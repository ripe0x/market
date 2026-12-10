// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Test} from "forge-std/Test.sol";
import {Vm} from "forge-std/Vm.sol";
import {IERC1155} from "@openzeppelin/contracts/token/ERC1155/IERC1155.sol";
import {IERC721Receiver} from "@openzeppelin/contracts/token/ERC721/IERC721Receiver.sol";
import {Market} from "../../contracts/Market.sol";
import {ISeriesMarket} from "../../contracts/ISeriesMarket.sol";
import {SeriesAccount} from "../../contracts/SeriesAccount.sol";
import {SeriesBase} from "../../contracts/actions/SeriesBase.sol";
import {AccountState, ExecutionAccess} from "../../contracts/MarketTypes.sol";
import {
    SeriesSpec,
    UsageMode,
    SeriesAskParams,
    SeriesOffer,
    SeriesBuyLimits,
    SeriesQuote
} from "../../contracts/SeriesTypes.sol";
import {ReservedMintSeries} from "../../contracts/series/ReservedMintSeries.sol";
import {ReusableLicenseSeries} from "../../contracts/series/ReusableLicenseSeries.sol";
import {MintReservation} from "../../contracts/series/IReservedMintTarget.sol";
import {ReservedMintTarget} from "../../examples/market/ReservedMintTarget.sol";
import {LicensedArtworkTarget} from "../../examples/market/LicensedArtworkTarget.sol";
import {MarketDeploy} from "./helpers/MarketDeploy.sol";

interface ISeriesCreation {
    function createSeries(SeriesSpec calldata spec, address owner) external payable returns (SeriesAccount);
}

contract RejectReservedMint is IERC721Receiver {
    error RejectDelivery();

    function onERC721Received(address, address, uint256, bytes calldata) external pure returns (bytes4) {
        revert RejectDelivery();
    }
}

contract SeriesModulesTest is Test {
    Market private market;
    ISeriesMarket private ledger;
    ReservedMintSeries private mintModule;
    ReusableLicenseSeries private licenseModule;
    ReservedMintTarget private mintTarget;
    LicensedArtworkTarget private artwork;
    address private issuer;
    address private alice;
    address private bob;
    address private charlie;
    uint256 private constant RESERVE = 0.1 ether;
    uint64 private constant DEADLINE = 2_000_000;
    bytes32 private constant ARTWORK = keccak256("LICENSED_ARTWORK");

    function setUp() public {
        vm.warp(1_000_000);
        issuer = makeAddr("series issuer");
        alice = makeAddr("series Alice");
        bob = makeAddr("series Bob");
        charlie = makeAddr("series Charlie");
        vm.deal(address(this), 100 ether);
        vm.deal(issuer, 100 ether);
        vm.deal(alice, 100 ether);
        vm.deal(bob, 100 ether);
        market = MarketDeploy.deploy(address(0));
        ledger = ISeriesMarket(address(market));
        mintModule = new ReservedMintSeries(ledger);
        licenseModule = new ReusableLicenseSeries(ledger);
        mintTarget = new ReservedMintTarget(ledger, issuer, 100, RESERVE);
        artwork = new LicensedArtworkTarget(ledger, issuer);
    }

    function testHundredReservedUnitsPartialTradeUseFailureClaimsAndIndependentReceipts() public {
        SeriesAccount series = _mintSeries(100, true);
        uint256 id = series.tokenId();
        assertEq(ledger.totalSupply(id), 100);
        assertEq(mintTarget.totalReserved(), 100);
        assertEq(series.refundLiability(), 10 ether);
        assertEq(series.availableCapital(), 0);

        _list(series, issuer, 100, 0.2 ether, 1);
        _buy(series, issuer, alice, 10);
        assertEq(series.balanceOf(alice), 10);
        assertEq(series.balanceOf(issuer), 90);
        assertEq(series.creditOf(issuer), 2 ether);
        _list(series, alice, 4, 0.3 ether, 1);
        _buy(series, alice, bob, 4);
        assertEq(series.balanceOf(alice), 6);
        assertEq(series.balanceOf(bob), 4);
        assertEq(series.creditOf(alice), 1.2 ether);

        _list(series, alice, 6, 0.4 ether, 1);
        _list(series, bob, 4, 0.5 ether, 1);
        (,, bytes32 bobOffer) = series.offer(bob);
        (,, bytes32 issuerOffer) = series.offer(issuer);
        vm.recordLogs();
        vm.prank(alice);
        bytes memory result = series.execute(alice, 3, alice, "");
        uint256 receiptId = _receiptId(vm.getRecordedLogs(), address(series));
        uint256[] memory mintedIds = abi.decode(result, (uint256[]));
        assertEq(mintedIds.length, 3);
        for (uint256 i; i < mintedIds.length; ++i) {
            assertEq(mintTarget.ownerOf(mintedIds[i]), alice);
        }
        assertEq(series.balanceOf(alice), 3);
        assertEq(series.outstandingSupply(), 97);
        assertEq(ledger.totalSupply(id), 97);
        assertEq(series.refundLiability(), 9.7 ether);
        assertEq(series.totalCredits(), 3.2 ether);
        assertEq(address(series).balance, 12.9 ether);
        assertEq(address(mintTarget).balance, 0.3 ether);
        assertEq(mintTarget.totalReserved(), 97);
        assertEq(series.completedUses(), 1);
        assertTrue(series.isActive());
        (, bool aliceAvailable,) = series.offer(alice);
        assertFalse(aliceAvailable);
        (,, bytes32 bobOfferAfter) = series.offer(bob);
        (,, bytes32 issuerOfferAfter) = series.offer(issuer);
        assertEq(bobOfferAfter, bobOffer);
        assertEq(issuerOfferAfter, issuerOffer);

        RejectReservedMint rejector = new RejectReservedMint();
        vm.prank(alice);
        vm.expectRevert(RejectReservedMint.RejectDelivery.selector);
        series.execute(alice, 1, address(rejector), "");
        assertEq(series.balanceOf(alice), 3);
        assertEq(series.outstandingSupply(), 97);
        assertEq(series.totalCredits(), 3.2 ether);
        assertEq(address(series).balance, 12.9 ether);
        assertEq(mintTarget.totalMinted(), 3);
        assertEq(mintTarget.totalReserved(), 97);
        assertEq(series.completedUses(), 1);

        assertGt(receiptId, type(uint160).max);
        assertEq(market.recordOf(receiptId), address(series));
        assertEq(ledger.balanceOf(alice, receiptId), 1);
        vm.prank(alice);
        IERC1155(address(market)).safeTransferFrom(alice, charlie, receiptId, 1, "");
        vm.prank(charlie);
        vm.expectRevert(SeriesAccount.InvalidQuantity.selector);
        series.execute(charlie, 1, charlie, "");

        vm.warp(DEADLINE);
        series.finalizeExpiry();
        // Capacity can be released after expiry while every unused unit keeps its refund.
        series.release("");
        assertEq(mintTarget.totalReserved(), 0);
        assertEq(series.refundLiability(), 9.7 ether);
        vm.prank(charlie);
        vm.expectRevert(SeriesAccount.InvalidQuantity.selector);
        series.claim(1);
        vm.prank(alice);
        series.claim(3);
        assertEq(series.creditOf(alice), 1.5 ether);
        series.releaseUnallocatedEth();
        assertEq(series.refundLiability(), 9.4 ether);
        assertEq(series.availableCapital(), 0);
        vm.prank(bob);
        series.claim(4);
        assertEq(series.creditOf(bob), 0.4 ether);
        vm.prank(issuer);
        series.claim(90);
        assertEq(series.creditOf(issuer), 11 ether);
        assertEq(series.outstandingSupply(), 0);
        assertEq(series.refundLiability(), 0);
        assertEq(series.claimedQuantity(), 97);
        assertEq(series.consumedQuantity(), 3);
        assertEq(series.totalCredits(), 12.9 ether);
        assertEq(series.availableCapital(), 0);
        assertEq(ledger.balanceOf(charlie, receiptId), 1);
        assertEq(ledger.totalSupply(receiptId), 1);
        uint256 before = alice.balance;
        vm.prank(alice);
        series.withdrawCredit(alice);
        assertEq(alice.balance, before + 1.5 ether);
        assertEq(series.creditOf(issuer), 11 ether);
        assertEq(series.creditOf(bob), 0.4 ether);
    }

    function testPartialFillRevisionsMinimumFillAndIndependentHolderOrders() public {
        SeriesAccount series = _mintSeries(100, true);
        _list(series, issuer, 10, 0.2 ether, 4);
        SeriesQuote memory original = series.quoteUnits(issuer, 4, alice);
        assertTrue(original.available);
        assertFalse(series.quoteUnits(issuer, 3, alice).available);
        vm.prank(alice);
        series.buyUnits{value: original.totalPrice}(
            issuer, 4, SeriesBuyLimits(original.offerHash, original.totalPrice, 0)
        );
        (SeriesOffer memory remaining, bool available, bytes32 revised) = series.offer(issuer);
        assertTrue(available);
        assertEq(remaining.quantity, 6);
        assertTrue(revised != original.offerHash);
        vm.prank(bob);
        vm.expectRevert(SeriesAccount.OfferChanged.selector);
        series.buyUnits{value: original.totalPrice}(
            issuer, 4, SeriesBuyLimits(original.offerHash, original.totalPrice, 0)
        );
        _list(series, alice, 4, 0.3 ether, 1);
        (,, bytes32 aliceOffer) = series.offer(alice);
        _buy(series, issuer, bob, 4);
        assertTrue(series.quoteUnits(issuer, 2, bob).available);
        _buy(series, issuer, bob, 2);
        (,, bytes32 aliceOfferAfter) = series.offer(alice);
        assertEq(aliceOfferAfter, aliceOffer);
        assertEq(series.balanceOf(alice), 4);
        assertEq(series.balanceOf(bob), 6);
    }

    function testAtomicPurchaseAndConsumptionKeepsSalePriceOutsideBacking() public {
        SeriesAccount series = _mintSeries(100, true);
        _list(series, issuer, 100, 0.2 ether, 1);
        SeriesQuote memory q = series.quoteUnits(issuer, 3, alice);
        vm.prank(alice);
        series.buyUnitsAndExecute{value: 0.7 ether}(
            issuer, 3, SeriesBuyLimits(q.offerHash, q.totalPrice, 0), 0, alice, ""
        );
        assertEq(series.balanceOf(alice), 0);
        assertEq(series.balanceOf(issuer), 97);
        assertEq(series.creditOf(issuer), 0.6 ether);
        assertEq(series.creditOf(alice), 0.1 ether);
        assertEq(series.refundLiability(), 9.7 ether);
        assertEq(series.totalCredits(), 0.7 ether);
        assertEq(address(series).balance, 10.4 ether);
        assertEq(mintTarget.balanceOf(alice), 3);
    }

    function testCouponHolderChoosesBeneficiaryAndKeepsConsumptionReceipt() public {
        SeriesAccount series = _mintSeries(100, true);
        _list(series, issuer, 100, 0.2 ether, 1);
        _buy(series, issuer, alice, 1);
        vm.recordLogs();
        vm.prank(alice);
        series.execute(alice, 1, bob, "");
        uint256 receiptId = _receiptId(vm.getRecordedLogs(), address(series));
        assertEq(mintTarget.ownerOf(1), bob);
        assertEq(ledger.balanceOf(alice, receiptId), 1);
        assertEq(ledger.balanceOf(bob, receiptId), 0);
        assertEq(series.balanceOf(alice), 0);
        assertEq(series.balanceOf(bob), 0);
        assertEq(series.creditOf(issuer), 0.2 ether);
    }

    function testAtomicConsumptionFailureRestoresSellerAskAndAllNativeFunding() public {
        SeriesAccount series = _mintSeries(100, true);
        _list(series, issuer, 100, 0.2 ether, 1);
        SeriesQuote memory q = series.quoteUnits(issuer, 3, alice);
        RejectReservedMint rejector = new RejectReservedMint();
        uint256 before = alice.balance;
        vm.prank(alice);
        vm.expectRevert(RejectReservedMint.RejectDelivery.selector);
        series.buyUnitsAndExecute{value: q.totalPrice}(
            issuer, 3, SeriesBuyLimits(q.offerHash, q.totalPrice, 0), 0, address(rejector), ""
        );
        assertEq(alice.balance, before);
        assertEq(series.balanceOf(issuer), 100);
        assertEq(series.balanceOf(alice), 0);
        assertEq(series.totalCredits(), 0);
        assertEq(series.outstandingSupply(), 100);
        assertEq(mintTarget.totalMinted(), 0);
        assertEq(mintTarget.totalReserved(), 100);
        (,, bytes32 afterOffer) = series.offer(issuer);
        assertEq(afterOffer, q.offerHash);
    }

    function testCancelledUnitsReceiveOnlyTheirReserveAndCannotReissueAuthority() public {
        SeriesAccount series = _mintSeries(100, true);
        _list(series, issuer, 100, 0.4 ether, 1);
        _buy(series, issuer, alice, 10);
        vm.prank(alice);
        series.cancel(4);
        assertEq(series.balanceOf(alice), 6);
        assertEq(series.creditOf(alice), 0.4 ether);
        assertEq(series.creditOf(issuer), 4 ether);
        assertEq(series.outstandingSupply(), 96);
        assertEq(series.initialSupply(), 100);
        // Mint capacity remains reserved until terminal cleanup, never transferable to the issuer early.
        assertEq(mintTarget.totalReserved(), 100);
        vm.prank(issuer);
        vm.expectRevert(SeriesAccount.WrongState.selector);
        series.releaseUnallocatedEth();
        vm.prank(alice);
        vm.expectRevert(SeriesAccount.InvalidQuantity.selector);
        series.cancel(7);
    }

    function testExpiryClaimsDoNotDependOnModuleCodeAvailability() public {
        SeriesAccount series = _mintSeries(100, false);
        _list(series, issuer, 100, 0.2 ether, 1);
        _buy(series, issuer, alice, 2);
        vm.etch(address(mintModule), hex"00");
        vm.warp(DEADLINE);
        vm.prank(alice);
        series.claim(2);
        assertEq(series.creditOf(alice), 2 * RESERVE);
        assertEq(series.creditOf(issuer), 0.4 ether);
        assertEq(series.refundLiability(), 98 * RESERVE);
    }

    function testTargetCannotOverbookCapacityOrAcceptAnUnfundedSeries() public {
        SeriesSpec memory spec = _mintSpec(100, true);
        vm.prank(issuer);
        vm.expectRevert(SeriesAccount.InsufficientCapital.selector);
        ISeriesCreation(address(market)).createSeries{value: 10 ether - 1}(spec, issuer);
        assertEq(mintTarget.totalReserved(), 0);
        _mintSeries(100, true);
        vm.prank(issuer);
        vm.expectRevert(ReservedMintTarget.CapacityUnavailable.selector);
        ISeriesCreation(address(market)).createSeries{value: RESERVE}(_mintSpec(1, true), issuer);
        assertEq(mintTarget.totalReserved(), 100);
    }

    function testPermissionlessModuleCreationDoesNotGrantSomeoneElsesTargetAuthority() public {
        SeriesSpec memory spec = _mintSpec(1, true);
        vm.prank(alice);
        vm.expectRevert(ReservedMintTarget.InvalidReservation.selector);
        ISeriesCreation(address(market)).createSeries{value: RESERVE}(spec, alice);
        assertEq(mintTarget.totalReserved(), 0);
    }

    function testRepeatedLicenseUseAndTransferMoveAccessWithoutBurningSupply() public {
        SeriesAccount series = _licenseSeries(5);
        uint256 tokenId = series.tokenId();
        assertEq(artwork.licenseSeries(ARTWORK), address(series));
        vm.prank(issuer);
        IERC1155(address(market)).safeTransferFrom(issuer, alice, tokenId, 2, "");
        vm.prank(alice);
        series.execute(alice, 1, bob, abi.encode(bytes32("first")));
        vm.prank(alice);
        series.execute(alice, 1, alice, abi.encode(bytes32("second")));
        assertEq(artwork.currentValue(ARTWORK), bytes32("second"));
        assertEq(artwork.updateCount(ARTWORK), 2);
        assertEq(series.balanceOf(alice), 2);
        assertEq(series.outstandingSupply(), 5);
        assertEq(series.completedUses(), 0);
        assertEq(series.consumedQuantity(), 0);
        vm.prank(alice);
        IERC1155(address(market)).safeTransferFrom(alice, bob, tokenId, 2, "");
        vm.prank(alice);
        vm.expectRevert(SeriesAccount.InvalidQuantity.selector);
        series.execute(alice, 1, alice, abi.encode(bytes32("old holder")));
        vm.prank(bob);
        series.execute(bob, 1, charlie, abi.encode(bytes32("new holder")));
        assertEq(artwork.currentValue(ARTWORK), bytes32("new holder"));
        assertEq(artwork.lastHolder(ARTWORK), bob);
        assertEq(artwork.lastBeneficiary(ARTWORK), charlie);
        assertEq(series.outstandingSupply(), 5);
    }

    function testLicenseTargetHasNoArtistOverrideOrReplacementSeries() public {
        _licenseSeries(5);
        vm.prank(issuer);
        vm.expectRevert(LicensedArtworkTarget.NotAuthorized.selector);
        artwork.updateArtwork(ARTWORK, bytes32("override"), issuer, issuer);
        vm.prank(issuer);
        vm.expectRevert(LicensedArtworkTarget.AlreadyBound.selector);
        ISeriesCreation(address(market)).createSeries(_licenseSpec(5), issuer);
    }

    function testTransferOperatorCannotConsumeAnotherHoldersUnitsDirectly() public {
        SeriesAccount series = _mintSeries(100, true);
        vm.prank(issuer);
        IERC1155(address(market)).setApprovalForAll(alice, true);
        vm.prank(alice);
        vm.expectRevert(SeriesAccount.Unauthorized.selector);
        series.execute(issuer, 1, alice, "");
        assertEq(series.balanceOf(issuer), 100);
        assertEq(mintTarget.totalMinted(), 0);
    }

    function _mintSeries(uint256 supply, bool cancellable) private returns (SeriesAccount series) {
        SeriesSpec memory spec = _mintSpec(supply, cancellable);
        vm.prank(issuer);
        return ISeriesCreation(address(market)).createSeries{value: supply * RESERVE}(spec, issuer);
    }

    function _mintSpec(uint256 supply, bool cancellable) private view returns (SeriesSpec memory) {
        return SeriesSpec({
            module: address(mintModule),
            deadline: DEADLINE,
            executionAccess: ExecutionAccess.OwnerOnly,
            usageMode: UsageMode.Consumable,
            holderMayCancel: cancellable,
            supply: supply,
            refundPerUnit: RESERVE,
            residualBeneficiary: issuer,
            config: abi.encode(ReservedMintSeries.Config(address(mintTarget)))
        });
    }

    function _licenseSeries(uint256 supply) private returns (SeriesAccount series) {
        SeriesSpec memory spec = _licenseSpec(supply);
        vm.prank(issuer);
        return ISeriesCreation(address(market)).createSeries(spec, issuer);
    }

    function _licenseSpec(uint256 supply) private view returns (SeriesSpec memory) {
        return SeriesSpec({
            module: address(licenseModule),
            deadline: 0,
            executionAccess: ExecutionAccess.OwnerOnly,
            usageMode: UsageMode.Reusable,
            holderMayCancel: false,
            supply: supply,
            refundPerUnit: 0,
            residualBeneficiary: issuer,
            config: abi.encode(ReusableLicenseSeries.Config(address(artwork), ARTWORK))
        });
    }

    function _list(SeriesAccount series, address seller, uint256 quantity, uint256 unitPrice, uint256 minFill) private {
        vm.prank(seller);
        series.setAsk(SeriesAskParams(quantity, unitPrice, unitPrice, minFill, 0, ""));
    }

    function _buy(SeriesAccount series, address seller, address buyer, uint256 quantity) private {
        SeriesQuote memory q = series.quoteUnits(seller, quantity, buyer);
        assertTrue(q.available);
        vm.prank(buyer);
        series.buyUnits{value: q.totalPrice}(seller, quantity, SeriesBuyLimits(q.offerHash, q.totalPrice, 0));
    }

    function _receiptId(Vm.Log[] memory logs, address series) private pure returns (uint256 id) {
        bytes32 eventHash = keccak256("Executed(address,address,address,uint256,uint256)");
        for (uint256 i; i < logs.length; ++i) {
            if (logs[i].emitter == series && logs[i].topics.length == 4 && logs[i].topics[0] == eventHash) {
                (, id) = abi.decode(logs[i].data, (uint256, uint256));
                return id;
            }
        }
        revert("missing series receipt");
    }
}
