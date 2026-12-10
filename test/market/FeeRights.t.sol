// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {MarketDeploy} from "./helpers/MarketDeploy.sol";

import {Test} from "forge-std/Test.sol";
import {IERC165} from "@openzeppelin/contracts/utils/introspection/IERC165.sol";
import {Market} from "../../contracts/Market.sol";
import {ActionAccount} from "../../contracts/ActionAccount.sol";
import {OfferAccount} from "../../contracts/OfferAccount.sol";
import {SeriesAccount} from "../../contracts/SeriesAccount.sol";
import {PayoutRelay} from "../../contracts/PayoutRelay.sol";
import {IMarket} from "../../contracts/IMarket.sol";
import {IOfferMarket} from "../../contracts/IOfferMarket.sol";
import {ISeriesMarket} from "../../contracts/ISeriesMarket.sol";
import {INFTFeePolicy} from "../../contracts/interfaces/INFTFeePolicy.sol";
import {INFTBidOffer} from "../../contracts/interfaces/INFTBidOffer.sol";
import {ActionBase} from "../../contracts/actions/ActionBase.sol";
import {NFTFeeRights} from "../../contracts/actions/NFTFeeRights.sol";
import {NFTDeliveryAction} from "../../contracts/actions/NFTDeliveryAction.sol";
import {NFTBidOffer} from "../../contracts/offers/NFTBidOffer.sol";
import {OfferNFT} from "./helpers/OfferFixtures.sol";
import {SeriesProbe, SeriesCounter} from "./helpers/SeriesFixtures.sol";
import {SeriesSpec, SeriesAskParams, SeriesBuyLimits, UsageMode} from "../../contracts/SeriesTypes.sol";
import {
    CreateSpec,
    OfferSpec,
    AskParams,
    BuyLimits,
    OwnershipQuote,
    AccountState,
    ExecutionAccess,
    EthRecoveryMode
} from "../../contracts/MarketTypes.sol";

/// @dev Ordinary payout destination that cannot receive ETH.
contract FeeRightsRejectingRecipient {
    receive() external payable {
        revert();
    }
}

contract FeeRightsTest is Test {
    Market internal market;
    NFTFeeRights internal policy;
    ActionAccount internal income;
    ActionAccount internal rate;
    NFTDeliveryAction internal delivery;
    NFTBidOffer internal bids;
    OfferNFT internal nft;

    address internal incomeOwner;
    address internal rateOwner;
    address internal seller;
    address internal buyer;
    address internal maker;
    address internal royaltyRecipient;
    address internal nftRecipient;

    function setUp() public {
        vm.warp(1_000_000);
        incomeOwner = makeAddr("NFT income owner");
        rateOwner = makeAddr("NFT rate owner");
        seller = makeAddr("NFT seller");
        buyer = makeAddr("right buyer");
        maker = makeAddr("NFT offer maker");
        royaltyRecipient = makeAddr("NFT royalty recipient");
        nftRecipient = makeAddr("NFT delivery recipient");
        vm.deal(address(this), 1_000 ether);
        vm.deal(incomeOwner, 100 ether);
        vm.deal(rateOwner, 100 ether);
        vm.deal(seller, 100 ether);
        vm.deal(buyer, 100 ether);
        vm.deal(maker, 100 ether);

        market = MarketDeploy.deploy(address(0));
        policy = new NFTFeeRights(IMarket(address(market)), 100, incomeOwner, rateOwner);
        vm.prank(buyer);
        (address incomeAddress, address rateAddress) = policy.initialize();
        income = ActionAccount(payable(incomeAddress));
        rate = ActionAccount(payable(rateAddress));
        delivery = new NFTDeliveryAction(IMarket(address(market)), INFTFeePolicy(address(policy)));
        bids = new NFTBidOffer(IOfferMarket(address(market)), INFTFeePolicy(address(policy)));
        nft = new OfferNFT(royaltyRecipient);
        vm.startPrank(seller);
        nft.setApprovalForAll(address(delivery), true);
        nft.setApprovalForAll(address(bids), true);
        vm.stopPrank();
    }

    function testInitializationIssuesDiscoverableRightsToFixedOwners() public view {
        assertTrue(policy.initialized());
        assertEq(policy.initialIncomeOwner(), incomeOwner);
        assertEq(policy.initialRateOwner(), rateOwner);
        assertEq(policy.incomeAccount(), address(income));
        assertEq(policy.rateAccount(), address(rate));
        assertNotEq(address(income), address(rate));
        assertTrue(IERC165(address(policy)).supportsInterface(type(INFTFeePolicy).interfaceId));
        (uint16 currentRate, address currentRecipient) = policy.currentFee();
        assertEq(currentRate, 100);
        assertEq(currentRecipient, address(income));
        _assertRight(income, incomeOwner, NFTFeeRights.Role.Income);
        _assertRight(rate, rateOwner, NFTFeeRights.Role.Rate);
        assertEq(market.balanceOf(incomeOwner, income.tokenId()), 1);
        assertEq(market.balanceOf(rateOwner, rate.tokenId()), 1);
        assertEq(market.balanceOf(buyer, income.tokenId()), 0);
        assertEq(market.balanceOf(buyer, rate.tokenId()), 0);
    }

    function testInitializationIsPermissionlessAndOnceOnly() public {
        NFTFeeRights fresh = new NFTFeeRights(IMarket(address(market)), 35, incomeOwner, rateOwner);
        vm.expectRevert(NFTFeeRights.NotInitialized.selector);
        fresh.currentFee();
        assertEq(fresh.incomeAccount(), address(0));
        assertEq(fresh.rateAccount(), address(0));

        vm.prank(seller);
        (address freshIncome, address freshRate) = fresh.initialize();
        assertEq(market.tokenOwner(freshIncome), incomeOwner);
        assertEq(market.tokenOwner(freshRate), rateOwner);
        assertEq(ActionAccount(payable(freshIncome)).issuer(), address(fresh));
        assertEq(ActionAccount(payable(freshRate)).issuer(), address(fresh));
        (uint16 currentRate, address currentRecipient) = fresh.currentFee();
        assertEq(currentRate, 35);
        assertEq(currentRecipient, freshIncome);

        vm.expectRevert(NFTFeeRights.AlreadyInitialized.selector);
        vm.prank(incomeOwner);
        fresh.initialize();
        assertEq(fresh.incomeAccount(), freshIncome);
        assertEq(fresh.rateAccount(), freshRate);
    }

    function testUntrustedIssuanceCannotCreateOrDuplicateEitherRole() public {
        NFTFeeRights fresh = new NFTFeeRights(IMarket(address(market)), 100, incomeOwner, rateOwner);
        CreateSpec memory spec = _rightSpec(address(fresh), NFTFeeRights.Role.Income);
        vm.expectRevert(ActionBase.NotAuthorized.selector);
        vm.prank(buyer);
        market.create(spec, buyer);
        assertFalse(fresh.initialized());
        assertEq(fresh.incomeAccount(), address(0));
        assertEq(fresh.rateAccount(), address(0));

        spec = _rightSpec(address(policy), NFTFeeRights.Role.Income);
        vm.expectRevert(ActionBase.NotAuthorized.selector);
        vm.prank(incomeOwner);
        market.create(spec, incomeOwner);
        spec.config = abi.encode(NFTFeeRights.Role.Rate);
        vm.expectRevert(ActionBase.NotAuthorized.selector);
        vm.prank(rateOwner);
        market.create(spec, rateOwner);
        assertEq(policy.incomeAccount(), address(income));
        assertEq(policy.rateAccount(), address(rate));
        assertEq(market.balanceOf(incomeOwner, income.tokenId()), 1);
        assertEq(market.balanceOf(rateOwner, rate.tokenId()), 1);
    }

    function testConstructorRejectsUnavailableOwnersAndRatesAboveCap() public {
        vm.expectRevert(NFTFeeRights.InvalidFee.selector);
        new NFTFeeRights(IMarket(address(market)), 101, incomeOwner, rateOwner);
        vm.expectRevert(ActionBase.InvalidRecipient.selector);
        new NFTFeeRights(IMarket(address(market)), 100, address(0), rateOwner);
        address relay = address(market.payoutRelay());
        vm.expectRevert(ActionBase.InvalidRecipient.selector);
        new NFTFeeRights(IMarket(address(market)), 100, incomeOwner, relay);
    }

    function testOnlyEachCurrentOwnerCanExerciseItsRight() public {
        bytes memory claim = _claimInput(incomeOwner, 0, new address[](0));
        vm.expectRevert(ActionAccount.Unauthorized.selector);
        vm.prank(buyer);
        income.execute(claim);
        vm.expectRevert(ActionAccount.Unauthorized.selector);
        vm.prank(rateOwner);
        income.execute(claim);
        vm.expectRevert(ActionAccount.Unauthorized.selector);
        vm.prank(incomeOwner);
        rate.execute(abi.encode(uint16(50)));
        assertEq(policy.feeBps(), 100);
        assertEq(income.totalCredits(), 0);
    }

    function testDirectCallbacksCannotExerciseAccountAuthority() public {
        bytes memory config = rate.config();
        bytes memory terms = rate.activationTerms();
        vm.expectRevert(ActionBase.NotAuthorized.selector);
        vm.prank(rateOwner);
        policy.onActivate(address(rate), config);
        vm.expectRevert(ActionBase.NotAuthorized.selector);
        vm.prank(rateOwner);
        policy.onExecute(rateOwner, 0, config, terms, abi.encode(uint16(25)));
        vm.expectRevert(ActionBase.InvalidPolicy.selector);
        policy.onRelease(rateOwner, config, terms, "");
        assertEq(policy.feeBps(), 100);
        assertEq(rate.controller(), rateOwner);
    }

    function testRateChangesStayBoundedAndFollowTransferredOwnership() public {
        _setRate(rateOwner, 0);
        assertEq(policy.feeBps(), 0);
        _setRate(rateOwner, 75);
        uint256 rateTokenId = rate.tokenId();
        vm.prank(rateOwner);
        market.setApprovalForAll(buyer, true);
        // A transfer operator does not acquire permission to exercise the rate right.
        assertTrue(market.isApprovedForAll(rateOwner, buyer));
        vm.expectRevert(ActionAccount.Unauthorized.selector);
        vm.prank(buyer);
        rate.execute(abi.encode(uint16(40)));
        vm.prank(buyer);
        market.safeTransferFrom(rateOwner, buyer, rateTokenId, 1, "");

        vm.expectRevert(ActionAccount.Unauthorized.selector);
        vm.prank(rateOwner);
        rate.execute(abi.encode(uint16(10)));
        _setRate(buyer, 100);
        vm.expectRevert(NFTFeeRights.InvalidFee.selector);
        vm.prank(buyer);
        rate.execute(abi.encode(uint16(101)));
        assertEq(policy.feeBps(), 100);
        assertEq(rate.controller(), buyer);
        assertEq(income.controller(), incomeOwner);
        assertTrue(rate.isActive());
    }

    function testRateRightCanBeBoughtAndExercisedInOneTransaction() public {
        BuyLimits memory limits = _list(rate, 2 ether);
        OwnershipQuote memory quote = rate.quoteOwnershipSale(buyer);
        assertTrue(quote.available);
        assertEq(quote.payouts.length, 0);
        assertEq(quote.sellerProceeds, 2 ether);
        vm.prank(buyer);
        bytes memory result = rate.buyAndExecute{value: 2 ether}(limits, 0, abi.encode(uint16(25)));
        assertEq(abi.decode(result, (uint16)), 25);
        assertEq(policy.feeBps(), 25);
        assertEq(rate.controller(), buyer);
        assertEq(rate.creditOf(rateOwner), 2 ether);
        assertEq(rate.availableCapital(), 0);
        assertTrue(rate.isActive());
        _setRate(buyer, 50);
        assertEq(policy.feeBps(), 50);
    }

    function testRightsRemainActiveWithoutCancellationOrExpiry() public {
        vm.expectRevert(ActionAccount.CancellationDisabled.selector);
        vm.prank(incomeOwner);
        income.cancel();
        vm.expectRevert(ActionAccount.CancellationDisabled.selector);
        vm.prank(rateOwner);
        rate.cancel();
        vm.warp(2_000_000_000);
        vm.expectRevert(ActionAccount.NotExpired.selector);
        income.finalizeExpiry();
        vm.expectRevert(ActionAccount.NotExpired.selector);
        rate.finalizeExpiry();

        _setRate(rateOwner, 25);
        _setRate(rateOwner, 75);
        _claim(incomeOwner, incomeOwner, 0, new address[](0));
        _claim(incomeOwner, incomeOwner, 0, new address[](0));
        assertEq(uint8(income.state()), uint8(AccountState.Active));
        assertEq(uint8(rate.state()), uint8(AccountState.Active));
        assertEq(market.ownerOf(income.tokenId()), incomeOwner);
        assertEq(market.ownerOf(rate.tokenId()), rateOwner);
    }

    function testBothRightsRejectSuppliedExecutionValue() public {
        vm.expectRevert(abi.encodeWithSelector(NFTFeeRights.WrongPayment.selector, 0, 1));
        vm.prank(rateOwner);
        rate.execute{value: 1}(abi.encode(uint16(50)));
        bytes memory claim = _claimInput(incomeOwner, 0, new address[](0));
        vm.expectRevert(abi.encodeWithSelector(NFTFeeRights.WrongPayment.selector, 0, 1));
        vm.prank(incomeOwner);
        income.execute{value: 1}(claim);
        assertEq(policy.feeBps(), 100);
        assertEq(address(rate).balance, 0);
        assertEq(address(income).balance, 0);
    }

    function testDeliveryAndOfferFeesCollectIntoProtectedIncomeCredit() public {
        ActionAccount sale = _settledDelivery(1);
        OfferAccount offer = _settledOffer(2);
        address[] memory sources = new address[](2);
        sources[0] = address(sale);
        sources[1] = address(offer);
        assertEq(sale.creditOf(address(income)), 0.01 ether);
        assertEq(offer.creditOf(address(income)), 0.01 ether);
        assertEq(income.availableCapital(), 0);

        uint256 collected = _claim(incomeOwner, incomeOwner, 0.02 ether, sources);
        assertEq(collected, 0.02 ether);
        assertEq(sale.creditOf(address(income)), 0);
        assertEq(offer.creditOf(address(income)), 0);
        assertEq(sale.creditOf(seller), 0.94 ether);
        assertEq(offer.creditOf(seller), 0.94 ether);
        assertEq(sale.creditOf(royaltyRecipient), 0.05 ether);
        assertEq(offer.creditOf(royaltyRecipient), 0.05 ether);
        assertEq(income.creditOf(incomeOwner), 0.02 ether);
        assertEq(income.totalCredits(), 0.02 ether);
        assertEq(income.availableCapital(), 0);
        assertTrue(income.isActive());

        uint256 ownerBalance = incomeOwner.balance;
        vm.prank(incomeOwner);
        income.withdrawCredit(incomeOwner);
        assertEq(incomeOwner.balance, ownerBalance + 0.02 ether);
        assertEq(income.totalCredits(), 0);
        assertEq(address(income).balance, 0);
    }

    function testSeriesIncomeCollectionPreservesOtherCreditsAndOutstandingUnitReserves() public {
        SeriesAccount source = _settledSeries();
        assertEq(source.creditOf(address(income)), 0.05 ether);
        assertEq(source.creditOf(seller), 4.95 ether);
        assertEq(source.creditOf(buyer), 0.4 ether);
        assertEq(source.totalCredits(), 5.4 ether);
        assertEq(source.refundLiability(), 9.8 ether);
        assertEq(address(source).balance, 15.2 ether);

        uint256 collected = _claim(incomeOwner, incomeOwner, 0.05 ether, _oneSource(address(source)));
        assertEq(collected, 0.05 ether);
        assertEq(source.creditOf(address(income)), 0);
        assertEq(source.creditOf(seller), 4.95 ether);
        assertEq(source.creditOf(buyer), 0.4 ether);
        assertEq(source.totalCredits(), 5.35 ether);
        assertEq(source.refundLiability(), 9.8 ether);
        assertEq(source.outstandingSupply(), 98);
        assertEq(source.balanceOf(seller), 90);
        assertEq(source.balanceOf(buyer), 8);
        assertEq(source.claimedUnitsOf(buyer), 2);
        assertEq(source.availableCapital(), 0);
        assertEq(address(source).balance, 15.15 ether);
        assertEq(income.creditOf(incomeOwner), 0.05 ether);
        assertEq(income.totalCredits(), 0.05 ether);
        assertEq(income.availableCapital(), 0);

        // An empty repeat cannot turn another holder's reserve or allocated credit into income.
        assertEq(_claim(incomeOwner, incomeOwner, 0, _oneSource(address(source))), 0);
        assertEq(source.refundLiability(), 9.8 ether);
        assertEq(source.totalCredits(), 5.35 ether);
        uint256 ownerBalance = incomeOwner.balance;
        vm.prank(incomeOwner);
        income.withdrawCredit(incomeOwner);
        assertEq(incomeOwner.balance, ownerBalance + 0.05 ether);
        assertEq(address(income).balance, 0);
        assertEq(address(source).balance, 15.15 ether);
    }

    function testNoncanonicalSourceRollsBackEarlierSeriesIncomeCollection() public {
        SeriesAccount source = _settledSeries();
        address[] memory sources = new address[](2);
        sources[0] = address(source);
        // The module has code and is used by a genuine Series, but is not itself a credit source.
        sources[1] = source.module();
        assertTrue(sources[1].code.length != 0);
        assertFalse(market.isAccount(sources[1]));
        assertFalse(market.isOffer(sources[1]));
        assertFalse(market.isSeries(sources[1]));
        vm.prank(incomeOwner);
        vm.expectRevert(NFTFeeRights.InvalidSource.selector);
        income.execute(_claimInput(incomeOwner, 0, sources));
        assertEq(source.creditOf(address(income)), 0.05 ether);
        assertEq(source.creditOf(seller), 4.95 ether);
        assertEq(source.creditOf(buyer), 0.4 ether);
        assertEq(source.totalCredits(), 5.4 ether);
        assertEq(source.refundLiability(), 9.8 ether);
        assertEq(source.outstandingSupply(), 98);
        assertEq(source.availableCapital(), 0);
        assertEq(address(source).balance, 15.2 ether);
        assertEq(income.creditOf(incomeOwner), 0);
        assertEq(income.totalCredits(), 0);
        assertEq(address(income).balance, 0);
        assertTrue(income.isActive());
    }

    function testSellingIncomeRightMovesPendingAndFutureIncomeButKeepsExistingClaims() public {
        ActionAccount allocatedSale = _settledDelivery(1);
        _claim(incomeOwner, incomeOwner, 0.01 ether, _oneSource(address(allocatedSale)));
        ActionAccount releasedSale = _settledDelivery(2);
        releasedSale.releaseCredit(address(income));
        OfferAccount uncollectedOffer = _settledOffer(3);
        assertEq(income.creditOf(incomeOwner), 0.01 ether);
        assertEq(income.availableCapital(), 0.01 ether);

        BuyLimits memory limits = _list(income, 1 ether);
        vm.prank(buyer);
        income.buy{value: 1 ether}(limits);
        assertEq(income.controller(), buyer);
        assertEq(income.creditOf(incomeOwner), 1.01 ether);
        assertEq(income.availableCapital(), 0.01 ether);
        assertEq(uncollectedOffer.creditOf(address(income)), 0.01 ether);
        vm.expectRevert(ActionAccount.Unauthorized.selector);
        vm.prank(incomeOwner);
        income.execute(_claimInput(incomeOwner, 0, new address[](0)));

        _claim(buyer, buyer, 0.02 ether, _oneSource(address(uncollectedOffer)));
        assertEq(income.creditOf(buyer), 0.02 ether);
        assertEq(income.creditOf(incomeOwner), 1.01 ether);
        ActionAccount futureSale = _settledDelivery(4);
        _claim(buyer, buyer, 0.01 ether, _oneSource(address(futureSale)));
        assertEq(income.creditOf(buyer), 0.03 ether);
        assertEq(income.creditOf(incomeOwner), 1.01 ether);
        assertEq(income.availableCapital(), 0);
        assertEq(policy.incomeAccount(), address(income));

        uint256 priorOwnerBalance = incomeOwner.balance;
        vm.prank(incomeOwner);
        income.withdrawCredit(incomeOwner);
        assertEq(incomeOwner.balance, priorOwnerBalance + 1.01 ether);
        uint256 newOwnerBalance = buyer.balance;
        vm.prank(buyer);
        income.withdrawCredit(buyer);
        assertEq(buyer.balance, newOwnerBalance + 0.03 ether);
        assertEq(address(income).balance, 0);
        assertTrue(income.isActive());
    }

    function testBuyAndClaimPreservesSellerProceedsAndBuyerRefund() public {
        ActionAccount sale = _settledDelivery(1);
        BuyLimits memory limits = _list(income, 2 ether);
        bytes memory claim = _claimInput(buyer, 0.01 ether, _oneSource(address(sale)));
        vm.prank(buyer);
        bytes memory result = income.buyAndExecute{value: 2.2 ether}(limits, 0, claim);
        assertEq(abi.decode(result, (uint256)), 0.01 ether);
        assertEq(income.controller(), buyer);
        assertEq(income.creditOf(incomeOwner), 2 ether);
        assertEq(income.creditOf(buyer), 0.21 ether);
        assertEq(income.totalCredits(), 2.21 ether);
        assertEq(address(income).balance, 2.21 ether);
        assertEq(income.availableCapital(), 0);
        assertEq(sale.creditOf(address(income)), 0);
        assertTrue(income.isActive());
    }

    function testClaimMinimumRestoresAcquisitionAndSourceCreditWhenUnmet() public {
        ActionAccount sale = _settledDelivery(1);
        BuyLimits memory limits = _list(income, 1 ether);
        bytes memory claim = _claimInput(buyer, 0.02 ether, _oneSource(address(sale)));
        vm.expectRevert(abi.encodeWithSelector(NFTFeeRights.BelowMinimumIncome.selector, 0.01 ether, 0.02 ether));
        vm.prank(buyer);
        income.buyAndExecute{value: 1.2 ether}(limits, 0, claim);
        assertEq(income.controller(), incomeOwner);
        assertEq(income.totalCredits(), 0);
        assertEq(address(income).balance, 0);
        assertEq(sale.creditOf(address(income)), 0.01 ether);
        (, bool available, bytes32 offerHash) = income.offer();
        assertTrue(available);
        assertEq(offerHash, limits.expectedOffer);
    }

    function testInvalidSourceRollsBackEarlierCollection() public {
        ActionAccount sale = _settledDelivery(1);
        address[] memory sources = new address[](2);
        sources[0] = address(sale);
        sources[1] = buyer;
        vm.expectRevert(NFTFeeRights.InvalidSource.selector);
        vm.prank(incomeOwner);
        income.execute(_claimInput(incomeOwner, 0, sources));
        assertEq(sale.creditOf(address(income)), 0.01 ether);
        assertEq(address(income).balance, 0);

        sources[1] = address(income);
        vm.expectRevert(NFTFeeRights.InvalidSource.selector);
        vm.prank(incomeOwner);
        income.execute(_claimInput(incomeOwner, 0, sources));
        assertEq(sale.creditOf(address(income)), 0.01 ether);
        assertEq(income.totalCredits(), 0);
    }

    function testSourceBoundAndRepeatedEmptySourceArePredictable() public {
        ActionAccount sale = _settledDelivery(1);
        address[] memory tooMany = new address[](33);
        vm.expectRevert(NFTFeeRights.TooManySources.selector);
        vm.prank(incomeOwner);
        income.execute(_claimInput(incomeOwner, 0, tooMany));

        address[] memory sources = new address[](32);
        for (uint256 i; i < sources.length; ++i) {
            sources[i] = address(sale);
        }
        assertEq(_claim(incomeOwner, incomeOwner, 0.01 ether, sources), 0.01 ether);
        assertEq(_claim(incomeOwner, incomeOwner, 0, sources), 0);
        assertEq(income.creditOf(incomeOwner), 0.01 ether);
        assertEq(sale.creditOf(address(income)), 0);
        assertTrue(income.isActive());
    }

    function testClaimRejectsInvalidRecipientsEvenWithoutIncome() public {
        address[] memory sources = new address[](0);
        vm.expectRevert(ActionBase.InvalidRecipient.selector);
        vm.prank(incomeOwner);
        income.execute(_claimInput(address(0), 0, sources));
        vm.expectRevert(ActionBase.InvalidRecipient.selector);
        vm.prank(incomeOwner);
        income.execute(_claimInput(address(income), 0, sources));
        address relay = address(market.payoutRelay());
        vm.expectRevert(ActionBase.InvalidRecipient.selector);
        vm.prank(incomeOwner);
        income.execute(_claimInput(relay, 0, sources));
        assertEq(income.totalCredits(), 0);
    }

    function testRejectedWithdrawalPreservesTheAllocatedIncomeClaim() public {
        ActionAccount sale = _settledDelivery(1);
        _claim(incomeOwner, incomeOwner, 0.01 ether, _oneSource(address(sale)));
        FeeRightsRejectingRecipient rejectingRecipient = new FeeRightsRejectingRecipient();
        vm.expectRevert(PayoutRelay.PaymentFailed.selector);
        vm.prank(incomeOwner);
        income.withdrawCredit(address(rejectingRecipient));
        assertEq(income.creditOf(incomeOwner), 0.01 ether);
        assertEq(income.totalCredits(), 0.01 ether);
        assertEq(address(income).balance, 0.01 ether);
        assertEq(income.availableCapital(), 0);
        assertTrue(income.isActive());

        uint256 recipientBalance = seller.balance;
        vm.prank(incomeOwner);
        income.withdrawCredit(seller);
        assertEq(seller.balance, recipientBalance + 0.01 ether);
        assertEq(income.creditOf(incomeOwner), 0);
    }

    function _assertRight(ActionAccount account, address owner, NFTFeeRights.Role role) internal view {
        assertTrue(market.isAccount(address(account)));
        assertFalse(market.isOffer(address(account)));
        assertEq(address(market.accountOf(account.tokenId())), address(account));
        assertEq(account.module(), address(policy));
        assertEq(account.issuer(), address(policy));
        assertEq(account.controller(), owner);
        assertEq(account.config(), abi.encode(role));
        assertEq(account.activationTerms(), abi.encode(role, uint16(100)));
        assertEq(uint8(account.executionAccess()), uint8(ExecutionAccess.OwnerOnly));
        assertFalse(account.holderMayCancel());
        assertEq(account.deadline(), 0);
        assertEq(account.activationValue(), 0);
        assertEq(uint8(account.state()), uint8(AccountState.Active));
        assertEq(account.availableCapital(), 0);
        assertEq(account.totalCredits(), 0);
    }

    function _rightSpec(address module, NFTFeeRights.Role role) internal pure returns (CreateSpec memory) {
        return CreateSpec({
            module: module,
            deadline: 0,
            executionAccess: ExecutionAccess.OwnerOnly,
            holderMayCancel: false,
            ethRecoveryMode: EthRecoveryMode.HolderAtClose,
            fixedEthRecoveryBeneficiary: address(0),
            config: abi.encode(role)
        });
    }

    function _setRate(address owner, uint16 newFeeBps) internal {
        vm.prank(owner);
        bytes memory result = rate.execute(abi.encode(newFeeBps));
        assertEq(abi.decode(result, (uint16)), newFeeBps);
    }

    function _list(ActionAccount account, uint256 price) internal returns (BuyLimits memory) {
        address owner = account.controller();
        vm.prank(owner);
        account.setAsk(AskParams(price, 0, 0, ""));
        (, bool available, bytes32 hash) = account.offer();
        assertTrue(available);
        return BuyLimits(hash, price, 0);
    }

    function _settledDelivery(uint256 tokenId) internal returns (ActionAccount account) {
        nft.mint(seller, tokenId);
        CreateSpec memory spec = CreateSpec({
            module: address(delivery),
            deadline: 0,
            executionAccess: ExecutionAccess.OwnerOnly,
            holderMayCancel: true,
            ethRecoveryMode: EthRecoveryMode.HolderAtClose,
            fixedEthRecoveryBeneficiary: address(0),
            config: abi.encode(NFTDeliveryAction.Config(nft, tokenId, policy.feeBps()))
        });
        vm.prank(seller);
        account = market.create(spec, seller);
        BuyLimits memory limits = _list(account, 1 ether);
        vm.prank(buyer);
        account.buyAndExecute{value: 1 ether}(limits, 0, abi.encode(nftRecipient));
        assertEq(nft.ownerOf(tokenId), nftRecipient);
        assertEq(uint8(account.state()), uint8(AccountState.Completed));
    }

    function _settledSeries() internal returns (SeriesAccount account) {
        SeriesProbe module = new SeriesProbe(ISeriesMarket(address(market)));
        SeriesProbe.Config memory config;
        config.target = address(new SeriesCounter());
        config.saleBps = 100;
        config.saleRecipient = address(income);
        SeriesSpec memory spec = SeriesSpec({
            module: address(module),
            deadline: 2_000_000,
            executionAccess: ExecutionAccess.OwnerOnly,
            usageMode: UsageMode.Consumable,
            holderMayCancel: true,
            supply: 100,
            refundPerUnit: 0.1 ether,
            residualBeneficiary: seller,
            config: abi.encode(config)
        });
        vm.startPrank(seller);
        account = market.createSeries{value: 10 ether}(spec, seller);
        account.setAsk(SeriesAskParams(10, 0.5 ether, 0.495 ether, 1, 0, ""));
        vm.stopPrank();
        (,, bytes32 offerHash) = account.offer(seller);
        vm.startPrank(buyer);
        account.buyUnits{value: 5.2 ether}(seller, 10, SeriesBuyLimits(offerHash, 5 ether, 0));
        // The buyer's credit contains both a purchase refund and a claimed unit reserve.
        account.cancel(2);
        vm.stopPrank();
    }

    function _settledOffer(uint256 tokenId) internal returns (OfferAccount account) {
        nft.mint(seller, tokenId);
        INFTBidOffer.Config memory config = INFTBidOffer.Config({
            nft: nft,
            anyToken: false,
            tokenId: tokenId,
            schedule: INFTBidOffer.Schedule(1 ether, 1 ether, 1_000_000, 1_000_000),
            maxFills: 1,
            expectedFeeBps: policy.feeBps()
        });
        OfferSpec memory spec =
            OfferSpec({module: address(bids), deadline: 0, recipient: nftRecipient, config: abi.encode(config)});
        vm.prank(maker);
        account = market.createOffer{value: 1 ether}(spec);
        vm.prank(seller);
        account.fill(abi.encode(tokenId, 0.94 ether, seller));
        assertEq(nft.ownerOf(tokenId), nftRecipient);
        assertEq(uint8(account.state()), uint8(AccountState.Completed));
    }

    function _claim(address owner, address recipient, uint256 minimum, address[] memory sources)
        internal
        returns (uint256)
    {
        vm.prank(owner);
        return abi.decode(income.execute(_claimInput(recipient, minimum, sources)), (uint256));
    }

    function _claimInput(address recipient, uint256 minimum, address[] memory sources)
        internal
        pure
        returns (bytes memory)
    {
        return abi.encode(recipient, minimum, sources);
    }

    function _oneSource(address source) internal pure returns (address[] memory sources) {
        sources = new address[](1);
        sources[0] = source;
    }
}
