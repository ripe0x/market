// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Market} from "../src/Market.sol";
import {Order} from "../src/Order.sol";
import {IReservedActionTarget} from "../reservations/IReservedActionTarget.sol";
import {ActionBase} from "./ActionBase.sol";

/// @title ReservedAction
/// @notice Executes one operation a target has reserved for the order's address. The promise
/// is the target's: it records the reservation and enforces the executor, operation, deadline,
/// call value and single use. Activation asks the target to reserve the operation for this
/// order on behalf of the issuer, which requires the issuer to have authorized this contract on
/// the target (for Artwork, an ERC721 approval); it then checks the recorded reservation and
/// commits the target's runtime code hash. Execution takes exactly `price`, forwards
/// `targetValue` with the call, checks consumption and credits the rest to the side that did not
/// execute: the issuer when only the owner may execute, otherwise the owner.
///
/// The target code hash does not freeze a proxy target, mutable storage or dependencies.
contract ReservedAction is ActionBase {
    struct Config {
        IReservedActionTarget target;
        bytes operation;
        uint256 price;
        uint256 targetValue;
        /// True: only the order's owner may execute. False: anyone.
        bool ownerOnly;
    }

    event ActionPerformed(address indexed order, address indexed actor, address indexed target, uint256 price);

    error InvalidConfig();
    error ReservationMismatch();
    error TargetChanged();
    error WrongPayment(uint256 expected, uint256 actual);
    error NotConsumed();

    constructor(Market market_) ActionBase(market_) {}

    function configOf(Order order) external view returns (Config memory) {
        return abi.decode(order.config(), (Config));
    }

    function ownerExecutes(Order order) external view returns (bool) {
        return abi.decode(order.config(), (Config)).ownerOnly;
    }

    /// @return abi.encode(bytes32 targetCodehash)
    function onActivate(address order, bytes calldata config) external returns (bytes memory) {
        Order o = _activating(order);
        Config memory c = abi.decode(config, (Config));
        if (address(c.target).code.length == 0 || c.operation.length == 0 || c.targetValue > c.price) {
            revert InvalidConfig();
        }
        c.target.reserve(o.issuer(), order, c.operation, o.deadline(), c.targetValue);
        (bytes32 opHash, uint64 end, uint256 value, IReservedActionTarget.ReservationState s) =
            c.target.reservationOf(order);
        if (
            s != IReservedActionTarget.ReservationState.Reserved || opHash != keccak256(c.operation)
                || end != o.deadline() || value != c.targetValue
        ) revert ReservationMismatch();
        return abi.encode(address(c.target).codehash);
    }

    /// @param input Passed to the target unchanged; the target validates it.
    function onExecute(
        address actor,
        uint256 value,
        bytes calldata config,
        bytes calldata terms,
        bytes calldata input
    ) external returns (bool, bytes memory result) {
        Order o = _executing(actor, value, config, terms);
        Config memory c = abi.decode(config, (Config));
        if (c.ownerOnly) _requireOwner(o, actor);
        if (address(c.target).codehash != abi.decode(terms, (bytes32))) revert TargetChanged();
        if (value != c.price) revert WrongPayment(c.price, value);
        address payee = c.ownerOnly ? o.issuer() : o.owner();
        result = o.call(
            address(c.target),
            c.targetValue,
            abi.encodeCall(IReservedActionTarget.performAction, (c.operation, input))
        );
        (,,, IReservedActionTarget.ReservationState s) = c.target.reservationOf(address(o));
        if (s != IReservedActionTarget.ReservationState.Consumed) revert NotConsumed();
        if (c.price > c.targetValue) o.credit(payee, c.price - c.targetValue);
        emit ActionPerformed(address(o), actor, address(c.target), c.price);
        return (true, result);
    }

    /// @notice Release an ended order's reservation on the target. Anyone may trigger it (through
    /// `Order.release` with the residual as recipient). The committed target code must be unchanged.
    function onRelease(address actor, address recipient, bytes calldata config, bytes calldata terms, bytes calldata)
        external
        returns (bytes memory)
    {
        Order o = _releasing(actor, recipient, config, terms);
        Config memory c = abi.decode(config, (Config));
        if (address(c.target).codehash != abi.decode(terms, (bytes32))) revert TargetChanged();
        o.call(address(c.target), 0, abi.encodeCall(IReservedActionTarget.releaseReservation, ()));
        return "";
    }
}
