// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {ActionAccount} from "../ActionAccount.sol";
import {IMarket} from "../IMarket.sol";
import {AccountPhase, ExecutionAccess} from "../MarketTypes.sol";
import {ExecutionIdentity, ExecutionProfileConfig, ExecutionProfileInput} from "./ExecutionProfileTypes.sol";
import {IProfiledOperation} from "./IProfiledOperation.sol";

/// @notice A fixed typed executor shared by compatible accounts of one committed module.
/// It accepts only the genuine active account callback, never arbitrary target calldata.
contract SharedActionExecutor {
    IMarket public immutable market;
    address public immutable module;

    error NotAuthorized();
    error InvalidRequest();

    constructor(IMarket market_, address module_) {
        market = market_;
        module = module_;
    }

    function performMarketOperation(uint256 choice) external payable returns (bytes32 receipt) {
        if (!market.isAccount(msg.sender)) revert NotAuthorized();
        ActionAccount account = ActionAccount(payable(msg.sender));
        if (
            account.market() != address(market) || account.module() != module
                || account.phase() != AccountPhase.Executing || !account.isActive()
                || account.executionAccess() != ExecutionAccess.OwnerOnly || account.holder() != account.controller()
                || account.actor() != account.holder() || account.payer() != account.actor()
                || account.inputHash() != keccak256(abi.encode(ExecutionProfileInput(choice)))
        ) revert NotAuthorized();
        ExecutionProfileConfig memory config = abi.decode(account.config(), (ExecutionProfileConfig));
        if (
            config.identity != ExecutionIdentity.SharedExecutor || msg.value != config.executionValue
                || account.suppliedValue() != msg.value || choice > config.maxChoice
                || account.beneficiary() == address(0)
        ) revert InvalidRequest();
        // The forwarded account comes from the authenticated callback, never user input.
        return IProfiledOperation(config.target).perform{value: msg.value}(
            msg.sender, config.operation, choice, account.beneficiary()
        );
    }
}
