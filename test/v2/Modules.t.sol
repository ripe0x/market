// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {IERC2981} from "@openzeppelin/contracts/interfaces/IERC2981.sol";
import {IERC165} from "@openzeppelin/contracts/utils/introspection/IERC165.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {CoreV2Base} from "./helpers/CoreFixtures.sol";
import {ActionAccountV2} from "../../src/v2/ActionAccountV2.sol";
import {IMarketV2} from "../../src/v2/IMarketV2.sol";
import {IActionModule} from "../../src/v2/IActionModule.sol";
import {MarketV2} from "../../src/v2/MarketV2.sol";
import {
    CreateSpec,
    AskParams,
    BuyLimits,
    Payout,
    OwnershipQuote,
    AccountState,
    ExecutionAccess,
    EthRecoveryMode
} from "../../src/v2/MarketTypes.sol";
import {ActionBaseV2} from "../../actions/v2/ActionBaseV2.sol";
import {NFTTradeBaseV2} from "../../actions/v2/NFTTradeBaseV2.sol";
import {NFTDeliveryAction} from "../../actions/v2/NFTDeliveryAction.sol";
import {NFTBidAction} from "../../actions/v2/NFTBidAction.sol";
import {ReservedActionV2} from "../../actions/v2/ReservedActionV2.sol";
import {ReservedSwitchboard} from "../../examples/v2/ReservedSwitchboard.sol";
import {IReservedActionTarget} from "../../reservations/IReservedActionTarget.sol";

/// @dev A local ERC721 fixture with explicit unavailable/nonconforming responses for outcome
/// verification. It has no deployment or real asset interaction.
contract ModuleNFTV2 is ERC721, IERC2981 {
    address public royaltyRecipient;
    uint16 public royaltyBps;
    bool public royaltySupported = true;
    bool public royaltyReadFails;
    bool public interfaceReadFails;
    bool public ownerReadFails;
    bool public transferNoop;

    error ReadUnavailable();

    constructor(address recipient) ERC721("Module fixture", "MF") {
        royaltyRecipient = recipient;
        royaltyBps = 500;
    }

    function mint(address owner, uint256 tokenId) external {
        _mint(owner, tokenId);
    }

    function setRoyalty(address recipient, uint16 bps) external {
        royaltyRecipient = recipient;
        royaltyBps = bps;
    }

    function setRoyaltySupported(bool supported) external {
        royaltySupported = supported;
    }

    function setRoyaltyReadFails(bool fails) external {
        royaltyReadFails = fails;
    }

    function setInterfaceReadFails(bool fails) external {
        interfaceReadFails = fails;
    }

    function setOwnerReadFails(bool fails) external {
        ownerReadFails = fails;
    }

    function setTransferNoop(bool noop) external {
        transferNoop = noop;
    }

    function ownerOf(uint256 tokenId) public view override returns (address) {
        if (ownerReadFails) revert ReadUnavailable();
        return super.ownerOf(tokenId);
    }

    function transferFrom(address from, address to, uint256 tokenId) public override {
        if (!transferNoop) super.transferFrom(from, to, tokenId);
    }

    function royaltyInfo(uint256, uint256 price) external view returns (address, uint256) {
        if (royaltyReadFails) revert ReadUnavailable();
        return (royaltyRecipient, Math.mulDiv(price, royaltyBps, 10_000));
    }

    function supportsInterface(bytes4 id) public view override(ERC721, IERC165) returns (bool) {
        if (interfaceReadFails) revert ReadUnavailable();
        return (id == type(IERC2981).interfaceId && royaltySupported) || super.supportsInterface(id);
    }
}

/// @dev A local royalty schedule aggregates stored basis point shares for one recipient.
/// Cold reads exercise legitimate ERC2981 work near, and beyond, the supported gas limit.
contract ShareRoyaltyNFTV2 is ERC721, IERC2981 {
    address public immutable royaltyRecipient;
    uint256[] private _shareBps;

    constructor(address recipient, uint256 shareCount) ERC721("Royalty share fixture", "RSF") {
        royaltyRecipient = recipient;
        require(shareCount != 0 && shareCount <= 500);
        for (uint256 n; n < shareCount; ++n) {
            _shareBps.push(n == 0 ? 501 - shareCount : 1);
        }
    }

    function mint(address owner, uint256 tokenId) external {
        _mint(owner, tokenId);
    }

    function royaltyInfo(uint256, uint256 price) external view returns (address, uint256) {
        uint256 totalBps;
        uint256 count = _shareBps.length;
        for (uint256 n; n < count; ++n) {
            totalBps += _shareBps[n];
        }
        return (royaltyRecipient, Math.mulDiv(price, totalBps, 10_000));
    }

    function supportsInterface(bytes4 id) public view override(ERC721, IERC165) returns (bool) {
        return id == type(IERC2981).interfaceId || super.supportsInterface(id);
    }
}

contract ModulesV2Test is CoreV2Base {
    NFTDeliveryAction delivery;
    NFTBidAction bid;
    ReservedActionV2 reserved;
    ModuleNFTV2 nft;
    address feeTo;
    address royaltyTo;

    function setUp() public override {
        super.setUp();
        feeTo = makeAddr("v2 module fee");
        royaltyTo = makeAddr("v2 NFT royalty");
        delivery = new NFTDeliveryAction(IMarketV2(address(market)), 100, feeTo);
        bid = new NFTBidAction(IMarketV2(address(market)), 100, feeTo);
        reserved = new ReservedActionV2(IMarketV2(address(market)));
        nft = new ModuleNFTV2(royaltyTo);
        vm.prank(issuer);
        nft.setApprovalForAll(address(delivery), true);
        vm.prank(buyer);
        nft.setApprovalForAll(address(bid), true);
        vm.prank(other);
        nft.setApprovalForAll(address(bid), true);
    }

    function testDeliveryDiscoveryResaleAndSeparateFreeExecution() public {
        nft.mint(issuer, 1);
        ActionAccountV2 a = _delivery(1, 0);
        assertEq(nft.ownerOf(1), address(a));
        assertEq(delivery.accountForToken(nft, 1), address(a));
        (uint16 fixedFee, address fixedRecipient) = abi.decode(a.activationTerms(), (uint16, address));
        assertEq(fixedFee, 100);
        assertEq(fixedRecipient, feeTo);
        (, bool available,) = a.offer();
        assertFalse(available);

        BuyLimits memory limits = _list(a, 1 ether);
        OwnershipQuote memory q = delivery.quoteOwnershipSale(address(a), buyer);
        assertTrue(q.available);
        assertEq(q.sellerProceeds, 0.94 ether);
        assertEq(q.payouts[0].amount, 0.01 ether);
        assertEq(q.payouts[1].amount, 0.05 ether);
        vm.prank(buyer);
        a.buy{value: 1.02 ether}(limits);
        assertEq(a.controller(), buyer);
        assertEq(nft.ownerOf(1), address(a));
        assertEq(delivery.accountForToken(nft, 1), address(a));
        assertEq(a.creditOf(issuer), 0.94 ether);
        assertEq(a.creditOf(feeTo), 0.01 ether);
        assertEq(a.creditOf(royaltyTo), 0.05 ether);
        assertEq(a.creditOf(buyer), 0.02 ether);
        assertEq(a.availableCapital(), 0);

        vm.prank(buyer);
        a.execute(abi.encode(other));
        assertEq(nft.ownerOf(1), other);
        assertEq(uint256(a.state()), uint256(AccountState.Completed));
        assertEq(a.tokenOwner(), buyer);
        assertEq(a.closingHolder(), buyer);
        assertEq(a.totalCredits(), 1.02 ether);
        assertEq(delivery.accountForToken(nft, 1), address(0));
        (, uint256 receiptRoyalty) = market.royaltyInfo(uint256(uint160(address(a))), 1 ether);
        assertEq(receiptRoyalty, 0);
    }

    function testDeliveryCombinedPurchaseChargesOnlyNativeSale() public {
        nft.mint(issuer, 1);
        ActionAccountV2 a = _delivery(1, 0);
        BuyLimits memory limits = _list(a, 1 ether);
        vm.prank(buyer);
        a.buyAndExecute{value: 1 ether}(limits, 0, abi.encode(other));
        assertEq(nft.ownerOf(1), other);
        assertEq(a.totalCredits(), 1 ether);
        assertEq(a.creditOf(feeTo), 0.01 ether);
        assertEq(a.creditOf(royaltyTo), 0.05 ether);
        assertEq(uint256(a.state()), uint256(AccountState.Completed));
    }

    function testDeliverySaleRequiresCurrentReadableCustody() public {
        nft.mint(issuer, 1);
        ActionAccountV2 a = _delivery(1, 0);
        BuyLimits memory limits = _list(a, 1 ether);
        nft.setOwnerReadFails(true);
        vm.expectRevert(ActionBaseV2.DiscoveryUnavailable.selector);
        delivery.ownershipSalePayouts(address(a), issuer, buyer, 1 ether, "");
        vm.expectRevert(ActionAccountV2.SalePolicyUnavailable.selector);
        a.quoteOwnershipSale(buyer);
        vm.prank(buyer);
        vm.expectRevert(ActionAccountV2.SalePolicyUnavailable.selector);
        a.buy{value: 1 ether}(limits);

        nft.setOwnerReadFails(false);
        // Move fixture custody to model a collection whose backing changed after issuance.
        vm.prank(address(a));
        nft.transferFrom(address(a), other, 1);
        vm.expectRevert(NFTTradeBaseV2.NotEscrowed.selector);
        delivery.ownershipSalePayouts(address(a), issuer, buyer, 1 ether, "");
        vm.expectRevert(ActionAccountV2.SalePolicyUnavailable.selector);
        a.quoteOwnershipSale(buyer);
        vm.prank(buyer);
        vm.expectRevert(ActionAccountV2.SalePolicyUnavailable.selector);
        a.buy{value: 1 ether}(limits);
        assertEq(a.controller(), issuer);
        assertEq(a.totalCredits(), 0);
        assertEq(address(a).balance, 0);
        (, bool available, bytes32 offerHash) = a.offer();
        assertTrue(available);
        assertEq(offerHash, limits.expectedOffer);

        vm.prank(other);
        nft.transferFrom(other, address(a), 1);
        assertEq(a.quoteOwnershipSale(buyer).sellerProceeds, 0.94 ether);
        vm.prank(buyer);
        a.buy{value: 1 ether}(limits);
        assertEq(a.controller(), buyer);
        assertEq(nft.ownerOf(1), address(a));
        assertEq(a.totalCredits(), 1 ether);
    }

    function testDeliveryCombinedPurchaseRestoresAcquisitionIfDeliveryFails() public {
        nft.mint(issuer, 1);
        ActionAccountV2 a = _delivery(1, 0);
        BuyLimits memory limits = _list(a, 1 ether);
        nft.setTransferNoop(true);
        vm.prank(buyer);
        vm.expectRevert(NFTTradeBaseV2.NotEscrowed.selector);
        a.buyAndExecute{value: 1 ether}(limits, 0, abi.encode(other));
        assertEq(a.controller(), issuer);
        assertEq(nft.ownerOf(1), address(a));
        assertEq(a.totalCredits(), 0);
        assertEq(address(a).balance, 0);
        (, bool available, bytes32 offerHash) = a.offer();
        assertTrue(available);
        assertEq(offerHash, limits.expectedOffer);
        nft.setTransferNoop(false);
        vm.prank(buyer);
        a.buyAndExecute{value: 1 ether}(limits, 0, abi.encode(other));
        assertEq(nft.ownerOf(1), other);
        assertEq(uint256(a.state()), uint256(AccountState.Completed));
    }

    function testDeliveryPaymentAndSelfRecipientCannotComplete() public {
        nft.mint(issuer, 1);
        ActionAccountV2 a = _delivery(1, 0);
        vm.prank(issuer);
        vm.expectRevert(abi.encodeWithSelector(NFTTradeBaseV2.WrongPayment.selector, 0, 1));
        a.execute{value: 1}(abi.encode(other));
        vm.prank(issuer);
        vm.expectRevert(ActionBaseV2.InvalidRecipient.selector);
        a.execute(abi.encode(address(a)));
        assertEq(nft.ownerOf(1), address(a));
        assertTrue(a.isActive());
        assertEq(address(a).balance, 0);
    }

    function testDeliverySupportsAnotherAccountAsRecipient() public {
        nft.mint(issuer, 1);
        ActionAccountV2 receiver = _create(0);
        ActionAccountV2 a = _delivery(1, 0);
        vm.prank(issuer);
        a.execute(abi.encode(address(receiver)));
        assertEq(nft.ownerOf(1), address(receiver));
        assertEq(uint256(a.state()), uint256(AccountState.Completed));
    }

    function testDeliveryRoyaltyLimitAndSellerFloorApplyToBaseProceeds() public {
        nft.mint(issuer, 1);
        ActionAccountV2 a = _delivery(1, 0);
        vm.prank(issuer);
        a.setAsk(AskParams(1 ether, 0, 0, abi.encode(uint16(100))));
        vm.expectRevert(ActionAccountV2.SalePolicyUnavailable.selector);
        a.quoteOwnershipSale(buyer);
        nft.setRoyalty(issuer, 500);
        vm.prank(issuer);
        a.setAsk(AskParams(1 ether, 0, 0.95 ether, ""));
        vm.expectRevert(ActionAccountV2.BelowMinimumProceeds.selector);
        a.quoteOwnershipSale(buyer);
        vm.prank(issuer);
        a.setAsk(AskParams(1 ether, 0, 0.94 ether, ""));
        OwnershipQuote memory q = a.quoteOwnershipSale(buyer);
        assertEq(q.sellerProceeds, 0.94 ether);
        assertEq(q.payouts[1].beneficiary, issuer);
    }

    function testRoyaltyCapPreservesFeeAndStrictLookupFailure() public {
        nft.mint(issuer, 1);
        ActionAccountV2 a = _delivery(1, 0);
        _list(a, 1 ether);
        nft.setRoyalty(royaltyTo, 20_000);
        OwnershipQuote memory q = a.quoteOwnershipSale(buyer);
        assertEq(q.payouts[0].amount, 0.01 ether);
        assertEq(q.payouts[1].amount, 0.99 ether);
        assertEq(q.sellerProceeds, 0);
        nft.setRoyaltyReadFails(true);
        vm.expectRevert(ActionAccountV2.SalePolicyUnavailable.selector);
        a.quoteOwnershipSale(buyer);
        vm.expectRevert(MarketV2.RoyaltyUnavailable.selector);
        market.royaltyInfo(uint256(uint160(address(a))), 1 ether);
        nft.setRoyaltyReadFails(false);
        nft.setInterfaceReadFails(true);
        vm.expectRevert(ActionAccountV2.SalePolicyUnavailable.selector);
        a.quoteOwnershipSale(buyer);
        nft.setInterfaceReadFails(false);
        nft.setRoyaltySupported(false);
        q = a.quoteOwnershipSale(buyer);
        assertEq(q.payouts[1].amount, 0);
        assertEq(q.sellerProceeds, 0.99 ether);
    }

    function testRoyaltyRecipientsRejectZeroPayingAccountAndRelayButAllowOtherAccount() public {
        nft.mint(issuer, 1);
        ActionAccountV2 a = _delivery(1, 0);
        BuyLimits memory limits = _list(a, 1 ether);
        nft.setRoyalty(address(0), 500);
        vm.expectRevert(ActionAccountV2.SalePolicyUnavailable.selector);
        a.quoteOwnershipSale(buyer);
        nft.setRoyalty(address(a), 500);
        vm.expectRevert(ActionAccountV2.SalePolicyUnavailable.selector);
        a.quoteOwnershipSale(buyer);
        // Compatibility advertisement has a different, outside payer. Its receiver may be a.
        (address receiver, uint256 amount) = market.royaltyInfo(uint256(uint160(address(a))), 1 ether);
        assertEq(receiver, address(a));
        assertEq(amount, 0.05 ether);
        nft.setRoyalty(address(market.payoutRelay()), 500);
        vm.expectRevert(ActionBaseV2.InvalidRecipient.selector);
        delivery.ownershipSalePayouts(address(a), issuer, buyer, 1 ether, "");
        vm.expectRevert(ActionAccountV2.SalePolicyUnavailable.selector);
        a.quoteOwnershipSale(buyer);
        vm.prank(buyer);
        vm.expectRevert(ActionAccountV2.SalePolicyUnavailable.selector);
        a.buy{value: 1 ether}(limits);
        assertEq(a.totalCredits(), 0);
        assertEq(a.controller(), issuer);
        ActionAccountV2 otherAccount = _create(0);
        nft.setRoyalty(address(otherAccount), 500);
        vm.prank(buyer);
        a.buy{value: 1 ether}(limits);
        assertEq(a.creditOf(address(otherAccount)), 0.05 ether);
        a.releaseCredit(address(otherAccount));
        assertEq(otherAccount.availableCapital(), 0.05 ether);
    }

    function testZeroRoyaltyAmountsDoNotCreateBeneficiaryLiabilities() public {
        nft.mint(issuer, 1);
        ActionAccountV2 a = _delivery(1, 0);
        BuyLimits memory limits = _list(a, 1 ether);
        address[3] memory recipients = [address(0), address(a), address(market.payoutRelay())];
        for (uint256 i; i < recipients.length; ++i) {
            nft.setRoyalty(recipients[i], 0);
            OwnershipQuote memory q = a.quoteOwnershipSale(buyer);
            assertEq(q.payouts[1].amount, 0);
            assertEq(q.sellerProceeds, 0.99 ether);
        }
        vm.prank(buyer);
        a.buy{value: 1 ether}(limits);
        assertEq(a.creditOf(issuer), 0.99 ether);
        assertEq(a.creditOf(address(market.payoutRelay())), 0);
        assertEq(a.creditOf(address(a)), 0);
        assertEq(a.creditOf(address(0)), 0);
        assertEq(a.totalCredits(), 1 ether);
    }

    function testExpensiveRoyaltyReadSupportsDeliveryOwnershipQuote() public {
        (ShareRoyaltyNFTV2 collection, ActionAccountV2 a) = _shareDelivery(84);
        uint256 readGas = _coldRoyaltyReadGas(collection);
        assertGt(readGas, 180_000);
        assertLt(readGas, 200_000);
        _list(a, 1 ether);

        vm.cool(address(collection));
        OwnershipQuote memory q = delivery.quoteOwnershipSale(address(a), buyer);
        assertTrue(q.available);
        assertEq(q.sellerProceeds, 0.94 ether);
        assertEq(q.payouts[0].beneficiary, feeTo);
        assertEq(q.payouts[0].amount, 0.01 ether);
        assertEq(q.payouts[1].beneficiary, royaltyTo);
        assertEq(q.payouts[1].amount, 0.05 ether);

        vm.cool(address(collection));
        (address receiver, uint256 amount) = market.royaltyInfo(a.tokenId(), 1 ether);
        assertEq(receiver, royaltyTo);
        assertEq(amount, 0.05 ether);
    }

    function testExpensiveRoyaltyReadSupportsExternalNFTBidQuoteAndFill() public {
        ShareRoyaltyNFTV2 collection = new ShareRoyaltyNFTV2(royaltyTo, 84);
        collection.mint(issuer, 1);
        ActionAccountV2 a = _shareBid(collection, 1);

        vm.cool(address(collection));
        NFTBidAction.ExecutionQuote memory q = bid.quoteExecution(address(a), 1);
        assertTrue(q.active);
        assertTrue(q.started);
        assertTrue(q.tokenEligible);
        assertEq(q.remaining, 1);
        assertEq(q.capital, 1 ether);
        assertEq(q.deliveryRecipient, buyer);
        assertEq(q.deductions.proceeds, 0.94 ether);
        assertEq(q.deductions.fee, 0.01 ether);
        assertEq(q.deductions.royaltyTo, royaltyTo);
        assertEq(q.deductions.royalty, 0.05 ether);

        vm.cool(address(collection));
        vm.prank(issuer);
        a.execute(abi.encode(uint256(1), 0.94 ether, issuer));
        assertEq(collection.ownerOf(1), buyer);
        assertEq(a.creditOf(issuer), 0.94 ether);
        assertEq(a.creditOf(royaltyTo), 0.05 ether);
        assertEq(a.creditOf(feeTo), 0.01 ether);
        assertEq(a.totalCredits(), 1 ether);
        assertEq(a.availableCapital(), 0);
        assertEq(bid.remaining(address(a)), 0);
        assertEq(uint256(a.state()), uint256(AccountState.Completed));
    }

    function testExcessiveRoyaltyReadFailsExplicitlyAcrossDeliveryAndExternalNFTBid() public {
        (ShareRoyaltyNFTV2 collection, ActionAccountV2 underlying) = _shareDelivery(100);
        assertGt(_coldRoyaltyReadGas(collection), 200_000);
        _list(underlying, 1 ether);
        collection.mint(issuer, 2);
        ActionAccountV2 a = _shareBid(collection, 2);
        BuyLimits memory limits = _list(a, 0.1 ether);
        uint256 tokenId = underlying.tokenId();

        vm.cool(address(collection));
        vm.expectRevert(ActionAccountV2.SalePolicyUnavailable.selector);
        delivery.quoteOwnershipSale(address(underlying), buyer);

        vm.cool(address(collection));
        vm.expectRevert(MarketV2.RoyaltyUnavailable.selector);
        market.royaltyInfo(tokenId, 1 ether);

        vm.cool(address(collection));
        vm.expectRevert(NFTTradeBaseV2.RoyaltyUnavailable.selector);
        bid.quoteExecution(address(a), 2);

        vm.cool(address(collection));
        vm.prank(issuer);
        vm.expectRevert(NFTTradeBaseV2.RoyaltyUnavailable.selector);
        a.execute(abi.encode(uint256(2), 0, issuer));
        assertEq(underlying.controller(), issuer);
        assertEq(collection.ownerOf(1), address(underlying));
        assertEq(collection.ownerOf(2), issuer);
        assertEq(a.totalCredits(), 0);
        assertEq(a.availableCapital(), 1 ether);
        assertEq(bid.remaining(address(a)), 1);
        assertTrue(a.isActive());
        (, bool available, bytes32 offerHash) = a.offer();
        assertTrue(available);
        assertEq(offerHash, limits.expectedOffer);
    }

    function testDeliveryCleanupUsesFrozenHolderAndIsRepeatable() public {
        nft.mint(issuer, 1);
        ActionAccountV2 a = _delivery(1, 0);
        vm.prank(issuer);
        a.cancel();
        assertEq(a.tokenOwner(), address(0));
        vm.prank(other);
        vm.expectRevert(ActionBaseV2.NotAuthorized.selector);
        a.release(abi.encode(buyer));
        vm.prank(issuer);
        bytes memory first = a.release(abi.encode(buyer));
        assertTrue(abi.decode(first, (bool)));
        assertEq(nft.ownerOf(1), buyer);
        vm.prank(other);
        bytes memory repeated = a.release("");
        assertFalse(abi.decode(repeated, (bool)));
        assertEq(nft.ownerOf(1), buyer);
        vm.prank(buyer);
        nft.transferFrom(buyer, address(a), 1);
        vm.prank(other);
        bytes memory returned = a.release("");
        assertTrue(abi.decode(returned, (bool)));
        assertEq(nft.ownerOf(1), issuer);
    }

    function testThirdPartyCanReleaseDeliveryOnlyToFrozenHolder() public {
        nft.mint(issuer, 1);
        ActionAccountV2 a = _delivery(1, 1_000_010);
        vm.warp(1_000_010);
        a.finalizeExpiry();
        vm.prank(other);
        a.release("");
        assertEq(nft.ownerOf(1), issuer);
    }

    function testDiscoverySeparatesUnderlyingFailureFromNoEntitlement() public {
        nft.mint(issuer, 1);
        assertEq(delivery.accountForToken(nft, 1), address(0));
        ActionAccountV2 a = _delivery(1, 0);
        nft.setOwnerReadFails(true);
        NFTDeliveryAction.DeliveryView memory v = delivery.viewOf(address(a));
        assertFalse(v.custodyKnown);
        assertTrue(v.active);
        assertEq(v.config.tokenId, 1);
        vm.expectRevert(ActionBaseV2.DiscoveryUnavailable.selector);
        delivery.accountForToken(nft, 1);
        nft.setOwnerReadFails(false);
        vm.prank(issuer);
        a.cancel();
        assertEq(delivery.accountForToken(nft, 1), address(0));
    }

    function testDeliveryRequiresIssuerOriginDespitePrefundedConfiguredNFT() public {
        address predicted = vm.computeCreateAddress(address(market), vm.getNonce(address(market)));
        nft.mint(predicted, 1);
        CreateSpec memory s =
            _moduleSpec(address(delivery), ExecutionAccess.OwnerOnly, abi.encode(NFTDeliveryAction.Config(nft, 1)));
        vm.prank(issuer);
        vm.expectRevert(NFTTradeBaseV2.NotEscrowed.selector);
        market.create(s, issuer);
        assertFalse(market.isAccount(predicted));
        assertEq(nft.ownerOf(1), predicted);

        // An unrelated prefunded asset neither changes the promised token nor blocks issuance.
        nft.mint(issuer, 2);
        ActionAccountV2 a = _delivery(2, 0);
        assertEq(address(a), predicted);
        assertEq(nft.ownerOf(1), predicted);
        assertEq(nft.ownerOf(2), predicted);
        vm.prank(issuer);
        a.execute(abi.encode(buyer));
        assertEq(nft.ownerOf(1), predicted);
        assertEq(nft.ownerOf(2), buyer);
    }

    function testDeliveryRejectsLiveAndUnfinalizedExpiredActionBacking() public {
        nft.mint(issuer, 1);
        ActionAccountV2 underlying = _delivery(1, 1_000_010);
        CreateSpec memory s = _moduleSpec(
            address(delivery),
            ExecutionAccess.OwnerOnly,
            abi.encode(NFTDeliveryAction.Config(IERC721(address(market)), uint256(uint160(address(underlying)))))
        );
        vm.prank(issuer);
        vm.expectRevert(NFTDeliveryAction.LiveActionBacking.selector);
        market.create(s, issuer);
        vm.warp(1_000_010);
        vm.prank(issuer);
        vm.expectRevert(NFTDeliveryAction.LiveActionBacking.selector);
        market.create(s, issuer);
    }

    function testCompletedReceiptCanBeDeliveredWithoutRevivingAuthority() public {
        nft.mint(issuer, 1);
        ActionAccountV2 underlying = _delivery(1, 0);
        vm.prank(issuer);
        underlying.execute(abi.encode(other));
        uint256 tokenId = uint256(uint160(address(underlying)));
        vm.prank(issuer);
        market.approve(address(delivery), tokenId);
        CreateSpec memory s = _moduleSpec(
            address(delivery),
            ExecutionAccess.OwnerOnly,
            abi.encode(NFTDeliveryAction.Config(IERC721(address(market)), tokenId))
        );
        vm.prank(issuer);
        ActionAccountV2 wrapper = market.create(s, issuer);
        assertEq(market.ownerOf(tokenId), address(wrapper));
        _list(wrapper, 1 ether);
        OwnershipQuote memory q = wrapper.quoteOwnershipSale(buyer);
        assertEq(q.payouts[0].amount, 0.01 ether);
        assertEq(q.payouts[1].amount, 0);
        vm.prank(issuer);
        wrapper.execute(abi.encode(buyer));
        assertEq(market.ownerOf(tokenId), buyer);
        assertEq(underlying.controller(), address(0));
        assertEq(underlying.closingHolder(), issuer);
    }

    function testFirstPartyPoliciesAndDirectCallbackAuthentication() public {
        nft.mint(issuer, 1);
        CreateSpec memory s = _moduleSpec(
            address(delivery), ExecutionAccess.ModuleControlled, abi.encode(NFTDeliveryAction.Config(nft, 1))
        );
        vm.prank(issuer);
        vm.expectRevert(ActionBaseV2.InvalidPolicy.selector);
        market.create(s, issuer);
        s.executionAccess = ExecutionAccess.OwnerOnly;
        s.holderMayCancel = false;
        vm.prank(issuer);
        vm.expectRevert(ActionBaseV2.InvalidPolicy.selector);
        market.create(s, issuer);
        ActionAccountV2 a = _delivery(1, 0);
        bytes memory config = a.config();
        bytes memory terms = a.activationTerms();
        vm.expectRevert(ActionBaseV2.NotAuthorized.selector);
        delivery.onActivate(address(a), config);
        vm.expectRevert(ActionBaseV2.NotAuthorized.selector);
        delivery.onExecute(issuer, 0, config, terms, abi.encode(buyer));
        vm.expectRevert(ActionBaseV2.NotAuthorized.selector);
        delivery.onRelease(issuer, config, terms, "");
        assertEq(nft.ownerOf(1), address(a));
    }

    function testBidPartialAndFinalFillsAllocateCreditsAndUpdateIndex() public {
        nft.mint(buyer, 1);
        nft.mint(buyer, 2);
        NFTBidAction.Config memory c = _bidConfig(true, 0, 2);
        ActionAccountV2 a = _bid(c, 2 ether, 0);
        bytes32 scope = bid.scopeFor(nft, true, 0);
        assertEq(bid.candidateCount(scope), 1);
        _list(a, 0.1 ether);
        NFTBidAction.ExecutionQuote memory q = bid.quoteExecution(address(a), 1);
        assertTrue(q.tokenEligible);
        assertEq(q.deductions.proceeds, 0.94 ether);
        assertEq(q.capital, 2 ether);
        vm.prank(buyer);
        a.execute(abi.encode(uint256(1), 0.94 ether, buyer));
        assertTrue(a.isActive());
        assertEq(nft.ownerOf(1), issuer);
        assertEq(bid.remaining(address(a)), 1);
        assertEq(a.availableCapital(), 1 ether);
        assertEq(a.creditOf(buyer), 0.94 ether);
        assertEq(a.creditOf(royaltyTo), 0.05 ether);
        assertEq(a.creditOf(feeTo), 0.01 ether);
        (, bool available,) = a.offer();
        assertFalse(available);
        vm.prank(buyer);
        a.execute(abi.encode(uint256(2), 0.94 ether, buyer));
        assertEq(nft.ownerOf(2), issuer);
        assertEq(uint256(a.state()), uint256(AccountState.Completed));
        assertEq(bid.remaining(address(a)), 0);
        assertEq(a.availableCapital(), 0);
        assertEq(a.totalCredits(), 2 ether);
        assertEq(bid.candidateCount(scope), 0);
        assertFalse(bid.prune(address(a)));
        assertFalse(abi.decode(a.release(""), (bool)));
    }

    function testBidOwnershipResaleLeavesBackingAndHasNoPrematureNFTFee() public {
        nft.mint(other, 1);
        ActionAccountV2 a = _bid(_bidConfig(false, 1, 1), 1 ether, 0);
        BuyLimits memory limits = _list(a, 0.2 ether);
        OwnershipQuote memory q = a.quoteOwnershipSale(buyer);
        assertEq(q.payouts.length, 0);
        assertEq(q.sellerProceeds, 0.2 ether);
        (, uint256 ownershipRoyalty) = market.royaltyInfo(uint256(uint160(address(a))), 1 ether);
        assertEq(ownershipRoyalty, 0);
        vm.prank(buyer);
        a.buy{value: 0.2 ether}(limits);
        assertEq(a.availableCapital(), 1 ether);
        assertEq(a.creditOf(issuer), 0.2 ether);
        assertEq(a.creditOf(feeTo), 0);
        vm.prank(other);
        a.execute(abi.encode(uint256(1), 0.94 ether, other));
        assertEq(nft.ownerOf(1), buyer);
        assertEq(a.creditOf(other), 0.94 ether);
        assertEq(a.creditOf(feeTo), 0.01 ether);
        assertEq(a.totalCredits(), 1.2 ether);
    }

    function testBidRejectsUnavailableRoyaltiesWithoutConsumingCapacity() public {
        nft.mint(buyer, 1);
        ActionAccountV2 a = _bid(_bidConfig(false, 1, 1), 1 ether, 0);
        BuyLimits memory limits = _list(a, 0.1 ether);
        nft.setRoyaltyReadFails(true);
        vm.prank(buyer);
        vm.expectRevert(NFTTradeBaseV2.RoyaltyUnavailable.selector);
        a.execute(abi.encode(uint256(1), 0, buyer));
        nft.setRoyaltyReadFails(false);
        nft.setRoyalty(address(0), 500);
        vm.prank(buyer);
        vm.expectRevert(NFTTradeBaseV2.InvalidRoyaltyRecipient.selector);
        a.execute(abi.encode(uint256(1), 0, buyer));
        assertEq(bid.remaining(address(a)), 1);
        assertEq(a.availableCapital(), 1 ether);
        assertEq(a.totalCredits(), 0);
        assertEq(nft.ownerOf(1), buyer);
        (, bool available, bytes32 hash) = a.offer();
        assertTrue(available);
        assertEq(hash, limits.expectedOffer);
    }

    function testBidRejectsPositiveRelayPayoutsAndAcceptsAnotherAccount() public {
        nft.mint(buyer, 1);
        ActionAccountV2 a = _bid(_bidConfig(false, 1, 1), 1 ether, 0);
        address relay = address(market.payoutRelay());
        nft.setRoyalty(relay, 500);
        vm.expectRevert(ActionBaseV2.InvalidRecipient.selector);
        bid.quoteExecution(address(a), 1);
        vm.prank(buyer);
        vm.expectRevert(ActionBaseV2.InvalidRecipient.selector);
        a.execute(abi.encode(uint256(1), 0, buyer));
        assertEq(a.totalCredits(), 0);
        assertEq(a.availableCapital(), 1 ether);
        assertEq(bid.remaining(address(a)), 1);
        assertEq(nft.ownerOf(1), buyer);

        ActionAccountV2 beneficiary = _create(0);
        nft.setRoyalty(address(beneficiary), 500);
        assertEq(bid.quoteExecution(address(a), 1).deductions.proceeds, 0.94 ether);
        vm.prank(buyer);
        vm.expectRevert(ActionBaseV2.InvalidRecipient.selector);
        a.execute(abi.encode(uint256(1), 0, relay));
        vm.prank(buyer);
        a.execute(abi.encode(uint256(1), 0.94 ether, address(beneficiary)));
        assertEq(a.creditOf(address(beneficiary)), 0.99 ether);
        assertEq(a.creditOf(relay), 0);
        a.releaseCredit(address(beneficiary));
        assertEq(beneficiary.availableCapital(), 0.99 ether);
        assertEq(nft.ownerOf(1), issuer);
    }

    function testZeroPriceBidAllowsZeroAmountRelayDestinations() public {
        nft.mint(buyer, 1);
        NFTBidAction.Config memory c = _bidConfig(false, 1, 1);
        c.schedule.startPrice = 0;
        c.schedule.endPrice = 0;
        ActionAccountV2 a = _bid(c, 0, 0);
        address relay = address(market.payoutRelay());
        nft.setRoyalty(relay, 500);
        NFTBidAction.ExecutionQuote memory q = bid.quoteExecution(address(a), 1);
        assertEq(q.deductions.price, 0);
        assertEq(q.deductions.royalty, 0);
        vm.prank(buyer);
        a.execute(abi.encode(uint256(1), 0, relay));
        assertEq(a.totalCredits(), 0);
        assertEq(a.creditOf(relay), 0);
        assertEq(nft.ownerOf(1), issuer);
        assertEq(uint256(a.state()), uint256(AccountState.Completed));
    }

    function testBidValidatesStartCriteriaPaymentAndSellerProceeds() public {
        nft.mint(buyer, 1);
        nft.mint(buyer, 2);
        NFTBidAction.Config memory c = _bidConfig(false, 1, 1);
        c.schedule.startTime = 1_000_010;
        c.schedule.endTime = 1_000_020;
        ActionAccountV2 a = _bid(c, 1 ether, 0);
        vm.prank(buyer);
        vm.expectRevert(NFTBidAction.NotStarted.selector);
        a.execute(abi.encode(uint256(1), 0, buyer));
        vm.warp(1_000_010);
        vm.prank(buyer);
        vm.expectRevert(NFTBidAction.IneligibleToken.selector);
        a.execute(abi.encode(uint256(2), 0, buyer));
        vm.prank(buyer);
        vm.expectRevert(abi.encodeWithSelector(NFTTradeBaseV2.WrongPayment.selector, 0, 1));
        a.execute{value: 1}(abi.encode(uint256(1), 0, buyer));
        vm.prank(buyer);
        vm.expectRevert(abi.encodeWithSelector(NFTBidAction.BelowMinimumProceeds.selector, 0.94 ether, 0.95 ether));
        a.execute(abi.encode(uint256(1), 0.95 ether, buyer));
        assertEq(bid.remaining(address(a)), 1);
        assertEq(a.totalCredits(), 0);
    }

    function testBidDeliveryVerificationRestoresCreditsCapacityAndCandidate() public {
        nft.mint(buyer, 1);
        ActionAccountV2 a = _bid(_bidConfig(false, 1, 1), 1 ether, 0);
        bytes32 scope = bid.scopeOf(address(a));
        uint256 revision = bid.scopeRevision(scope);
        _list(a, 0.1 ether);
        nft.setTransferNoop(true);
        vm.prank(buyer);
        vm.expectRevert(NFTTradeBaseV2.NotEscrowed.selector);
        a.execute(abi.encode(uint256(1), 0, buyer));
        assertEq(nft.ownerOf(1), buyer);
        assertEq(bid.remaining(address(a)), 1);
        assertEq(bid.candidateCount(scope), 1);
        assertEq(bid.scopeRevision(scope), revision);
        assertEq(a.availableCapital(), 1 ether);
        assertEq(a.totalCredits(), 0);
        (, bool available,) = a.offer();
        assertTrue(available);
    }

    function testBidCannotCountControllersExistingTokenAsNewDelivery() public {
        nft.mint(issuer, 1);
        vm.prank(issuer);
        nft.approve(address(bid), 1);
        ActionAccountV2 a = _bid(_bidConfig(false, 1, 1), 1 ether, 0);
        vm.prank(issuer);
        vm.expectRevert(ActionBaseV2.InvalidRecipient.selector);
        a.execute(abi.encode(uint256(1), 0, issuer));
        assertEq(nft.ownerOf(1), issuer);
        assertEq(bid.remaining(address(a)), 1);
        assertEq(a.availableCapital(), 1 ether);
        assertEq(a.totalCredits(), 0);
    }

    function testBidRejectsCurrentMarketLiveActionsAndCollectionScope() public {
        nft.mint(issuer, 1);
        ActionAccountV2 underlying = _delivery(1, 1_001_000);
        uint256 tokenId = uint256(uint160(address(underlying)));
        NFTBidAction.Config memory c = _bidConfig(false, tokenId, 1);
        c.nft = IERC721(address(market));
        CreateSpec memory s = _moduleSpec(address(bid), ExecutionAccess.ModuleControlled, abi.encode(c));
        vm.prank(buyer);
        vm.expectRevert(NFTBidAction.IneligibleToken.selector);
        market.create{value: 1 ether}(s, buyer);
        c.anyToken = true;
        c.tokenId = 0;
        s.config = abi.encode(c);
        vm.prank(buyer);
        vm.expectRevert(NFTBidAction.IneligibleToken.selector);
        market.create(s, buyer);
        assertEq(underlying.controller(), issuer);
        assertEq(nft.ownerOf(1), address(underlying));
        assertEq(bid.candidateCount(bid.scopeFor(IERC721(address(market)), false, tokenId)), 0);
        assertEq(bid.candidateCount(bid.scopeFor(IERC721(address(market)), true, 0)), 0);
    }

    function testBidRejectsCurrentMarketReceiptsAndExpiredActions() public {
        nft.mint(issuer, 1);
        nft.mint(issuer, 2);
        ActionAccountV2 receipt = _delivery(1, 0);
        ActionAccountV2 expiring = _delivery(2, 1_000_100);
        vm.prank(issuer);
        receipt.execute(abi.encode(other));
        NFTBidAction.Config memory c = _bidConfig(false, receipt.tokenId(), 1);
        c.nft = IERC721(address(market));
        CreateSpec memory s = _moduleSpec(address(bid), ExecutionAccess.ModuleControlled, abi.encode(c));
        vm.prank(buyer);
        vm.expectRevert(NFTBidAction.IneligibleToken.selector);
        market.create(s, buyer);
        vm.warp(1_000_100);
        c.tokenId = expiring.tokenId();
        s.config = abi.encode(c);
        vm.prank(buyer);
        vm.expectRevert(NFTBidAction.IneligibleToken.selector);
        market.create(s, buyer);
        assertEq(market.ownerOf(receipt.tokenId()), issuer);
        assertEq(market.ownerOf(expiring.tokenId()), issuer);
        assertEq(receipt.controller(), address(0));
        assertEq(expiring.controller(), address(0));
    }

    function testBidPaginationDetectsRemovalAndInsertionWithoutScanningHistory() public {
        NFTBidAction.Config memory c = _bidConfig(true, 0, 1);
        ActionAccountV2 first = _bid(c, 0, 0);
        ActionAccountV2 second = _bid(c, 0, 0);
        bytes32 scope = bid.scopeFor(nft, true, 0);
        (address[] memory page, uint256 cursor, uint256 revision, bool stale) = bid.candidates(scope, 0, 0, 1);
        assertFalse(stale);
        assertEq(page.length, 1);
        assertEq(page[0], address(first));
        assertEq(cursor, 1);
        vm.prank(issuer);
        first.cancel();
        assertTrue(bid.prune(address(first)));
        (page, cursor,, stale) = bid.candidates(scope, cursor, revision, 1);
        assertTrue(stale);
        assertEq(page.length, 0);
        (page, cursor, revision, stale) = bid.candidates(scope, 0, 0, 64);
        assertFalse(stale);
        assertEq(page.length, 1);
        assertEq(page[0], address(second));
        assertEq(cursor, 0);
        _bid(c, 0, 0);
        (page,,, stale) = bid.candidates(scope, 0, revision, 64);
        assertTrue(stale);
        assertEq(page.length, 0);
        vm.expectRevert(NFTBidAction.InvalidPageSize.selector);
        bid.candidates(scope, 0, 0, 65);
    }

    function testBidPruningRetainsFutureAndUnderfundedCandidates() public {
        NFTBidAction.Config memory c = _bidConfig(true, 0, 1);
        c.schedule.startTime = 1_000_010;
        c.schedule.endTime = 1_000_020;
        ActionAccountV2 a = _bid(c, 0, 1_000_030);
        bytes32 scope = bid.scopeFor(nft, true, 0);
        assertFalse(bid.prune(address(a)));
        vm.warp(1_000_015);
        assertFalse(bid.prune(address(a)));
        assertEq(bid.candidateCount(scope), 1);
        vm.warp(1_000_030);
        assertTrue(bid.prune(address(a)));
        assertEq(bid.candidateCount(scope), 0);
        assertEq(uint256(a.state()), uint256(AccountState.Active));
        assertFalse(a.isActive());
        assertTrue(bid.scopeFor(nft, false, 0) != scope);
    }

    function testReservedModuleControlledExercisePaysCurrentHolderAndExposesScope() public {
        ReservedSwitchboard target = new ReservedSwitchboard();
        bytes32 resource = keccak256("module-controlled resource");
        vm.startPrank(issuer);
        target.createResource(resource, false);
        target.setOperator(address(reserved), true);
        vm.stopPrank();
        bytes memory operation = abi.encode(resource, true);
        CreateSpec memory s = _moduleSpec(
            address(reserved),
            ExecutionAccess.ModuleControlled,
            abi.encode(ReservedActionV2.Config(target, operation, 0.1 ether, 0.02 ether))
        );
        vm.prank(issuer);
        ActionAccountV2 a = market.create(s, issuer);
        assertEq(reserved.accountForScope(target, target.scopeOf(resource)), address(a));
        ReservedActionV2.ReservationView memory v = reserved.viewOf(address(a));
        assertTrue(v.reservationKnown);
        assertTrue(v.targetCodeMatches);
        assertEq(v.payee, issuer);
        BuyLimits memory limits = _list(a, 0.03 ether);
        assertEq(a.quoteOwnershipSale(buyer).payouts.length, 0);
        vm.prank(buyer);
        a.buy{value: 0.03 ether}(limits);
        v = reserved.viewOf(address(a));
        assertEq(v.payee, buyer);
        vm.prank(other);
        a.execute{value: 0.1 ether}("");
        assertTrue(target.enabled(resource));
        assertEq(target.totalValueReceived(resource), 0.02 ether);
        assertEq(a.creditOf(issuer), 0.03 ether);
        assertEq(a.creditOf(buyer), 0.08 ether);
        assertEq(a.availableCapital(), 0);
        assertEq(reserved.accountForScope(target, target.scopeOf(resource)), address(0));
        a.release("");
        a.release("");
        (,,, IReservedActionTarget.ReservationState state) = target.reservationOf(address(a));
        assertEq(uint256(state), uint256(IReservedActionTarget.ReservationState.Consumed));
    }

    function testNewModuleFeeTermsDoNotChangePreviouslyIssuedAccounts() public {
        nft.mint(issuer, 1);
        nft.mint(issuer, 2);
        ActionAccountV2 oldAccount = _delivery(1, 0);
        NFTDeliveryAction newModule = new NFTDeliveryAction(IMarketV2(address(market)), 0, address(0));
        vm.prank(issuer);
        nft.approve(address(newModule), 2);
        CreateSpec memory s =
            _moduleSpec(address(newModule), ExecutionAccess.OwnerOnly, abi.encode(NFTDeliveryAction.Config(nft, 2)));
        vm.prank(issuer);
        ActionAccountV2 newAccount = market.create(s, issuer);
        _list(oldAccount, 1 ether);
        _list(newAccount, 1 ether);
        assertEq(oldAccount.quoteOwnershipSale(buyer).payouts[0].amount, 0.01 ether);
        assertEq(newAccount.quoteOwnershipSale(buyer).payouts[0].amount, 0);
        assertEq(oldAccount.module(), address(delivery));
        vm.expectRevert(NFTTradeBaseV2.InvalidFee.selector);
        new NFTDeliveryAction(IMarketV2(address(market)), 101, feeTo);
    }

    function testNFTFeeConfigurationRejectsPositiveRelayFeeAndAllowsZero() public {
        address relay = address(market.payoutRelay());
        vm.expectRevert(NFTTradeBaseV2.InvalidFee.selector);
        new NFTDeliveryAction(IMarketV2(address(market)), 100, relay);
        vm.expectRevert(NFTTradeBaseV2.InvalidFee.selector);
        new NFTBidAction(IMarketV2(address(market)), 1, relay);
        NFTDeliveryAction zeroFeeDelivery = new NFTDeliveryAction(IMarketV2(address(market)), 0, relay);
        NFTBidAction zeroFeeBid = new NFTBidAction(IMarketV2(address(market)), 0, relay);
        assertEq(zeroFeeDelivery.feeBps(), 0);
        assertEq(zeroFeeBid.feeBps(), 0);
        assertEq(zeroFeeDelivery.feeRecipient(), relay);
        assertEq(zeroFeeBid.feeRecipient(), relay);
    }

    function testFuzzPriceScheduleClampsAndInterpolates(uint96 start, uint96 end, uint32 elapsed) public view {
        elapsed = uint32(bound(elapsed, 0, 1000));
        NFTBidAction.Schedule memory schedule = NFTBidAction.Schedule(start, end, 1000, 2000);
        assertEq(bid.priceAt(schedule, 999), start);
        assertEq(bid.priceAt(schedule, 2001), end);
        uint256 actual = bid.priceAt(schedule, 1000 + elapsed);
        uint256 expected = end < start
            ? start - Math.mulDiv(start - end, elapsed, 1000)
            : start + Math.mulDiv(end - start, elapsed, 1000);
        assertEq(actual, expected);
    }

    function _moduleSpec(address module, ExecutionAccess access, bytes memory config)
        private
        pure
        returns (CreateSpec memory)
    {
        return CreateSpec(module, 0, access, true, EthRecoveryMode.HolderAtClose, address(0), config);
    }

    function _delivery(uint256 tokenId, uint64 end) private returns (ActionAccountV2 a) {
        return _delivery(nft, tokenId, end);
    }

    function _delivery(IERC721 collection, uint256 tokenId, uint64 end) private returns (ActionAccountV2 a) {
        CreateSpec memory s = _moduleSpec(
            address(delivery), ExecutionAccess.OwnerOnly, abi.encode(NFTDeliveryAction.Config(collection, tokenId))
        );
        s.deadline = end;
        vm.prank(issuer);
        return market.create(s, issuer);
    }

    function _shareDelivery(uint256 shareCount)
        private
        returns (ShareRoyaltyNFTV2 collection, ActionAccountV2 account)
    {
        collection = new ShareRoyaltyNFTV2(royaltyTo, shareCount);
        collection.mint(issuer, 1);
        vm.prank(issuer);
        collection.approve(address(delivery), 1);
        account = _delivery(collection, 1, 1_001_000);
    }

    function _coldRoyaltyReadGas(ShareRoyaltyNFTV2 collection) private returns (uint256 used) {
        vm.cool(address(collection));
        uint256 beforeRead = gasleft();
        (address receiver, uint256 amount) = collection.royaltyInfo(1, 1 ether);
        used = beforeRead - gasleft();
        assertEq(receiver, royaltyTo);
        assertEq(amount, 0.05 ether);
        emit log_named_uint("cold underlying royalty read gas", used);
    }

    function _shareBid(ShareRoyaltyNFTV2 collection, uint256 tokenId) private returns (ActionAccountV2 a) {
        NFTBidAction.Config memory c = _bidConfig(false, tokenId, 1);
        c.nft = collection;
        CreateSpec memory s = _moduleSpec(address(bid), ExecutionAccess.ModuleControlled, abi.encode(c));
        vm.prank(buyer);
        a = market.create{value: 1 ether}(s, buyer);
        vm.prank(issuer);
        collection.approve(address(bid), tokenId);
    }

    function _bidConfig(bool anyToken, uint256 tokenId, uint64 maxExecutions)
        private
        view
        returns (NFTBidAction.Config memory)
    {
        return NFTBidAction.Config(
            nft, anyToken, tokenId, NFTBidAction.Schedule(1 ether, 1 ether, 1_000_000, 1_000_000), maxExecutions
        );
    }

    function _bid(NFTBidAction.Config memory c, uint256 funding, uint64 end) private returns (ActionAccountV2 a) {
        CreateSpec memory s = _moduleSpec(address(bid), ExecutionAccess.ModuleControlled, abi.encode(c));
        s.deadline = end;
        vm.prank(issuer);
        return market.create{value: funding}(s, issuer);
    }
}
