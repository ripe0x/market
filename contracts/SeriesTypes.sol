// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {ExecutionAccess, Payout} from "./MarketTypes.sol";

/// @notice Ownership quantity and permission use are separate immutable choices.
enum UsageMode {
    Consumable,
    Reusable
}

/// @notice All supply is issued once at creation. No issuer retains mint or revoke authority.
struct SeriesSpec {
    address module;
    uint64 deadline;
    ExecutionAccess executionAccess;
    UsageMode usageMode;
    bool holderMayCancel;
    uint256 supply;
    uint256 refundPerUnit;
    address residualBeneficiary;
    bytes config;
}

struct SeriesAskParams {
    uint256 quantity;
    uint256 unitPrice;
    uint256 minUnitProceeds;
    uint256 minFill;
    uint64 expiry;
    bytes sellerTerms;
}

/// @notice A partial fill creates a new revision. Quantity is the unfilled amount.
struct SeriesOffer {
    address seller;
    uint256 quantity;
    uint256 unitPrice;
    uint256 minUnitProceeds;
    uint256 minFill;
    uint64 expiry;
    uint256 revision;
    bytes sellerTerms;
}

struct SeriesBuyLimits {
    bytes32 expectedOffer;
    uint256 maxTotalPrice;
    uint64 validUntil;
}

struct SeriesQuote {
    bool available;
    bytes32 offerHash;
    address seller;
    uint256 quantity;
    uint256 totalPrice;
    uint256 sellerProceeds;
    Payout[] payouts;
}

/// @notice Authenticated actors for one invocation. Neither transfer approval nor a callback
/// argument alone authorizes consumption. The configured policy decides which actors may act.
struct SeriesExecutionContext {
    address holder;
    address actor;
    address payer;
    address beneficiary;
    uint256 quantity;
    uint256 suppliedValue;
}
