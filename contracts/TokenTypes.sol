// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

/// @notice An ID's mode is fixed at creation and never changes or permits replenishment.
enum TokenKind {
    None,
    Unique,
    Series,
    OfferReceipt,
    UseReceipt
}

/// @notice Historical evidence only. A receipt never carries its source units or their claims.
struct UseReceipt {
    address series;
    address holder;
    address actor;
    address beneficiary;
    uint256 quantity;
    uint256 ordinal;
}
