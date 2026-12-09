// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {IERC165} from "@openzeppelin/contracts/utils/introspection/IERC165.sol";
import {IReservedActionTarget} from "../../../contracts/reservations/IReservedActionTarget.sol";
import {IReservedActionConsent} from "../../../contracts/reservations/IReservedActionConsent.sol";
import {IReservedActionDiscovery} from "../../../contracts/reservations/IReservedActionDiscovery.sol";

/// @dev Local fixture that omits one required state transition while returning normally.
/// Exposes the reservation and switch reads used by the production module and consumer.
contract ReservationPostconditionTarget is IReservedActionTarget, IReservedActionConsent, IReservedActionDiscovery {
    enum Mode {
        UpdateWithoutConsumption,
        ConsumeWithoutUpdate
    }

    struct Reservation {
        bytes32 operationHash;
        uint64 deadline;
        uint256 value;
        ReservationState state;
    }

    address public immutable owner;
    address public immutable operator;
    bytes32 public immutable resource;
    Mode public immutable mode;
    mapping(address executor => Reservation) private _reservations;
    mapping(address executor => bytes32 requestHash) public override reservationApproval;
    mapping(bytes32 scope => address executor) public override scopeExecutor;
    mapping(bytes32 resource => bool) public enabled;
    mapping(bytes32 resource => uint256) public totalValueReceived;

    error FixtureMismatch();

    constructor(address owner_, address operator_, bytes32 resource_, Mode mode_) {
        owner = owner_;
        operator = operator_;
        resource = resource_;
        mode = mode_;
    }

    function supportsInterface(bytes4 id) external pure override returns (bool) {
        return id == type(IERC165).interfaceId || id == type(IReservedActionTarget).interfaceId
            || id == type(IReservedActionConsent).interfaceId || id == type(IReservedActionDiscovery).interfaceId;
    }

    function scopeOf(bytes32 resource_) public pure returns (bytes32) {
        return keccak256(abi.encode("RESERVED_SWITCHBOARD_CONFIGURATION", resource_));
    }

    function approveReservation(
        address owner_,
        address operator_,
        bytes32 operationHash,
        uint64 deadline,
        uint256 value
    ) external override {
        reservationApproval[msg.sender] = keccak256(abi.encode(owner_, operator_, operationHash, deadline, value));
    }

    function clearReservationApproval() external override {
        delete reservationApproval[msg.sender];
    }

    function reserve(address owner_, address executor, bytes calldata operation, uint64 deadline, uint256 value)
        external
        override
    {
        (bytes32 resource_,) = abi.decode(operation, (bytes32, bool));
        if (
            owner_ != owner || msg.sender != operator || resource_ != resource || executor == address(0)
                || reservationApproval[executor]
                    != keccak256(abi.encode(owner_, msg.sender, keccak256(operation), deadline, value))
                || _reservations[executor].state != ReservationState.None
                || scopeExecutor[scopeOf(resource)] != address(0) || (deadline != 0 && deadline <= block.timestamp)
        ) revert FixtureMismatch();
        delete reservationApproval[executor];
        _reservations[executor] = Reservation(keccak256(operation), deadline, value, ReservationState.Reserved);
        scopeExecutor[scopeOf(resource)] = executor;
    }

    function reservationOf(address executor)
        external
        view
        override
        returns (bytes32 operationHash, uint64 deadline, uint256 value, ReservationState state)
    {
        Reservation storage r = _reservations[executor];
        return (r.operationHash, r.deadline, r.value, r.state);
    }

    function isReservationLive(address executor) public view returns (bool) {
        Reservation storage r = _reservations[executor];
        return r.state == ReservationState.Reserved && (r.deadline == 0 || block.timestamp < r.deadline);
    }

    function performAction(bytes calldata operation, bytes calldata input)
        external
        payable
        override
        returns (bytes memory)
    {
        Reservation storage r = _reservations[msg.sender];
        if (
            !isReservationLive(msg.sender) || keccak256(operation) != r.operationHash || msg.value != r.value
                || input.length != 0
        ) revert FixtureMismatch();
        (bytes32 resource_, bool desiredValue) = abi.decode(operation, (bytes32, bool));
        totalValueReceived[resource_] += msg.value;
        if (mode == Mode.UpdateWithoutConsumption) {
            enabled[resource_] = desiredValue;
        } else {
            r.state = ReservationState.Consumed;
            delete scopeExecutor[scopeOf(resource_)];
        }
        return abi.encode(desiredValue);
    }

    function releaseReservation() external override {
        Reservation storage r = _reservations[msg.sender];
        if (r.state != ReservationState.Reserved) return;
        r.state = ReservationState.Released;
        if (scopeExecutor[scopeOf(resource)] == msg.sender) delete scopeExecutor[scopeOf(resource)];
    }
}
