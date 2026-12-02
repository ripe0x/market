// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {IERC721Metadata} from "@openzeppelin/contracts/token/ERC721/extensions/IERC721Metadata.sol";
import {Base64} from "@openzeppelin/contracts/utils/Base64.sol";
import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";
import {Actions, IActionsMetadata} from "../src/Actions.sol";
import {Order, OrderState, Phase} from "../src/Order.sol";
import {ExchangeAction} from "../actions/ExchangeAction.sol";
import {ReservedAction} from "../actions/ReservedAction.sol";

/// @title ActionsRenderer
/// @notice Renders an Actions token as JSON with an SVG card drawn from live chain state: what
/// the order does, its current price, and its time left. It knows the shipped actions by their
/// fixed addresses; any other action renders as "Unrecognized action" with its address, so an
/// unknown action can never present itself as a listing, offer or reserved action. A sale order's
/// card names the NFT it holds, since the card is what wallets show for the order's Actions token.
///
/// Every string it emits is built from numbers, hex addresses and fixed text, except a
/// collection's `name()`, which is reduced to letters, digits, spaces and `.-_` and truncated, so
/// nothing can break out of the JSON or SVG. A collection whose `name()` reverts or runs out of its
/// gas allowance shows its address instead; one that returns undecodable data makes this renderer
/// revert, and Actions then serves its built-in metadata.
contract ActionsRenderer is IActionsMetadata {
    using Strings for uint256;
    using Strings for address;

    Actions public immutable actions;
    ExchangeAction public immutable exchange;
    ReservedAction public immutable reserved;

    uint256 private constant NAME_GAS = 50_000;
    uint256 private constant NAME_MAX = 24;

    struct Card {
        string kind;
        string line1;
        string line2;
        string line3;
    }

    constructor(Actions actions_, ExchangeAction exchange_, ReservedAction reserved_) {
        actions = actions_;
        exchange = exchange_;
        reserved = reserved_;
    }

    function tokenURI(uint256 id) external view returns (string memory) {
        Order order = actions.orderOf(id);
        Card memory c = _card(order);
        string memory status = _status(order);
        string memory name = string.concat(c.kind, ": ", c.line1);
        // An executed order's token is a kept record: say so instead of its last live terms.
        if (order.state() == OrderState.Completed) {
            name = string.concat(name, " (executed)");
            (c.line2, c.line3) = ("Executed", "A record; owns nothing");
        }
        bytes memory json = abi.encodePacked(
            '{"name":"',
            name,
            '","description":"A Market order, owned through this token. Details are read from the chain when shown.",',
            '"image":"data:image/svg+xml;base64,',
            Base64.encode(_svg(order, c, _statusLine(order, status))),
            '","attributes":[{"trait_type":"kind","value":"',
            c.kind,
            '"},{"trait_type":"status","value":"',
            status,
            '"},{"trait_type":"action","value":"',
            order.action().toHexString(),
            '"},{"trait_type":"issuer","value":"',
            order.issuer().toHexString(),
            '"},{"trait_type":"order","value":"',
            address(order).toHexString(),
            '"}]}'
        );
        return string.concat("data:application/json;base64,", Base64.encode(json));
    }

    // ---- content ----

    function _card(Order order) private view returns (Card memory c) {
        address action = order.action();
        if (action == address(exchange)) {
            if (exchange.sideOf(order) == ExchangeAction.Side.Sale) {
                ExchangeAction.SaleConfig memory s = exchange.saleConfigOf(order);
                (ExchangeAction.Schedule memory ask,,, bool active,) = exchange.askOf(order);
                c.kind = "Listing";
                c.line1 = string.concat("Holds ", _item(address(s.nft), s.tokenId));
                c.line2 = active ? string.concat("Price ", _eth(exchange.priceAt(ask, block.timestamp))) : "Not for sale";
                c.line3 = "Owner may claim the NFT";
            } else {
                ExchangeAction.BidConfig memory b = exchange.bidConfigOf(order);
                uint256 done = exchange.executions(address(order));
                c.kind = "Offer";
                c.line1 = b.anyToken ? string.concat(_collection(address(b.nft)), " any token") : _item(address(b.nft), b.tokenId);
                c.line2 = string.concat("Price ", _eth(exchange.priceAt(b.schedule, block.timestamp)));
                c.line3 = string.concat(
                    (b.maxExecutions > done ? b.maxExecutions - done : 0).toString(), " of ", uint256(b.maxExecutions).toString(), " left"
                );
            }
        } else if (action == address(reserved)) {
            ReservedAction.Config memory r = reserved.configOf(order);
            c.kind = "Reserved action";
            c.line1 = _collection(address(r.target));
            c.line2 = string.concat("Price ", _eth(r.price));
            c.line3 = r.ownerOnly ? "Owner may execute" : "Anyone may execute";
        } else {
            c.kind = "Unrecognized action";
            c.line1 = _short(action);
            c.line2 = "Not a Market action";
            c.line3 = "Check before trading";
        }
    }

    /// @dev The filterable trait: Live, Busy, Expired or Executed.
    function _status(Order order) private view returns (string memory) {
        if (order.state() == OrderState.Completed) return "Executed";
        if (order.isExpired()) return "Expired";
        if (order.phase() != Phase.Idle) return "Busy";
        return "Live";
    }

    /// @dev The card's status line: the trait, plus time left for a live order with a deadline.
    function _statusLine(Order order, string memory status) private view returns (string memory) {
        uint256 end = order.deadline();
        if (keccak256(bytes(status)) != keccak256("Live") || end == 0) return status;
        return string.concat("Live, ", _left(end - block.timestamp), " left");
    }

    // ---- drawing ----

    function _svg(Order order, Card memory c, string memory status) private pure returns (bytes memory) {
        return abi.encodePacked(
            '<svg xmlns="http://www.w3.org/2000/svg" width="350" height="350" viewBox="0 0 350 350">',
            '<rect width="350" height="350" fill="#0b0d0e"/><rect x="12" y="12" width="326" height="326" fill="none" stroke="#2a3136"/>',
            '<g font-family="monospace" fill="#e6eef1">',
            _text(28, 52, 13, "#8ea0a8", "MARKET ORDER"),
            _text(28, 96, 22, "#e6eef1", c.kind),
            _text(28, 150, 15, "#e6eef1", c.line1),
            _text(28, 180, 15, "#e6eef1", c.line2),
            _text(28, 210, 13, "#8ea0a8", c.line3),
            _text(28, 290, 13, "#35d07f", status),
            _text(28, 316, 11, "#8ea0a8", _short(address(order))),
            "</g></svg>"
        );
    }

    function _text(uint256 x, uint256 y, uint256 size, string memory fill, string memory body)
        private
        pure
        returns (bytes memory)
    {
        return abi.encodePacked(
            '<text x="', x.toString(), '" y="', y.toString(), '" font-size="', size.toString(), '" fill="', fill, '">', body, "</text>"
        );
    }

    // ---- formatting ----

    function _item(address nft, uint256 tokenId) private view returns (string memory) {
        if (nft == address(actions)) return string.concat("Market order ", _short(address(uint160(tokenId))));
        return string.concat(_collection(nft), " #", tokenId.toString());
    }

    /// @dev The collection's name, sanitized, or its short address.
    function _collection(address nft) private view returns (string memory) {
        try IERC721Metadata(nft).name{gas: NAME_GAS}() returns (string memory n) {
            bytes memory raw = bytes(n);
            bytes memory out = new bytes(raw.length < NAME_MAX ? raw.length : NAME_MAX);
            uint256 len;
            for (uint256 i; i < raw.length && len < NAME_MAX; ++i) {
                bytes1 ch = raw[i];
                if (
                    (ch >= "a" && ch <= "z") || (ch >= "A" && ch <= "Z") || (ch >= "0" && ch <= "9") || ch == " " || ch == "."
                        || ch == "-" || ch == "_"
                ) out[len++] = ch;
            }
            if (len == 0) return _short(nft);
            assembly ("memory-safe") {
                mstore(out, len)
            }
            return string(out);
        } catch {
            return _short(nft);
        }
    }

    /// @dev "0x1234...abcd".
    function _short(address a) private pure returns (string memory) {
        bytes memory h = bytes(a.toHexString());
        bytes memory out = new bytes(13);
        for (uint256 i; i < 6; ++i) out[i] = h[i];
        out[6] = ".";
        out[7] = ".";
        out[8] = ".";
        for (uint256 i; i < 4; ++i) out[9 + i] = h[38 + i];
        return string(out);
    }

    /// @dev Wei as ETH with up to four decimals, rounded down, trailing zeros dropped.
    function _eth(uint256 wei_) private pure returns (string memory) {
        uint256 whole = wei_ / 1e18;
        uint256 frac = (wei_ % 1e18) / 1e14;
        if (frac == 0) return string.concat(whole.toString(), " ETH");
        bytes memory f = bytes(frac.toString());
        bytes memory d = new bytes(4);
        uint256 pad = 4 - f.length;
        for (uint256 i; i < 4; ++i) d[i] = i < pad ? bytes1("0") : f[i - pad];
        uint256 n = 4;
        while (d[n - 1] == "0") --n;
        assembly ("memory-safe") {
            mstore(d, n)
        }
        return string.concat(whole.toString(), ".", string(d), " ETH");
    }

    /// @dev "3d 4h", "5h 12m" or "12m".
    function _left(uint256 s) private pure returns (string memory) {
        uint256 days_ = s / 1 days;
        uint256 hours_ = (s % 1 days) / 1 hours;
        uint256 mins = (s % 1 hours) / 1 minutes;
        if (days_ != 0) return string.concat(days_.toString(), "d ", hours_.toString(), "h");
        if (hours_ != 0) return string.concat(hours_.toString(), "h ", mins.toString(), "m");
        return string.concat(mins.toString(), "m");
    }
}
