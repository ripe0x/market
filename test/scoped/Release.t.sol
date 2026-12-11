// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Test} from "forge-std/Test.sol";
import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {ERC2981} from "@openzeppelin/contracts/token/common/ERC2981.sol";
import {IERC2981} from "@openzeppelin/contracts/interfaces/IERC2981.sol";
import {ERC1155Holder} from "@openzeppelin/contracts/token/ERC1155/utils/ERC1155Holder.sol";
import {ScopedMarket} from "../../contracts/scoped/ScopedMarket.sol";
import {FeePolicy} from "../../contracts/scoped/FeePolicy.sol";
import {NFTPolicy} from "../../contracts/scoped/NFTPolicy.sol";
import {NFTListings} from "../../contracts/scoped/NFTListings.sol";
import {Payments} from "../../contracts/scoped/Payments.sol";
import {Spec, Word, Source, Context, Payout} from "../../contracts/scoped/Types.sol";
import {Order} from "../../contracts/scoped/OrderBook.sol";

contract ListingNFT is ERC721,ERC2981 {
    constructor(address receiver,uint96 rate) ERC721("Listing fixture","LF") { _setDefaultRoyalty(receiver,rate); }
    function mint(address owner,uint256 id) external { _mint(owner,id); }
    function supportsInterface(bytes4 id) public view override(ERC721,ERC2981) returns(bool) {
        return super.supportsInterface(id);
    }
}

contract ListingReceiver is ERC1155Holder {
    function list(NFTListings helper,ListingNFT nft,uint256 tokenId) external returns(uint256) {
        nft.approve(address(helper),tokenId);
        return helper.list(nft,tokenId,100,1 ether,0);
    }
    function onERC1155Received(address,address,uint256,uint256,bytes memory) public pure override returns(bytes4) {
        revert("receiver refuses issuance");
    }
}

// A cooperating resource with mutable backing. Deliberately lets a receiver change it.
contract RevocableResource {
    bool public available=true;
    function revoke() external { available=false; }
    function run() external {}
    function validate(address) external pure returns(bool) { return true; }
    function backed(address) external view returns(bool) { return available; }
    function verify(address,Context calldata,bytes32) external pure returns(bool) { return true; }
    function royaltyInfo(address,uint256) external pure returns(address,uint256) { return (address(0),0); }
    function payouts(address,address,address,uint256,uint256) external pure returns(Payout[2] memory p) { return p; }
}
contract BackingReceiver is ERC1155Holder {
    RevocableResource immutable resource;
    constructor(RevocableResource t) { resource=t; }
    function buy(ScopedMarket m,uint256 id,address seller,uint256 rev) external payable {
        m.buy{value:msg.value}(id,seller,1,rev,msg.value,0);
    }
    function bid(ScopedMarket m,uint256 id) external payable { m.bid{value:msg.value}(id,1,msg.value); }
    function cancel(ScopedMarket m,uint256 id) external { m.cancelBid(id); }
    function onERC1155Received(address,address,uint256,uint256,bytes memory) public override returns(bytes4) {
        resource.revoke();
        return this.onERC1155Received.selector;
    }
}

contract ScopedReleaseTest is Test {
    ScopedMarket m;
    FeePolicy fee;
    NFTPolicy policy;
    NFTListings helper;
    ListingNFT nft;
    address alice=makeAddr("seller");
    address bob=makeAddr("buyer");
    address royalty=makeAddr("royalty");
    function setUp() public {
        m=new ScopedMarket(address(0));
        fee=new FeePolicy(m,alice,bob,100); fee.initialize();
        policy=new NFTPolicy(m,fee); helper=new NFTListings(policy);
        nft=new ListingNFT(royalty,500);
        nft.mint(alice,1); nft.mint(alice,2);
        vm.deal(alice,10 ether); vm.deal(bob,10 ether); vm.deal(address(this),10 ether);
        vm.prank(alice); nft.approve(address(helper),1);
    }
    function testAtomicEOAListingAndRoyaltyAdvertisement() public {
        uint256 nonce=m.creationNonce(address(helper));
        vm.prank(alice); uint256 id=helper.list(nft,1,100,1 ether,0.94 ether);
        assertEq(m.creationNonce(address(helper)),nonce+1);
        assertEq(nft.ownerOf(1),address(uint160(id)));
        assertEq(m.actionOf(id).issuer(),address(helper));
        assertEq(m.balanceOf(alice,id),1);
        assertEq(m.balanceOf(address(helper),id),0);
        assertEq(policy.actionForToken(address(nft),1),id);
        (address seller,Order memory order)=m.bestAsk(id);
        assertEq(seller,alice); assertEq(order.price,1 ether);
        assertTrue(m.supportsInterface(type(IERC2981).interfaceId));
        (address receiver,uint256 amount)=m.royaltyInfo(id,1 ether);
        assertEq(receiver,royalty); assertEq(amount,0.05 ether);
        (,amount)=m.royaltyInfo(id,20000); assertEq(amount,1000); // same unit, no native fee included
        vm.prank(bob); uint256 receipt=m.buyAndExecute{value:1 ether}(id,alice,1,order.revision,1 ether,0,1,bob,0);
        assertEq(nft.ownerOf(1),bob);
        assertEq(m.payments().creditOf(alice),0.94 ether);
        assertEq(m.payments().creditOf(royalty),0.05 ether);
        assertEq(m.payments().creditOf(address(uint160(fee.incomeId()))),0.01 ether);
        (receiver,amount)=m.royaltyInfo(id,1 ether); assertEq(receiver,address(0)); assertEq(amount,0);
        vm.prank(bob); m.claimReceipt(receipt,bob);
        (receiver,amount)=m.royaltyInfo(receipt,1 ether); assertEq(receiver,address(0)); assertEq(amount,0);
        assertEq(address(helper).balance,0);
    }
    function testInsufficientForwardingGasRollsBackThenAdequateAllowanceSucceeds() public {
        vm.prank(alice); uint256 id=helper.list(nft,1,100,1 ether,0);
        uint256 rev=m.askOf(id,alice).revision;
        vm.prank(bob); vm.expectRevert();
        m.buyAndExecute{value:1 ether,gas:350_000}(id,alice,1,rev,1 ether,0,1,bob,0);
        assertEq(nft.ownerOf(1),address(uint160(id)));
        assertEq(m.balanceOf(alice,id),1);
        assertEq(m.askOf(id,alice).revision,rev);
        assertEq(m.payments().totalCredits(),0);
        vm.prank(bob);
        m.buyAndExecute{value:1 ether,gas:3_000_000}(id,alice,1,rev,1 ether,0,1,bob,0);
        assertEq(nft.ownerOf(1),bob);
        assertEq(m.totalSupply(id),0);
    }
    function testListingFailureRollsBackDepositApprovalAndNonce() public {
        uint256 nonce=m.creationNonce(address(helper));
        vm.prank(alice); vm.expectRevert(); helper.list(nft,1,100,1 ether,2 ether);
        assertEq(nft.ownerOf(1),alice); assertEq(nft.getApproved(1),address(helper));
        assertEq(m.creationNonce(address(helper)),nonce);
        assertEq(policy.actionForToken(address(nft),1),0);
        vm.prank(bob); vm.expectRevert(); helper.list(nft,1,100,1 ether,0);
        assertEq(nft.ownerOf(1),alice);
        // No approval was granted for token 2.
        vm.prank(alice); vm.expectRevert(); helper.list(nft,2,100,1 ether,0);
        assertEq(nft.ownerOf(2),alice);
    }
    function testUnlistedPredictedCustodyCannotBeSubstitutedForInitialAsk() public {
        // Alice expects to receive an unlisted right issued by Bob. A distinct listing
        // commitment must not be able to use the NFT deposited to that expected address.
        Spec memory s;
        s.target=address(nft); s.targetHash=s.target.codehash; s.selector=nft.transferFrom.selector;
        s.words=new Word[](3); s.words[0]=Word(Source.Self,0);
        s.words[1]=Word(Source.Beneficiary,0); s.words[2]=Word(Source.Fixed,bytes32(uint256(1)));
        s.supply=1; s.maxUnits=1; s.consumable=true; s.surplusTo=alice; s.gasLimit=300_000;
        s.policy=address(policy); s.policyHash=s.policy.codehash;
        s.policyConfig=abi.encode(uint16(100),address(uint160(fee.incomeId())));
        uint256 nonce=m.creationNonce(bob);
        address unlisted=m.predictAction(bob,alice,s,nonce);
        address listed=m.predictListedAction(bob,alice,s,nonce,0,0);
        assertTrue(listed!=unlisted);
        assertTrue(listed!=m.predictListedAction(bob,alice,s,nonce,1 ether,0));
        assertTrue(m.predictListedAction(bob,alice,s,nonce,1 ether,0)
            !=m.predictListedAction(bob,alice,s,nonce,1 ether,1));
        vm.prank(alice); nft.transferFrom(alice,unlisted,1);
        vm.prank(bob); vm.expectRevert(); m.createAndAsk(s,alice,0,0);
        assertEq(nft.ownerOf(1),unlisted); assertEq(m.creationNonce(bob),nonce);
        vm.prank(bob); uint256 id=m.create(s,alice);
        assertEq(address(uint160(id)),unlisted); assertEq(m.balanceOf(alice,id),1);
        assertEq(m.askOf(id,alice).quantity,0);
        vm.prank(alice); m.execute(id,1,alice,0);
        assertEq(nft.ownerOf(1),alice);
    }
    function testInitialAskNeverAuthorizesExistingHolderUnits() public {
        vm.prank(alice); uint256 id=helper.list(nft,1,100,1 ether,0);
        vm.prank(bob); vm.expectRevert(); m.ask(id,1,0,0);
        vm.prank(alice); m.cancelAsk(id);
        assertEq(m.askOf(id,alice).quantity,0);
        assertEq(m.balanceOf(alice,id),1);
        vm.prank(alice); m.execute(id,1,alice,0);
        assertEq(nft.ownerOf(1),alice);
    }
    function testRejectingInitialRecipientCannotStrandDepositedNFT() public {
        ListingReceiver r=new ListingReceiver();
        nft.mint(address(r),3);
        uint256 nonce=m.creationNonce(address(helper));
        vm.expectRevert(); r.list(helper,nft,3);
        assertEq(nft.ownerOf(3),address(r));
        assertEq(nft.getApproved(3),address(0));
        assertEq(m.creationNonce(address(helper)),nonce);
    }
    function testExternalRoyaltyUnreducedByNativeFeeAndNativeCapRemains() public {
        ListingNFT high=new ListingNFT(royalty,10_000);
        high.mint(alice,1);
        vm.startPrank(alice); high.approve(address(helper),1);
        uint256 id=helper.list(high,1,100,1 ether,0); vm.stopPrank();
        (,uint256 amount)=m.royaltyInfo(id,1 ether); assertEq(amount,1 ether);
        (uint256 gross,uint256 net,uint256 rev)=m.quoteBuy(id,alice,bob,1);
        assertEq(gross,1 ether); assertEq(net,0);
        vm.prank(bob); m.buy{value:gross}(id,alice,1,rev,gross,0);
        assertEq(m.payments().creditOf(royalty),0.99 ether);
        assertEq(m.payments().creditOf(address(uint160(fee.incomeId()))),0.01 ether);
    }
    function testPrepaidETHRedemptionNeedsNoModuleOrApplicationTarget() public {
        Payments p=m.payments();
        Spec memory s;
        s.target=address(p); s.targetHash=s.target.codehash; s.selector=p.depositFor.selector;
        s.words=new Word[](1); s.words[0]=Word(Source.Beneficiary,0);
        s.supply=10; s.maxUnits=10; s.consumable=true; s.cancelable=true;
        s.backingPerUnit=0.1 ether; s.backingSpentPerUnit=0.1 ether; s.valuePerUnit=0.1 ether;
        s.surplusTo=alice; s.gasLimit=150_000;
        vm.prank(alice); uint256 id=m.createAndAsk{value:1 ether}(s,alice,0.12 ether,0.12 ether);
        uint256 rev=m.askOf(id,alice).revision;
        vm.prank(bob); m.buyAndExecute{value:0.36 ether}(id,alice,3,rev,0.36 ether,0,2,bob,0);
        assertEq(m.balanceOf(bob,id),1); assertEq(m.totalSupply(id),8);
        assertEq(p.creditOf(bob),0.2 ether); assertEq(p.creditOf(alice),0.36 ether);
        assertEq(address(m.actionOf(id)).balance,0.8 ether);
        vm.prank(bob); m.cancel(id,1);
        assertEq(p.creditOf(bob),0.3 ether);
        assertEq(address(m.actionOf(id)).balance,0.7 ether);
        vm.prank(alice); m.cancel(id,7);
        assertEq(p.creditOf(alice),1.06 ether); assertEq(m.totalSupply(id),0);
        assertEq(address(m.actionOf(id)).balance,0); assertEq(p.totalCredits(),1.36 ether);
    }
    function revocable() private returns(RevocableResource r,uint256 id) {
        r=new RevocableResource();
        Spec memory s;
        s.target=address(r); s.targetHash=s.target.codehash; s.selector=r.run.selector;
        s.words=new Word[](0); s.supply=1; s.maxUnits=1; s.consumable=true; s.cancelable=true;
        s.surplusTo=alice; s.gasLimit=100_000; s.policy=address(r); s.policyHash=s.policy.codehash;
        vm.prank(alice); id=m.createAndAsk(s,alice,1 ether,0);
    }
    function testAskReceiverCannotFinishSaleWithRevokedBacking() public {
        (RevocableResource r,uint256 id)=revocable();
        BackingReceiver buyer=new BackingReceiver(r);
        uint256 rev=m.askOf(id,alice).revision;
        vm.expectRevert(); buyer.buy{value:1 ether}(m,id,alice,rev);
        assertTrue(r.available()); assertEq(m.balanceOf(alice,id),1);
        assertEq(m.balanceOf(address(buyer),id),0);
        assertEq(m.askOf(id,alice).revision,rev);
        assertEq(m.payments().totalCredits(),0); assertEq(address(m).balance,0);
    }
    function testBidReceiverCannotFinishSaleWithRevokedBacking() public {
        (RevocableResource r,uint256 id)=revocable();
        BackingReceiver buyer=new BackingReceiver(r);
        buyer.bid{value:1 ether}(m,id);
        uint256 rev=m.bidOf(id,address(buyer)).revision;
        vm.prank(alice); vm.expectRevert(); m.sell(id,address(buyer),1,rev,0,0);
        assertTrue(r.available()); assertEq(m.balanceOf(alice,id),1);
        assertEq(m.bidOf(id,address(buyer)).revision,rev);
        assertEq(m.totalBidEscrow(),1 ether); assertEq(m.payments().totalCredits(),0);
        buyer.cancel(m,id); assertEq(m.payments().creditOf(address(buyer)),1 ether);
    }
}
