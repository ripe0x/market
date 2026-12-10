// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

/// @notice Offer provenance and the authenticated receipt mint.
interface IOfferMarket {
    function payoutRelay() external view returns (address);
    function isOffer(address offer) external view returns (bool);
    function mintOfferReceipt(address recipient) external;
}
