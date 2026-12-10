// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {StaticFeePolicy} from "./helpers/StaticFeePolicy.sol";

import {IERC1155Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {IERC165} from "@openzeppelin/contracts/utils/introspection/IERC165.sol";
import {Base64} from "@openzeppelin/contracts/utils/Base64.sol";
import {Bytes} from "@openzeppelin/contracts/utils/Bytes.sol";
import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";
import {CoreBase} from "./helpers/CoreFixtures.sol";
import {OfferConsumer} from "./helpers/OfferConsumer.sol";
import {OfferNFT} from "./helpers/OfferFixtures.sol";
import {Market} from "../../contracts/Market.sol";
import {ActionAccount} from "../../contracts/ActionAccount.sol";
import {OfferAccount} from "../../contracts/OfferAccount.sol";
import {IMarket} from "../../contracts/IMarket.sol";
import {IOfferMarket} from "../../contracts/IOfferMarket.sol";
import {IOfferModule} from "../../contracts/IOfferModule.sol";
import {IActionAccount} from "../../contracts/interfaces/IActionAccount.sol";
import {IOfferAccount} from "../../contracts/interfaces/IOfferAccount.sol";
import {IMarketPublic} from "../../contracts/interfaces/IMarketPublic.sol";
import {INFTBidOffer} from "../../contracts/interfaces/INFTBidOffer.sol";
import {OfferBase} from "../../contracts/offers/OfferBase.sol";
import {NFTBidOffer} from "../../contracts/offers/NFTBidOffer.sol";
import {ActionBase} from "../../contracts/actions/ActionBase.sol";
import {NFTDeliveryAction} from "../../contracts/actions/NFTDeliveryAction.sol";
import {NFTFeeRights} from "../../contracts/actions/NFTFeeRights.sol";
import {
    CreateSpec,
    OfferSpec,
    AskParams,
    BuyLimits,
    OwnershipQuote,
    AccountState,
    AccountPhase,
    ExecutionAccess,
    EthRecoveryMode
} from "../../contracts/MarketTypes.sol";

contract OffersTest is CoreBase {
    using Strings for address;

    NFTBidOffer internal bids;
    OfferNFT internal nft;
    address internal feeTo;
    address internal royaltyTo;
    address internal nftRecipient;

    function setUp() public override {
        super.setUp();
        feeTo = makeAddr("offer module fee");
        royaltyTo = makeAddr("offer NFT royalty");
        nftRecipient = makeAddr("immutable NFT recipient");
        bids = new NFTBidOffer(IOfferMarket(address(market)), new StaticFeePolicy(100, feeTo));
        nft = new OfferNFT(royaltyTo);
        vm.prank(buyer);
        nft.setApprovalForAll(address(bids), true);
        vm.prank(other);
        nft.setApprovalForAll(address(bids), true);
    }

    function testLiveOfferHasReadableTermsAndDistinctCanonicalProvenance() public {
        ActionAccount right = _create(0);
        OfferAccount offer = _offer(2, 2.5 ether, nftRecipient, 0);
        uint256 rightId = right.tokenId();
        uint256 id = _id(offer);

        assertTrue(market.isAccount(address(right)));
        assertFalse(market.isOffer(address(right)));
        assertTrue(market.isOffer(address(offer)));
        assertFalse(market.isAccount(address(offer)));
        assertEq(address(market.accountOf(rightId)), address(right));
        assertEq(address(market.offerOf(id)), address(offer));
        assertEq(market.recordOf(id), address(offer));
        assertEq(market.recordOf(rightId), address(right));
        vm.expectRevert(Market.NotAccount.selector);
        market.accountOf(id);
        vm.expectRevert(Market.NotOffer.selector);
        market.offerOf(rightId);
        vm.expectRevert(Market.NotOffer.selector);
        market.mintOfferReceipt(issuer);

        assertEq(offer.market(), address(market));
        assertEq(offer.maker(), issuer);
        assertEq(offer.issuer(), issuer);
        assertEq(offer.recipient(), nftRecipient);
        assertEq(offer.module(), address(bids));
        assertEq(offer.moduleCodehash(), address(bids).codehash);
        assertEq(offer.config(), abi.encode(_config(2)));
        assertEq(offer.activationTerms(), abi.encode(uint16(100), feeTo));
        assertEq(offer.activationTermsHash(), keccak256(offer.activationTerms()));
        assertNotEq(offer.commitmentHash(), bytes32(0));
        assertEq(uint8(offer.state()), uint8(AccountState.Active));
        assertEq(uint8(offer.phase()), uint8(AccountPhase.Idle));
        assertEq(offer.availableCapital(), 2.5 ether);
        assertEq(offer.totalCredits(), 0);
        _assertNoReceipt(offer);

        assertTrue(market.supportsInterface(type(IMarketPublic).interfaceId));
        assertTrue(IERC165(address(right)).supportsInterface(type(IActionAccount).interfaceId));
        assertTrue(IERC165(address(offer)).supportsInterface(type(IOfferAccount).interfaceId));
        assertTrue(bids.supportsInterface(type(INFTBidOffer).interfaceId));
        assertTrue(bids.supportsInterface(type(IOfferModule).interfaceId));
        assertFalse(bids.supportsInterface(0xffffffff));
    }

    function testTwoFillsAllowOneReceiptClaimAndKeepPayoutsIndependentOfItsOwner() public {
        OfferAccount offer = _offer(2, 2.5 ether, nftRecipient, 0);
        nft.mint(buyer, 1);
        nft.mint(other, 2);
        _assertNoReceipt(offer);
        assertEq(market.balanceOf(issuer, _id(offer)), 0);

        INFTBidOffer.OfferFillQuote memory quote = bids.quoteFill(address(offer), 1);
        _assertOneEtherQuote(quote);
        assertEq(quote.remaining, 2);
        assertEq(quote.capital, 2.5 ether);
        assertEq(quote.deliveryRecipient, nftRecipient);

        vm.prank(buyer);
        offer.fill(abi.encode(uint256(1), 0.94 ether, buyer));
        assertEq(nft.ownerOf(1), nftRecipient);
        assertEq(uint8(offer.state()), uint8(AccountState.Active));
        assertEq(offer.availableCapital(), 1.5 ether);
        assertEq(offer.totalCredits(), 1 ether);
        assertEq(offer.creditOf(buyer), 0.94 ether);
        assertEq(bids.remaining(address(offer)), 1);
        _assertNoReceipt(offer);
        assertEq(market.balanceOf(buyer, _id(offer)), 0);

        vm.prank(other);
        bytes memory result = offer.fill(abi.encode(uint256(2), 0.94 ether, other));
        (uint256 deliveredId, address deliveredTo, uint256 proceeds) = abi.decode(result, (uint256, address, uint256));
        assertEq(deliveredId, 2);
        assertEq(deliveredTo, nftRecipient);
        assertEq(proceeds, 0.94 ether);
        assertEq(nft.ownerOf(2), nftRecipient);
        assertEq(uint8(offer.state()), uint8(AccountState.Completed));
        assertFalse(offer.isActive());
        _assertNoReceipt(offer);
        vm.prank(issuer);
        offer.claimReceipt(issuer);
        assertEq(market.totalSupply(_id(offer)), 1);
        assertEq(market.ownerOf(_id(offer)), issuer);
        assertEq(market.balanceOf(issuer, _id(offer)), 1);
        assertEq(market.balanceOf(other, _id(offer)), 0);
        assertEq(bids.fills(address(offer)), 2);
        assertEq(bids.remaining(address(offer)), 0);
        assertEq(bids.candidateCount(bids.scopeFor(nft, true, 0)), 0);
        assertEq(offer.availableCapital(), 0.5 ether);
        assertEq(offer.totalCredits(), 2 ether);
        assertEq(offer.creditOf(feeTo), 0.02 ether);
        assertEq(offer.creditOf(royaltyTo), 0.1 ether);
        string memory receiptURI = market.tokenURI(_id(offer));
        _assertOfferReceiptMetadata(receiptURI, offer);

        address collector = makeAddr("offer receipt collector");
        vm.prank(issuer);
        market.safeTransferFrom(issuer, collector, _id(offer), 1, "");
        assertEq(market.ownerOf(_id(offer)), collector);
        assertEq(offer.maker(), issuer);
        assertEq(offer.recipient(), nftRecipient);
        assertEq(offer.creditOf(buyer), 0.94 ether);
        assertEq(offer.creditOf(other), 0.94 ether);
        assertEq(market.tokenURI(_id(offer)), receiptURI);
        (address royaltyReceiver, uint256 receiptRoyalty) = market.royaltyInfo(_id(offer), 1 ether);
        assertEq(royaltyReceiver, address(0));
        assertEq(receiptRoyalty, 0);

        vm.expectRevert(OfferAccount.Unauthorized.selector);
        vm.prank(collector);
        offer.withdrawUnallocatedEth(collector, 0.5 ether);
        vm.expectRevert(OfferAccount.WrongState.selector);
        vm.prank(other);
        offer.fill(abi.encode(uint256(2), 0, other));
        assertEq(market.balanceOf(collector, _id(offer)), 1);

        address refundTo = makeAddr("maker refund destination");
        vm.expectRevert(OfferAccount.InsufficientCapital.selector);
        vm.prank(issuer);
        offer.withdrawUnallocatedEth(refundTo, 0.5 ether + 1);
        vm.prank(issuer);
        offer.withdrawUnallocatedEth(refundTo, 0.5 ether);
        assertEq(refundTo.balance, 0.5 ether);
        assertEq(offer.availableCapital(), 0);
        assertEq(offer.totalCredits(), 2 ether);

        uint256 buyerBalance = buyer.balance;
        uint256 otherBalance = other.balance;
        offer.releaseCredit(buyer);
        offer.releaseCredit(other);
        offer.releaseCredit(feeTo);
        offer.releaseCredit(royaltyTo);
        assertEq(buyer.balance, buyerBalance + 0.94 ether);
        assertEq(other.balance, otherBalance + 0.94 ether);
        assertEq(feeTo.balance, 0.02 ether);
        assertEq(royaltyTo.balance, 0.1 ether);
        assertEq(offer.totalCredits(), 0);
        assertEq(address(offer).balance, 0);
        assertEq(market.ownerOf(_id(offer)), collector);
    }

    function testZeroRecipientDefaultsToActualMaker() public {
        OfferAccount offer = _offer(1, 1 ether, address(0), 0);
        assertEq(offer.maker(), issuer);
        assertEq(offer.recipient(), issuer);
        nft.mint(buyer, 3);
        vm.prank(buyer);
        offer.fill(abi.encode(uint256(3), 0.94 ether, buyer));
        assertEq(nft.ownerOf(3), issuer);
        _assertNoReceipt(offer);
    }

    function testMakerCancellationAfterPartialFillPreservesCreditsWithoutReceipt() public {
        OfferAccount offer = _offer(2, 2.5 ether, nftRecipient, 0);
        nft.mint(buyer, 4);
        vm.prank(buyer);
        offer.fill(abi.encode(uint256(4), 0.94 ether, buyer));

        vm.expectRevert(OfferAccount.Unauthorized.selector);
        vm.prank(other);
        offer.cancel();
        assertTrue(offer.isActive());
        vm.prank(issuer);
        offer.cancel();
        assertEq(uint8(offer.state()), uint8(AccountState.Canceled));
        vm.expectRevert(OfferAccount.WrongState.selector);
        vm.prank(issuer);
        offer.claimReceipt(issuer);
        _assertNoReceipt(offer);
        assertEq(offer.totalCredits(), 1 ether);

        uint256 makerBalance = issuer.balance;
        vm.prank(other);
        offer.releaseUnallocatedEth();
        assertEq(issuer.balance, makerBalance + 1.5 ether);
        assertEq(offer.availableCapital(), 0);
        assertEq(offer.creditOf(buyer), 0.94 ether);
        assertEq(address(offer).balance, 1 ether);
        assertTrue(abi.decode(offer.release(""), (bool)));
        assertFalse(abi.decode(offer.release(""), (bool)));
        assertEq(bids.candidateCount(bids.scopeFor(nft, true, 0)), 0);
        assertEq(nft.ownerOf(4), nftRecipient);
    }

    function testExpiryIsExclusiveAndNeverCreatesReceipt() public {
        OfferAccount offer = _offer(1, 1 ether, nftRecipient, 1_000_100);
        nft.mint(buyer, 5);
        vm.expectRevert(OfferAccount.NotExpired.selector);
        offer.finalizeExpiry();
        vm.warp(1_000_100);
        assertTrue(offer.isExpired());
        assertFalse(offer.isActive());
        vm.expectRevert(OfferAccount.DeadlinePassed.selector);
        vm.prank(buyer);
        offer.fill(abi.encode(uint256(5), 0.94 ether, buyer));
        assertTrue(bids.prune(address(offer)));
        vm.prank(other);
        offer.finalizeExpiry();
        assertEq(uint8(offer.state()), uint8(AccountState.Expired));
        vm.expectRevert(OfferAccount.WrongState.selector);
        vm.prank(issuer);
        offer.claimReceipt(issuer);
        _assertNoReceipt(offer);
        assertEq(nft.ownerOf(5), buyer);
        assertFalse(abi.decode(offer.release(""), (bool)));
        uint256 makerBalance = issuer.balance;
        offer.releaseUnallocatedEth();
        assertEq(issuer.balance, makerBalance + 1 ether);
        assertEq(address(offer).balance, 0);
    }

    function testFillValidatesSellerInputPaymentAndMinimumBeforeSettlement() public {
        OfferAccount offer = _offer(1, 1 ether, nftRecipient, 0);
        nft.mint(buyer, 6);

        bytes memory config = offer.config();
        bytes memory terms = offer.activationTerms();
        bytes memory input = abi.encode(uint256(6), 0.94 ether, buyer);
        vm.expectRevert(OfferBase.NotAuthorized.selector);
        vm.prank(buyer);
        bids.onFill(buyer, 0, config, terms, input);

        vm.expectRevert(NFTBidOffer.InvalidInput.selector);
        vm.prank(buyer);
        offer.fill(abi.encode(uint256(6)));
        vm.expectRevert();
        vm.prank(buyer);
        offer.fill{value: 1}(abi.encode(uint256(6), 0.94 ether, buyer));
        vm.expectRevert(OfferBase.NotAuthorized.selector);
        vm.prank(other);
        offer.fill(abi.encode(uint256(6), 0.94 ether, other));
        vm.expectRevert(abi.encodeWithSelector(NFTBidOffer.BelowMinimumProceeds.selector, 0.94 ether, 0.95 ether));
        vm.prank(buyer);
        offer.fill(abi.encode(uint256(6), 0.95 ether, buyer));

        assertEq(nft.ownerOf(6), buyer);
        assertEq(bids.fills(address(offer)), 0);
        assertEq(offer.availableCapital(), 1 ether);
        assertEq(offer.totalCredits(), 0);
        _assertNoReceipt(offer);

        vm.prank(buyer);
        offer.fill(abi.encode(uint256(6), 0.94 ether, buyer));
        assertEq(nft.ownerOf(6), nftRecipient);
        assertEq(offer.creditOf(buyer), 0.94 ether);
    }

    function testInvalidCreationTermsFailBeforeIssuance() public {
        uint256 predictedId = uint256(uint160(vm.computeCreateAddress(address(market), vm.getNonce(address(market)))));
        OfferSpec memory spec = _spec(_config(1), nftRecipient, 0);
        spec.module = buyer;
        vm.expectRevert(Market.NoModuleCode.selector);
        vm.prank(issuer);
        market.createOffer{value: 1 ether}(spec);

        spec.module = address(bids);
        spec.deadline = 1_000_000;
        vm.expectRevert(Market.BadDeadline.selector);
        vm.prank(issuer);
        market.createOffer{value: 1 ether}(spec);

        spec.deadline = 0;
        spec.recipient = address(market.payoutRelay());
        vm.expectRevert();
        vm.prank(issuer);
        market.createOffer{value: 1 ether}(spec);
        assertEq(market.balanceOf(issuer, predictedId), 0);
        assertEq(bids.candidateCount(bids.scopeFor(nft, true, 0)), 0);
    }

    function testRoyaltyCapKeepsDeductionsWithinFundedPrice() public {
        nft.setRoyaltyBps(10_000);
        OfferAccount offer = _offer(1, 1 ether, nftRecipient, 0);
        nft.mint(buyer, 7);
        INFTBidOffer.OfferFillQuote memory quote = bids.quoteFill(address(offer), 7);
        assertEq(quote.deductions.price, 1 ether);
        assertEq(quote.deductions.fee, 0.01 ether);
        assertEq(quote.deductions.royalty, 0.99 ether);
        assertEq(quote.deductions.proceeds, 0);
        vm.prank(buyer);
        offer.fill(abi.encode(uint256(7), 0, buyer));
        assertEq(offer.creditOf(buyer), 0);
        assertEq(offer.creditOf(feeTo), 0.01 ether);
        assertEq(offer.creditOf(royaltyTo), 0.99 ether);
        assertEq(offer.totalCredits(), 1 ether);
        assertEq(offer.availableCapital(), 0);
        assertEq(nft.ownerOf(7), nftRecipient);
    }

    function testCandidatesRemainUsableThroughFundingAndTimeChanges() public {
        INFTBidOffer.Config memory futureConfig = _config(1);
        futureConfig.schedule.startTime = 1_000_100;
        futureConfig.schedule.endTime = 1_000_200;
        OfferAccount future = _createOffer(_spec(futureConfig, nftRecipient, 0), 1 ether);
        OfferAccount unfunded = _offer(1, 0, nftRecipient, 0);
        bytes32 scope = bids.scopeFor(nft, true, 0);
        assertNotEq(scope, bids.scopeFor(nft, false, 0));
        assertEq(bids.candidateCount(scope), 2);
        (address[] memory first, uint256 next, uint256 revision, bool stale) = bids.candidates(scope, 0, 0, 1);
        assertFalse(stale);
        assertEq(first.length, 1);
        assertEq(first[0], address(future));
        assertEq(next, 1);
        assertFalse(bids.prune(address(future)));
        assertFalse(bids.prune(address(unfunded)));
        assertFalse(bids.viewOf(address(future)).started);
        assertEq(bids.viewOf(address(unfunded)).capital, 0);

        nft.mint(buyer, 8);
        vm.expectRevert(NFTBidOffer.InsufficientFunding.selector);
        vm.prank(buyer);
        unfunded.fill(abi.encode(uint256(8), 0.94 ether, buyer));
        (bool funded,) = address(unfunded).call{value: 1 ether}("");
        assertTrue(funded);
        assertEq(bids.scopeRevision(scope), revision);
        vm.prank(buyer);
        unfunded.fill(abi.encode(uint256(8), 0.94 ether, buyer));

        (address[] memory continuation,,, bool outdated) = bids.candidates(scope, next, revision, 1);
        assertTrue(outdated);
        assertEq(continuation.length, 0);
        assertEq(bids.candidateCount(scope), 1);
        nft.mint(other, 9);
        vm.expectRevert(NFTBidOffer.NotStarted.selector);
        vm.prank(other);
        future.fill(abi.encode(uint256(9), 0.94 ether, other));
        vm.warp(1_000_100);
        assertTrue(bids.viewOf(address(future)).started);
        vm.prank(other);
        future.fill(abi.encode(uint256(9), 0.94 ether, other));
        assertEq(bids.candidateCount(scope), 0);
        assertEq(nft.ownerOf(8), nftRecipient);
        assertEq(nft.ownerOf(9), nftRecipient);
    }

    function testContractSellerDiscoversFillsAndWithdrawsUsingInterfacesOnly() public {
        OfferAccount offer = _offer(1, 1 ether, nftRecipient, 0);
        OfferConsumer consumer = new OfferConsumer();
        nft.mint(address(consumer), 10);
        address proceedsTo = makeAddr("contract seller proceeds");
        (address filled, uint256 proceeds) = consumer.discoverFillAndWithdraw(
            IMarketPublic(address(market)), INFTBidOffer(address(bids)), nft, 10, 0.94 ether, proceedsTo
        );
        assertEq(filled, address(offer));
        assertEq(proceeds, 0.94 ether);
        assertEq(proceedsTo.balance, 0.94 ether);
        assertEq(offer.creditOf(address(consumer)), 0);
        assertEq(offer.totalCredits(), 0.06 ether);
        assertEq(nft.ownerOf(10), nftRecipient);
        assertEq(market.balanceOf(address(consumer), _id(offer)), 0);
        _assertNoReceipt(offer);
    }

    function testMakerWithoutERC1155ReceiverSettlesThenClaimsToAnotherRecipient() public {
        NFTFeeRights policy = new NFTFeeRights(IMarket(address(market)), 100, feeTo, other);
        (address incomeAccount,) = policy.initialize();
        bids = new NFTBidOffer(IOfferMarket(address(market)), policy);
        OfferConsumer makerContract = new OfferConsumer();
        IOfferAccount offer =
            makerContract.post{value: 1.25 ether}(IMarketPublic(address(market)), _spec(_config(1), nftRecipient, 0));
        uint256 id = uint256(uint160(address(offer)));
        assertEq(offer.maker(), address(makerContract));
        assertEq(offer.issuer(), address(makerContract));
        assertEq(offer.recipient(), nftRecipient);
        assertEq(market.totalSupply(id), 0);
        vm.expectRevert(OfferAccount.WrongState.selector);
        makerContract.claim(offer, issuer);

        nft.mint(buyer, 11);
        vm.prank(buyer);
        nft.approve(address(bids), 11);
        vm.prank(buyer);
        offer.fill(abi.encode(uint256(11), 0.94 ether, buyer));
        assertEq(nft.ownerOf(11), nftRecipient);
        assertEq(uint8(offer.state()), uint8(AccountState.Completed));
        assertEq(uint8(offer.phase()), uint8(AccountPhase.Idle));
        assertEq(market.totalSupply(id), 0);
        assertEq(offer.creditOf(buyer), 0.94 ether);
        assertEq(offer.creditOf(royaltyTo), 0.05 ether);
        assertEq(offer.creditOf(incomeAccount), 0.01 ether);
        assertEq(offer.availableCapital(), 0.25 ether);

        vm.expectRevert(OfferAccount.Unauthorized.selector);
        vm.prank(issuer);
        offer.claimReceipt(issuer);
        vm.expectRevert(abi.encodeWithSelector(IERC1155Errors.ERC1155InvalidReceiver.selector, address(makerContract)));
        makerContract.claim(offer, address(makerContract));
        assertEq(market.totalSupply(id), 0);
        assertEq(uint8(offer.state()), uint8(AccountState.Completed));
        assertEq(uint8(offer.phase()), uint8(AccountPhase.Idle));
        assertEq(nft.ownerOf(11), nftRecipient);
        assertEq(address(offer).balance, 1.25 ether);

        makerContract.claim(offer, issuer);
        assertEq(market.ownerOf(id), issuer);
        assertEq(market.totalSupply(id), 1);
        vm.expectRevert(Market.InvalidTransition.selector);
        makerContract.claim(offer, other);
        assertEq(market.ownerOf(id), issuer);
        assertEq(market.totalSupply(id), 1);
        assertEq(offer.maker(), address(makerContract));
        assertEq(offer.recipient(), nftRecipient);

        address recoveryTo = makeAddr("contract maker recovery");
        makerContract.recover(offer, recoveryTo);
        assertEq(recoveryTo.balance, 0.25 ether);
        assertEq(offer.totalCredits(), 1 ether);
        assertEq(offer.creditOf(buyer), 0.94 ether);
        assertEq(offer.creditOf(royaltyTo), 0.05 ether);
        assertEq(offer.creditOf(incomeAccount), 0.01 ether);
    }

    function testSpecificTokenTermsAndMarketCollectionExclusion() public {
        INFTBidOffer.Config memory specific = _config(1);
        specific.anyToken = false;
        specific.tokenId = 12;
        OfferAccount offer = _createOffer(_spec(specific, nftRecipient, 0), 1 ether);
        assertTrue(bids.quoteFill(address(offer), 12).tokenEligible);
        assertFalse(bids.quoteFill(address(offer), 13).tokenEligible);
        nft.mint(buyer, 13);
        vm.expectRevert(NFTBidOffer.IneligibleToken.selector);
        vm.prank(buyer);
        offer.fill(abi.encode(uint256(13), 0.94 ether, buyer));
        assertEq(nft.ownerOf(13), buyer);
        assertEq(offer.totalCredits(), 0);

        INFTBidOffer.Config memory excluded = _config(1);
        excluded.nft = IERC721(address(market));
        OfferSpec memory spec = _spec(excluded, nftRecipient, 0);
        vm.expectRevert(NFTBidOffer.IneligibleToken.selector);
        vm.prank(issuer);
        market.createOffer{value: 1 ether}(spec);
    }

    function testModulesRejectWrongAccountProfileDuringActivation() public {
        uint256 predictedId = uint256(uint160(vm.computeCreateAddress(address(market), vm.getNonce(address(market)))));
        OfferSpec memory wrongOffer =
            OfferSpec({module: address(probe), deadline: 0, recipient: nftRecipient, config: abi.encode(_config())});
        vm.expectRevert(ActionBase.NotAuthorized.selector);
        vm.prank(issuer);
        market.createOffer{value: 1 ether}(wrongOffer);

        CreateSpec memory wrongRight = _spec(_config());
        wrongRight.module = address(bids);
        wrongRight.config = abi.encode(_config(1));
        vm.expectRevert(OfferBase.NotAuthorized.selector);
        vm.prank(issuer);
        market.create{value: 1 ether}(wrongRight, address(0));
        assertEq(market.balanceOf(issuer, predictedId), 0);
        assertEq(bids.candidateCount(bids.scopeFor(nft, true, 0)), 0);
    }

    function testCompletedOfferReceiptCanBeSoldThroughNFTDelivery() public {
        OfferAccount offer = _offer(1, 1.5 ether, nftRecipient, 0);
        nft.mint(buyer, 14);
        vm.prank(buyer);
        offer.fill(abi.encode(uint256(14), 0.94 ether, buyer));
        uint256 receiptId = _id(offer);
        _assertNoReceipt(offer);
        vm.prank(issuer);
        offer.claimReceipt(issuer);

        NFTDeliveryAction delivery = new NFTDeliveryAction(IMarket(address(market)), new StaticFeePolicy(100, feeTo));
        vm.prank(issuer);
        market.setApprovalForAll(address(delivery), true);
        CreateSpec memory spec = CreateSpec({
            module: address(delivery),
            deadline: 0,
            executionAccess: ExecutionAccess.OwnerOnly,
            holderMayCancel: true,
            ethRecoveryMode: EthRecoveryMode.HolderAtClose,
            fixedEthRecoveryBeneficiary: address(0),
            config: abi.encode(NFTDeliveryAction.Config(IERC721(address(market)), receiptId, 100))
        });
        vm.prank(issuer);
        ActionAccount sale = market.createAndList(spec, address(0), AskParams(2 ether, 0, 1.98 ether, ""));
        assertEq(market.ownerOf(receiptId), address(sale));
        assertEq(delivery.accountForToken(IERC721(address(market)), receiptId), address(sale));
        OwnershipQuote memory quote = sale.quoteOwnershipSale(other);
        assertTrue(quote.available);
        assertEq(quote.price, 2 ether);
        assertEq(quote.sellerProceeds, 1.98 ether);
        assertEq(quote.payouts[0].beneficiary, feeTo);
        assertEq(quote.payouts[0].amount, 0.02 ether);
        assertEq(quote.payouts[1].amount, 0);

        vm.prank(other);
        sale.buyAndExecute{value: 2 ether}(BuyLimits(quote.offerHash, 2 ether, 0), 0, abi.encode(other));
        assertEq(market.ownerOf(receiptId), other);
        assertEq(uint8(sale.state()), uint8(AccountState.Completed));
        assertEq(sale.creditOf(issuer), 1.98 ether);
        assertEq(sale.creditOf(feeTo), 0.02 ether);
        assertEq(sale.creditOf(royaltyTo), 0);

        assertEq(offer.maker(), issuer);
        assertEq(offer.recipient(), nftRecipient);
        assertEq(offer.availableCapital(), 0.5 ether);
        assertEq(offer.totalCredits(), 1 ether);
        assertEq(offer.creditOf(buyer), 0.94 ether);
        assertEq(offer.creditOf(feeTo), 0.01 ether);
        assertEq(offer.creditOf(royaltyTo), 0.05 ether);
        uint256 makerBalance = issuer.balance;
        offer.releaseUnallocatedEth();
        assertEq(issuer.balance, makerBalance + 0.5 ether);
        assertEq(offer.totalCredits(), 1 ether);
        assertEq(market.ownerOf(receiptId), other);
    }

    function _config(uint64 maxFills) internal view returns (INFTBidOffer.Config memory) {
        return INFTBidOffer.Config({
            nft: nft,
            anyToken: true,
            tokenId: 0,
            schedule: INFTBidOffer.Schedule(1 ether, 1 ether, 1_000_000, 1_000_000),
            maxFills: maxFills,
            expectedFeeBps: 100
        });
    }

    function _spec(INFTBidOffer.Config memory config, address recipient, uint64 deadline)
        internal
        view
        returns (OfferSpec memory)
    {
        return OfferSpec({module: address(bids), deadline: deadline, recipient: recipient, config: abi.encode(config)});
    }

    function _offer(uint64 maxFills, uint256 funding, address recipient, uint64 deadline)
        internal
        returns (OfferAccount)
    {
        return _createOffer(_spec(_config(maxFills), recipient, deadline), funding);
    }

    function _createOffer(OfferSpec memory spec, uint256 funding) internal returns (OfferAccount) {
        vm.prank(issuer);
        return market.createOffer{value: funding}(spec);
    }

    function _id(OfferAccount offer) internal pure returns (uint256) {
        return uint256(uint160(address(offer)));
    }

    function _assertNoReceipt(OfferAccount offer) internal {
        uint256 id = _id(offer);
        assertEq(market.totalSupply(id), 0);
        assertEq(market.tokenOwner(address(offer)), address(0));
        vm.expectRevert(Market.NotToken.selector);
        market.ownerOf(id);
    }

    function _assertOneEtherQuote(INFTBidOffer.OfferFillQuote memory quote) internal view {
        assertTrue(quote.active);
        assertTrue(quote.started);
        assertTrue(quote.tokenEligible);
        assertEq(quote.deductions.price, 1 ether);
        assertEq(quote.deductions.fee, 0.01 ether);
        assertEq(quote.deductions.royaltyTo, royaltyTo);
        assertEq(quote.deductions.royalty, 0.05 ether);
        assertEq(quote.deductions.proceeds, 0.94 ether);
    }

    function _assertOfferReceiptMetadata(string memory uri, OfferAccount offer) internal view {
        bytes memory data = bytes(uri);
        bytes memory prefix = bytes("data:application/json;base64,");
        assertEq(Bytes.slice(data, 0, prefix.length), prefix);
        string memory json = string(Base64.decode(string(Bytes.slice(data, prefix.length))));
        assertEq(
            vm.parseJsonString(json, ".name"), string.concat("Market Offer Receipt ", address(offer).toHexString())
        );
        assertEq(
            vm.parseJsonString(json, ".description"),
            "A transferable historical receipt of a completed Market offer. Receipt ownership grants no offer authority, allocated credits, or recovery rights."
        );
        assertEq(vm.parseJsonString(json, ".attributes[0].value"), address(market).toHexString());
        assertEq(vm.parseJsonString(json, ".attributes[7].trait_type"), "maker");
        assertEq(vm.parseJsonString(json, ".attributes[7].value"), issuer.toHexString());
        assertEq(vm.parseJsonString(json, ".attributes[8].trait_type"), "recipient");
        assertEq(vm.parseJsonString(json, ".attributes[8].value"), nftRecipient.toHexString());
        assertEq(vm.parseJsonString(json, ".attributes[9].trait_type"), "status");
        assertEq(vm.parseJsonString(json, ".attributes[9].value"), "completed");
    }
}
