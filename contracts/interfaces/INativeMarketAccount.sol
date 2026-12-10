// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {SeriesBuyLimits, SeriesQuote} from "../SeriesTypes.sol";

/// @notice Native onchain acquisition shared by unique positions and quantity series.
/// A unique position accepts quantity one. Purchases always acquire for the actual caller;
/// execution beneficiary is separate and must satisfy the committed module policy.
interface INativeMarketAccount {
    function quoteUnits(address seller, uint256 quantity, address buyer) external view returns (SeriesQuote memory);
    function buyUnits(address seller, uint256 quantity, SeriesBuyLimits calldata limits) external payable;
    function buyUnitsAndExecute(
        address seller,
        uint256 quantity,
        SeriesBuyLimits calldata limits,
        uint256 executionValue,
        address beneficiary,
        bytes calldata input
    ) external payable returns (bytes memory result);
}
