// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {IAction, Order, Phase} from "../src/Order.sol";
import {Market} from "../src/Market.sol";

/// @notice Authentication shared by the action implementations. Anyone can call a callback
/// directly with any arguments, and an order's own calls can reach it; only an order Market
/// created, bound to this implementation, in the matching phase and with matching readable
/// context vouches for its arguments.
abstract contract ActionBase is IAction {
    Market public immutable market;

    error NotAuthorized();
    error NothingToRelease();
    error NotEscrowed();

    constructor(Market market_) {
        market = market_;
    }

    /// @dev For onActivate: the genuine order, inside its own `activate`. The Activating phase is
    /// what makes moving the issuer's assets safe. In that phase an order calls only this hook,
    /// with its own `config()`, and then `Actions.mint`; `Order.call` refuses the phase. So the
    /// config argument needs no separate check.
    function _activating(address order) internal view returns (Order o) {
        if (msg.sender != order) revert NotAuthorized();
        o = _bound();
        if (o.phase() != Phase.Activating) revert NotAuthorized();
    }

    /// @dev Escrow `id` in the activating order. If the issuer still holds it, move it in with the
    /// approval the issuer granted this contract, then check custody by ownerOf. Only the issuer's
    /// own token, only into its own order.
    function _escrow(Order o, IERC721 nft, uint256 id) internal {
        address held = nft.ownerOf(id);
        if (held == address(o)) return;
        if (held != o.issuer()) revert NotEscrowed();
        nft.transferFrom(held, address(o), id);
        if (nft.ownerOf(id) != address(o)) revert NotEscrowed();
    }

    function _executing(address actor, uint256 value, bytes calldata config, bytes calldata terms)
        internal
        view
        returns (Order o)
    {
        o = _bound();
        if (o.phase() != Phase.Executing || o.actor() != actor || o.suppliedValue() != value) revert NotAuthorized();
        _matches(o, config, terms);
    }

    function _releasing(address actor, address recipient, bytes calldata config, bytes calldata terms)
        internal
        view
        returns (Order o)
    {
        o = _bound();
        if (o.phase() != Phase.Releasing || o.actor() != actor || o.releaseRecipient() != recipient) {
            revert NotAuthorized();
        }
        _matches(o, config, terms);
    }

    function _bound() private view returns (Order o) {
        o = Order(payable(msg.sender));
        if (!market.isOrder(msg.sender) || o.action() != address(this)) revert NotAuthorized();
    }

    function _matches(Order o, bytes calldata config, bytes calldata terms) private view {
        if (keccak256(config) != keccak256(o.config()) || keccak256(terms) != keccak256(o.activationTerms())) {
            revert NotAuthorized();
        }
    }

    error NotOwner();

    /// @dev Owner-executed actions call this on every execution.
    function _requireOwner(Order o, address actor) internal view {
        if (o.owner() != actor) revert NotOwner();
    }

    /// @dev Pay from the order's free balance. Zero amounts make no call.
    function _pay(Order o, address to, uint256 amount) internal {
        if (amount != 0) o.call(to, amount, "");
    }
}
