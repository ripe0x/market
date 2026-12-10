// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {SeriesBase} from "../actions/SeriesBase.sol";
import {SeriesAccount} from "../SeriesAccount.sol";
import {ISeriesMarket} from "../ISeriesMarket.sol";
import {ExecutionAccess} from "../MarketTypes.sol";
import {SeriesExecutionContext, UsageMode} from "../SeriesTypes.sol";
import {ILicensedArtworkTarget} from "./ILicensedArtworkTarget.sol";

/// @notice Holding one license permits repeated updates; no unit burns or receipt is minted.
/// Several license units convey equal access, not a larger share of funds or governance.
contract ReusableLicenseSeries is SeriesBase {
    struct Config {
        address target;
        bytes32 artwork;
    }

    error InvalidTarget();
    error InvalidInput();
    error UnexpectedValue();
    error UpdateNotEstablished();

    constructor(ISeriesMarket market_) SeriesBase(market_) {}

    function onActivate(address account, bytes calldata config) external override callback returns (bytes memory) {
        SeriesAccount a = _activating(account, config);
        if (
            a.executionAccess() != ExecutionAccess.OwnerOnly || a.usageMode() != UsageMode.Reusable
                || a.refundPerUnit() != 0
        ) revert InvalidPolicy();
        Config memory c = abi.decode(config, (Config));
        if (c.target.code.length == 0 || c.artwork == bytes32(0)) revert InvalidTarget();
        a.call(c.target, 0, abi.encodeCall(ILicensedArtworkTarget.authorizeSeries, (c.artwork)));
        if (ILicensedArtworkTarget(c.target).licenseSeries(c.artwork) != account) revert InvalidTarget();
        return abi.encode(c.target.codehash);
    }

    function onExecute(
        SeriesExecutionContext calldata context,
        bytes calldata config,
        bytes calldata terms,
        bytes calldata input
    ) external override callback returns (bytes memory result) {
        SeriesAccount a = _executing(context, config, terms, input);
        if (context.actor != context.holder || context.payer != context.actor) revert NotAuthorized();
        if (context.quantity != 1 || input.length != 32) revert InvalidInput();
        if (context.suppliedValue != 0) revert UnexpectedValue();
        Config memory c = abi.decode(config, (Config));
        if (c.target.codehash != abi.decode(terms, (bytes32))) revert InvalidTarget();
        bytes32 value = abi.decode(input, (bytes32));
        ILicensedArtworkTarget target = ILicensedArtworkTarget(c.target);
        uint256 beforeRevision = target.updateCount(c.artwork);
        result = a.call(
            c.target,
            0,
            abi.encodeCall(
                ILicensedArtworkTarget.updateArtwork, (c.artwork, value, context.holder, context.beneficiary)
            )
        );
        if (
            result.length != 32 || abi.decode(result, (uint256)) != beforeRevision + 1
                || target.updateCount(c.artwork) != beforeRevision + 1 || target.currentValue(c.artwork) != value
        ) revert UpdateNotEstablished();
    }

    function onRelease(address actor, bytes calldata config, bytes calldata terms, bytes calldata input)
        external
        override
        callback
        returns (bytes memory)
    {
        _releasing(actor, config, terms, input);
        if (input.length != 0) revert InvalidInput();
        return "";
    }
}
