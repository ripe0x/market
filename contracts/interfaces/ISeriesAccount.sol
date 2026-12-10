// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {AccountState, AccountPhase, ExecutionAccess} from "../MarketTypes.sol";
import {UsageMode, SeriesAskParams, SeriesOffer, SeriesExecutionContext} from "../SeriesTypes.sol";
import {INativeMarketAccount} from "./INativeMarketAccount.sol";

/// @notice Public integration surface for a fixed supply of equivalent permission units.
interface ISeriesAccount is INativeMarketAccount {
    function market() external view returns (address);
    function implementation() external view returns (address);
    function issuer() external view returns (address);
    function module() external view returns (address);
    function moduleCodehash() external view returns (bytes32);
    function tokenId() external view returns (uint256);
    function commitmentHash() external view returns (bytes32);
    function deadline() external view returns (uint64);
    function executionAccess() external view returns (ExecutionAccess);
    function usageMode() external view returns (UsageMode);
    function holderMayCancel() external view returns (bool);
    function initialSupply() external view returns (uint256);
    function outstandingSupply() external view returns (uint256);
    /// @notice Claimed unit entitlement remains with its claimant after later unit transfers.
    /// External asset settlement, if any, belongs to the selected module's committed policy.
    function claimedUnitsOf(address claimant) external view returns (uint256);
    function refundPerUnit() external view returns (uint256);
    function refundLiability() external view returns (uint256);
    function residualBeneficiary() external view returns (address);
    function config() external view returns (bytes memory);
    function activationTerms() external view returns (bytes memory);
    function activationTermsHash() external view returns (bytes32);
    function state() external view returns (AccountState);
    function phase() external view returns (AccountPhase);
    function isActive() external view returns (bool);
    function isExpired() external view returns (bool);
    function balanceOf(address holder) external view returns (uint256);
    function executionContext() external view returns (SeriesExecutionContext memory);
    function setAsk(SeriesAskParams calldata terms) external;
    function cancelAsk() external;
    function offer(address seller) external view returns (SeriesOffer memory terms, bool available, bytes32 offerHash);
    function execute(address holder, uint256 quantity, address beneficiary, bytes calldata input)
        external
        payable
        returns (bytes memory result);
    function cancel(uint256 quantity) external;
    function claim(uint256 quantity) external;
    function finalizeExpiry() external;
    function release(bytes calldata input) external returns (bytes memory result);
    function availableCapital() external view returns (uint256);
    function creditOf(address beneficiary) external view returns (uint256);
    function totalCredits() external view returns (uint256);
    function withdrawCredit(address recipient) external;
    function releaseCredit(address beneficiary) external;
    function withdrawUnallocatedEth(address recipient, uint256 amount) external;
    function releaseUnallocatedEth() external;
}
