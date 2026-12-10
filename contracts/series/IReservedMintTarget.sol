// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

struct MintReservation {
    uint256 capacity;
    uint256 remaining;
    uint256 minted;
    uint256 unitPrice;
    uint64 deadline;
    bool released;
}

/// @notice Aggregate mint capacity belongs to a series, separately from its ETH backing.
interface IReservedMintTarget {
    function unitPrice() external view returns (uint256);
    function reservation(address series) external view returns (MintReservation memory);
    function reserve(uint256 capacity, uint64 deadline) external;
    function mintReserved(uint256 quantity, address beneficiary) external payable returns (uint256[] memory ids);
    function releaseReservation() external;
    function ownerOf(uint256 id) external view returns (address);
}
