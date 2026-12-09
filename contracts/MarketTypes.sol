// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

enum AccountState {
    None,
    Active,
    Completed,
    Canceled,
    Expired
}
enum AccountPhase {
    Idle,
    Activating,
    Acquiring,
    Executing,
    Releasing,
    Withdrawing,
    Finalizing
}
enum ExecutionAccess {
    OwnerOnly,
    ModuleControlled
}
enum EthRecoveryMode {
    HolderAtClose,
    FixedBeneficiary
}

struct CreateSpec {
    address module;
    uint64 deadline;
    ExecutionAccess executionAccess;
    bool holderMayCancel;
    EthRecoveryMode ethRecoveryMode;
    address fixedEthRecoveryBeneficiary;
    bytes config;
}

/// @notice A maker-controlled offer. Its recipient and maker remain fixed for its lifetime.
struct OfferSpec {
    address module;
    uint64 deadline;
    address recipient;
    bytes config;
}

struct AskParams {
    uint256 price;
    uint64 expiry;
    uint256 minSellerProceeds;
    bytes sellerTerms;
}

struct Offer {
    address seller;
    uint256 price;
    uint64 expiry;
    uint256 minSellerProceeds;
    uint256 ownershipEpoch;
    uint256 revision;
    bytes sellerTerms;
}

struct BuyLimits {
    bytes32 expectedOffer;
    uint256 maxPrice;
    uint64 validUntil;
}

struct Payout {
    address beneficiary;
    uint256 amount;
}

struct OwnershipQuote {
    bool available;
    bytes32 offerHash;
    address seller;
    uint256 price;
    uint256 sellerProceeds;
    Payout[] payouts;
}
