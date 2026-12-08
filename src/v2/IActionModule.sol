// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Payout} from "./MarketTypes.sol";

interface IActionModule {
    function onActivate(address account, bytes calldata config) external returns (bytes memory activationTerms);
    function onExecute(
        address actor,
        uint256 suppliedValue,
        bytes calldata config,
        bytes calldata activationTerms,
        bytes calldata input
    ) external returns (bool complete, bytes memory result);
    function onRelease(address actor, bytes calldata config, bytes calldata activationTerms, bytes calldata input)
        external
        returns (bytes memory result);
    function ownershipSalePayouts(
        address account,
        address seller,
        address buyer,
        uint256 price,
        bytes calldata sellerTerms
    ) external view returns (Payout[] memory payouts);
}

/// @notice Explicit compatibility advertisement; independent of native settlement fees.
interface IActionRoyaltyV2 {
    function ownershipRoyalty(address account, uint256 price) external view returns (address receiver, uint256 amount);
}

interface IActionRendererV2 {
    function tokenURI(address account) external view returns (string memory);
}
