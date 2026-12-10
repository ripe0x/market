// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {MarketDeploy} from "./helpers/MarketDeploy.sol";

import {CoreBase} from "./helpers/CoreFixtures.sol";
import {ReservationPostconditionTarget} from "./helpers/ReservationPostconditionFixtures.sol";
import {IERC165} from "@openzeppelin/contracts/utils/introspection/IERC165.sol";
import {Market} from "../../contracts/Market.sol";
import {ActionAccount} from "../../contracts/ActionAccount.sol";
import {IMarket} from "../../contracts/IMarket.sol";
import {ReservedAction} from "../../contracts/actions/ReservedAction.sol";
import {IReservedActionTarget} from "../../contracts/reservations/IReservedActionTarget.sol";
import {IReservedActionConsent} from "../../contracts/reservations/IReservedActionConsent.sol";
import {IReservedActionDiscovery} from "../../contracts/reservations/IReservedActionDiscovery.sol";
import {ReservedActionTarget} from "../../contracts/reservations/ReservedActionTarget.sol";
import {ReservedSwitchboard} from "../../examples/market/ReservedSwitchboard.sol";
import {ReservedSwitchConsumer} from "../../examples/market/ReservedSwitchConsumer.sol";
import {
    CreateSpec,
    AskParams,
    BuyLimits,
    AccountState,
    ExecutionAccess,
    EthRecoveryMode
} from "../../contracts/MarketTypes.sol";

contract IntegrationTest is CoreBase {
    bytes32 internal constant RESOURCE = keccak256("community feature");
    ReservedAction internal reservationModule;
    ReservedSwitchboard internal target;
    ReservedSwitchConsumer internal consumer;

    function setUp() public override {
        super.setUp();
        reservationModule = new ReservedAction(IMarket(address(market)));
        target = new ReservedSwitchboard();
        consumer = new ReservedSwitchConsumer(market, reservationModule);
        vm.startPrank(issuer);
        target.createResource(RESOURCE, false);
        target.setOperator(address(reservationModule), true);
        vm.stopPrank();
    }

    function _reserved(uint64 end) internal returns (ActionAccount account) {
        return _reservedAt(market, reservationModule, RESOURCE, end);
    }

    function _reservedAt(Market factory, ReservedAction module, bytes32 resource, uint64 end)
        internal
        returns (ActionAccount account)
    {
        return _reservedAt(factory, module, resource, end, 0);
    }

    function _reservedAt(Market factory, ReservedAction module, bytes32 resource, uint64 end, uint256 targetValue)
        internal
        returns (ActionAccount account)
    {
        ReservedAction.Config memory config = ReservedAction.Config({
            target: IReservedActionTarget(address(target)),
            operation: abi.encode(resource, true),
            price: 0.05 ether,
            targetValue: targetValue
        });
        CreateSpec memory spec = CreateSpec({
            module: address(module),
            deadline: end,
            executionAccess: ExecutionAccess.OwnerOnly,
            holderMayCancel: true,
            ethRecoveryMode: EthRecoveryMode.HolderAtClose,
            fixedEthRecoveryBeneficiary: address(0),
            config: abi.encode(config)
        });
        vm.prank(issuer);
        account = factory.createAndList(spec, issuer, AskParams(0.1 ether, 0, 0.1 ether, ""));
    }

    function testContractDiscoversBuysAndExecutesNonTokenActionOnChain() public {
        assertTrue(target.supportsInterface(type(IERC165).interfaceId));
        assertTrue(target.supportsInterface(type(IReservedActionTarget).interfaceId));
        assertTrue(target.supportsInterface(type(IReservedActionConsent).interfaceId));
        assertTrue(target.supportsInterface(type(IReservedActionDiscovery).interfaceId));
        assertFalse(target.supportsInterface(0xffffffff));
        ActionAccount account = _reserved(1_000_100);
        assertEq(target.reservationApproval(address(account)), bytes32(0));
        assertEq(target.scopeExecutor(target.scopeOf(RESOURCE)), address(account));
        vm.prank(buyer);
        ActionAccount acquired = consumer.acquireAndSet{value: 0.15 ether}(target, RESOURCE, true, 0.1 ether, 1_000_100);
        assertEq(address(acquired), address(account));
        assertTrue(target.enabled(RESOURCE));
        assertEq(address(target).balance, 0);
        assertEq(account.creditOf(issuer), 0.15 ether);
        assertEq(account.creditOf(address(consumer)), 0);
        assertEq(account.totalCredits(), 0.15 ether);
        assertEq(account.availableCapital(), 0);
        assertEq(uint256(account.state()), uint256(AccountState.Completed));
        assertEq(account.tokenOwner(), address(consumer));
        assertEq(account.controller(), address(0));
        assertEq(account.closingHolder(), address(consumer));
        assertEq(target.scopeExecutor(target.scopeOf(RESOURCE)), address(0));
        (,,, IReservedActionTarget.ReservationState state) = target.reservationOf(address(account));
        assertEq(uint256(state), uint256(IReservedActionTarget.ReservationState.Consumed));
    }

    function testReservationSurvivesTargetOwnershipAndApprovalChanges() public {
        ActionAccount account = _reserved(1_000_100);
        vm.startPrank(issuer);
        target.setOperator(address(reservationModule), false);
        target.transferResource(RESOURCE, other);
        vm.stopPrank();
        vm.prank(buyer);
        consumer.acquireAndSet{value: 0.15 ether}(target, RESOURCE, true, 0.1 ether, 0);
        assertTrue(target.enabled(RESOURCE));
        assertEq(target.controllerOf(RESOURCE), other);
        assertEq(uint256(account.state()), uint256(AccountState.Completed));
    }

    function testReservedExecutionReturnsTheTargetsAbiEncodedBytes() public {
        ActionAccount account = _reserved(1_000_100);
        vm.prank(issuer);
        bytes memory result = account.execute{value: 0.05 ether}("");
        bytes memory targetResult = abi.decode(result, (bytes));
        assertTrue(abi.decode(targetResult, (bool)));
        assertTrue(target.enabled(RESOURCE));
        assertEq(uint256(account.state()), uint256(AccountState.Completed));
    }

    function testConsumerPreservesResidualCapitalForItsInitiatingCaller() public {
        ActionAccount account = _reserved(1_000_100);
        (bool donated,) = address(account).call{value: 0.4 ether}("");
        assertTrue(donated);
        vm.prank(buyer);
        consumer.acquireAndSet{value: 0.15 ether}(target, RESOURCE, true, 0.1 ether, 0);
        assertEq(consumer.acquiredFor(address(account)), buyer);
        assertEq(account.availableCapital(), 0.4 ether);
        vm.prank(other);
        vm.expectRevert(ReservedSwitchConsumer.UnauthorizedRecovery.selector);
        consumer.recoverCapital(account, other);
        uint256 before = buyer.balance;
        consumer.recoverCapital(account, buyer);
        assertEq(buyer.balance, before + 0.4 ether);
        assertEq(account.creditOf(issuer), 0.15 ether);
        assertEq(address(account).balance, 0.15 ether);

        // Later donations use the same fixed entitlement; the beneficiary may redirect them.
        (donated,) = address(account).call{value: 0.2 ether}("");
        assertTrue(donated);
        before = other.balance;
        vm.prank(buyer);
        consumer.recoverCapital(account, other);
        assertEq(other.balance, before + 0.2 ether);
        assertEq(account.availableCapital(), 0);
        assertEq(account.totalCredits(), 0.15 ether);
    }

    function testConsumerChecksCommittedActionBeforeSpending() public {
        ActionAccount account = _reserved(1_000_100);
        vm.prank(buyer);
        vm.expectRevert(ReservedSwitchConsumer.NoMatchingAction.selector);
        consumer.acquireAndSet{value: 0.15 ether}(target, RESOURCE, false, 0.1 ether, 0);
        assertEq(account.controller(), issuer);
        assertFalse(target.enabled(RESOURCE));
        assertEq(account.totalCredits(), 0);
        assertTrue(target.isReservationLive(address(account)));
    }

    function testConsumerChecksCanonicalModuleForScope() public {
        ReservedAction independentModule = new ReservedAction(IMarket(address(market)));
        vm.prank(issuer);
        target.setOperator(address(independentModule), true);
        ActionAccount unrelated = _reservedAt(market, independentModule, RESOURCE, 1_000_100);
        vm.prank(buyer);
        vm.expectRevert(ReservedSwitchConsumer.NoMatchingAction.selector);
        consumer.acquireAndSet{value: 0.1 ether}(target, RESOURCE, true, 0.1 ether, 0);
        assertEq(unrelated.controller(), issuer);
    }

    function testConsumerRejectsModuleFromAnotherMarket() public {
        Market anotherMarket = MarketDeploy.deploy(address(0));
        vm.expectRevert(ReservedSwitchConsumer.InvalidModuleBinding.selector);
        new ReservedSwitchConsumer(anotherMarket, reservationModule);
    }

    function testCompatibleNewModuleRequiresExplicitConsumerAdoption() public {
        ActionAccount oldAccount = _reserved(1_000_100);
        ReservedAction nextModule = new ReservedAction(IMarket(address(market)));
        bytes32 nextResource = keccak256("compatible module resource");
        vm.startPrank(issuer);
        target.createResource(nextResource, false);
        target.setOperator(address(nextModule), true);
        vm.stopPrank();
        ActionAccount nextAccount = _reservedAt(market, nextModule, nextResource, 1_000_100);
        vm.prank(buyer);
        vm.expectRevert(ReservedSwitchConsumer.NoMatchingAction.selector);
        consumer.acquireAndSet{value: 0.15 ether}(target, nextResource, true, 0.1 ether, 0);
        assertEq(nextAccount.controller(), issuer);
        assertEq(nextAccount.totalCredits(), 0);

        // Existing commitments continue to work with the consumer's original binding.
        vm.prank(buyer);
        consumer.acquireAndSet{value: 0.15 ether}(target, RESOURCE, true, 0.1 ether, 0);
        assertEq(uint256(oldAccount.state()), uint256(AccountState.Completed));

        ReservedSwitchConsumer nextConsumer = new ReservedSwitchConsumer(market, nextModule);
        vm.prank(buyer);
        nextConsumer.acquireAndSet{value: 0.15 ether}(target, nextResource, true, 0.1 ether, 0);
        assertEq(uint256(nextAccount.state()), uint256(AccountState.Completed));
        assertTrue(target.enabled(nextResource));
    }

    function testNewCoreGenerationRequiresExplicitConsumerAdoption() public {
        Market nextMarket = MarketDeploy.deploy(address(0));
        ReservedAction nextModule = new ReservedAction(IMarket(address(nextMarket)));
        vm.prank(issuer);
        target.setOperator(address(nextModule), true);
        ActionAccount nextAccount = _reservedAt(nextMarket, nextModule, RESOURCE, 1_000_100);
        assertFalse(market.isAccount(address(nextAccount)));
        assertTrue(nextMarket.isAccount(address(nextAccount)));
        vm.prank(buyer);
        vm.expectRevert(ReservedSwitchConsumer.NoMatchingAction.selector);
        consumer.acquireAndSet{value: 0.15 ether}(target, RESOURCE, true, 0.1 ether, 0);
        assertEq(nextAccount.controller(), issuer);
        assertEq(nextAccount.totalCredits(), 0);

        ReservedSwitchConsumer nextConsumer = new ReservedSwitchConsumer(nextMarket, nextModule);
        vm.prank(buyer);
        nextConsumer.acquireAndSet{value: 0.15 ether}(target, RESOURCE, true, 0.1 ether, 0);
        assertEq(uint256(nextAccount.state()), uint256(AccountState.Completed));
        assertTrue(target.enabled(RESOURCE));
    }

    function testConsumerRequiresExactPaymentAndHonorsCallerPriceBound() public {
        ActionAccount account = _reserved(1_000_100);
        vm.prank(buyer);
        vm.expectRevert(abi.encodeWithSelector(ReservedSwitchConsumer.WrongPayment.selector, 0.15 ether, 0.16 ether));
        consumer.acquireAndSet{value: 0.16 ether}(target, RESOURCE, true, 0.1 ether, 0);
        vm.prank(buyer);
        vm.expectRevert(ActionAccount.PriceAboveMaximum.selector);
        consumer.acquireAndSet{value: 0.15 ether}(target, RESOURCE, true, 0.09 ether, 0);
        assertEq(account.controller(), issuer);
        assertEq(account.totalCredits(), 0);
        assertFalse(target.enabled(RESOURCE));
    }

    function testRejectedTargetInputRollsBackPurchaseAndReservationConsumption() public {
        ActionAccount account = _reserved(1_000_100);
        (,, bytes32 offerHash) = account.offer();
        vm.prank(buyer);
        vm.expectRevert(ReservedSwitchboard.UnexpectedInput.selector);
        account.buyAndExecute{value: 0.15 ether}(BuyLimits(offerHash, 0.1 ether, 0), 0.05 ether, hex"01");
        assertEq(account.controller(), issuer);
        assertEq(account.totalCredits(), 0);
        assertEq(address(account).balance, 0);
        assertEq(address(target).balance, 0);
        assertFalse(target.enabled(RESOURCE));
        assertTrue(target.isReservationLive(address(account)));
        (, bool available, bytes32 currentHash) = account.offer();
        assertTrue(available);
        assertEq(currentHash, offerHash);
    }

    function testUnconsumedReservationRollsBackPurchaseAndTargetEffects() public {
        (ActionAccount account, ReservationPostconditionTarget fixture) =
            _postconditionAccount(ReservationPostconditionTarget.Mode.UpdateWithoutConsumption);
        (,, bytes32 offerHash) = account.offer();
        uint256 buyerBalance = buyer.balance;
        vm.expectCall(
            address(fixture),
            0.02 ether,
            abi.encodeCall(IReservedActionTarget.performAction, (abi.encode(RESOURCE, true), bytes("")))
        );
        vm.prank(buyer);
        vm.expectRevert(ReservedAction.NotConsumed.selector);
        account.buyAndExecute{value: 0.15 ether}(BuyLimits(offerHash, 0.1 ether, 0), 0.05 ether, "");
        _assertPostconditionRollback(account, fixture, offerHash, buyerBalance);
    }

    function testUnchangedOutcomeRollsBackConsumerPurchaseAndConsumption() public {
        (ActionAccount account, ReservationPostconditionTarget fixture) =
            _postconditionAccount(ReservationPostconditionTarget.Mode.ConsumeWithoutUpdate);
        (,, bytes32 offerHash) = account.offer();
        uint256 buyerBalance = buyer.balance;
        vm.expectCall(
            address(fixture),
            0.02 ether,
            abi.encodeCall(IReservedActionTarget.performAction, (abi.encode(RESOURCE, true), bytes("")))
        );
        vm.prank(buyer);
        vm.expectRevert(ReservedSwitchConsumer.OutcomeNotObserved.selector);
        consumer.acquireAndSet{value: 0.15 ether}(target, RESOURCE, true, 0.1 ether, 0);
        _assertPostconditionRollback(account, fixture, offerHash, buyerBalance);
    }

    function _postconditionAccount(ReservationPostconditionTarget.Mode mode)
        internal
        returns (ActionAccount account, ReservationPostconditionTarget fixture)
    {
        fixture = new ReservationPostconditionTarget(issuer, address(reservationModule), RESOURCE, mode);
        target = ReservedSwitchboard(address(fixture));
        account = _reservedAt(market, reservationModule, RESOURCE, 1_000_100, 0.02 ether);

        // An earlier purchase leaves protected credit even after ownership returns to the issuer.
        (,, bytes32 offerHash) = account.offer();
        vm.startPrank(other);
        account.buy{value: 0.1 ether}(BuyLimits(offerHash, 0.1 ether, 0));
        market.safeTransferFrom(other, issuer, account.tokenId(), 1, "");
        vm.stopPrank();
        _list(account, 0.1 ether);
        (bool donated,) = address(account).call{value: 0.4 ether}("");
        assertTrue(donated);
    }

    function _assertPostconditionRollback(
        ActionAccount account,
        ReservationPostconditionTarget fixture,
        bytes32 offerHash,
        uint256 buyerBalance
    ) internal view {
        assertEq(market.ownerOf(account.tokenId()), issuer);
        assertEq(account.tokenOwner(), issuer);
        assertEq(account.controller(), issuer);
        assertEq(uint256(account.state()), uint256(AccountState.Active));
        assertEq(account.closingHolder(), address(0));
        assertEq(account.resolvedEthRecoveryBeneficiary(), address(0));
        (, bool available, bytes32 currentHash) = account.offer();
        assertTrue(available);
        assertEq(currentHash, offerHash);
        assertEq(account.creditOf(issuer), 0.1 ether);
        assertEq(account.creditOf(buyer), 0);
        assertEq(account.creditOf(address(consumer)), 0);
        assertEq(account.totalCredits(), 0.1 ether);
        assertEq(address(account).balance, 0.5 ether);
        assertEq(account.availableCapital(), 0.4 ether);
        assertEq(buyer.balance, buyerBalance);
        assertEq(address(consumer).balance, 0);
        assertEq(consumer.acquiredFor(address(account)), address(0));
        assertEq(address(fixture).balance, 0);
        assertEq(fixture.totalValueReceived(RESOURCE), 0);
        assertFalse(fixture.enabled(RESOURCE));
        assertEq(fixture.scopeExecutor(fixture.scopeOf(RESOURCE)), address(account));
        assertTrue(fixture.isReservationLive(address(account)));
        (bytes32 operationHash, uint64 deadline, uint256 value, IReservedActionTarget.ReservationState state) =
            fixture.reservationOf(address(account));
        assertEq(operationHash, keccak256(abi.encode(RESOURCE, true)));
        assertEq(deadline, 1_000_100);
        assertEq(value, 0.02 ether);
        assertEq(uint256(state), uint256(IReservedActionTarget.ReservationState.Reserved));
    }

    function testExpiredScopeCanBeReusedAndOldCleanupPreservesNewReservation() public {
        ActionAccount old = _reserved(1_000_100);
        vm.warp(1_000_100);
        assertFalse(target.isScopeReserved(target.scopeOf(RESOURCE)));
        assertEq(target.scopeExecutor(target.scopeOf(RESOURCE)), address(old));
        ActionAccount current = _reserved(1_000_200);
        old.finalizeExpiry();
        old.release("");
        assertEq(target.scopeExecutor(target.scopeOf(RESOURCE)), address(current));
        assertTrue(target.isReservationLive(address(current)));
        (,,, IReservedActionTarget.ReservationState state) = target.reservationOf(address(old));
        assertEq(uint256(state), uint256(IReservedActionTarget.ReservationState.Released));
        vm.prank(buyer);
        consumer.acquireAndSet{value: 0.15 ether}(target, RESOURCE, true, 0.1 ether, 0);
        assertTrue(target.enabled(RESOURCE));
    }

    function testLiveScopeCannotBePromisedToAnotherAccount() public {
        ActionAccount first = _reserved(1_000_100);
        vm.expectRevert(ReservedActionTarget.ScopeReserved.selector);
        _reserved(1_000_100);
        assertEq(target.scopeExecutor(target.scopeOf(RESOURCE)), address(first));
        assertTrue(target.isReservationLive(address(first)));
    }

    function testCleanupReportsReleasedStateOnFirstAndRepeatedRelease() public {
        ActionAccount account = _reserved(1_000_100);
        vm.prank(issuer);
        account.cancel();
        for (uint256 i; i < 2; ++i) {
            vm.expectEmit(true, true, false, true, address(reservationModule));
            emit ReservedAction.ReservationCleanup(
                address(account), address(target), IReservedActionTarget.ReservationState.Released
            );
            bytes memory result = account.release("");
            assertEq(
                uint256(abi.decode(result, (IReservedActionTarget.ReservationState))),
                uint256(IReservedActionTarget.ReservationState.Released)
            );
        }
    }

    function testCleanupReportsConsumedStateAfterExecutionAndRepeatedRelease() public {
        ActionAccount account = _reserved(1_000_100);
        vm.prank(issuer);
        account.execute{value: 0.05 ether}("");
        for (uint256 i; i < 2; ++i) {
            vm.expectEmit(true, true, false, true, address(reservationModule));
            emit ReservedAction.ReservationCleanup(
                address(account), address(target), IReservedActionTarget.ReservationState.Consumed
            );
            bytes memory result = account.release("");
            assertEq(
                uint256(abi.decode(result, (IReservedActionTarget.ReservationState))),
                uint256(IReservedActionTarget.ReservationState.Consumed)
            );
        }
        (,,, IReservedActionTarget.ReservationState state) = target.reservationOf(address(account));
        assertEq(uint256(state), uint256(IReservedActionTarget.ReservationState.Consumed));
    }
}
