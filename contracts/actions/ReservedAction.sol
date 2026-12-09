// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {ActionAccount} from "../ActionAccount.sol";
import {IMarket} from "../IMarket.sol";
import {BoundedCall} from "../BoundedCall.sol";
import {AccountState, ExecutionAccess, Payout} from "../MarketTypes.sol";
import {IReservedActionTarget} from "../reservations/IReservedActionTarget.sol";
import {IReservedActionConsent} from "../reservations/IReservedActionConsent.sol";
import {IReservedActionDiscovery} from "../reservations/IReservedActionDiscovery.sol";
import {ActionBase} from "./ActionBase.sol";

/// @notice One target-enforced reserved operation. The target binds executor, operation,
/// deadline and value. Native ownership resale has no charge under this module. Exercise
/// takes exactly price, forwards targetValue, and credits the committed payee rule's remainder.
/// A codehash does not freeze target storage, proxy implementations or external dependencies.
contract ReservedAction is ActionBase {
    bytes32 public constant SCHEMA_ID = keccak256("market.reserved-operation.config.1");
    uint256 private constant DISCOVERY_GAS = 100_000;

    struct Config {
        IReservedActionTarget target;
        bytes operation;
        uint256 price;
        uint256 targetValue;
    }

    struct ReservationView {
        Config config;
        AccountState state;
        bool active;
        uint64 deadline;
        ExecutionAccess executionAccess;
        address payee;
        bool targetCodeMatches;
        bool reservationKnown;
        bytes32 reservedOperationHash;
        uint64 reservedDeadline;
        uint256 reservedValue;
        IReservedActionTarget.ReservationState reservationState;
    }

    error InvalidConfig();
    error InvalidInput();
    error ReservationMismatch();
    error TargetChanged();
    error WrongPayment(uint256 expected, uint256 actual);
    error NotConsumed();
    error NotReleased();

    event ActionPerformed(address indexed account, address indexed actor, address indexed target, uint256 price);
    event ReservationCleanup(
        address indexed account, address indexed target, IReservedActionTarget.ReservationState state
    );

    constructor(IMarket market_) ActionBase(market_) {}

    function configOf(address account) external view returns (Config memory) {
        return abi.decode(_read(account).config(), (Config));
    }

    /// @notice Reservation failure is explicit in reservationKnown. Fixed account terms remain
    /// readable. OwnerOnly credits the issuer; ModuleControlled credits the controller at exercise.
    function viewOf(address account) external view returns (ReservationView memory v) {
        ActionAccount a = _read(account);
        v.config = abi.decode(a.config(), (Config));
        v.state = a.state();
        v.active = a.isActive();
        v.deadline = a.deadline();
        v.executionAccess = a.executionAccess();
        v.payee = v.executionAccess == ExecutionAccess.OwnerOnly
            ? a.issuer()
            : (v.active ? a.controller() : a.closingHolder());
        bytes memory terms = a.activationTerms();
        v.targetCodeMatches = terms.length == 32 && address(v.config.target).codehash == abi.decode(terms, (bytes32));
        (v.reservationKnown, v.reservedOperationHash, v.reservedDeadline, v.reservedValue, v.reservationState) =
            _reservation(v.config.target, account);
    }

    /// @notice Authenticate a discoverable target's current scope pointer against this fixed
    /// Market and module. Zero means no matching live entitlement; failed target reads revert.
    /// The target defines scope derivation. A consumer must also check the desired operation.
    function accountForScope(IReservedActionTarget target, bytes32 scope) external view returns (address account) {
        (bool ok, bytes memory data) = BoundedCall.query(
            address(target), abi.encodeCall(IReservedActionDiscovery.scopeExecutor, (scope)), DISCOVERY_GAS, 32
        );
        if (!ok || data.length != 32) revert DiscoveryUnavailable();
        uint256 rawCandidate;
        assembly ("memory-safe") { rawCandidate := mload(add(data, 0x20)) }
        if (rawCandidate > type(uint160).max) revert DiscoveryUnavailable();
        account = address(uint160(rawCandidate));
        if (!market.isAccount(account)) return address(0);
        ActionAccount a = ActionAccount(payable(account));
        if (a.module() != address(this) || !a.isActive()) return address(0);
        Config memory c = abi.decode(a.config(), (Config));
        if (c.target != target) return address(0);
        bytes memory terms = a.activationTerms();
        if (terms.length != 32 || address(target).codehash != abi.decode(terms, (bytes32))) return address(0);
        (bool known, bytes32 operationHash, uint64 end, uint256 value, IReservedActionTarget.ReservationState s) =
            _reservation(target, account);
        if (!known) revert DiscoveryUnavailable();
        if (
            s != IReservedActionTarget.ReservationState.Reserved || operationHash != keccak256(c.operation)
                || end != a.deadline() || value != c.targetValue
        ) return address(0);
    }

    /// @notice Quotes and settlement require the exact current grant and committed target code.
    /// Ownership resale has no deduction. Present backing does not guarantee a future outcome.
    function ownershipSalePayouts(address account, address seller, address, uint256, bytes calldata)
        external
        view
        override
        returns (Payout[] memory payouts)
    {
        ActionAccount a = _read(account);
        _requireSeller(a, seller);
        Config memory c = abi.decode(a.config(), (Config));
        _requireTarget(c, a.activationTerms());
        _requireReservation(c, a, IReservedActionTarget.ReservationState.Reserved);
        return new Payout[](0);
    }

    /// @notice The account first consents to the exact request. The module then reserves as
    /// the issuer's authorized operator. Targets must implement IReservedActionConsent.
    /// @return terms abi.encode(bytes32 targetCodehash).
    function onActivate(address account, bytes calldata config) external callback returns (bytes memory terms) {
        ActionAccount a = _activating(account, config);
        _requireCancelableHolderRecovery(a);
        Config memory c = abi.decode(config, (Config));
        if (address(c.target).code.length == 0 || c.operation.length == 0 || c.targetValue > c.price) {
            revert InvalidConfig();
        }
        a.call(
            address(c.target),
            0,
            abi.encodeCall(
                IReservedActionConsent.approveReservation,
                (a.issuer(), address(this), keccak256(c.operation), a.deadline(), c.targetValue)
            )
        );
        c.target.reserve(a.issuer(), account, c.operation, a.deadline(), c.targetValue);
        _requireReservation(c, a, IReservedActionTarget.ReservationState.Reserved);
        return abi.encode(address(c.target).codehash);
    }

    /// @param input Target-validated dynamic input to the exact committed performAction method.
    /// @return complete True after the exact reservation has been consumed.
    /// @return result Raw call returndata, including the ABI encoding of the target's bytes return value.
    function onExecute(
        address actor,
        uint256 suppliedValue,
        bytes calldata config,
        bytes calldata terms,
        bytes calldata input
    ) external callback returns (bool complete, bytes memory result) {
        ActionAccount a = _executing(actor, suppliedValue, config, terms, input);
        Config memory c = abi.decode(config, (Config));
        if (a.executionAccess() == ExecutionAccess.OwnerOnly) _requireOwner(a, actor);
        _requireTarget(c, terms);
        if (suppliedValue != c.price) revert WrongPayment(c.price, suppliedValue);
        _requireReservation(c, a, IReservedActionTarget.ReservationState.Reserved);
        address payee = a.executionAccess() == ExecutionAccess.OwnerOnly ? a.issuer() : a.controller();
        result = a.call(
            address(c.target), c.targetValue, abi.encodeCall(IReservedActionTarget.performAction, (c.operation, input))
        );
        _requireReservation(c, a, IReservedActionTarget.ReservationState.Consumed);
        _credit(a, payee, c.price - c.targetValue);
        emit ActionPerformed(address(a), actor, address(c.target), c.price);
        return (true, result);
    }

    /// @notice Anyone may trigger the committed target's idempotent reservation release after
    /// closure. The cleanup event reports the observed state, including earlier consumption
    /// or release. Empty input only; no asset destination is selected by this module.
    function onRelease(address actor, bytes calldata config, bytes calldata terms, bytes calldata input)
        external
        callback
        returns (bytes memory result)
    {
        ActionAccount a = _releasing(actor, config, terms, input);
        if (input.length != 0) revert InvalidInput();
        Config memory c = abi.decode(config, (Config));
        _requireTarget(c, terms);
        a.call(address(c.target), 0, abi.encodeCall(IReservedActionTarget.releaseReservation, ()));
        (bool known,,,, IReservedActionTarget.ReservationState s) = _reservation(c.target, address(a));
        if (!known || s == IReservedActionTarget.ReservationState.Reserved) revert NotReleased();
        emit ReservationCleanup(address(a), address(c.target), s);
        return abi.encode(s);
    }

    function _requireTarget(Config memory c, bytes memory terms) private view {
        if (address(c.target).codehash != abi.decode(terms, (bytes32))) revert TargetChanged();
    }

    function _requireReservation(Config memory c, ActionAccount a, IReservedActionTarget.ReservationState expected)
        private
        view
    {
        (bool known, bytes32 operationHash, uint64 end, uint256 value, IReservedActionTarget.ReservationState s) =
            _reservation(c.target, address(a));
        if (!known || operationHash != keccak256(c.operation) || end != a.deadline() || value != c.targetValue) {
            revert ReservationMismatch();
        }
        if (s != expected) {
            if (expected == IReservedActionTarget.ReservationState.Consumed) revert NotConsumed();
            revert ReservationMismatch();
        }
    }

    function _reservation(IReservedActionTarget target, address account)
        private
        view
        returns (bool known, bytes32 operationHash, uint64 end, uint256 value, IReservedActionTarget.ReservationState s)
    {
        (bool ok, bytes memory data) = BoundedCall.query(
            address(target), abi.encodeCall(IReservedActionTarget.reservationOf, (account)), DISCOVERY_GAS, 128
        );
        if (!ok || data.length != 128) return (false, bytes32(0), 0, 0, IReservedActionTarget.ReservationState.None);
        uint256 rawEnd;
        uint256 rawState;
        assembly ("memory-safe") {
            operationHash := mload(add(data, 0x20))
            rawEnd := mload(add(data, 0x40))
            value := mload(add(data, 0x60))
            rawState := mload(add(data, 0x80))
        }
        if (rawEnd > type(uint64).max || rawState > uint256(IReservedActionTarget.ReservationState.Released)) {
            return (false, bytes32(0), 0, 0, IReservedActionTarget.ReservationState.None);
        }
        return (true, operationHash, uint64(rawEnd), value, IReservedActionTarget.ReservationState(rawState));
    }
}
