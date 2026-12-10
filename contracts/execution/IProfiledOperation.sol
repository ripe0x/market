// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

/// @notice A narrow example operation. Every call uses this fixed ABI and committed operation.
/// A target must establish its own caller authority, capacity and resulting state.
interface IProfiledOperation {
    function perform(address account, bytes32 operation, uint256 choice, address beneficiary)
        external
        payable
        returns (bytes32 receipt);
    function executionState(address account, bytes32 operation, address executor)
        external
        view
        returns (uint256 count, bytes32 receipt);
}

/// @notice Concrete wallet callback used by ProfiledAction. This is not an ERC7579 claim.
interface IScopedActionWallet {
    function performMarketOperation(uint256 choice) external payable returns (bytes32 receipt);
}
