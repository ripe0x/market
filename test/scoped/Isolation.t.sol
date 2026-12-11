// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;
import {Test} from "forge-std/Test.sol";
import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {ScopedMarket} from "../../contracts/scoped/ScopedMarket.sol";
import {Payments} from "../../contracts/scoped/Payments.sol";
import {Action} from "../../contracts/scoped/Action.sol";
import {Spec,Source,Word,Context,Payout} from "../../contracts/scoped/Types.sol";
import {Order} from "../../contracts/scoped/OrderBook.sol";

contract AttackNFT is ERC721 {
    constructor() ERC721("Attack fixture","AF") {}
    function mint(address owner,uint256 id) external { _mint(owner,id); }
}
contract ExternalForwarder {
    IERC721 immutable nft;
    address immutable victim;
    uint256 immutable tokenId;
    bool public blocked;
    constructor(IERC721 n,address v,uint256 id) { nft=n; victim=v; tokenId=id; }
    function invoke(address recipient) external {
        (bool ok,)=address(nft).call(abi.encodeCall(IERC721.transferFrom,(victim,recipient,tokenId)));
        blocked=!ok;
        require(blocked,"forwarder acquired action identity");
    }
}
contract OverpayPolicy {
    function validate(address) external pure returns(bool) { return true; }
    function backed(address) external pure returns(bool) { return true; }
    function verify(address,Context calldata,bytes32) external pure returns(bool) { return true; }
    function royaltyInfo(address,uint256) external pure returns(address,uint256) { return (address(0),0); }
    function payouts(address,uint256,uint256 gross) external pure returns(Payout[2] memory p) {
        p[0]=Payout(address(0x1234),gross+1);
    }
}
contract NoopTarget { function invoke() external {} }
contract ScopedIsolationTest is Test {
    ScopedMarket m;
    NoopTarget target;
    address alice=makeAddr("holder");
    address bob=makeAddr("attacker");
    address carol=makeAddr("buyer");
    function setUp() public {
        m=new ScopedMarket(address(0)); target=new NoopTarget();
        vm.deal(alice,100 ether); vm.deal(bob,100 ether); vm.deal(carol,100 ether);
    }
    function spec(address t,bytes4 selector,uint256 q) private view returns(Spec memory s) {
        s.target=t; s.targetHash=t.codehash; s.selector=selector; s.words=new Word[](0);
        s.supply=q; s.maxUnits=1; s.consumable=true; s.cancelable=true;
        s.surplusTo=alice; 
    }
    function testTargetCannotUseApprovalGrantedToAction() public {
        AttackNFT nft=new AttackNFT(); nft.mint(alice,7);
        ExternalForwarder forwarder=new ExternalForwarder(nft,alice,7);
        Spec memory s=spec(address(forwarder),forwarder.invoke.selector,1);
        s.words=new Word[](1); s.words[0]=Word(Source.Beneficiary,0);
        vm.prank(bob); uint256 id=m.create(s,bob);
        vm.prank(alice); nft.approve(address(uint160(id)),7);
        vm.prank(bob); m.execute(id,1,bob,0);
        assertTrue(forwarder.blocked()); assertEq(nft.ownerOf(7),alice);
        assertEq(m.totalSupply(id),0);
    }
    function testCanonicalActionHasNoImplicitMarketOrVaultAuthority() public {
        Spec memory ordinary=spec(address(target),target.invoke.selector,1);
        vm.prank(alice); uint256 victim=m.create(ordinary,alice);
        Spec memory s=spec(address(m),m.safeTransferFrom.selector,1);
        // Exact ABI bytes, including an empty fixed dynamic tail. Provenance is not approval.
        s.words=new Word[](6);
        s.words[0]=Word(Source.Fixed,bytes32(uint256(uint160(alice))));
        s.words[1]=Word(Source.Beneficiary,0);
        s.words[2]=Word(Source.Fixed,bytes32(victim));
        s.words[3]=Word(Source.Fixed,bytes32(uint256(1)));
        s.words[4]=Word(Source.Fixed,bytes32(uint256(160)));
        s.words[5]=Word(Source.Fixed,0);
        vm.prank(bob); uint256 attempt=m.create(s,bob);
        vm.prank(bob); vm.expectRevert(); m.execute(attempt,1,bob,0);
        assertEq(m.balanceOf(alice,victim),1); assertEq(m.balanceOf(bob,attempt),1);
        Payments p=m.payments();
        vm.prank(alice); p.depositFor{value:1 ether}(alice);
        s=spec(address(p),p.withdraw.selector,1);
        s.words=new Word[](2); s.words[0]=Word(Source.Beneficiary,0);
        s.words[1]=Word(Source.Fixed,bytes32(uint256(1 ether)));
        vm.prank(bob); uint256 debit=m.create(s,bob);
        vm.prank(bob); vm.expectRevert(); m.execute(debit,1,bob,0);
        assertEq(p.creditOf(alice),1 ether); assertEq(address(p).balance,1 ether);
        assertEq(m.balanceOf(bob,debit),1);
    }
    function testPolicyCannotAllocateMoreThanTheGrossPrice() public {
        OverpayPolicy policy=new OverpayPolicy();
        Spec memory s=spec(address(target),target.invoke.selector,1);
        s.policy=address(policy); s.policyHash=s.policy.codehash;
        vm.prank(alice); uint256 id=m.create(s,alice);
        vm.prank(alice); m.ask(id,1,1 ether,0);
        uint256 askRev=m.askOf(id,alice).orderId;
        vm.prank(bob); vm.expectRevert(); m.buy{value:1 ether}(id,alice,1,askRev,0);
        vm.prank(bob); m.bid{value:1 ether}(id,1,1 ether);
        uint256 bidRev=m.bidOf(id,bob).orderId;
        vm.prank(alice); vm.expectRevert(); m.sell(id,bob,1,bidRev,0,0);
        assertEq(m.totalBidEscrow(),1 ether); assertEq(m.payments().totalCredits(),0);
        assertEq(m.balanceOf(alice,id),1); assertEq(m.askOf(id,alice).orderId,askRev);
        assertEq(m.bidOf(id,bob).orderId,bidRev);
    }
    function testPartialFillRetainsIdentityAndReplacementRejectsOldOrder() public {
        Spec memory s=spec(address(target),target.invoke.selector,6);
        vm.prank(alice); uint256 id=m.create(s,alice);
        vm.prank(alice); m.ask(id,4,1 ether,0);
        uint256 askId=m.askOf(id,alice).orderId;
        vm.prank(bob); m.buy{value:1 ether}(id,alice,1,askId,0);
        assertEq(m.askOf(id,alice).orderId,askId);
        vm.prank(carol); m.buy{value:1 ether}(id,alice,1,askId,0);
        assertEq(m.askOf(id,alice).quantity,2);
        vm.prank(alice); m.ask(id,4,1 ether,0);
        uint256 nextAsk=m.askOf(id,alice).orderId;
        assertTrue(nextAsk!=askId);
        vm.prank(bob); vm.expectRevert(); m.buy{value:1 ether}(id,alice,1,askId,0);
        vm.prank(bob); vm.expectRevert(); m.buy{value:1 ether+1}(id,alice,1,nextAsk,0);
        vm.prank(carol); m.bid{value:2 ether}(id,2,1 ether);
        uint256 bidId=m.bidOf(id,carol).orderId;
        vm.prank(alice); m.sell(id,carol,1,bidId,1 ether,0);
        assertEq(m.bidOf(id,carol).orderId,bidId);
        vm.prank(alice); m.sell(id,carol,1,bidId,1 ether,0);
        assertEq(m.totalBidEscrow(),0); assertEq(m.balanceOf(carol,id),3);
        vm.prank(carol); m.bid{value:1 ether}(id,1,1 ether);
        assertTrue(m.bidOf(id,carol).orderId!=bidId);
        vm.prank(alice); vm.expectRevert(); m.sell(id,carol,1,bidId,1 ether,0);
        assertEq(m.totalBidEscrow(),1 ether);
    }
    function test1024IndependentBidsAndPriorityRestoration() public {
        Spec memory s=spec(address(target),target.invoke.selector,1);
        vm.prank(alice); uint256 id=m.create(s,alice);
        uint256 n=1024;
        uint256 lastInsertGas;
        for(uint256 i=1;i<=n;++i) {
            address who=address(uint160(0x10000+i));
            vm.deal(who,i);
            uint256 before=gasleft();
            vm.prank(who); m.bid{value:i}(id,1,i);
            lastInsertGas=before-gasleft();
        }
        uint256 readBefore=gasleft();
        (address root,Order memory order)=m.bestBid(id);
        uint256 readGas=readBefore-gasleft();
        assertEq(root,address(uint160(0x10000+n))); assertEq(order.price,n);
        assertEq(m.totalBidEscrow(),n*(n+1)/2);
        uint256 cancelBefore=gasleft();
        vm.prank(root); m.cancelBid(id);
        uint256 cancelGas=cancelBefore-gasleft();
        (root,order)=m.bestBid(id);
        assertEq(root,address(uint160(0x10000+n-1))); assertEq(order.price,n-1);
        assertEq(m.totalBidEscrow(),n*(n-1)/2);
        assertLt(readGas,100_000); assertLt(lastInsertGas,2_000_000); assertLt(cancelGas,2_000_000);
        emit log_named_uint("1024 book warm root read gas",readGas);
        emit log_named_uint("1024 book final insert gas",lastInsertGas);
        emit log_named_uint("1024 book root cancel gas",cancelGas);
    }
}
