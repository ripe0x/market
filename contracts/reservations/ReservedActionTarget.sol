// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {IReservedActionTarget} from "./IReservedActionTarget.sol";
import {IReservedActionConsent} from "./IReservedActionConsent.sol";

/// @notice Reservation bookkeeping with independent resource authorization and executor
/// consent. The inheriting target authorizes resources in _authorizeReservation and
/// implements _perform. Neither the helper nor its approval protocol depends on Market.
///
/// Each executor address holds at most one reservation, ever. Each scope holds at most one
/// live reservation. Granted reservations end only through consumption, executor release or
/// expiry. Revoking a pending approval does not revoke a reservation. A perpetual reservation
/// to an executor that never acts occupies its scope permanently.
abstract contract ReservedActionTarget is IReservedActionTarget, IReservedActionConsent {
    struct Reservation {
        bytes32 operationHash;
        bytes32 scope;
        uint64 deadline;
        uint256 value;
        ReservationState state;
    }

    mapping(address executor => Reservation) private _reservations;
    mapping(address executor => bytes32 requestHash) public override reservationApproval;

    /// @notice Last executor for a scope. Expiry can leave a stale pointer; use
    /// isScopeReserved to determine whether its reservation is live.
    mapping(bytes32 scope => address executor) public scopeExecutor;

    error ExecutorUsed();
    error ScopeReserved();
    error BadReservation();
    error MissingExecutorConsent();
    error NotReserved();
    error WrongOperation();
    error WrongValue(uint256 expected, uint256 actual);

    function approveReservation(address owner, address operator, bytes32 operationHash, uint64 deadline, uint256 value)
        external
    {
        if (
            owner == address(0) || operator == address(0) || operationHash == bytes32(0)
                || (deadline != 0 && deadline <= block.timestamp)
        ) revert BadReservation();
        if (_reservations[msg.sender].state != ReservationState.None) revert ExecutorUsed();
        bytes32 requestHash = keccak256(abi.encode(owner, operator, operationHash, deadline, value));
        reservationApproval[msg.sender] = requestHash;
        emit ReservationApprovalChanged(msg.sender, requestHash);
    }

    function clearReservationApproval() external {
        delete reservationApproval[msg.sender];
        emit ReservationApprovalChanged(msg.sender, bytes32(0));
    }

    function reserve(address owner, address executor, bytes calldata operation, uint64 deadline, uint256 value)
        external
    {
        bytes32 requestHash = keccak256(abi.encode(owner, msg.sender, keccak256(operation), deadline, value));
        if (reservationApproval[executor] != requestHash) revert MissingExecutorConsent();
        bytes32 scope = _authorizeReservation(owner, msg.sender, operation, value);
        if (executor == address(0) || operation.length == 0 || (deadline != 0 && deadline <= block.timestamp)) {
            revert BadReservation();
        }
        if (_reservations[executor].state != ReservationState.None) revert ExecutorUsed();
        if (isScopeReserved(scope)) revert ScopeReserved();
        bytes32 operationHash = keccak256(operation);
        delete reservationApproval[executor];
        _reservations[executor] = Reservation(operationHash, scope, deadline, value, ReservationState.Reserved);
        scopeExecutor[scope] = executor;
        emit ReservationApprovalChanged(executor, bytes32(0));
        emit ReservationGranted(executor, scope, operationHash, deadline, value);
    }

    function reservationOf(address executor)
        external
        view
        returns (bytes32 operationHash, uint64 deadline, uint256 value, ReservationState state)
    {
        Reservation storage r = _reservations[executor];
        return (r.operationHash, r.deadline, r.value, r.state);
    }

    function isReservationLive(address executor) public view returns (bool) {
        Reservation storage r = _reservations[executor];
        return r.state == ReservationState.Reserved && (r.deadline == 0 || block.timestamp < r.deadline);
    }

    function isScopeReserved(bytes32 scope) public view returns (bool) {
        return isReservationLive(scopeExecutor[scope]);
    }

    function performAction(bytes calldata operation, bytes calldata input) external payable returns (bytes memory) {
        Reservation storage r = _reservations[msg.sender];
        if (!isReservationLive(msg.sender)) revert NotReserved();
        if (keccak256(operation) != r.operationHash) revert WrongOperation();
        if (msg.value != r.value) revert WrongValue(r.value, msg.value);
        r.state = ReservationState.Consumed;
        _clearScope(r.scope);
        emit ReservationConsumed(msg.sender);
        return _perform(operation, input);
    }

    function releaseReservation() external {
        Reservation storage r = _reservations[msg.sender];
        if (r.state != ReservationState.Reserved) return;
        r.state = ReservationState.Released;
        _clearScope(r.scope);
        emit ReservationReleased(msg.sender);
    }

    function _clearScope(bytes32 scope) private {
        if (scopeExecutor[scope] == msg.sender) delete scopeExecutor[scope];
    }

    /// @dev Require owner to control the resource and caller to be that owner or its
    /// authorized operator, and validate the operation and its required call value.
    /// Executor consent has already been checked separately.
    function _authorizeReservation(address owner, address caller, bytes calldata operation, uint256 value)
        internal
        view
        virtual
        returns (bytes32 scope);

    /// @dev Runs after consumption is recorded. A revert restores the reservation.
    function _perform(bytes calldata operation, bytes calldata input) internal virtual returns (bytes memory);
}
