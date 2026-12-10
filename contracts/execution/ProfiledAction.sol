// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {ActionAccount} from "../ActionAccount.sol";
import {IMarket} from "../IMarket.sol";
import {ExecutionAccess} from "../MarketTypes.sol";
import {ActionBase} from "../actions/ActionBase.sol";
import {
    ExecutionIdentity,
    ExecutionProfileConfig,
    ExecutionProfileInput,
    ExecutionProfileReceipt
} from "./ExecutionProfileTypes.sol";
import {IProfiledOperation, IScopedActionWallet} from "./IProfiledOperation.sol";
import {SharedActionExecutor} from "./SharedActionExecutor.sol";

/// @notice Holder controlled typed operations with an immutable execution identity policy.
/// Target state and permission rules remain external dependencies, not protocol certification.
contract ProfiledAction is ActionBase {
    SharedActionExecutor public immutable sharedExecutor;

    error InvalidProfile();
    error InvalidInput();
    error UnsupportedWallet();
    error UnexpectedValue();
    error OperationNotEstablished();

    constructor(IMarket market_) ActionBase(market_) {
        sharedExecutor = new SharedActionExecutor(market_, address(this));
    }

    /// @notice Current resolved caller plus all immutable operation and funding terms.
    /// For HolderWallet, an address is a candidate only; its explicit authorization is also required.
    function executionProfile(address account_)
        external
        view
        returns (ExecutionProfileConfig memory config, address executor)
    {
        ActionAccount account = _read(account_);
        config = abi.decode(account.config(), (ExecutionProfileConfig));
        executor = _executor(account, config.identity);
    }

    function onActivate(address account_, bytes calldata config_) external override callback returns (bytes memory) {
        ActionAccount account = _activating(account_, config_);
        if (account.executionAccess() != ExecutionAccess.OwnerOnly) revert InvalidPolicy();
        ExecutionProfileConfig memory config = abi.decode(config_, (ExecutionProfileConfig));
        if (config.target.code.length == 0 || config.operation == bytes32(0)) revert InvalidProfile();
        // Target authorization may be established separately. Activation certifies no capacity.
        return abi.encode(keccak256("MARKET_TYPED_PROFILE_V2"), keccak256(config_));
    }

    function onExecute(
        address actor,
        uint256 value,
        bytes calldata config_,
        bytes calldata terms,
        bytes calldata input_
    ) external override callback returns (bool complete, bytes memory result) {
        ActionAccount account = _executing(actor, value, config_, terms, input_);
        _requireOwner(account, actor);
        if (account.holder() != actor || account.payer() != actor) revert NotAuthorized();
        ExecutionProfileConfig memory config = abi.decode(config_, (ExecutionProfileConfig));
        if (input_.length != 32) revert InvalidInput();
        ExecutionProfileInput memory input = abi.decode(input_, (ExecutionProfileInput));
        if (input.choice > config.maxChoice || account.beneficiary() == address(0)) revert InvalidInput();
        if (value != config.executionValue) revert UnexpectedValue();

        address executor = _executor(account, config.identity);
        if (config.identity == ExecutionIdentity.HolderWallet && executor.code.length == 0) revert UnsupportedWallet();
        (uint256 previousCount,) =
            IProfiledOperation(config.target).executionState(address(account), config.operation, executor);
        bytes memory response;
        if (config.identity == ExecutionIdentity.Account) {
            response = account.call(
                config.target,
                value,
                abi.encodeCall(
                    IProfiledOperation.perform,
                    (address(account), config.operation, input.choice, account.beneficiary())
                )
            );
        } else {
            response = account.call(
                executor, value, abi.encodeCall(IScopedActionWallet.performMarketOperation, (input.choice))
            );
        }

        (uint256 count, bytes32 recorded) =
            IProfiledOperation(config.target).executionState(address(account), config.operation, executor);
        bytes32 expected = ExecutionProfileReceipt.hash(
            config.target,
            address(account),
            config.operation,
            executor,
            account.beneficiary(),
            input.choice,
            previousCount + 1,
            value
        );
        if (
            response.length != 32 || abi.decode(response, (bytes32)) != expected || recorded != expected
                || count != previousCount + 1
        ) revert OperationNotEstablished();
        return (config.completeOnSuccess, abi.encode(expected));
    }

    function onRelease(address actor, bytes calldata config_, bytes calldata terms, bytes calldata input)
        external
        override
        callback
        returns (bytes memory)
    {
        _releasing(actor, config_, terms, input);
        if (input.length != 0) revert InvalidInput();
        return "";
    }

    function _executor(ActionAccount account, ExecutionIdentity identity) private view returns (address) {
        if (identity == ExecutionIdentity.Account) return address(account);
        if (identity == ExecutionIdentity.SharedExecutor) return address(sharedExecutor);
        return account.controller();
    }
}
