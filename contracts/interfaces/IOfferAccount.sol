// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {IAccountMetadata} from "./IAccountMetadata.sol";

/// @notice Public offer inspection, filling, cancellation, and accounting interface.
/// A completion receipt never changes the maker, recipient, credits, or recovery authority.
interface IOfferAccount is IAccountMetadata {
    function implementation() external view returns (address);
    function maker() external view returns (address);
    function recipient() external view returns (address);
    function isActive() external view returns (bool);
    function actor() external view returns (address);
    function suppliedValue() external view returns (uint256);
    function inputHash() external view returns (bytes32);
    function activationValue() external view returns (uint256);
    function activationTerms() external view returns (bytes memory);
    function availableCapital() external view returns (uint256);
    function creditOf(address beneficiary) external view returns (uint256);
    function totalCredits() external view returns (uint256);
    function checkModuleCode() external view;
    function fill(bytes calldata input) external payable returns (bytes memory result);
    /// @notice The maker can claim the completed offer's single receipt to a chosen recipient.
    function claimReceipt(address recipient_) external;
    function cancel() external;
    function finalizeExpiry() external;
    function release(bytes calldata input) external returns (bytes memory result);
    function call(address target, uint256 value, bytes calldata data) external returns (bytes memory result);
    function credit(address beneficiary, uint256 amount) external;
    function withdrawCredit(address recipient) external;
    function releaseCredit(address beneficiary) external;
    function withdrawUnallocatedEth(address recipient, uint256 amount) external;
    function releaseUnallocatedEth() external;
}
