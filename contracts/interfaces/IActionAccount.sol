// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {
    AccountState,
    AccountPhase,
    ExecutionAccess,
    EthRecoveryMode,
    AskParams,
    Offer,
    BuyLimits,
    OwnershipQuote
} from "../MarketTypes.sol";

/// @notice Public integration surface for a unique action right and its completed receipt.
/// @dev The Market ERC1155 unique token carries ownership. Module callbacks and factory initialization
/// are separate interfaces; this interface grants no authority beyond the account's own checks.
interface IActionAccount {
    function market() external view returns (address);
    function implementation() external view returns (address);
    function issuer() external view returns (address);
    function module() external view returns (address);
    function moduleCodehash() external view returns (bytes32);
    function tokenId() external view returns (uint256);
    function commitmentHash() external view returns (bytes32);
    function deadline() external view returns (uint64);
    function executionAccess() external view returns (ExecutionAccess);
    function holderMayCancel() external view returns (bool);
    function ethRecoveryMode() external view returns (EthRecoveryMode);
    function fixedEthRecoveryBeneficiary() external view returns (address);
    function config() external view returns (bytes memory);
    function activationTerms() external view returns (bytes memory);
    function activationTermsHash() external view returns (bytes32);

    function state() external view returns (AccountState);
    function phase() external view returns (AccountPhase);
    function isActive() external view returns (bool);
    function isExpired() external view returns (bool);

    /// @notice Current live authority, or zero once the right has closed or expired.
    function controller() external view returns (address);

    /// @notice Current token owner, including a transferable completed receipt.
    function tokenOwner() external view returns (address);
    function closingHolder() external view returns (address);
    function resolvedEthRecoveryBeneficiary() external view returns (address);

    function setAsk(AskParams calldata terms) external;
    function cancelAsk() external;
    function offer() external view returns (Offer memory terms, bool available, bytes32 offerHash);
    function quoteOwnershipSale(address buyer) external view returns (OwnershipQuote memory);
    function buy(BuyLimits calldata limits) external payable;
    function buyAndExecute(BuyLimits calldata limits, uint256 executionValue, bytes calldata input)
        external
        payable
        returns (bytes memory);

    /// @notice Invoke the committed module. A successful invocation need not complete the right.
    function holder() external view returns (address);
    function actor() external view returns (address);
    function payer() external view returns (address);
    function beneficiary() external view returns (address);
    function executeTo(address beneficiary, bytes calldata input) external payable returns (bytes memory);
    function execute(bytes calldata input) external payable returns (bytes memory);

    function cancel() external;
    function finalizeExpiry() external;
    function release(bytes calldata input) external returns (bytes memory);

    /// @notice ETH available to the operation, excluding protected credits and transaction budgets.
    function availableCapital() external view returns (uint256);
    function creditOf(address beneficiary) external view returns (uint256);
    function totalCredits() external view returns (uint256);
    function withdrawCredit(address recipient) external;
    function releaseCredit(address beneficiary) external;
    function withdrawUnallocatedEth(address recipient, uint256 amount) external;
    function releaseUnallocatedEth() external;
}
