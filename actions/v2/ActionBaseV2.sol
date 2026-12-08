// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {IERC165} from "@openzeppelin/contracts/utils/introspection/IERC165.sol";
import {ActionAccountV2} from "../../src/v2/ActionAccountV2.sol";
import {IMarketV2} from "../../src/v2/IMarketV2.sol";
import {IActionModule, IActionRoyaltyV2} from "../../src/v2/IActionModule.sol";
import {AccountState, AccountPhase, ExecutionAccess, EthRecoveryMode, Payout} from "../../src/v2/MarketTypes.sol";

/// @notice Common authentication for this generation's first party modules. The accepted
/// Market is fixed at deployment. A callback's arguments confer no authority on their own.
abstract contract ActionBaseV2 is IActionModule, IActionRoyaltyV2, IERC165 {
    IMarketV2 public immutable market;

    bytes32 private constant CALLBACK_NAMESPACE = keccak256("market.v2.module.callback");

    error NotAuthorized();
    error CallbackBusy();
    error InvalidPolicy();
    error InvalidRecipient();
    error DiscoveryUnavailable();

    constructor(IMarketV2 market_) {
        if (address(market_).code.length == 0) revert NotAuthorized();
        market = market_;
    }

    /// @dev Authenticate the caller before deriving its guard key. The same module remains
    /// callable by a different account while this account's callback is running.
    modifier callback() {
        _read(msg.sender);
        bytes32 slot = keccak256(abi.encode(CALLBACK_NAMESPACE, msg.sender));
        bool entered;
        assembly ("memory-safe") { entered := tload(slot) }
        if (entered) revert CallbackBusy();
        assembly ("memory-safe") { tstore(slot, 1) }
        _;
        assembly ("memory-safe") { tstore(slot, 0) }
    }

    function supportsInterface(bytes4 interfaceId) external pure virtual returns (bool) {
        return interfaceId == type(IActionModule).interfaceId || interfaceId == type(IActionRoyaltyV2).interfaceId
            || interfaceId == type(IERC165).interfaceId;
    }

    /// @notice Explicit default: resale of a position allocates no module payouts.
    /// Views authenticate the binding, but do not require an idle account or a current offer.
    function ownershipSalePayouts(address account, address seller, address, uint256, bytes calldata)
        external
        view
        virtual
        returns (Payout[] memory payouts)
    {
        ActionAccountV2 a = _read(account);
        _requireSeller(a, seller);
        return new Payout[](0);
    }

    /// @notice Explicit compatibility policy, separate from native ownership settlement.
    function ownershipRoyalty(address account, uint256)
        external
        view
        virtual
        returns (address receiver, uint256 amount)
    {
        _read(account);
        return (address(0), 0);
    }

    function _read(address account) internal view returns (ActionAccountV2 a) {
        if (!market.isAccount(account)) revert NotAuthorized();
        a = ActionAccountV2(payable(account));
        if (a.market() != address(market) || a.module() != address(this)) revert NotAuthorized();
    }

    function _activating(address account, bytes calldata config) internal view returns (ActionAccountV2 a) {
        if (account != msg.sender) revert NotAuthorized();
        a = _read(msg.sender);
        if (
            a.phase() != AccountPhase.Activating || a.state() != AccountState.None || a.actor() != a.issuer()
                || a.suppliedValue() != a.activationValue() || a.activationOwner() == address(0)
                || a.inputHash() != keccak256(config) || keccak256(config) != keccak256(a.config())
        ) revert NotAuthorized();
    }

    function _executing(address actor, uint256 value, bytes calldata config, bytes calldata terms, bytes calldata input)
        internal
        view
        returns (ActionAccountV2 a)
    {
        a = _read(msg.sender);
        if (
            a.phase() != AccountPhase.Executing || !a.isActive() || a.actor() != actor || a.suppliedValue() != value
                || a.inputHash() != keccak256(input)
        ) revert NotAuthorized();
        _matches(a, config, terms);
    }

    function _releasing(address actor, bytes calldata config, bytes calldata terms, bytes calldata input)
        internal
        view
        returns (ActionAccountV2 a)
    {
        a = _read(msg.sender);
        AccountState s = a.state();
        if (
            a.phase() != AccountPhase.Releasing || a.actor() != actor || a.suppliedValue() != 0
                || a.inputHash() != keccak256(input)
                || (s != AccountState.Completed && s != AccountState.Canceled && s != AccountState.Expired)
        ) revert NotAuthorized();
        _matches(a, config, terms);
    }

    function _matches(ActionAccountV2 a, bytes calldata config, bytes calldata terms) private view {
        if (keccak256(config) != keccak256(a.config()) || keccak256(terms) != a.activationTermsHash()) {
            revert NotAuthorized();
        }
    }

    function _requirePolicies(ActionAccountV2 a, ExecutionAccess access) internal view {
        if (a.executionAccess() != access) revert InvalidPolicy();
        _requireCancelableHolderRecovery(a);
    }

    function _requireCancelableHolderRecovery(ActionAccountV2 a) internal view {
        if (
            !a.holderMayCancel() || a.ethRecoveryMode() != EthRecoveryMode.HolderAtClose
                || a.fixedEthRecoveryBeneficiary() != address(0)
        ) revert InvalidPolicy();
    }

    function _requireOwner(ActionAccountV2 a, address actor) internal view {
        if (a.controller() != actor) revert NotAuthorized();
    }

    function _requireSeller(ActionAccountV2 a, address seller) internal view {
        if (seller == address(0) || a.controller() != seller) revert NotAuthorized();
    }

    function _credit(ActionAccountV2 a, address beneficiary, uint256 amount) internal {
        if (amount != 0) a.credit(beneficiary, amount);
    }

    /// @dev Terminal asset entitlement belongs to the frozen holder. A different caller may
    /// trigger fixed destination cleanup, but only that holder may redirect the asset.
    function _cleanupRecipient(ActionAccountV2 a, address actor, bytes calldata input)
        internal
        view
        returns (address recipient)
    {
        address beneficiary = a.closingHolder();
        if (input.length == 0) {
            recipient = beneficiary;
        } else {
            if (input.length != 32) revert InvalidRecipient();
            recipient = abi.decode(input, (address));
        }
        if (actor != beneficiary && recipient != beneficiary) revert NotAuthorized();
        if (recipient == address(0) || recipient == address(a)) revert InvalidRecipient();
    }
}
