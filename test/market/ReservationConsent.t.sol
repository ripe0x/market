// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Test} from "forge-std/Test.sol";
import {IReservedActionTarget} from "../../contracts/reservations/IReservedActionTarget.sol";
import {ReservedActionTarget} from "../../contracts/reservations/ReservedActionTarget.sol";
import {ReservedSwitchboard} from "../../examples/market/ReservedSwitchboard.sol";

/// @dev Exercises the target's two independent admission requirements with ordinary local
/// callers. No Market binding is needed for an executor to consent to a reservation.
contract ReservationConsentTest is Test {
    bytes32 private constant RESOURCE = keccak256("consenting resource");
    uint64 private constant DEADLINE = 1_000_100;
    uint256 private constant VALUE = 0;

    ReservedSwitchboard private target;
    address private owner;
    address private operator;
    address private executor;
    address private other;
    bytes private operation;

    function setUp() public {
        vm.warp(1_000_000);
        owner = makeAddr("consent resource owner");
        operator = makeAddr("consent resource operator");
        executor = makeAddr("consenting executor");
        other = makeAddr("other consent caller");
        target = new ReservedSwitchboard();
        operation = abi.encode(RESOURCE, true);
        vm.startPrank(owner);
        target.createResource(RESOURCE, false);
        target.setOperator(operator, true);
        vm.stopPrank();
    }

    function testResourceAuthorityRequiresIndependentExecutorConsent() public {
        vm.prank(operator);
        vm.expectRevert(ReservedActionTarget.MissingExecutorConsent.selector);
        target.reserve(owner, executor, operation, DEADLINE, VALUE);
        (,,, IReservedActionTarget.ReservationState state) = target.reservationOf(executor);
        assertEq(uint256(state), uint256(IReservedActionTarget.ReservationState.None));
        assertEq(target.scopeExecutor(target.scopeOf(RESOURCE)), address(0));
    }

    function testExactApprovalIsReadableAndConsumedByGrant() public {
        _approve(executor, operator, operation, DEADLINE, VALUE);
        assertEq(
            target.reservationApproval(executor),
            keccak256(abi.encode(owner, operator, keccak256(operation), DEADLINE, VALUE))
        );
        _reserve(executor);
        assertEq(target.reservationApproval(executor), bytes32(0));
        assertTrue(target.isReservationLive(executor));
        assertEq(target.scopeExecutor(target.scopeOf(RESOURCE)), executor);
        (bytes32 operationHash, uint64 deadline, uint256 value, IReservedActionTarget.ReservationState state) =
            target.reservationOf(executor);
        assertEq(operationHash, keccak256(operation));
        assertEq(deadline, DEADLINE);
        assertEq(value, VALUE);
        assertEq(uint256(state), uint256(IReservedActionTarget.ReservationState.Reserved));

        vm.prank(executor);
        target.clearReservationApproval();
        assertTrue(target.isReservationLive(executor), "clearing an approval preserves a granted reservation");
    }

    function testApprovalBindsEveryRequestField() public {
        _approve(executor, operator, operation, DEADLINE, VALUE);
        bytes32 expected = target.reservationApproval(executor);
        for (uint256 field; field < 5; ++field) {
            address requestOwner = field == 0 ? other : owner;
            address requestOperator = field == 1 ? other : operator;
            bytes memory requestOperation = field == 2 ? abi.encode(RESOURCE, false) : operation;
            uint64 requestDeadline = field == 3 ? DEADLINE + 1 : DEADLINE;
            uint256 requestValue = field == 4 ? VALUE + 1 : VALUE;
            vm.prank(requestOperator);
            vm.expectRevert(ReservedActionTarget.MissingExecutorConsent.selector);
            target.reserve(requestOwner, executor, requestOperation, requestDeadline, requestValue);
            assertEq(target.reservationApproval(executor), expected, "a failed request preserves consent");
            assertFalse(target.isReservationLive(executor));
        }
        _reserve(executor);
        assertTrue(target.isReservationLive(executor));
    }

    function testApprovalIsScopedToItsExecutorAndTarget() public {
        _approve(executor, operator, operation, DEADLINE, VALUE);
        vm.prank(operator);
        vm.expectRevert(ReservedActionTarget.MissingExecutorConsent.selector);
        target.reserve(owner, other, operation, DEADLINE, VALUE);

        ReservedSwitchboard anotherTarget = new ReservedSwitchboard();
        vm.startPrank(owner);
        anotherTarget.createResource(RESOURCE, false);
        anotherTarget.setOperator(operator, true);
        vm.stopPrank();
        vm.prank(operator);
        vm.expectRevert(ReservedActionTarget.MissingExecutorConsent.selector);
        anotherTarget.reserve(owner, executor, operation, DEADLINE, VALUE);
        _reserve(executor);
        assertTrue(target.isReservationLive(executor));
        assertFalse(anotherTarget.isReservationLive(executor));
    }

    function testExecutorCanReplaceAndClearPendingConsent() public {
        _approve(executor, operator, operation, DEADLINE, VALUE);
        bytes memory replacement = abi.encode(RESOURCE, false);
        _approve(executor, operator, replacement, DEADLINE, VALUE);
        vm.prank(operator);
        vm.expectRevert(ReservedActionTarget.MissingExecutorConsent.selector);
        target.reserve(owner, executor, operation, DEADLINE, VALUE);
        vm.prank(executor);
        target.clearReservationApproval();
        assertEq(target.reservationApproval(executor), bytes32(0));
        vm.prank(operator);
        vm.expectRevert(ReservedActionTarget.MissingExecutorConsent.selector);
        target.reserve(owner, executor, replacement, DEADLINE, VALUE);
        _approve(executor, operator, operation, DEADLINE, VALUE);
        _reserve(executor);
        assertTrue(target.isReservationLive(executor));
    }

    function testConsentDoesNotReplaceResourceAuthorization() public {
        _approve(executor, other, operation, DEADLINE, VALUE);
        bytes32 approved = target.reservationApproval(executor);
        vm.prank(other);
        vm.expectRevert(ReservedSwitchboard.Unauthorized.selector);
        target.reserve(owner, executor, operation, DEADLINE, VALUE);
        assertEq(target.reservationApproval(executor), approved);
        assertFalse(target.isReservationLive(executor));

        vm.prank(owner);
        target.setOperator(other, true);
        vm.prank(other);
        target.reserve(owner, executor, operation, DEADLINE, VALUE);
        assertTrue(target.isReservationLive(executor));
    }

    function testOccupiedScopePreservesPendingConsentUntilAvailable() public {
        _approve(executor, operator, operation, DEADLINE, VALUE);
        _reserve(executor);
        _approve(other, operator, operation, DEADLINE, VALUE);
        bytes32 approved = target.reservationApproval(other);
        vm.prank(operator);
        vm.expectRevert(ReservedActionTarget.ScopeReserved.selector);
        target.reserve(owner, other, operation, DEADLINE, VALUE);
        assertEq(target.reservationApproval(other), approved);
        assertTrue(target.isReservationLive(executor));

        vm.prank(executor);
        target.releaseReservation();
        _reserve(other);
        assertTrue(target.isReservationLive(other));
        assertEq(target.reservationApproval(other), bytes32(0));
    }

    function testUsedExecutorCannotApproveASecondReservation() public {
        _approve(executor, operator, operation, DEADLINE, VALUE);
        _reserve(executor);
        vm.startPrank(executor);
        target.releaseReservation();
        vm.expectRevert(ReservedActionTarget.ExecutorUsed.selector);
        target.approveReservation(owner, operator, keccak256(operation), DEADLINE, VALUE);
        vm.stopPrank();
        assertEq(target.reservationApproval(executor), bytes32(0));
        (,,, IReservedActionTarget.ReservationState state) = target.reservationOf(executor);
        assertEq(uint256(state), uint256(IReservedActionTarget.ReservationState.Released));
    }

    function testApprovalRejectsIncompleteAndExpiredTerms() public {
        for (uint256 field; field < 4; ++field) {
            vm.prank(executor);
            vm.expectRevert(ReservedActionTarget.BadReservation.selector);
            target.approveReservation(
                field == 0 ? address(0) : owner,
                field == 1 ? address(0) : operator,
                field == 2 ? bytes32(0) : keccak256(operation),
                field == 3 ? uint64(1_000_000) : DEADLINE,
                VALUE
            );
        }
        assertEq(target.reservationApproval(executor), bytes32(0));
        _approve(executor, operator, operation, 0, 0);
        vm.prank(operator);
        target.reserve(owner, executor, operation, 0, 0);
        assertTrue(target.isReservationLive(executor), "perpetual zero value reservations remain supported");
    }

    function testGrantRejectsNonzeroTargetValueAtAdmission() public {
        _approve(executor, operator, operation, DEADLINE, 1);
        bytes32 approved = target.reservationApproval(executor);
        vm.prank(operator);
        vm.expectRevert(abi.encodeWithSelector(ReservedActionTarget.WrongValue.selector, 0, 1));
        target.reserve(owner, executor, operation, DEADLINE, 1);
        assertEq(target.reservationApproval(executor), approved);
        assertFalse(target.isReservationLive(executor));
        assertEq(target.scopeExecutor(target.scopeOf(RESOURCE)), address(0));
        (,,, IReservedActionTarget.ReservationState state) = target.reservationOf(executor);
        assertEq(uint256(state), uint256(IReservedActionTarget.ReservationState.None));

        _approve(executor, operator, operation, DEADLINE, VALUE);
        _reserve(executor);
        assertTrue(target.isReservationLive(executor));
    }

    function testGrantRequiresCanonicalOperationLength() public {
        bytes[] memory invalid = new bytes[](3);
        invalid[0] = abi.encode(RESOURCE);
        invalid[1] = bytes.concat(operation, hex"00");
        invalid[2] = bytes.concat(operation, abi.encode(uint256(0)));
        for (uint256 i; i < invalid.length; ++i) {
            _approve(executor, operator, invalid[i], DEADLINE, VALUE);
            bytes32 approved = target.reservationApproval(executor);
            vm.prank(operator);
            vm.expectRevert(ReservedSwitchboard.InvalidOperation.selector);
            target.reserve(owner, executor, invalid[i], DEADLINE, VALUE);
            assertEq(target.reservationApproval(executor), approved);
            assertFalse(target.isReservationLive(executor));
            assertEq(target.scopeExecutor(target.scopeOf(RESOURCE)), address(0));
        }
        _approve(executor, operator, operation, DEADLINE, VALUE);
        _reserve(executor);
        assertTrue(target.isReservationLive(executor));
    }

    function _approve(address executor_, address operator_, bytes memory operation_, uint64 deadline, uint256 value)
        private
    {
        vm.prank(executor_);
        target.approveReservation(owner, operator_, keccak256(operation_), deadline, value);
    }

    function _reserve(address executor_) private {
        vm.prank(operator);
        target.reserve(owner, executor_, operation, DEADLINE, VALUE);
    }
}
