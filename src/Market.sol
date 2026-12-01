// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Clones} from "@openzeppelin/contracts/proxy/Clones.sol";
import {Order, OrderSpec} from "./Order.sol";
import {Actions, IActionsMetadata} from "./Actions.sol";

/// @title Market
/// @notice Immutable factory and canonical registry of Order accounts, and deployer of the
/// Actions collection. Each order is deployed with CREATE and activated in the same call.
contract Market {
    Actions public immutable actions;
    address public immutable implementation;
    mapping(address account => bool) public isOrder;

    event Created(Order indexed order, address indexed issuer, address indexed action, OrderSpec spec);

    error NoActionCode();
    error DelegatedAction();
    error BadDeadline();

    /// @param metadata Where the Actions collection asks for token metadata (zero: built-in only).
    constructor(IActionsMetadata metadata) {
        actions = new Actions(address(this), metadata);
        implementation = address(new Order(address(this), actions));
    }

    /// @notice Deploy a live order issued by the caller and owned by `owner` (zero: the caller).
    /// Any ETH sent funds it. A failing activation reverts the whole call.
    function create(OrderSpec calldata spec, address owner) public payable returns (Order order) {
        if (spec.deadline != 0 && spec.deadline <= block.timestamp) revert BadDeadline();
        uint256 size = spec.action.code.length;
        if (size == 0) revert NoActionCode();
        if (size == 23 && bytes3(spec.action.code) == 0xef0100) revert DelegatedAction();
        order = Order(
            payable(
                Clones.cloneWithImmutableArgs(
                    implementation,
                    abi.encodePacked(msg.sender, spec.action, spec.action.codehash, spec.deadline, spec.config),
                    msg.value
                )
            )
        );
        isOrder[address(order)] = true;
        emit Created(order, msg.sender, spec.action, spec);
        order.activate(owner == address(0) ? msg.sender : owner);
    }

    /// @notice `create` for each spec, all issued by the caller and owned by `owner`, all or
    /// nothing, without ETH.
    function createMany(OrderSpec[] calldata specs, address owner) external returns (Order[] memory orders) {
        orders = new Order[](specs.length);
        for (uint256 i; i < specs.length; ++i) {
            orders[i] = create(specs[i], owner);
        }
    }
}
