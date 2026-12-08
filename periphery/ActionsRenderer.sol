// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Base64} from "@openzeppelin/contracts/utils/Base64.sol";
import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";
import {Actions, IActionsMetadata} from "../src/Actions.sol";
import {Order, OrderState, Phase} from "../src/Order.sol";
import {ScoreRenderer} from "../scores/ScoreRenderer.sol";

/// @title ActionsRenderer
/// @notice Renders an Actions token as JSON from the order alone: the core's own name and
/// description, the score of the order's address as the image, and issuer, action and status
/// traits. It knows no action, collection or price, so every action, first-party or not, present
/// or future, gets the same card; what an order does is for apps to read from its action. Every
/// string is fixed text or a hex address, so nothing can break out of the JSON or SVG.
contract ActionsRenderer is IActionsMetadata {
    using Strings for address;

    Actions public immutable actions;
    ScoreRenderer public immutable score;

    constructor(Actions actions_, ScoreRenderer score_) {
        actions = actions_;
        score = score_;
    }

    function tokenURI(uint256 id) external view returns (string memory) {
        Order order = actions.orderOf(id);
        bytes memory json = abi.encodePacked(
            '{"name":"Market Action ',
            address(order).toHexString(),
            '","description":"Ownership of one Market order: one committed contract action in its own account.",',
            '"image":"data:image/svg+xml;base64,',
            Base64.encode(bytes(score.svg(address(order)))),
            '","attributes":[{"trait_type":"issuer","value":"',
            order.issuer().toHexString(),
            '"},{"trait_type":"action","value":"',
            order.action().toHexString(),
            '"},{"trait_type":"status","value":"',
            _status(order),
            '"}]}'
        );
        return string.concat("data:application/json;base64,", Base64.encode(json));
    }

    /// @dev The filterable trait: Live, Busy, Expired or Executed.
    function _status(Order order) private view returns (string memory) {
        if (order.state() == OrderState.Completed) return "Executed";
        if (order.isExpired()) return "Expired";
        if (order.phase() != Phase.Idle) return "Busy";
        return "Live";
    }
}
