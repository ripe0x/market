// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

/// @notice Address-derived artwork shared by stateless SVG renderers.
interface IAddressArtwork {
    function svg(address subject) external view returns (string memory);
}
