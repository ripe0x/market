// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

/// @notice Immutable offer policy. Only a fully authenticated offer callback grants authority.
interface IOfferModule {
    function onActivate(address offer, bytes calldata config) external returns (bytes memory activationTerms);
    function onFill(
        address actor,
        uint256 suppliedValue,
        bytes calldata config,
        bytes calldata activationTerms,
        bytes calldata input
    ) external returns (bool complete, bytes memory result);
    function onRelease(address actor, bytes calldata config, bytes calldata activationTerms, bytes calldata input)
        external
        returns (bytes memory result);
}
