// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {
    CoreV2Base,
    CoreProbeV2,
    ConditionalCollateralV2,
    PaymentObserverV2,
    RefusingPayeeV2,
    RefundObserverV2,
    TransferObserverV2,
    AssetReceiptTargetV2,
    PassiveERC721V2,
    PassiveERC1155V2
} from "./helpers/CoreFixtures.sol";
import {ActionAccountV2} from "../../src/v2/ActionAccountV2.sol";
import {MarketV2} from "../../src/v2/MarketV2.sol";
import {IMarketV2} from "../../src/v2/IMarketV2.sol";
import {PayoutRelay} from "../../src/v2/PayoutRelay.sol";
import {IERC165} from "@openzeppelin/contracts/utils/introspection/IERC165.sol";
import {IERC1155Receiver} from "@openzeppelin/contracts/token/ERC1155/IERC1155Receiver.sol";
import {
    CreateSpec,
    AskParams,
    BuyLimits,
    OwnershipQuote,
    AccountState,
    AccountPhase,
    ExecutionAccess,
    EthRecoveryMode
} from "../../src/v2/MarketTypes.sol";

contract CoreV2Test is CoreV2Base {
    bytes32 private constant COLLATERAL_CONDITION = keccak256("exercise condition satisfied");

    function testCommitmentsAndContextRemainReadable() public {
        CoreProbeV2.Config memory c = _config();
        CreateSpec memory s = _spec(c);
        s.deadline = 1_000_100;
        ActionAccountV2 a = _create(s, 1 ether);
        bytes32 commitment = a.commitmentHash();
        assertEq(a.issuer(), issuer);
        assertEq(a.module(), address(probe));
        assertEq(a.moduleCodehash(), address(probe).codehash);
        assertEq(a.config(), abi.encode(c));
        assertEq(a.deadline(), 1_000_100);
        assertEq(uint256(a.executionAccess()), uint256(ExecutionAccess.OwnerOnly));
        assertTrue(a.holderMayCancel());
        assertEq(a.controller(), issuer);
        assertEq(a.tokenOwner(), issuer);
        assertEq(uint256(a.phase()), uint256(AccountPhase.Idle));
        assertEq(a.actor(), address(0));
        assertEq(a.suppliedValue(), 0);
        assertEq(a.inputHash(), bytes32(0));
        vm.prank(issuer);
        a.cancel();
        assertEq(a.commitmentHash(), commitment);
        assertEq(a.controller(), address(0));
        assertEq(a.tokenOwner(), address(0));
        assertEq(a.closingHolder(), issuer);
        assertEq(a.resolvedEthRecoveryBeneficiary(), issuer);
        assertEq(a.availableCapital(), 1 ether);
    }

    function testPlainBuyDoesNotTreatPurchaseAsBacking() public {
        CoreProbeV2.Config memory c = _config();
        c.expectedQuoteCapital = 1 ether;
        ActionAccountV2 a = _create(_spec(c), 1 ether);
        BuyLimits memory limits = _list(a, 0.1 ether);
        vm.prank(buyer);
        a.buy{value: 0.13 ether}(limits);
        assertEq(a.controller(), buyer);
        assertEq(a.availableCapital(), 1 ether);
        assertEq(a.creditOf(issuer), 0.1 ether);
        assertEq(a.creditOf(buyer), 0.03 ether);
        assertEq(a.totalCredits(), 0.13 ether);
        assertEq(address(a).balance, 1.13 ether);
        assertEq(a.reservedBudget(), 0);
        assertEq(uint256(a.phase()), uint256(AccountPhase.Idle));
    }

    function testCombinedNumericBudgetAndOriginalActor() public {
        PaymentObserverV2 target = new PaymentObserverV2();
        CoreProbeV2.Config memory c = _config();
        c.target = address(target);
        c.expectedQuoteCapital = 1 ether;
        ActionAccountV2 a = _create(_spec(c), 1.2 ether);
        _credit(a, beneficiary, 0.2 ether);
        BuyLimits memory limits = _list(a, 0.1 ether);
        vm.prank(buyer);
        bytes memory result = a.buyAndExecute{value: 0.15 ether}(
            limits, 0.02 ether, _input(CoreProbeV2.Operation.Pay, address(0), 0.02 ether, false)
        );
        (address actor, uint256 value) = abi.decode(result, (address, uint256));
        assertEq(actor, buyer);
        assertEq(value, 0.02 ether);
        assertEq(probe.lastActor(address(a)), buyer);
        assertEq(probe.lastValue(address(a)), 0.02 ether);
        assertEq(probe.lastCapital(address(a)), 1.02 ether);
        assertTrue(probe.activeDuringExecution(address(a)));
        assertEq(uint256(probe.observedPhase(address(a))), uint256(AccountPhase.Executing));
        assertEq(target.lastCaller(), address(a));
        assertEq(target.lastValue(), 0.02 ether);
        assertEq(a.availableCapital(), 1 ether);
        assertEq(a.totalCredits(), 0.33 ether);
        assertEq(a.creditOf(beneficiary), 0.2 ether);
        assertEq(a.creditOf(issuer), 0.1 ether);
        assertEq(a.creditOf(buyer), 0.03 ether);
        assertEq(address(a).balance, 1.33 ether);
        assertEq(a.reservedBudget(), 0);
    }

    function testCombinedFailureRestoresOfferOwnershipAndLedger() public {
        ActionAccountV2 a = _create(1 ether);
        _credit(a, beneficiary, 0.2 ether);
        BuyLimits memory limits = _list(a, 0.1 ether);
        uint256 epoch = a.ownershipEpoch();
        uint256 revision = a.offerRevision();
        uint256 calls = probe.executions(address(a));
        vm.prank(buyer);
        vm.expectRevert(CoreProbeV2.ProbeRejected.selector);
        a.buyAndExecute{value: 0.15 ether}(
            limits, 0.02 ether, _input(CoreProbeV2.Operation.Reject, address(0), 0, true)
        );
        assertEq(a.controller(), issuer);
        assertEq(a.ownershipEpoch(), epoch);
        assertEq(a.offerRevision(), revision);
        assertEq(probe.executions(address(a)), calls);
        assertEq(address(a).balance, 1 ether);
        assertEq(a.totalCredits(), 0.2 ether);
        assertEq(a.creditOf(issuer), 0);
        assertEq(a.creditOf(buyer), 0);
        (, bool available, bytes32 hash) = a.offer();
        assertTrue(available);
        assertEq(hash, limits.expectedOffer);
    }

    function testPurchaseCreditsCannotBeSpentByCombinedExecution() public {
        PaymentObserverV2 target = new PaymentObserverV2();
        CoreProbeV2.Config memory c = _config();
        c.target = address(target);
        ActionAccountV2 a = _create(_spec(c), 0);
        BuyLimits memory limits = _list(a, 1 ether);
        vm.prank(buyer);
        vm.expectRevert(ActionAccountV2.InsufficientCapital.selector);
        a.buyAndExecute{value: 1.1 ether}(
            limits, 0.1 ether, _input(CoreProbeV2.Operation.Pay, address(0), 0.11 ether, false)
        );
        assertEq(a.controller(), issuer);
        assertEq(address(a).balance, 0);
        assertEq(target.calls(), 0);
    }

    function testOverlappingPolicyCreditsAccumulate() public {
        CoreProbeV2.Config memory c = _config();
        c.payoutBeneficiary = issuer;
        c.payoutAmount = 0.01 ether;
        c.payoutCount = 2;
        ActionAccountV2 a = _create(_spec(c), 0.2 ether);
        _credit(a, issuer, 0.2 ether);
        BuyLimits memory limits = _list(a, 0.1 ether);
        vm.prank(buyer);
        a.buy{value: 0.13 ether}(limits);
        assertEq(a.creditOf(issuer), 0.3 ether);
        assertEq(a.creditOf(buyer), 0.03 ether);
        assertEq(a.totalCredits(), 0.33 ether);
        assertEq(a.availableCapital(), 0);
    }

    function testSellerFloorUsesBaseProceedsBeforeOverlappingPayout() public {
        CoreProbeV2.Config memory c = _config();
        c.payoutBeneficiary = issuer;
        c.payoutAmount = 0.02 ether;
        c.payoutCount = 1;
        ActionAccountV2 a = _create(_spec(c), 0);
        vm.prank(issuer);
        a.setAsk(AskParams(0.1 ether, 0, 0.09 ether, ""));
        (,, bytes32 hash) = a.offer();
        vm.prank(buyer);
        vm.expectRevert(ActionAccountV2.BelowMinimumProceeds.selector);
        a.buy{value: 0.1 ether}(BuyLimits(hash, 0.1 ether, 0));
        assertEq(a.totalCredits(), 0);
    }

    function testBuyerDeadlineBoundsDelayedAcquisition() public {
        ActionAccountV2 a = _create(0);
        BuyLimits memory limits = _list(a, 1 ether);
        limits.validUntil = 1_000_010;
        vm.warp(1_000_011);
        vm.prank(buyer);
        vm.expectRevert(ActionAccountV2.BuyerDeadlinePassed.selector);
        a.buy{value: 1 ether}(limits);
        assertEq(a.controller(), issuer);
    }

    function testTransferAwayAndBackCannotReviveOffer() public {
        ActionAccountV2 a = _create(0);
        BuyLimits memory limits = _list(a, 1 ether);
        vm.prank(issuer);
        market.transferFrom(issuer, other, uint256(uint160(address(a))));
        vm.prank(other);
        market.transferFrom(other, issuer, uint256(uint160(address(a))));
        (, bool available,) = a.offer();
        assertFalse(available);
        vm.prank(buyer);
        vm.expectRevert();
        a.buy{value: 1 ether}(limits);
    }

    function testSelfTransferInvalidatesOffer() public {
        ActionAccountV2 a = _create(0);
        _list(a, 1 ether);
        uint256 epoch = a.ownershipEpoch();
        vm.prank(issuer);
        market.transferFrom(issuer, issuer, uint256(uint160(address(a))));
        (, bool available,) = a.offer();
        assertFalse(available);
        assertGt(a.ownershipEpoch(), epoch);
    }

    function testSafeTransferCallbackSeesNewHolderAndInvalidatedOffer() public {
        ActionAccountV2 a = _create(0);
        _list(a, 1 ether);
        TransferObserverV2 receiver = new TransferObserverV2();
        vm.prank(issuer);
        market.safeTransferFrom(issuer, address(receiver), uint256(uint160(address(a))));
        assertTrue(receiver.sawNewOwner());
        assertTrue(receiver.sawClearedOffer());
    }

    function testPartialExecutionInvalidatesOffer() public {
        ActionAccountV2 a = _create(0);
        _list(a, 1 ether);
        vm.prank(issuer);
        a.execute(_observe(false));
        (, bool available,) = a.offer();
        assertFalse(available);
        assertTrue(a.isActive());
    }

    function testDonationAndCreditWithdrawalPreserveOffer() public {
        ActionAccountV2 a = _create(1 ether);
        _credit(a, beneficiary, 0.2 ether);
        BuyLimits memory limits = _list(a, 0.1 ether);
        (bool donated,) = address(a).call{value: 0.3 ether}("");
        assertTrue(donated);
        a.releaseCredit(beneficiary);
        (, bool available, bytes32 hash) = a.offer();
        assertTrue(available);
        assertEq(hash, limits.expectedOffer);
        assertEq(a.availableCapital(), 1.1 ether);
    }

    function testFixedBeneficiaryCollateralSurvivesPurchaseAndSurrender() public {
        CreateSpec memory s = _spec(_config());
        s.ethRecoveryMode = EthRecoveryMode.FixedBeneficiary;
        s.fixedEthRecoveryBeneficiary = issuer;
        ActionAccountV2 a = _create(s, 1 ether);
        BuyLimits memory limits = _list(a, 0.1 ether);
        vm.prank(buyer);
        a.buy{value: 0.1 ether}(limits);
        vm.prank(buyer);
        a.cancel();
        assertEq(a.closingHolder(), buyer);
        assertEq(a.resolvedEthRecoveryBeneficiary(), issuer);
        vm.prank(buyer);
        vm.expectRevert(ActionAccountV2.Unauthorized.selector);
        a.withdrawUnallocatedEth(buyer, 1 ether);
        uint256 before = issuer.balance;
        a.releaseUnallocatedEth();
        assertEq(issuer.balance, before + 1 ether);
        assertEq(a.creditOf(issuer), 0.1 ether);
        assertEq(address(a).balance, 0.1 ether);
    }

    function testConditionalCollateralFollowsAcquisitionAndTransfer() public {
        ActionAccountV2 a = _collateral();
        BuyLimits memory limits = _list(a, 0.1 ether);
        vm.prank(buyer);
        a.buy{value: 0.1 ether}(limits);
        vm.prank(buyer);
        market.transferFrom(buyer, other, uint256(uint160(address(a))));
        vm.prank(buyer);
        vm.expectRevert(ActionAccountV2.Unauthorized.selector);
        a.execute(abi.encode(COLLATERAL_CONDITION));
        vm.prank(other);
        a.execute(abi.encode(COLLATERAL_CONDITION));
        assertEq(uint256(a.state()), uint256(AccountState.Completed));
        assertEq(a.tokenOwner(), other);
        assertEq(a.closingHolder(), other);
        assertEq(a.resolvedEthRecoveryBeneficiary(), issuer);
        assertEq(a.creditOf(issuer), 0.1 ether);
        assertEq(a.creditOf(other), 1 ether);
        assertEq(a.availableCapital(), 0.5 ether);
        uint256 before = issuer.balance;
        a.releaseUnallocatedEth();
        assertEq(issuer.balance, before + 0.5 ether);
        assertEq(a.totalCredits(), 1.1 ether);
        a.releaseCredit(issuer);
        a.releaseCredit(other);
        assertEq(address(a).balance, 0);
        assertEq(a.totalCredits(), 0);
    }

    function testConditionalExerciseFailureRollsBackPurchaseAndRefundCredits() public {
        ActionAccountV2 a = _collateral();
        BuyLimits memory limits = _list(a, 0.1 ether);
        vm.prank(buyer);
        vm.expectRevert(ConditionalCollateralV2.BadCondition.selector);
        a.buyAndExecute{value: 0.13 ether}(limits, 0, abi.encode(bytes32("unmet condition")));
        assertEq(a.controller(), issuer);
        assertEq(a.totalCredits(), 0);
        assertEq(a.availableCapital(), 1.5 ether);
        (, bool available, bytes32 hash) = a.offer();
        assertTrue(available);
        assertEq(hash, limits.expectedOffer);
        vm.prank(buyer);
        a.buyAndExecute{value: 0.13 ether}(limits, 0, abi.encode(COLLATERAL_CONDITION));
        assertEq(a.creditOf(issuer), 0.1 ether);
        assertEq(a.creditOf(buyer), 1.03 ether);
        assertEq(a.totalCredits(), 1.13 ether);
        assertEq(a.availableCapital(), 0.5 ether);
        assertEq(uint256(a.state()), uint256(AccountState.Completed));
    }

    function testConditionalSurrenderKeepsCollateralAndPurchaseCreditsSeparate() public {
        ActionAccountV2 a = _collateral();
        BuyLimits memory limits = _list(a, 0.1 ether);
        vm.prank(buyer);
        a.buy{value: 0.13 ether}(limits);
        vm.prank(buyer);
        a.cancel();
        assertEq(a.closingHolder(), buyer);
        assertEq(a.resolvedEthRecoveryBeneficiary(), issuer);
        assertEq(a.creditOf(issuer), 0.1 ether);
        assertEq(a.creditOf(buyer), 0.03 ether);
        assertEq(a.availableCapital(), 1.5 ether);
        vm.prank(buyer);
        vm.expectRevert(ActionAccountV2.Unauthorized.selector);
        a.withdrawUnallocatedEth(buyer, 1.5 ether);
        a.releaseUnallocatedEth();
        assertEq(address(a).balance, 0.13 ether);
        a.releaseCredit(buyer);
        a.releaseCredit(issuer);
        assertEq(address(a).balance, 0);
    }

    function testConditionalExpiryKeepsCollateralAndPurchaseCreditsSeparate() public {
        ActionAccountV2 a = _collateral();
        BuyLimits memory limits = _list(a, 0.1 ether);
        vm.prank(buyer);
        a.buy{value: 0.1 ether}(limits);
        vm.warp(1_000_100);
        vm.prank(buyer);
        vm.expectRevert(ActionAccountV2.DeadlinePassed.selector);
        a.execute(abi.encode(COLLATERAL_CONDITION));
        a.finalizeExpiry();
        assertEq(a.controller(), address(0));
        assertEq(a.tokenOwner(), address(0));
        assertEq(a.closingHolder(), buyer);
        assertEq(a.resolvedEthRecoveryBeneficiary(), issuer);
        assertEq(a.creditOf(issuer), 0.1 ether);
        assertEq(a.availableCapital(), 1.5 ether);
        a.releaseCredit(issuer);
        assertEq(a.availableCapital(), 1.5 ether);
        a.releaseUnallocatedEth();
        assertEq(address(a).balance, 0);
    }

    function testReceiptTransferDoesNotChangeRecoveryOrCredits() public {
        CreateSpec memory s = _spec(_config());
        s.ethRecoveryMode = EthRecoveryMode.FixedBeneficiary;
        s.fixedEthRecoveryBeneficiary = beneficiary;
        ActionAccountV2 a = _create(s, 1 ether);
        BuyLimits memory limits = _list(a, 0.1 ether);
        vm.prank(buyer);
        a.buyAndExecute{value: 0.1 ether}(limits, 0, _observe(true));
        vm.prank(buyer);
        market.transferFrom(buyer, other, uint256(uint160(address(a))));
        assertEq(a.tokenOwner(), other);
        assertEq(a.controller(), address(0));
        assertEq(a.closingHolder(), buyer);
        assertEq(a.resolvedEthRecoveryBeneficiary(), beneficiary);
        assertEq(a.creditOf(issuer), 0.1 ether);
        vm.prank(other);
        vm.expectRevert(ActionAccountV2.Unauthorized.selector);
        a.withdrawUnallocatedEth(other, 1 ether);
        vm.prank(beneficiary);
        a.withdrawUnallocatedEth(beneficiary, 1 ether);
        assertEq(address(a).balance, 0.1 ether);
    }

    function testExpiryDisablesControlBeforeFinalization() public {
        CreateSpec memory s = _spec(_config());
        s.deadline = 1_000_100;
        ActionAccountV2 a = _create(s, 1 ether);
        BuyLimits memory limits = _list(a, 0.1 ether);
        vm.warp(1_000_100);
        assertFalse(a.isActive());
        assertEq(a.controller(), address(0));
        assertEq(a.tokenOwner(), issuer);
        vm.prank(issuer);
        vm.expectRevert();
        a.execute(_observe(false));
        vm.prank(buyer);
        vm.expectRevert();
        a.buy{value: 0.1 ether}(limits);
        vm.prank(issuer);
        vm.expectRevert();
        market.transferFrom(issuer, other, uint256(uint160(address(a))));
        a.finalizeExpiry();
        assertEq(uint256(a.state()), uint256(AccountState.Expired));
        assertEq(a.tokenOwner(), address(0));
        assertEq(a.closingHolder(), issuer);
        assertEq(a.availableCapital(), 1 ether);
    }

    function testNoncancelableActionStillAllowsAskCancellation() public {
        CreateSpec memory s = _spec(_config());
        s.holderMayCancel = false;
        s.deadline = 1_000_100;
        ActionAccountV2 a = _create(s, 0);
        _list(a, 1 ether);
        vm.prank(issuer);
        a.cancelAsk();
        vm.prank(issuer);
        vm.expectRevert(ActionAccountV2.CancellationDisabled.selector);
        a.cancel();
        vm.warp(1_000_100);
        a.finalizeExpiry();
        assertEq(uint256(a.state()), uint256(AccountState.Expired));
    }

    function testCreditWithdrawalUsesRelayAndFailurePreservesLiability() public {
        RefusingPayeeV2 refusing = new RefusingPayeeV2();
        PaymentObserverV2 observer = new PaymentObserverV2();
        ActionAccountV2 a = _create(1 ether);
        _credit(a, address(refusing), 0.3 ether);
        vm.expectRevert(PayoutRelay.PaymentFailed.selector);
        a.releaseCredit(address(refusing));
        assertEq(a.creditOf(address(refusing)), 0.3 ether);
        assertEq(a.totalCredits(), 0.3 ether);
        refusing.withdraw(a, address(observer));
        assertEq(observer.lastCaller(), address(market.payoutRelay()));
        assertEq(observer.lastValue(), 0.3 ether);
        assertEq(a.totalCredits(), 0);
        assertEq(a.availableCapital(), 0.7 ether);
    }

    function testRelayDoesNotForwardUnrelatedBalance() public {
        PaymentObserverV2 observer = new PaymentObserverV2();
        PayoutRelay relay = market.payoutRelay();
        vm.deal(address(relay), 2 ether);
        relay.pay{value: 0.1 ether}(address(observer));
        assertEq(address(observer).balance, 0.1 ether);
        assertEq(address(relay).balance, 2 ether);
    }

    function testPassiveRefundWorksDuringExecution() public {
        RefundObserverV2 target = new RefundObserverV2();
        CoreProbeV2.Config memory c = _config();
        c.target = address(target);
        ActionAccountV2 a = _create(_spec(c), 1 ether);
        vm.prank(issuer);
        a.execute(_input(CoreProbeV2.Operation.Refund, address(0), 0.4 ether, false));
        assertEq(uint256(target.observedPhase()), uint256(AccountPhase.Executing));
        assertEq(target.observedCaller(), address(a));
        assertEq(a.availableCapital(), 0.8 ether);
        assertEq(address(target).balance, 0.2 ether);
    }

    function testActivationMayMakeAuthenticatedSetupPayment() public {
        PaymentObserverV2 target = new PaymentObserverV2();
        CoreProbeV2.Config memory c = _config();
        c.target = address(target);
        c.setupValue = 0.2 ether;
        ActionAccountV2 a = _create(_spec(c), 1 ether);
        assertEq(target.lastCaller(), address(a));
        assertEq(a.availableCapital(), 0.8 ether);
        assertEq(a.controller(), issuer);
    }

    function testPassiveAssetReceiversWorkInsideActiveExecution() public {
        AssetReceiptTargetV2 target = new AssetReceiptTargetV2();
        CoreProbeV2.Config memory c = _config();
        c.target = address(target);
        ActionAccountV2 a = _create(_spec(c), 0);
        vm.prank(issuer);
        a.execute(_input(CoreProbeV2.Operation.ReceiveAssets, address(0), 0, false));
        assertEq(uint256(target.observedPhase()), uint256(AccountPhase.Executing));
        assertEq(target.nft().ownerOf(1), address(a));
        assertEq(target.multi().balanceOf(address(a), 7), 7);
        assertEq(target.multi().balanceOf(address(a), 8), 5);
        assertEq(a.controller(), issuer);
        assertEq(uint256(a.phase()), uint256(AccountPhase.Idle));
        assertTrue(a.supportsInterface(type(IERC165).interfaceId));
        assertTrue(a.supportsInterface(type(IERC1155Receiver).interfaceId));
        assertFalse(a.supportsInterface(0xffffffff));
    }

    function testPassiveAssetReceiversDoNotReopenClosedAccount() public {
        ActionAccountV2 a = _create(1 ether);
        _credit(a, beneficiary, 0.2 ether);
        vm.prank(issuer);
        a.cancel();
        PassiveERC721V2 nft = new PassiveERC721V2();
        PassiveERC1155V2 multi = new PassiveERC1155V2();
        nft.mint(address(a), 1);
        multi.mint(address(a), 7, 3);
        uint256[] memory ids = new uint256[](2);
        uint256[] memory amounts = new uint256[](2);
        ids[0] = 7;
        ids[1] = 8;
        amounts[0] = 4;
        amounts[1] = 5;
        multi.mintBatch(address(a), ids, amounts);
        assertEq(nft.ownerOf(1), address(a));
        assertEq(multi.balanceOf(address(a), 7), 7);
        assertEq(multi.balanceOf(address(a), 8), 5);
        assertEq(uint256(a.state()), uint256(AccountState.Canceled));
        assertEq(a.controller(), address(0));
        assertEq(a.tokenOwner(), address(0));
        assertEq(a.closingHolder(), issuer);
        assertEq(a.creditOf(beneficiary), 0.2 ether);
        assertEq(a.availableCapital(), 0.8 ether);
    }

    function testSameModuleCanComposeIndependentAccounts() public {
        CreateSpec memory childSpec = _spec(_config());
        childSpec.executionAccess = ExecutionAccess.ModuleControlled;
        ActionAccountV2 child = _create(childSpec, 0);
        CoreProbeV2.Config memory c = _config();
        c.target = address(child);
        ActionAccountV2 parent = _create(_spec(c), 0);
        bytes memory nested = _observe(false);
        bytes memory input = abi.encode(CoreProbeV2.Input(CoreProbeV2.Operation.Compose, address(0), 0, false, nested));
        vm.prank(issuer);
        parent.execute(input);
        assertEq(probe.executions(address(parent)), 1);
        assertEq(probe.executions(address(child)), 1);
        assertEq(probe.lastActor(address(child)), address(parent));
        assertEq(uint256(parent.phase()), uint256(AccountPhase.Idle));
        assertEq(uint256(child.phase()), uint256(AccountPhase.Idle));
    }

    function testCallbackReentryForSameAccountIsRejected() public {
        ActionAccountV2 a = _create(0);
        vm.prank(issuer);
        vm.expectRevert();
        a.execute(_input(CoreProbeV2.Operation.RepeatCallback, address(0), 0, false));
        assertEq(probe.executions(address(a)), 0);
        assertEq(a.controller(), issuer);
    }

    function testModuleCannotMoveControllerThroughKernelEndpoint() public {
        ActionAccountV2 a = _create(0);
        vm.prank(issuer);
        vm.expectRevert();
        a.execute(_input(CoreProbeV2.Operation.CoreMove, buyer, 0, false));
        assertEq(a.controller(), issuer);
    }

    function testModuleCannotFinalizeThroughKernelEndpoint() public {
        ActionAccountV2 a = _create(0);
        vm.prank(issuer);
        vm.expectRevert();
        a.execute(_input(CoreProbeV2.Operation.CoreClose, address(0), 0, false));
        assertEq(uint256(a.state()), uint256(AccountState.Active));
        assertEq(a.tokenOwner(), issuer);
    }

    function testCleanupCannotSpendValueOrReassignCapitalAsCredits() public {
        ActionAccountV2 a = _create(1 ether);
        vm.prank(issuer);
        a.cancel();
        vm.prank(issuer);
        vm.expectRevert(ActionAccountV2.Unauthorized.selector);
        a.release(_input(CoreProbeV2.Operation.Credit, buyer, 1 ether, false));
        vm.prank(issuer);
        vm.expectRevert(ActionAccountV2.Unauthorized.selector);
        a.release(_input(CoreProbeV2.Operation.Pay, address(0), 1 ether, false));
        assertEq(a.availableCapital(), 1 ether);
        assertEq(a.totalCredits(), 0);
    }

    function testUnavailableMalformedAndTooLongPoliciesNeverBecomeFreeSales() public {
        for (uint8 mode = 1; mode <= 3; ++mode) {
            CoreProbeV2.Config memory c = _config();
            c.policyMode = mode;
            c.payoutCount = 1;
            c.payoutAmount = 0.01 ether;
            ActionAccountV2 a = _create(_spec(c), 0);
            BuyLimits memory limits = _list(a, 0.1 ether);
            vm.prank(buyer);
            vm.expectRevert();
            a.buy{value: 0.1 ether}(limits);
            assertEq(a.controller(), issuer);
            assertEq(a.totalCredits(), 0);
        }
        CoreProbeV2.Config memory oversized = _config();
        oversized.payoutCount = 9; // Even zero entries count toward the total bound.
        ActionAccountV2 longPolicy = _create(_spec(oversized), 0);
        BuyLimits memory longLimits = _list(longPolicy, 0.1 ether);
        vm.prank(buyer);
        vm.expectRevert();
        longPolicy.buy{value: 0.1 ether}(longLimits);
    }

    function testZeroAndSelfCreditBeneficiariesAreRejected() public {
        ActionAccountV2 a = _create(1 ether);
        vm.prank(issuer);
        vm.expectRevert(ActionAccountV2.InvalidBeneficiary.selector);
        a.execute(_input(CoreProbeV2.Operation.Credit, address(0), 1, false));
        vm.prank(issuer);
        vm.expectRevert(ActionAccountV2.InvalidBeneficiary.selector);
        a.execute(_input(CoreProbeV2.Operation.Credit, address(a), 1, false));
        assertEq(a.availableCapital(), 1 ether);
    }

    function testPositiveRelayCreditIsRejectedWithoutChangingLiabilities() public {
        ActionAccountV2 a = _create(1 ether);
        address relay = address(market.payoutRelay());
        vm.prank(issuer);
        vm.expectRevert(ActionAccountV2.InvalidBeneficiary.selector);
        a.execute(_input(CoreProbeV2.Operation.Credit, relay, 1, false));
        assertEq(a.creditOf(relay), 0);
        assertEq(a.totalCredits(), 0);
        assertEq(a.availableCapital(), 1 ether);
    }

    function testZeroAmountCreditsDoNotCreateBeneficiaryLiabilities() public {
        ActionAccountV2 a = _create(1 ether);
        address[3] memory recipients = [address(0), address(a), address(market.payoutRelay())];
        for (uint256 i; i < recipients.length; ++i) {
            _credit(a, recipients[i], 0);
            assertEq(a.creditOf(recipients[i]), 0);
        }
        assertEq(a.totalCredits(), 0);
        assertEq(a.availableCapital(), 1 ether);
    }

    function testRelayPayoutAdmissionAgreesInQuoteAndSettlement() public {
        CoreProbeV2.Config memory c = _config();
        c.payoutBeneficiary = address(market.payoutRelay());
        c.payoutAmount = 0.01 ether;
        c.payoutCount = 1;
        ActionAccountV2 a = _create(_spec(c), 0);
        BuyLimits memory limits = _list(a, 0.1 ether);
        vm.expectRevert(ActionAccountV2.InvalidBeneficiary.selector);
        a.quoteOwnershipSale(buyer);
        vm.prank(buyer);
        vm.expectRevert(ActionAccountV2.InvalidBeneficiary.selector);
        a.buy{value: 0.1 ether}(limits);
        assertEq(a.controller(), issuer);
        assertEq(a.totalCredits(), 0);
        assertEq(address(a).balance, 0);
        (,, bytes32 offerHash) = a.offer();
        assertEq(offerHash, limits.expectedOffer);
    }

    function testZeroRelayPayoutDoesNotPreventOwnershipPurchase() public {
        CoreProbeV2.Config memory c = _config();
        c.payoutBeneficiary = address(market.payoutRelay());
        c.payoutCount = 1;
        ActionAccountV2 a = _create(_spec(c), 0);
        BuyLimits memory limits = _list(a, 0.1 ether);
        OwnershipQuote memory q = a.quoteOwnershipSale(buyer);
        assertEq(q.sellerProceeds, 0.1 ether);
        vm.prank(buyer);
        a.buy{value: 0.1 ether}(limits);
        assertEq(a.controller(), buyer);
        assertEq(a.creditOf(issuer), 0.1 ether);
        assertEq(a.creditOf(address(market.payoutRelay())), 0);
    }

    function testFixedRecoveryRejectsRelayBeforeCreatingAnAccount() public {
        CreateSpec memory spec = _spec(_config());
        spec.ethRecoveryMode = EthRecoveryMode.FixedBeneficiary;
        spec.fixedEthRecoveryBeneficiary = address(market.payoutRelay());
        for (uint256 funding; funding < 2; ++funding) {
            vm.prank(issuer);
            vm.expectRevert(MarketV2.InvalidRecoveryPolicy.selector);
            market.create{value: funding}(spec, issuer);
        }
    }

    function testOtherAccountCanReceiveCreditsAndFixedRecovery() public {
        ActionAccountV2 recipient = _create(0);
        CreateSpec memory spec = _spec(_config());
        spec.ethRecoveryMode = EthRecoveryMode.FixedBeneficiary;
        spec.fixedEthRecoveryBeneficiary = address(recipient);
        ActionAccountV2 payer = _create(spec, 1 ether);
        _credit(payer, address(recipient), 0.2 ether);
        payer.releaseCredit(address(recipient));
        assertEq(recipient.availableCapital(), 0.2 ether);
        assertEq(payer.totalCredits(), 0);
        vm.prank(issuer);
        payer.cancel();
        payer.releaseUnallocatedEth();
        assertEq(payer.resolvedEthRecoveryBeneficiary(), address(recipient));
        assertEq(recipient.availableCapital(), 1 ether);
        assertEq(address(payer).balance, 0);
    }

    function testOperatorTransferApprovalDoesNotGrantExecutionOrCancellation() public {
        ActionAccountV2 a = _create(0);
        vm.prank(issuer);
        market.approve(other, uint256(uint160(address(a))));
        vm.prank(other);
        vm.expectRevert(ActionAccountV2.Unauthorized.selector);
        a.execute(_observe(false));
        vm.prank(other);
        vm.expectRevert(ActionAccountV2.Unauthorized.selector);
        a.cancel();
        vm.prank(other);
        market.transferFrom(issuer, buyer, uint256(uint160(address(a))));
        assertEq(a.controller(), buyer);
    }

    function _collateral() private returns (ActionAccountV2 a) {
        ConditionalCollateralV2 collateral = new ConditionalCollateralV2(IMarketV2(address(market)));
        ConditionalCollateralV2.Config memory config = ConditionalCollateralV2.Config({
            claimAmount: 1 ether, conditionHash: keccak256(abi.encode(COLLATERAL_CONDITION))
        });
        CreateSpec memory spec = CreateSpec({
            module: address(collateral),
            deadline: 1_000_100,
            executionAccess: ExecutionAccess.OwnerOnly,
            holderMayCancel: true,
            ethRecoveryMode: EthRecoveryMode.FixedBeneficiary,
            fixedEthRecoveryBeneficiary: issuer,
            config: abi.encode(config)
        });
        return _create(spec, 1.5 ether);
    }
}
