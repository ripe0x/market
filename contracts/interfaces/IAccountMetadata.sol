// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {AccountState, AccountPhase} from "../MarketTypes.sol";

/// @notice Structural commitments shared by rights and offers. No ownership authority is implied.
interface IAccountMetadata {
    function market() external view returns (address);
    function issuer() external view returns (address);
    function module() external view returns (address);
    function moduleCodehash() external view returns (bytes32);
    function config() external view returns (bytes memory);
    function deadline() external view returns (uint64);
    function activationTermsHash() external view returns (bytes32);
    function commitmentHash() external view returns (bytes32);
    function state() external view returns (AccountState);
    function phase() external view returns (AccountPhase);
    function isExpired() external view returns (bool);
}
