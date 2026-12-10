// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

interface ILicensedArtworkTarget {
    function licenseSeries(bytes32 artwork) external view returns (address);
    function currentValue(bytes32 artwork) external view returns (bytes32);
    function updateCount(bytes32 artwork) external view returns (uint256);
    function authorizeSeries(bytes32 artwork) external;
    function updateArtwork(bytes32 artwork, bytes32 value, address holder, address beneficiary)
        external
        returns (uint256 revision);
}
