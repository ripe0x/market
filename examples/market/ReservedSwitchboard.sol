// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {ReservedActionTarget} from "../../contracts/reservations/ReservedActionTarget.sol";
import {IReservedActionTarget} from "../../contracts/reservations/IReservedActionTarget.sol";
import {IReservedActionConsent} from "../../contracts/reservations/IReservedActionConsent.sol";
import {IReservedActionDiscovery} from "../../contracts/reservations/IReservedActionDiscovery.sol";
import {IERC165} from "@openzeppelin/contracts/utils/introspection/IERC165.sol";

/// @notice A non-token example: reserve one change to a named resource's configuration.
/// A resource's owner can authorize an operator to reserve that change. The executor must
/// separately approve the exact reservation request. The resulting reservation remains
/// valid when the resource changes owners, until consumed or released
/// by its executor, or until its deadline. The target has no dependency on Market.
/// Grants require the canonical operation encoding and zero call value. Any Market exercise
/// price is settled by the action module; changing this configuration needs no target payment.
contract ReservedSwitchboard is ReservedActionTarget, IERC165 {
    mapping(bytes32 resource => address) public controllerOf;
    mapping(bytes32 resource => bool) public enabled;
    mapping(address owner => mapping(address operator => bool)) public approvedOperator;

    error Unauthorized();
    error ResourceExists();
    error InvalidController();
    error UnexpectedInput();
    error InvalidOperation();

    event ResourceCreated(bytes32 indexed resource, address indexed controller, bool enabled);
    event ResourceTransferred(bytes32 indexed resource, address indexed controller);
    event ConfigurationChanged(bytes32 indexed resource, bool enabled, address indexed executor);

    function supportsInterface(bytes4 id) external pure override returns (bool) {
        return id == type(IERC165).interfaceId || id == type(IReservedActionTarget).interfaceId
            || id == type(IReservedActionConsent).interfaceId || id == type(IReservedActionDiscovery).interfaceId;
    }

    function createResource(bytes32 resource, bool initiallyEnabled) external {
        if (controllerOf[resource] != address(0)) revert ResourceExists();
        controllerOf[resource] = msg.sender;
        enabled[resource] = initiallyEnabled;
        emit ResourceCreated(resource, msg.sender, initiallyEnabled);
    }

    function setOperator(address operator, bool approved) external {
        approvedOperator[msg.sender][operator] = approved;
    }

    function transferResource(bytes32 resource, address to) external {
        if (controllerOf[resource] != msg.sender) revert Unauthorized();
        if (to == address(0)) revert InvalidController();
        controllerOf[resource] = to;
        emit ResourceTransferred(resource, to);
    }

    function scopeOf(bytes32 resource) public pure returns (bytes32) {
        return keccak256(abi.encode("RESERVED_SWITCHBOARD_CONFIGURATION", resource));
    }

    function operationOf(bytes32 resource, bool desiredValue) external pure returns (bytes memory) {
        return abi.encode(resource, desiredValue);
    }

    function _authorizeReservation(address owner, address caller, bytes calldata operation, uint256 value)
        internal
        view
        override
        returns (bytes32)
    {
        if (operation.length != 64) revert InvalidOperation();
        if (value != 0) revert WrongValue(0, value);
        (bytes32 resource,) = abi.decode(operation, (bytes32, bool));
        if (controllerOf[resource] != owner || owner == address(0)) revert Unauthorized();
        if (caller != owner && !approvedOperator[owner][caller]) revert Unauthorized();
        return scopeOf(resource);
    }

    function _perform(bytes calldata operation, bytes calldata input) internal override returns (bytes memory) {
        if (input.length != 0) revert UnexpectedInput();
        (bytes32 resource, bool desiredValue) = abi.decode(operation, (bytes32, bool));
        enabled[resource] = desiredValue;
        emit ConfigurationChanged(resource, desiredValue, msg.sender);
        return abi.encode(desiredValue);
    }
}
