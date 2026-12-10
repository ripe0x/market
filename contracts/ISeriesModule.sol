// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Payout} from "./MarketTypes.sol";
import {SeriesExecutionContext} from "./SeriesTypes.sol";

/// @notice Permissionless module interface. A module must authenticate the calling account
/// and every callback field before acting on an issuer's, holder's or actor's authority.
interface ISeriesModule {
    function onActivate(address account, bytes calldata config) external returns (bytes memory activationTerms);
    function onExecute(
        SeriesExecutionContext calldata context,
        bytes calldata config,
        bytes calldata activationTerms,
        bytes calldata input
    ) external returns (bytes memory result);
    function onRelease(address actor, bytes calldata config, bytes calldata activationTerms, bytes calldata input)
        external
        returns (bytes memory result);
    function quantitySalePayouts(
        address account,
        address seller,
        address buyer,
        uint256 quantity,
        uint256 totalPrice,
        bytes calldata sellerTerms
    ) external view returns (Payout[] memory payouts);
}
