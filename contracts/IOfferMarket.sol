// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

/// @notice Offer provenance and its narrowly authorized completion callback.
interface IOfferMarket {
    function payoutRelay() external view returns (address);
    function isOffer(address offer) external view returns (bool);
    function finalizeOffer() external;
}
