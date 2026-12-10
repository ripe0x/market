// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {SeriesBase} from "../../../contracts/actions/SeriesBase.sol";
import {SeriesAccount} from "../../../contracts/SeriesAccount.sol";
import {ISeriesMarket} from "../../../contracts/ISeriesMarket.sol";
import {SeriesExecutionContext} from "../../../contracts/SeriesTypes.sol";
import {ExecutionAccess, Payout} from "../../../contracts/MarketTypes.sol";

/// @dev Local functional target. Rejection models an unavailable resource, not a live target.
contract SeriesCounter {
    bool public rejecting;
    uint256 public calls;
    uint256 public performed;
    address public lastCaller;
    address public lastBeneficiary;
    uint256 public received;

    error ResourceUnavailable();

    function setRejecting(bool value) external {
        rejecting = value;
    }

    function perform(address beneficiary, uint256 amount) external payable {
        if (rejecting) revert ResourceUnavailable();
        ++calls;
        performed += amount;
        received += msg.value;
        lastCaller = msg.sender;
        lastBeneficiary = beneficiary;
    }
}

/// @dev Fixed typed test operation, authenticated through the production module base.
contract SeriesProbe is SeriesBase {
    struct Config {
        address target;
        uint256 unitSpend;
        bool publicFulfillment;
        uint256 publicUnitValue;
        uint256 saleBps;
        address saleRecipient;
    }

    mapping(address account => uint256) public executions;
    mapping(address account => uint256) public observedCapital;
    mapping(address account => uint256) public observedLiability;
    mapping(address account => address) public observedHolder;
    mapping(address account => address) public observedActor;
    mapping(address account => address) public observedPayer;

    error InvalidCondition();

    constructor(ISeriesMarket market_) SeriesBase(market_) {}

    function onActivate(address account, bytes calldata config) external override callback returns (bytes memory) {
        SeriesAccount a = _activating(account, config);
        Config memory c = abi.decode(config, (Config));
        if (c.target.code.length == 0 || c.saleBps > 10_000) revert InvalidPolicy();
        if (a.executionAccess() != (c.publicFulfillment ? ExecutionAccess.ModuleControlled : ExecutionAccess.OwnerOnly))
        {
            revert InvalidPolicy();
        }
        return abi.encode(keccak256(config));
    }

    function onExecute(
        SeriesExecutionContext calldata context,
        bytes calldata config,
        bytes calldata terms,
        bytes calldata input
    ) external override callback returns (bytes memory) {
        SeriesAccount a = _executing(context, config, terms, input);
        Config memory c = abi.decode(config, (Config));
        if (input.length != 0) revert InvalidCondition();
        if (c.publicFulfillment) {
            if (context.beneficiary != context.holder || context.suppliedValue != c.publicUnitValue * context.quantity)
            {
                revert InvalidCondition();
            }
        }
        observedCapital[address(a)] = a.availableCapital();
        observedLiability[address(a)] = a.refundLiability();
        observedHolder[address(a)] = context.holder;
        observedActor[address(a)] = context.actor;
        observedPayer[address(a)] = context.payer;
        ++executions[address(a)];
        a.call(
            c.target,
            c.unitSpend * context.quantity,
            abi.encodeCall(SeriesCounter.perform, (context.beneficiary, context.quantity))
        );
        return abi.encode(context.quantity);
    }

    function onRelease(address actor, bytes calldata config, bytes calldata terms, bytes calldata input)
        external
        override
        callback
        returns (bytes memory)
    {
        _releasing(actor, config, terms, input);
        return "";
    }

    function quantitySalePayouts(
        address account,
        address seller,
        address,
        uint256 amount,
        uint256 price,
        bytes calldata
    ) external view override returns (Payout[] memory payouts) {
        SeriesAccount a = _read(account);
        if (seller == address(0) || amount == 0 || amount > a.balanceOf(seller)) revert NotAuthorized();
        Config memory c = abi.decode(a.config(), (Config));
        payouts = new Payout[](c.saleBps == 0 ? 0 : 1);
        if (payouts.length != 0) payouts[0] = Payout(c.saleRecipient, price * c.saleBps / 10_000);
    }
}
