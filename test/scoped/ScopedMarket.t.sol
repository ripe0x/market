// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Test} from "forge-std/Test.sol";
import {ERC1155Holder} from "@openzeppelin/contracts/token/ERC1155/utils/ERC1155Holder.sol";
import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {ERC2981} from "@openzeppelin/contracts/token/common/ERC2981.sol";
import {ScopedMarket} from "../../contracts/scoped/ScopedMarket.sol";
import {Action} from "../../contracts/scoped/Action.sol";
import {Payments} from "../../contracts/scoped/Payments.sol";
import {FeePolicy} from "../../contracts/scoped/FeePolicy.sol";
import {NFTPolicy} from "../../contracts/scoped/NFTPolicy.sol";
import {Spec, Source, Word, Context} from "../../contracts/scoped/Types.sol";
import {Order} from "../../contracts/scoped/OrderBook.sol";

contract ScopedTarget {
    bool public fail;
    uint256 public count;
    uint256 public number;
    address public lastCaller;
    address public recipient;
    function setFail(bool value) external { fail = value; }
    function run(uint256 q, address to, uint256 n) external payable {
        require(!fail, "target refused");
        count += q; number = n; lastCaller = msg.sender; recipient = to;
    }
    function oversized() external pure {
        assembly { return(0, 4097) }
    }
    function reenter(ScopedMarket m, uint256 id) external {
        // This contract can hold units itself. Same-ID mutation must still be blocked.
        (bool ok,) = address(m).call(abi.encodeCall(m.surrender, (id, 1)));
        require(!ok, "reentry allowed");
    }
}
contract ScopedReceiver is ERC1155Holder {
    bool public reject;
    function setReject(bool r) external { reject = r; }
    function place(ScopedMarket m, uint256 id, uint256 q, uint256 price) external payable {
        m.bid{value: msg.value}(id,q,price);
    }
    function exercise(ScopedMarket m, uint256 id) external returns (uint256) {
        return m.execute(id, 1, address(this), 0);
    }
    function claim(ScopedMarket m, uint256 id, address to) external { m.claimReceipt(id,to); }
    function onERC1155Received(address, address, uint256, uint256, bytes memory)
        public view override returns (bytes4)
    {
        require(!reject, "receiver refused");
        return this.onERC1155Received.selector;
    }
}
contract ScopedNFT is ERC721, ERC2981 {
    constructor(address royalty) ERC721("Fixture","FIX") { _setDefaultRoyalty(royalty,500); }
    function mint(address to,uint256 id) external { _mint(to,id); }
    function supportsInterface(bytes4 id) public view override(ERC721,ERC2981) returns(bool) {
        return super.supportsInterface(id);
    }
}
contract ScopedMarketTest is Test, ERC1155Holder {
    ScopedMarket m;
    Payments p;
    ScopedTarget target;
    address alice = makeAddr("alice");
    address bob = makeAddr("bob");
    address carol = makeAddr("carol");
    address royalty = makeAddr("royalty");
    function setUp() public {
        m = new ScopedMarket(address(0));
        p = m.payments();
        target = new ScopedTarget();
        vm.deal(alice,100 ether); vm.deal(bob,100 ether); vm.deal(carol,100 ether);
        vm.deal(address(this),100 ether);
    }
    function _spec(uint256 q) internal view returns (Spec memory s) {
        s.target = address(target); s.targetHash = address(target).codehash;
        s.selector = target.run.selector;
        s.words = new Word[](3);
        s.words[0] = Word(Source.Units,0);
        s.words[1] = Word(Source.Beneficiary,0);
        s.words[2] = Word(Source.Number,0);
        s.maxNumber = 100; s.supply = q; s.maxUnits = q;
        s.consumable = true; s.cancelable = true; s.surplusTo = alice; 
    }
    function _create(uint256 q) internal returns(uint256 id) {
        vm.prank(alice); id = m.create(_spec(q),alice);
    }
    function _ask(uint256 id,uint256 q,uint256 price) internal returns(uint256 rev) {
        vm.prank(alice); m.ask(id,q,price,price);
        rev = m.askOf(id,alice).orderId;
    }
    function testExactInvocationAndNoOpenAuthority() public {
        uint256 id = _create(3);
        Action a = m.actionOf(id);
        assertEq(a.preview(Context(alice,bob,2,99)),abi.encodeCall(target.run,(2,bob,99)));
        vm.prank(bob); vm.expectRevert(); m.execute(id,1,bob,0);
        vm.prank(alice); vm.expectRevert(); m.execute(id,1,bob,101);
        vm.prank(alice); vm.expectRevert(); a.perform(Context(alice,bob,1,0));
        (bool ok,) = address(a).call(abi.encodeWithSignature("call(address,uint256,bytes)",address(target),0,abi.encodeCall(target.run,(1,bob,0))));
        assertFalse(ok);
        vm.prank(alice); uint256 receiptId = m.execute(id,2,bob,99);
        assertEq(target.lastCaller(),address(a)); assertEq(target.recipient(),bob); assertEq(target.number(),99);
        assertEq(target.count(),2); assertEq(m.balanceOf(alice,id),1); assertEq(m.totalSupply(id),1);
        assertEq(m.totalSupply(receiptId),0);
        vm.prank(alice); m.claimReceipt(receiptId,carol);
        assertEq(m.balanceOf(carol,receiptId),1);
        vm.prank(carol); vm.expectRevert(); m.execute(receiptId,1,carol,0);
    }
    function testReserveExactFundingAndIndependentClaim() public {
        Spec memory s = _spec(100);
        s.backingPerUnit = 0.1 ether; s.backingSpentPerUnit = 0.08 ether; s.valuePerUnit = 0.09 ether;
        vm.prank(alice); uint256 id = m.create{value:10 ether}(s,alice);
        vm.prank(alice); m.safeTransferFrom(alice,bob,id,10,"");
        vm.prank(bob); vm.expectRevert(); m.execute{value:0.029 ether}(id,3,bob,0);
        vm.prank(bob); m.execute{value:0.03 ether}(id,3,bob,0);
        assertEq(address(m.actionOf(id)).balance,9.7 ether);
        assertEq(address(target).balance,0.27 ether);
        assertEq(p.creditOf(bob),0.06 ether);
        assertEq(m.totalSupply(id),97);
        target.setFail(true);
        vm.prank(bob); m.surrender(id,7);
        assertEq(p.creditOf(bob),0.76 ether);
        assertEq(address(m.actionOf(id)).balance,9 ether);
        assertEq(m.totalSupply(id),90);
        assertEq(address(p).balance,p.totalCredits());
    }
    function testFixedRefundCannotBeStolenByBuyer() public {
        Spec memory s = _spec(1); s.refundTo = alice; s.backingPerUnit = 1 ether;
        vm.prank(alice); uint256 id = m.create{value:1 ether}(s,alice);
        uint256 rev = _ask(id,1,0.2 ether);
        vm.prank(bob); m.buy{value:0.2 ether}(id,alice,1,rev,0);
        vm.prank(bob); m.surrender(id,1);
        assertEq(p.creditOf(alice),1.2 ether); assertEq(p.creditOf(bob),0);
    }
    function testCombinedFailureRestoresAskFundsAndOwnership() public {
        uint256 id = _create(2); uint256 rev = _ask(id,2,1 ether);
        target.setFail(true);
        vm.prank(bob); vm.expectRevert(); m.buyAndExecute{value:1 ether}(id,alice,1,rev,0,1,bob,0);
        assertEq(m.askOf(id,alice).orderId,rev); assertEq(m.askOf(id,alice).quantity,2);
        assertEq(m.balanceOf(alice,id),2); assertEq(m.balanceOf(bob,id),0); assertEq(p.totalCredits(),0);
        target.setFail(false);
        vm.prank(bob); m.buyAndExecute{value:1 ether}(id,alice,1,rev,0,1,bob,0);
        assertEq(m.totalSupply(id),1); assertEq(m.balanceOf(alice,id),1); assertEq(p.creditOf(alice),1 ether);
        assertEq(m.askOf(id,alice).quantity,1);
    }
    function testOutbidCancelPreservesOtherOrdersAndEscrow() public {
        uint256 id = _create(4);
        vm.prank(bob); m.bid{value:2 ether}(id,2,1 ether);
        uint256 rev = m.bidOf(id,bob).orderId;
        vm.prank(carol); m.bid{value:2 ether}(id,1,2 ether);
        (address best,) = m.bestBid(id); assertEq(best,carol);
        vm.prank(carol); m.cancelBid(id);
        (best,) = m.bestBid(id); assertEq(best,bob);
        assertEq(m.bidOf(id,bob).orderId,rev);
        assertEq(p.creditOf(carol),2 ether);
        vm.prank(alice); m.sell(id,bob,1,rev,1 ether,0);
        assertEq(m.bidOf(id,bob).quantity,1); assertEq(m.balanceOf(bob,id),1);
        assertEq(m.totalBidEscrow(),1 ether); assertEq(address(m).balance,1 ether);
        vm.prank(bob); m.cancelBid(id);
        assertEq(m.totalBidEscrow(),0); assertEq(p.creditOf(bob),1 ether);
        assertEq(p.creditOf(alice),1 ether);
    }
    function testRejectingBestBidDoesNotBlockNamedAlternative() public {
        uint256 id = _create(1);
        vm.prank(bob); m.bid{value:1 ether}(id,1,1 ether);
        ScopedReceiver bad = new ScopedReceiver();
        bad.setReject(true);
        bad.place{value:2 ether}(m,id,1,2 ether);
        uint256 badRevision = m.bidOf(id,address(bad)).orderId;
        uint256 goodRevision = m.bidOf(id,bob).orderId;
        vm.prank(alice); vm.expectRevert(); m.sell(id,address(bad),1,badRevision,0,0);
        assertEq(m.totalBidEscrow(),3 ether);
        vm.prank(alice); m.sell(id,bob,1,goodRevision,1 ether,0);
        assertEq(m.balanceOf(bob,id),1); assertEq(m.totalBidEscrow(),2 ether);
    }
    function testReceiptRejectionCannotUndoExecution() public {
        ScopedReceiver r = new ScopedReceiver();
        uint256 id = _create(1);
        vm.prank(alice); m.safeTransferFrom(alice,address(r),id,1,"");
        r.setReject(true);
        uint256 receiptId = r.exercise(m,id);
        assertEq(m.totalSupply(id),0); assertEq(target.count(),1);
        vm.expectRevert(); r.claim(m,receiptId,address(r));
        r.claim(m,receiptId,bob);
        assertEq(m.balanceOf(bob,receiptId),1);
    }
    function testOutgoingTransferInvalidatesAskAndIncomingDoesNot() public {
        uint256 id = _create(4);
        _ask(id,4,1 ether);
        vm.prank(alice); m.safeTransferFrom(alice,bob,id,1,"");
        assertEq(m.askOf(id,alice).quantity,0);
        vm.prank(bob); m.ask(id,1,1 ether,0);
        uint256 rev = m.askOf(id,bob).orderId;
        vm.prank(alice); m.safeTransferFrom(alice,bob,id,1,"");
        assertEq(m.askOf(id,bob).orderId,rev);
        vm.prank(bob); m.safeTransferFrom(bob,bob,id,1,"");
        assertEq(m.askOf(id,bob).quantity,0);
    }
    function testExpiredClaimsAndBidsExitEvenWithDeadTarget() public {
        Spec memory s = _spec(2); s.deadline = uint64(block.timestamp + 100); s.backingPerUnit = 1 ether; s.cancelable = false;
        vm.prank(alice); uint256 id = m.create{value:2 ether}(s,alice);
        vm.prank(bob); m.bid{value:1 ether}(id,1,1 ether);
        vm.warp(s.deadline);
        vm.etch(address(target),"");
        vm.prank(alice); m.surrender(id,2);
        vm.prank(bob); m.cancelBid(id);
        assertEq(p.creditOf(alice),2 ether); assertEq(p.creditOf(bob),1 ether);
        assertEq(m.totalBidEscrow(),0);
    }
    function testReturnDataBombRollsBack() public {
        Spec memory s = _spec(1);
        s.selector = target.oversized.selector; s.words = new Word[](0); s.maxNumber = 0;
        vm.prank(alice); uint256 id = m.create(s,alice);
        vm.prank(alice); vm.expectRevert(); m.execute(id,1,alice,0);
        assertEq(m.balanceOf(alice,id),1);
    }
    function testFeesAreOrdinaryActionsAndSnapshotNFTPolicy() public {
        FeePolicy f = new FeePolicy(m,alice,bob,100);
        f.initialize();
        uint256 incomeId = f.incomeId(); uint256 rateId = f.rateId();
        vm.expectRevert(); f.initialize();
        vm.prank(alice); vm.expectRevert(); f.setRate(0);
        NFTPolicy policy = new NFTPolicy(m,f);
        ScopedNFT nft = new ScopedNFT(royalty);
        nft.mint(alice,7);
        Spec memory s = _spec(1);
        s.target = address(nft); s.targetHash = s.target.codehash; s.selector = nft.transferFrom.selector;
        s.words[0] = Word(Source.Self,0); s.words[1] = Word(Source.Beneficiary,0); s.words[2] = Word(Source.Fixed,bytes32(uint256(7)));
        s.maxNumber = 0; s.cancelable = false; s.policy = address(policy); s.policyHash = s.policy.codehash;
        s.policyConfig = abi.encode(uint16(100));
        vm.prank(alice); uint256 id = m.create(s,alice);
        vm.prank(alice); vm.expectRevert(); m.ask(id,1,1 ether,0);
        vm.prank(alice); nft.transferFrom(alice,address(uint160(id)),7);
        assertEq(policy.actionForToken(address(nft),7),id);
        vm.prank(bob); m.execute(rateId,1,bob,25);
        assertEq(f.rate(),25);
        vm.prank(alice); m.ask(id,1,1 ether,0.94 ether);
        uint256 rev = m.askOf(id,alice).orderId;
        vm.prank(carol); m.buyAndExecute{value:1 ether}(id,alice,1,rev,0,1,carol,0);
        assertEq(nft.ownerOf(7),carol);
        assertEq(p.creditOf(alice),0.94 ether); assertEq(p.creditOf(royalty),0.05 ether);
        assertEq(p.creditOf(address(uint160(f.incomeId()))),0.01 ether);
        uint256 aliceBefore=alice.balance;
        vm.prank(alice); m.execute(incomeId,1,alice,0.01 ether);
        assertEq(alice.balance,aliceBefore+0.01 ether);
        assertEq(p.creditOf(alice),0.94 ether);
        assertEq(p.creditOf(address(uint160(incomeId))),0);
        vm.prank(alice); m.safeTransferFrom(alice,carol,incomeId,1,"");
        p.depositFor{value:0.3 ether}(address(uint160(f.incomeId())));
        vm.prank(alice); vm.expectRevert(); m.execute(incomeId,1,alice,0);
        uint256 carolBefore=carol.balance;
        vm.prank(carol); m.execute(incomeId,1,carol,0.1 ether);
        assertEq(carol.balance,carolBefore+0.1 ether);
        assertEq(p.creditOf(address(uint160(incomeId))),0.2 ether);
        vm.prank(carol); vm.expectRevert(); m.execute(incomeId,1,carol,0.3 ether);
        assertEq(p.creditOf(address(uint160(incomeId))),0.2 ether);
        vm.prank(carol); m.execute(incomeId,1,carol,0.2 ether);
        assertEq(carol.balance,carolBefore+0.3 ether);
        assertEq(p.creditOf(carol),0); assertEq(p.creditOf(alice),0.94 ether);
        assertEq(p.creditOf(address(uint160(incomeId))),0);
    }
}
