// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {Base64} from "@openzeppelin/contracts/utils/Base64.sol";
import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";
import {IERC2981} from "@openzeppelin/contracts/interfaces/IERC2981.sol";
import {IERC165} from "@openzeppelin/contracts/utils/introspection/IERC165.sol";
import {Order, OrderState, Phase} from "./Order.sol";

interface IOrderRegistry {
    function isOrder(address account) external view returns (bool);
}

/// @notice Where Actions asks for token metadata. Outside the core and replaceable by its own
/// rules; it never gains authority over orders or assets.
interface IActionsMetadata {
    function tokenURI(uint256 id) external view returns (string memory);
}

/// @notice What an action may report as the royalty on a sale of one of its orders' Actions
/// tokens (ERC-2981 on Actions). Optional.
interface IActionRoyalty {
    function royaltyOf(address order, uint256 price) external view returns (address receiver, uint256 amount);
}

/// @title Actions
/// @notice ERC721 ownership of every order. The token id is the order's address. The
/// order mints it once while activating and burns it when canceled or expired. An executed
/// order keeps its token as a freely transferable record that carries no authority over the
/// order: the residual was fixed when it ended. A mint to the issuer writes only the balance:
/// until that token's first transfer its owner is derived (the issuer of a live or executed
/// order). A token moves only while its order is live or executed, never to the order itself,
/// and into another Market order only as that order's escrow while it activates.
contract Actions is ERC721, IERC2981 {
    using Strings for uint256;
    using Strings for address;

    IOrderRegistry public immutable market;
    /// @notice Metadata source. Zero, a revert or an empty answer falls back to `defaultURI`.
    IActionsMetadata public immutable metadata;

    /// @dev Gas an action's royalty answer may use, so a hostile action cannot block a sale.
    uint256 private constant ROYALTY_GAS = 100_000;
    /// @dev Gas kept back from the metadata source so `defaultURI` can still answer when the
    /// source uses all it is given. It does not bound the cost of copying a huge answer back, so
    /// `metadata` must be a source like ActionsMetadata that calls any untrusted renderer itself.
    uint256 private constant FALLBACK_GAS = 500_000;

    /// @notice ERC-4906.
    event MetadataUpdate(uint256 _tokenId);
    /// @notice ERC-4906.
    event BatchMetadataUpdate(uint256 fromTokenId, uint256 toTokenId);

    error NotOrder();
    error InvalidTransfer();

    constructor(address market_, IActionsMetadata metadata_) ERC721("Market Actions", "ACTION") {
        market = IOrderRegistry(market_);
        metadata = metadata_;
    }

    /// @notice Ask marketplaces to refetch every token's metadata (ERC-4906). Anyone may call it;
    /// it changes nothing.
    function refreshMetadata() external {
        emit BatchMetadataUpdate(0, type(uint256).max);
    }

    function supportsInterface(bytes4 id) public view override(ERC721, IERC165) returns (bool) {
        return id == bytes4(0x49064906) || id == type(IERC2981).interfaceId || super.supportsInterface(id);
    }

    /// @notice The order a token id names. Reverts unless Market created it.
    function orderOf(uint256 id) public view returns (Order) {
        if (id > type(uint160).max || !market.isOrder(address(uint160(id)))) revert NotOrder();
        return Order(payable(address(uint160(id))));
    }

    /// @notice Whether the token's order is Live, idle and unexpired.
    function isLive(uint256 id) external view returns (bool) {
        return orderOf(id).isLive();
    }

    /// @notice Only the order, while it activates, and never to a Market order. A mint to the
    /// issuer stores no owner.
    function mint(address to, uint256 id) external {
        Order order = orderOf(id);
        if (msg.sender != address(order) || order.phase() != Phase.Activating) revert NotOrder();
        // An order owning an order (itself included) may have no way to act for it.
        if (market.isOrder(to)) revert InvalidTransfer();
        if (to != order.issuer()) return _mint(to, id);
        _increaseBalance(to, 1);
        emit Transfer(address(0), to, id);
    }

    /// @notice Only the order, while its bound action executes (`Order.transferOwnership`). Moves
    /// the token without approval; the zero address and every Market order are refused.
    function move(uint256 id, address to) external {
        Order order = orderOf(id);
        if (msg.sender != address(order) || order.phase() != Phase.Executing) revert NotOrder();
        if (to == address(0) || market.isOrder(to)) revert InvalidTransfer();
        super._update(to, id, address(0));
    }

    /// @notice ERC-2981, answered by the order's action while the order is Live, capped at the
    /// price. An executed order's token, no answer, a revert or one with no receiver gives no
    /// royalty.
    function royaltyInfo(uint256 id, uint256 price) external view returns (address receiver, uint256 amount) {
        Order order = orderOf(id);
        if (order.state() != OrderState.Live) return (address(0), 0);
        try IActionRoyalty(order.action()).royaltyOf{gas: ROYALTY_GAS}(address(order), price) returns (
            address r, uint256 a
        ) {
            if (r != address(0)) return (r, a < price ? a : price);
        } catch {}
    }

    /// @notice Only the order, as its execution completes. The token stays with its owner as a
    /// record; its metadata status changes to executed (ERC-4906). Returns that owner.
    function executed(uint256 id) external returns (address) {
        Order order = orderOf(id);
        if (msg.sender != address(order) || order.phase() != Phase.Executing) revert NotOrder();
        emit MetadataUpdate(id);
        return ownerOf(id);
    }

    /// @notice Only the order, as it is canceled or expires: Idle and still Live. Its action, which
    /// calls out as the order only while executing or releasing, can never burn it. Returns the
    /// owner it burned from.
    function burn(uint256 id) external returns (address from) {
        Order order = orderOf(id);
        if (msg.sender != address(order) || order.phase() != Phase.Idle || order.state() != OrderState.Live) {
            revert NotOrder();
        }
        from = _update(address(0), id, address(0));
        if (from == address(0)) revert ERC721NonexistentToken(id);
    }

    function _ownerOf(uint256 id) internal view override returns (address owner) {
        owner = super._ownerOf(id);
        if (owner == address(0) && id <= type(uint160).max && market.isOrder(address(uint160(id)))) {
            Order order = Order(payable(address(uint160(id))));
            OrderState s = order.state();
            if (s == OrderState.Live || s == OrderState.Completed) owner = order.issuer();
        }
    }

    /// @dev Gates transfers only. A burn has a zero `to`; a mint runs before the order is Live,
    /// when its token has no owner. A token enters another Market order only as that order's
    /// escrow: while it activates, moved by its own action, which was built to hold and release
    /// it. Held any other way, no one might be able to act for the token's order or its backing.
    function _update(address to, uint256 id, address auth) internal override returns (address) {
        if (to != address(0) && _ownerOf(id) != address(0)) {
            Order order = orderOf(id);
            if (to == address(order) || !(order.isLive() || order.state() == OrderState.Completed)) {
                revert InvalidTransfer();
            }
            if (market.isOrder(to)) {
                Order holder = Order(payable(to));
                if (holder.phase() != Phase.Activating || _msgSender() != holder.action()) revert InvalidTransfer();
            }
        }
        return super._update(to, id, auth);
    }

    /// @notice The metadata source's answer, or `defaultURI` if it has none, reverts, answers
    /// empty or the call has too little gas for both, so a broken renderer never breaks the token.
    function tokenURI(uint256 id) public view override returns (string memory) {
        _requireOwned(id);
        uint256 g = gasleft();
        if (address(metadata) != address(0) && g > FALLBACK_GAS) {
            try metadata.tokenURI{gas: g - FALLBACK_GAS}(id) returns (string memory uri) {
                if (bytes(uri).length != 0) return uri;
            } catch {}
        }
        return defaultURI(id);
    }

    /// @notice Metadata built only from the order's own commitments and state. No action or
    /// target contract is called.
    function defaultURI(uint256 id) public view returns (string memory) {
        _requireOwned(id);
        Order order = orderOf(id);
        uint256 end = order.deadline();
        bytes memory json = abi.encodePacked(
            '{"name":"Market Action ',
            address(order).toHexString(),
            '","description":"Ownership of one Market order: one committed contract action in its own account.",',
            '"attributes":[{"trait_type":"issuer","value":"',
            order.issuer().toHexString(),
            '"},{"trait_type":"action","value":"',
            order.action().toHexString(),
            '"},{"trait_type":"actionCodehash","value":"',
            uint256(order.actionCodehash()).toHexString(32),
            '"},{"trait_type":"configHash","value":"',
            uint256(keccak256(order.config())).toHexString(32),
            '"},{"trait_type":"activationTermsHash","value":"',
            uint256(keccak256(order.activationTerms())).toHexString(32)
        );
        json = abi.encodePacked(
            json,
            '"},{"trait_type":"deadline","value":"',
            end == 0 ? "perpetual" : end.toString(),
            '"},{"trait_type":"status","value":"',
            _status(order),
            '"}]}'
        );
        return string.concat("data:application/json;base64,", Base64.encode(json));
    }

    /// @dev One of live, busy, expired, executed. A filterable trait; executed tokens are records.
    function _status(Order order) private view returns (string memory) {
        if (order.state() == OrderState.Completed) return "executed";
        if (order.isExpired()) return "expired";
        return order.phase() != Phase.Idle ? "busy" : "live";
    }
}
