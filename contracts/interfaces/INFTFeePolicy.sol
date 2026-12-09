// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

/// @notice Fee terms offered to a newly activated NFT trading account.
/// @dev Trading modules snapshot these terms. Existing accounts use their own accepted
/// activation terms, independently of later changes to the policy's current default.
interface INFTFeePolicy {
    function currentFee() external view returns (uint16 feeBps, address feeRecipient);
}
