// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {IERC165} from "@openzeppelin/contracts/utils/introspection/IERC165.sol";
import {IOfferMarket} from "../IOfferMarket.sol";
import {IOfferModule} from "../IOfferModule.sol";
import {IOfferAccount} from "../interfaces/IOfferAccount.sol";
import {AccountState, AccountPhase} from "../MarketTypes.sol";

/// @notice Authenticates callbacks from ordinary offers in one immutable Market.
/// A callback's arguments confer no authority without its registered account context.
abstract contract OfferBase is IOfferModule, IERC165 {
    IOfferMarket public immutable market;

    bytes32 private constant CALLBACK_NAMESPACE = keccak256("market.offer-module.callback");

    error NotAuthorized();
    error CallbackBusy();
    error InvalidRecipient();

    constructor(IOfferMarket market_) {
        if (address(market_).code.length == 0) revert NotAuthorized();
        market = market_;
    }

    /// @dev Guard each authenticated offer independently so separate offers can compose
    /// through this module in the same transaction.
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
        return interfaceId == type(IOfferModule).interfaceId || interfaceId == type(IERC165).interfaceId;
    }

    function _read(address offer) internal view returns (IOfferAccount a) {
        if (!market.isOffer(offer)) revert NotAuthorized();
        a = IOfferAccount(offer);
        if (a.market() != address(market) || a.module() != address(this)) revert NotAuthorized();
    }

    function _activating(address offer, bytes calldata config) internal view returns (IOfferAccount a) {
        if (offer != msg.sender) revert NotAuthorized();
        a = _read(msg.sender);
        if (
            a.phase() != AccountPhase.Activating || a.state() != AccountState.None || a.actor() != a.maker()
                || a.suppliedValue() != a.activationValue() || a.inputHash() != keccak256(config)
                || keccak256(config) != keccak256(a.config())
        ) revert NotAuthorized();
    }

    function _filling(address actor, uint256 value, bytes calldata config, bytes calldata terms, bytes calldata input)
        internal
        view
        returns (IOfferAccount a)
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
        returns (IOfferAccount a)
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

    function _matches(IOfferAccount a, bytes calldata config, bytes calldata terms) private view {
        if (keccak256(config) != keccak256(a.config()) || keccak256(terms) != a.activationTermsHash()) {
            revert NotAuthorized();
        }
    }

    function _credit(IOfferAccount a, address beneficiary, uint256 amount) internal {
        if (amount != 0) a.credit(beneficiary, amount);
    }
}
