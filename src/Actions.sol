// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {Base64} from "@openzeppelin/contracts/utils/Base64.sol";
import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";
import {Order, OrderState, Phase} from "./Order.sol";

interface IOrderRegistry {
    function isOrder(address account) external view returns (bool);
}

/// @notice Where Actions asks for token metadata. Outside the core and replaceable by its own
/// rules; it never gains authority over orders or assets.
interface IActionsMetadata {
    function tokenURI(uint256 id) external view returns (string memory);
}

/// @title Actions
/// @notice ERC721 ownership of every order. The token id is the order's address. The
/// order mints it once while activating and burns it as it ends. Until the first transfer the
/// owner is derived (the issuer of a live order), so a mint to the issuer writes only the balance.
/// A token moves only while its order is live, and never to the order itself.
contract Actions is ERC721 {
    using Strings for uint256;
    using Strings for address;

    IOrderRegistry public immutable market;
    /// @notice Metadata source. Zero, a revert or an empty answer falls back to `defaultURI`.
    IActionsMetadata public immutable metadata;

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

    function supportsInterface(bytes4 id) public view override returns (bool) {
        return id == bytes4(0x49064906) || super.supportsInterface(id);
    }

    function orderOf(uint256 id) public view returns (Order) {
        if (id > type(uint160).max || !market.isOrder(address(uint160(id)))) revert NotOrder();
        return Order(payable(address(uint160(id))));
    }

    function isLive(uint256 id) external view returns (bool) {
        return orderOf(id).isLive();
    }

    function mint(address to, uint256 id) external {
        Order order = orderOf(id);
        if (msg.sender != address(order) || order.phase() != Phase.Activating) revert NotOrder();
        if (to != order.issuer()) return _mint(to, id);
        _increaseBalance(to, 1);
        emit Transfer(address(0), to, id);
    }

    /// @notice Only the order, as it ends, while still Live. Returns the owner it burned from.
    function burn(uint256 id) external returns (address from) {
        if (msg.sender != address(orderOf(id))) revert NotOrder();
        from = _update(address(0), id, address(0));
        if (from == address(0)) revert ERC721NonexistentToken(id);
    }

    function _ownerOf(uint256 id) internal view override returns (address owner) {
        owner = super._ownerOf(id);
        if (owner == address(0) && id <= type(uint160).max && market.isOrder(address(uint160(id)))) {
            Order order = Order(payable(address(uint160(id))));
            if (order.state() == OrderState.Live) owner = order.issuer();
        }
    }

    /// @dev Transfers only; mint is lazy and burn needs no gate, so neither derives the owner here.
    function _update(address to, uint256 id, address auth) internal override returns (address) {
        if (to != address(0) && _ownerOf(id) != address(0)) {
            Order order = orderOf(id);
            if (to == address(order) || !order.isLive()) revert InvalidTransfer();
        }
        return super._update(to, id, auth);
    }

    /// @notice The metadata source's answer, or `defaultURI` if it has none, reverts or answers
    /// empty, so a broken renderer never breaks the token.
    function tokenURI(uint256 id) public view override returns (string memory) {
        _requireOwned(id);
        if (address(metadata) != address(0)) {
            try metadata.tokenURI(id) returns (string memory uri) {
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
            order.isExpired() ? "expired" : order.phase() != Phase.Idle ? "busy" : "live",
            '"}]}'
        );
        return string.concat("data:application/json;base64,", Base64.encode(json));
    }
}
