// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {CoreBase} from "./helpers/CoreFixtures.sol";
import {OfferNFT} from "./helpers/OfferFixtures.sol";
import {ActionAccount} from "../../contracts/ActionAccount.sol";
import {OfferAccount} from "../../contracts/OfferAccount.sol";
import {IMarket} from "../../contracts/IMarket.sol";
import {IOfferMarket} from "../../contracts/IOfferMarket.sol";
import {INFTFeePolicy} from "../../contracts/interfaces/INFTFeePolicy.sol";
import {INFTBidOffer} from "../../contracts/interfaces/INFTBidOffer.sol";
import {NFTTradeBase} from "../../contracts/actions/NFTTradeBase.sol";
import {NFTDeliveryAction} from "../../contracts/actions/NFTDeliveryAction.sol";
import {NFTBidAction} from "../../contracts/actions/NFTBidAction.sol";
import {NFTBidOffer} from "../../contracts/offers/NFTBidOffer.sol";
import {
    CreateSpec,
    OfferSpec,
    BuyLimits,
    AccountState,
    ExecutionAccess,
    EthRecoveryMode
} from "../../contracts/MarketTypes.sol";

/// @dev Local policy fixture for normal changes and unavailable dependency responses.
contract SnapshotFeePolicy is INFTFeePolicy {
    address private immutable _operator;
    uint16 private _rate = 100;
    address private _recipient;
    bool private _available = true;

    constructor(address recipient) {
        _operator = msg.sender;
        _recipient = recipient;
    }

    function setRate(uint16 rate) external {
        require(msg.sender == _operator);
        _rate = rate;
    }

    function setRecipient(address recipient) external {
        require(msg.sender == _operator);
        _recipient = recipient;
    }

    function setAvailable(bool available) external {
        require(msg.sender == _operator);
        _available = available;
    }

    function currentFee() external view returns (uint16, address) {
        require(_available);
        return (_rate, _recipient);
    }
}

contract FeeSnapshotsTest is CoreBase {
    SnapshotFeePolicy private policy;
    NFTDeliveryAction private delivery;
    NFTBidAction private bid;
    NFTBidOffer private offers;
    OfferNFT private nft;
    address private feeTo;
    address private royaltyTo;
    address private recipient;

    function setUp() public override {
        super.setUp();
        feeTo = makeAddr("snapshot fee recipient");
        royaltyTo = makeAddr("snapshot royalty recipient");
        recipient = makeAddr("snapshot fixed recipient");
        policy = new SnapshotFeePolicy(feeTo);
        delivery = new NFTDeliveryAction(IMarket(address(market)), policy);
        bid = new NFTBidAction(IMarket(address(market)), policy);
        offers = new NFTBidOffer(IOfferMarket(address(market)), policy);
        nft = new OfferNFT(royaltyTo);
        vm.prank(issuer);
        nft.setApprovalForAll(address(delivery), true);
        vm.startPrank(buyer);
        nft.setApprovalForAll(address(bid), true);
        nft.setApprovalForAll(address(offers), true);
        vm.stopPrank();
        vm.startPrank(other);
        nft.setApprovalForAll(address(bid), true);
        nft.setApprovalForAll(address(offers), true);
        vm.stopPrank();
    }

    function testDeliveryKeepsItsFeeThroughRateChangeAndRepeatedResale() public {
        ActionAccount oldAccount = _delivery(1, 100);
        bytes32 commitment = oldAccount.commitmentHash();
        BuyLimits memory limits = _list(oldAccount, 1 ether);
        vm.prank(buyer);
        oldAccount.buy{value: 1 ether}(limits);
        assertEq(oldAccount.creditOf(feeTo), 0.01 ether);

        policy.setRate(25);
        ActionAccount newAccount = _delivery(2, 25);
        assertEq(delivery.feeBps(), 25);
        assertEq(delivery.viewOf(address(oldAccount)).feeBps, 100);
        assertEq(delivery.viewOf(address(newAccount)).feeBps, 25);
        assertEq(oldAccount.activationTerms(), abi.encode(uint16(100), feeTo));
        assertEq(newAccount.activationTerms(), abi.encode(uint16(25), feeTo));

        limits = _list(oldAccount, 2 ether);
        assertEq(oldAccount.quoteOwnershipSale(other).payouts[0].amount, 0.02 ether);
        assertEq(oldAccount.quoteOwnershipSale(other).sellerProceeds, 1.88 ether);
        vm.prank(other);
        oldAccount.buy{value: 2 ether}(limits);
        assertEq(oldAccount.creditOf(feeTo), 0.03 ether);
        assertEq(oldAccount.creditOf(royaltyTo), 0.15 ether);
        assertEq(oldAccount.commitmentHash(), commitment);

        limits = _list(newAccount, 1 ether);
        assertEq(newAccount.quoteOwnershipSale(buyer).payouts[0].amount, 0.0025 ether);
        vm.prank(buyer);
        newAccount.buy{value: 1 ether}(limits);
        assertEq(newAccount.creditOf(feeTo), 0.0025 ether);
        assertEq(newAccount.creditOf(issuer), 0.9475 ether);
        vm.prank(other);
        oldAccount.execute(abi.encode(other));
        assertEq(nft.ownerOf(1), other);
    }

    function testBidActionKeepsOriginalFeeForRemainingFills() public {
        ActionAccount oldAccount = _bid(100, 2);
        bytes32 commitment = oldAccount.commitmentHash();
        nft.mint(buyer, 1);
        vm.prank(buyer);
        oldAccount.execute(abi.encode(uint256(1), 0.94 ether, buyer));

        policy.setRate(25);
        ActionAccount newAccount = _bid(25, 1);
        assertEq(bid.feeBps(), 25);
        assertEq(bid.viewOf(address(oldAccount)).feeBps, 100);
        assertEq(bid.viewOf(address(newAccount)).feeBps, 25);
        assertEq(bid.quoteExecution(address(oldAccount), 2).deductions.fee, 0.01 ether);
        assertEq(bid.quoteExecution(address(newAccount), 3).deductions.fee, 0.0025 ether);
        nft.mint(other, 2);
        nft.mint(buyer, 3);
        vm.prank(other);
        oldAccount.execute(abi.encode(uint256(2), 0.94 ether, other));
        vm.prank(buyer);
        newAccount.execute(abi.encode(uint256(3), 0.9475 ether, buyer));

        assertEq(oldAccount.creditOf(feeTo), 0.02 ether);
        assertEq(oldAccount.creditOf(royaltyTo), 0.1 ether);
        assertEq(newAccount.creditOf(feeTo), 0.0025 ether);
        assertEq(newAccount.creditOf(buyer), 0.9475 ether);
        assertEq(oldAccount.commitmentHash(), commitment);
        assertEq(uint8(oldAccount.state()), uint8(AccountState.Completed));
        assertEq(nft.ownerOf(2), issuer);
        assertEq(nft.ownerOf(3), issuer);
    }

    function testOfferKeepsOriginalFeeForRemainingFills() public {
        OfferAccount oldOffer = _offer(100, 2);
        bytes32 commitment = oldOffer.commitmentHash();
        nft.mint(buyer, 1);
        vm.prank(buyer);
        oldOffer.fill(abi.encode(uint256(1), 0.94 ether, buyer));

        policy.setRate(25);
        OfferAccount newOffer = _offer(25, 1);
        assertEq(offers.feeBps(), 25);
        assertEq(offers.viewOf(address(oldOffer)).feeBps, 100);
        assertEq(offers.viewOf(address(newOffer)).feeBps, 25);
        assertEq(offers.quoteFill(address(oldOffer), 2).deductions.fee, 0.01 ether);
        assertEq(offers.quoteFill(address(newOffer), 3).deductions.fee, 0.0025 ether);
        nft.mint(other, 2);
        nft.mint(buyer, 3);
        vm.prank(other);
        oldOffer.fill(abi.encode(uint256(2), 0.94 ether, other));
        vm.prank(buyer);
        newOffer.fill(abi.encode(uint256(3), 0.9475 ether, buyer));

        assertEq(oldOffer.creditOf(feeTo), 0.02 ether);
        assertEq(oldOffer.creditOf(royaltyTo), 0.1 ether);
        assertEq(newOffer.creditOf(feeTo), 0.0025 ether);
        assertEq(newOffer.creditOf(buyer), 0.9475 ether);
        assertEq(oldOffer.commitmentHash(), commitment);
        assertEq(uint8(oldOffer.state()), uint8(AccountState.Completed));
        assertEq(nft.ownerOf(2), recipient);
        assertEq(nft.ownerOf(3), recipient);
    }

    function testStaleFeeConsentRevertsCreationWithoutMovingAssetsOrCapital() public {
        nft.mint(issuer, 1);
        CreateSpec memory deliverySpec = _deliverySpec(1, 100);
        CreateSpec memory bidSpec = _bidSpec(100, 1);
        OfferSpec memory offerSpec = _offerSpec(100, 1);
        uint64 nonce = vm.getNonce(address(market));
        uint256 issuerBalance = issuer.balance;
        policy.setRate(25);
        bytes memory reason = abi.encodeWithSelector(NFTTradeBase.FeeRateChanged.selector, uint16(100), uint16(25));

        vm.expectRevert(reason);
        vm.prank(issuer);
        market.create{value: 1 ether}(deliverySpec, issuer);
        vm.expectRevert(reason);
        vm.prank(issuer);
        market.create{value: 1 ether}(bidSpec, issuer);
        vm.expectRevert(reason);
        vm.prank(issuer);
        market.createOffer{value: 1 ether}(offerSpec);

        assertEq(nft.ownerOf(1), issuer);
        assertEq(issuer.balance, issuerBalance);
        assertEq(address(market).balance, 0);
        assertEq(vm.getNonce(address(market)), nonce);
        assertEq(market.balanceOf(issuer, uint256(uint160(vm.computeCreateAddress(address(market), nonce)))), 0);
        assertEq(bid.candidateCount(bid.scopeFor(nft, true, 0)), 0);
        assertEq(offers.candidateCount(offers.scopeFor(nft, true, 0)), 0);
    }

    function testUnavailablePolicyDoesNotBlockCommittedViewsSalesOrFills() public {
        ActionAccount deliveryAccount = _delivery(1, 100);
        ActionAccount bidAccount = _bid(100, 1);
        OfferAccount offer = _offer(100, 1);
        BuyLimits memory limits = _list(deliveryAccount, 1 ether);
        nft.mint(buyer, 2);
        nft.mint(buyer, 3);
        policy.setAvailable(false);

        assertEq(delivery.viewOf(address(deliveryAccount)).feeBps, 100);
        assertEq(bid.viewOf(address(bidAccount)).feeBps, 100);
        assertEq(offers.viewOf(address(offer)).feeBps, 100);
        assertEq(deliveryAccount.quoteOwnershipSale(buyer).payouts[0].amount, 0.01 ether);
        assertEq(bid.quoteExecution(address(bidAccount), 2).deductions.fee, 0.01 ether);
        assertEq(offers.quoteFill(address(offer), 3).deductions.fee, 0.01 ether);
        vm.startPrank(buyer);
        deliveryAccount.buy{value: 1 ether}(limits);
        deliveryAccount.execute(abi.encode(buyer));
        bidAccount.execute(abi.encode(uint256(2), 0.94 ether, buyer));
        offer.fill(abi.encode(uint256(3), 0.94 ether, buyer));
        vm.stopPrank();
        assertEq(deliveryAccount.creditOf(feeTo), 0.01 ether);
        assertEq(bidAccount.creditOf(feeTo), 0.01 ether);
        assertEq(offer.creditOf(feeTo), 0.01 ether);
        assertEq(nft.ownerOf(1), buyer);
        assertEq(nft.ownerOf(2), issuer);
        assertEq(nft.ownerOf(3), recipient);

        vm.expectRevert(NFTTradeBase.FeePolicyUnavailable.selector);
        delivery.feeBps();
        vm.expectRevert(NFTTradeBase.FeePolicyUnavailable.selector);
        bid.feeBps();
        vm.expectRevert(NFTBidOffer.FeePolicyUnavailable.selector);
        offers.feeBps();
        CreateSpec memory bidSpec = _bidSpec(100, 1);
        vm.expectRevert(NFTTradeBase.FeePolicyUnavailable.selector);
        vm.prank(issuer);
        market.create{value: 1 ether}(bidSpec, issuer);
        OfferSpec memory offerSpec = _offerSpec(100, 1);
        vm.expectRevert(NFTBidOffer.FeePolicyUnavailable.selector);
        vm.prank(issuer);
        market.createOffer{value: 1 ether}(offerSpec);
    }

    function testModulePinsRecipientAndCapForEveryNewCommitment() public {
        ActionAccount oldAccount = _delivery(1, 100);
        _list(oldAccount, 1 ether);
        nft.mint(issuer, 2);
        CreateSpec memory deliverySpec = _deliverySpec(2, 100);
        CreateSpec memory bidSpec = _bidSpec(100, 1);
        OfferSpec memory offerSpec = _offerSpec(100, 1);
        policy.setRecipient(other);
        _assertInvalidPolicy(deliverySpec, bidSpec, offerSpec);
        assertEq(delivery.viewOf(address(oldAccount)).feeRecipient, feeTo);
        assertEq(oldAccount.quoteOwnershipSale(buyer).payouts[0].beneficiary, feeTo);

        policy.setRecipient(feeTo);
        policy.setRate(101);
        _assertInvalidPolicy(deliverySpec, bidSpec, offerSpec);
        assertEq(oldAccount.quoteOwnershipSale(buyer).payouts[0].amount, 0.01 ether);
    }

    function _assertInvalidPolicy(CreateSpec memory deliverySpec, CreateSpec memory bidSpec, OfferSpec memory offerSpec)
        private
    {
        vm.expectRevert(NFTTradeBase.InvalidFee.selector);
        vm.prank(issuer);
        market.create(deliverySpec, issuer);
        vm.expectRevert(NFTTradeBase.InvalidFee.selector);
        vm.prank(issuer);
        market.create{value: 1 ether}(bidSpec, issuer);
        vm.expectRevert(NFTBidOffer.InvalidFee.selector);
        vm.prank(issuer);
        market.createOffer{value: 1 ether}(offerSpec);
    }

    function _delivery(uint256 tokenId, uint16 expectedFeeBps) private returns (ActionAccount) {
        nft.mint(issuer, tokenId);
        return _create(_deliverySpec(tokenId, expectedFeeBps), 0);
    }

    function _bid(uint16 expectedFeeBps, uint64 count) private returns (ActionAccount) {
        return _create(_bidSpec(expectedFeeBps, count), uint256(count) * 1 ether);
    }

    function _offer(uint16 expectedFeeBps, uint64 count) private returns (OfferAccount) {
        OfferSpec memory spec = _offerSpec(expectedFeeBps, count);
        vm.prank(issuer);
        return market.createOffer{value: uint256(count) * 1 ether}(spec);
    }

    function _deliverySpec(uint256 tokenId, uint16 expectedFeeBps) private view returns (CreateSpec memory) {
        return _actionSpec(
            address(delivery),
            ExecutionAccess.OwnerOnly,
            abi.encode(NFTDeliveryAction.Config(nft, tokenId, expectedFeeBps))
        );
    }

    function _bidSpec(uint16 expectedFeeBps, uint64 count) private view returns (CreateSpec memory) {
        return _actionSpec(
            address(bid),
            ExecutionAccess.ModuleControlled,
            abi.encode(
                NFTBidAction.Config(
                    nft, true, 0, NFTBidAction.Schedule(1 ether, 1 ether, 1_000_000, 1_000_000), count, expectedFeeBps
                )
            )
        );
    }

    function _offerSpec(uint16 expectedFeeBps, uint64 count) private view returns (OfferSpec memory) {
        return OfferSpec({
            module: address(offers),
            deadline: 0,
            recipient: recipient,
            config: abi.encode(
                INFTBidOffer.Config(
                    nft, true, 0, INFTBidOffer.Schedule(1 ether, 1 ether, 1_000_000, 1_000_000), count, expectedFeeBps
                )
            )
        });
    }

    function _actionSpec(address module, ExecutionAccess access, bytes memory config)
        private
        pure
        returns (CreateSpec memory)
    {
        return CreateSpec(module, 0, access, true, EthRecoveryMode.HolderAtClose, address(0), config);
    }
}
