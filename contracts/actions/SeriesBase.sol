// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {IERC165} from "@openzeppelin/contracts/utils/introspection/IERC165.sol";
import {SeriesAccount} from "../SeriesAccount.sol";
import {ISeriesMarket} from "../ISeriesMarket.sol";
import {ISeriesModule} from "../ISeriesModule.sol";
import {IActionRoyalty} from "../IActionModule.sol";
import {SeriesExecutionContext} from "../SeriesTypes.sol";
import {AccountState, AccountPhase, Payout} from "../MarketTypes.sol";

/// @notice Complete callback authentication for permissionless first party series modules.
/// Binding proves provenance, not module safety. Resource authorization remains target policy.
abstract contract SeriesBase is ISeriesModule, IActionRoyalty, IERC165 {
    ISeriesMarket public immutable market;
    bytes32 private constant CALLBACK_NAMESPACE = keccak256("market.series.module.callback");

    error NotAuthorized();
    error CallbackBusy();
    error InvalidPolicy();
    error InvalidRecipient();

    constructor(ISeriesMarket market_) {
        if (address(market_).code.length == 0) revert NotAuthorized();
        market = market_;
    }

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

    function supportsInterface(bytes4 id) external pure virtual returns (bool) {
        return id == type(ISeriesModule).interfaceId || id == type(IActionRoyalty).interfaceId
            || id == type(IERC165).interfaceId;
    }

    /// @notice The base resale policy takes no deductions. A type may commit another policy.
    function quantitySalePayouts(address account, address seller, address, uint256 amount, uint256, bytes calldata)
        external
        view
        virtual
        returns (Payout[] memory payouts)
    {
        SeriesAccount a = _read(account);
        if (seller == address(0) || amount == 0 || amount > a.balanceOf(seller)) revert NotAuthorized();
        return new Payout[](0);
    }

    /// @notice Explicit outside-market royalty policy, independent of native settlement.
    function ownershipRoyalty(address account, uint256)
        external
        view
        virtual
        returns (address receiver, uint256 amount)
    {
        _read(account);
        return (address(0), 0);
    }

    function _read(address account) internal view returns (SeriesAccount a) {
        if (!market.isSeries(account)) revert NotAuthorized();
        a = SeriesAccount(payable(account));
        if (a.market() != address(market) || a.module() != address(this)) revert NotAuthorized();
    }

    function _activating(address account, bytes calldata config) internal view returns (SeriesAccount a) {
        if (account != msg.sender) revert NotAuthorized();
        a = _read(account);
        if (
            a.phase() != AccountPhase.Activating || a.state() != AccountState.None || a.actor() != a.issuer()
                || a.payer() != a.issuer() || a.suppliedValue() != a.activationValue()
                || a.activationOwner() == address(0) || a.inputHash() != keccak256(config)
                || keccak256(config) != keccak256(a.config())
        ) revert NotAuthorized();
    }

    function _executing(
        SeriesExecutionContext calldata context,
        bytes calldata config,
        bytes calldata terms,
        bytes calldata input
    ) internal view returns (SeriesAccount a) {
        a = _read(msg.sender);
        if (
            a.phase() != AccountPhase.Executing || !a.isActive() || context.holder == address(0)
                || context.actor == address(0) || context.payer == address(0) || context.beneficiary == address(0)
                || context.quantity == 0 || a.inputHash() != keccak256(input)
                || keccak256(abi.encode(context)) != keccak256(abi.encode(a.executionContext()))
        ) revert NotAuthorized();
        _matches(a, config, terms);
    }

    function _releasing(address actor, bytes calldata config, bytes calldata terms, bytes calldata input)
        internal
        view
        returns (SeriesAccount a)
    {
        a = _read(msg.sender);
        AccountState s = a.state();
        if (
            a.phase() != AccountPhase.Releasing || a.actor() != actor || a.suppliedValue() != 0
                || a.inputHash() != keccak256(input) || (s != AccountState.Completed && s != AccountState.Expired)
        ) revert NotAuthorized();
        _matches(a, config, terms);
    }

    function _matches(SeriesAccount a, bytes calldata config, bytes calldata terms) private view {
        if (keccak256(config) != keccak256(a.config()) || keccak256(terms) != a.activationTermsHash()) {
            revert NotAuthorized();
        }
    }
}
