// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {ERC1155Holder} from "@openzeppelin/contracts/token/ERC1155/utils/ERC1155Holder.sol";
import {Market} from "../../contracts/Market.sol";
import {ActionAccount} from "../../contracts/ActionAccount.sol";
import {ReservedAction} from "../../contracts/actions/ReservedAction.sol";
import {AccountState, ExecutionAccess, BuyLimits, OwnershipQuote} from "../../contracts/MarketTypes.sol";
import {ReservedSwitchboard} from "./ReservedSwitchboard.sol";

/// @notice An independent application discovers and purchases a configuration change using
/// contract state alone. Callers supply the resource and their spending bound; no signed
/// order, event index or marketplace API supplies the offer or execution payload.
/// The consumer is the executing buyer and keeps the completed receipt. This example
/// deliberately requires exact payment, so it does not retain buyer refund credits.
/// Residual capital belongs to the initiating caller and can be recovered separately.
contract ReservedSwitchConsumer is ERC1155Holder {
    Market public immutable market;
    ReservedAction public immutable reservationModule;
    mapping(address account => address beneficiary) public acquiredFor;

    error NoMatchingAction();
    error WrongPayment(uint256 expected, uint256 actual);
    error OutcomeNotObserved();
    error UnauthorizedRecovery();
    error InvalidModuleBinding();

    constructor(Market market_, ReservedAction reservationModule_) {
        if (
            address(market_).code.length == 0 || address(reservationModule_).code.length == 0
                || address(reservationModule_.market()) != address(market_)
        ) revert InvalidModuleBinding();
        market = market_;
        reservationModule = reservationModule_;
    }

    function acquireAndSet(
        ReservedSwitchboard target,
        bytes32 resource,
        bool desiredValue,
        uint256 maxPurchasePrice,
        uint64 buyerDeadline
    ) external payable returns (ActionAccount account) {
        address candidate = target.scopeExecutor(target.scopeOf(resource));
        if (!market.isAccount(candidate)) revert NoMatchingAction();
        account = ActionAccount(payable(candidate));
        if (account.module() != address(reservationModule) || account.executionAccess() != ExecutionAccess.OwnerOnly) {
            revert NoMatchingAction();
        }

        ReservedAction.Config memory config = abi.decode(account.config(), (ReservedAction.Config));
        if (
            address(config.target) != address(target)
                || keccak256(config.operation) != keccak256(abi.encode(resource, desiredValue))
        ) {
            revert NoMatchingAction();
        }
        OwnershipQuote memory quote = account.quoteOwnershipSale(address(this));
        if (!quote.available) revert NoMatchingAction();
        uint256 requiredPayment = quote.price + config.price;
        if (msg.value != requiredPayment) revert WrongPayment(requiredPayment, msg.value);
        account.buyAndExecute{value: msg.value}(
            BuyLimits(quote.offerHash, maxPurchasePrice, buyerDeadline), config.price, ""
        );
        if (account.state() != AccountState.Completed || target.enabled(resource) != desiredValue) {
            revert OutcomeNotObserved();
        }
        acquiredFor[address(account)] = msg.sender;
    }

    /// @notice Anyone may release residual ETH to the recorded beneficiary. Only that
    /// beneficiary may choose another recipient. Purchase settlement credits remain separate.
    function recoverCapital(ActionAccount account, address recipient) external {
        address beneficiary = acquiredFor[address(account)];
        if (beneficiary == address(0) || (recipient != beneficiary && msg.sender != beneficiary)) {
            revert UnauthorizedRecovery();
        }
        account.withdrawUnallocatedEth(recipient, account.availableCapital());
    }
}
