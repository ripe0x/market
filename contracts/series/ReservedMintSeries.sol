// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {SeriesBase} from "../actions/SeriesBase.sol";
import {SeriesAccount} from "../SeriesAccount.sol";
import {ISeriesMarket} from "../ISeriesMarket.sol";
import {ExecutionAccess} from "../MarketTypes.sol";
import {SeriesExecutionContext, UsageMode} from "../SeriesTypes.sol";
import {IReservedMintTarget, MintReservation} from "./IReservedMintTarget.sol";

/// @notice One unit buys one already reserved mint, funded by that unit's fixed ETH reserve.
/// Native secondary prices remain seller proceeds, independently of the refundable reserve.
contract ReservedMintSeries is SeriesBase {
    struct Config {
        address target;
    }

    struct Terms {
        bytes32 targetCodehash;
        uint256 unitPrice;
        uint256 reservedCapacity;
    }

    error InvalidTarget();
    error InvalidInput();
    error UnexpectedValue();
    error ReservationNotEstablished();
    error MintNotEstablished();

    constructor(ISeriesMarket market_) SeriesBase(market_) {}

    function onActivate(address account, bytes calldata config) external override callback returns (bytes memory) {
        SeriesAccount a = _activating(account, config);
        if (a.executionAccess() != ExecutionAccess.OwnerOnly || a.usageMode() != UsageMode.Consumable) {
            revert InvalidPolicy();
        }
        Config memory c = abi.decode(config, (Config));
        if (c.target.code.length == 0) revert InvalidTarget();
        uint256 price = IReservedMintTarget(c.target).unitPrice();
        if (a.refundPerUnit() != price || a.deadline() == 0) revert InvalidPolicy();
        a.call(c.target, 0, abi.encodeCall(IReservedMintTarget.reserve, (a.initialSupply(), a.deadline())));
        MintReservation memory reservation = IReservedMintTarget(c.target).reservation(account);
        if (
            reservation.capacity != a.initialSupply() || reservation.remaining != a.initialSupply()
                || reservation.minted != 0 || reservation.unitPrice != price || reservation.deadline != a.deadline()
                || reservation.released
        ) revert ReservationNotEstablished();
        return abi.encode(Terms(c.target.codehash, price, a.initialSupply()));
    }

    function onExecute(
        SeriesExecutionContext calldata context,
        bytes calldata config,
        bytes calldata terms,
        bytes calldata input
    ) external override callback returns (bytes memory result) {
        SeriesAccount a = _executing(context, config, terms, input);
        if (context.actor != context.holder || context.payer != context.actor) revert NotAuthorized();
        if (context.suppliedValue != 0) revert UnexpectedValue();
        if (input.length != 0) revert InvalidInput();
        Config memory c = abi.decode(config, (Config));
        Terms memory t = abi.decode(terms, (Terms));
        if (c.target.codehash != t.targetCodehash) revert InvalidTarget();
        IReservedMintTarget target = IReservedMintTarget(c.target);
        MintReservation memory beforeReservation = target.reservation(address(a));
        bytes memory response = a.call(
            c.target,
            context.quantity * t.unitPrice,
            abi.encodeCall(IReservedMintTarget.mintReserved, (context.quantity, context.beneficiary))
        );
        uint256[] memory ids = abi.decode(response, (uint256[]));
        MintReservation memory afterReservation = target.reservation(address(a));
        if (
            ids.length != context.quantity || afterReservation.minted != beforeReservation.minted + context.quantity
                || afterReservation.remaining + context.quantity != beforeReservation.remaining
                || afterReservation.capacity != t.reservedCapacity || afterReservation.unitPrice != t.unitPrice
                || afterReservation.deadline != a.deadline() || afterReservation.released
        ) revert MintNotEstablished();
        for (uint256 i; i < ids.length; ++i) {
            if (target.ownerOf(ids[i]) != context.beneficiary) revert MintNotEstablished();
            if (i != 0 && ids[i] <= ids[i - 1]) revert MintNotEstablished();
        }
        return response;
    }

    /// @notice Only already terminal capacity is released. Refund claims remain in the kernel.
    function onRelease(address actor, bytes calldata config, bytes calldata terms, bytes calldata input)
        external
        override
        callback
        returns (bytes memory)
    {
        SeriesAccount a = _releasing(actor, config, terms, input);
        if (input.length != 0) revert InvalidInput();
        Config memory c = abi.decode(config, (Config));
        Terms memory t = abi.decode(terms, (Terms));
        if (c.target.codehash != t.targetCodehash) revert InvalidTarget();
        a.call(c.target, 0, abi.encodeCall(IReservedMintTarget.releaseReservation, ()));
        MintReservation memory reservation = IReservedMintTarget(c.target).reservation(address(a));
        if (!reservation.released || reservation.remaining != 0) revert ReservationNotEstablished();
        return "";
    }
}
