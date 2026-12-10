// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {PayoutRelay} from "./PayoutRelay.sol";

/// @notice Series provenance, canonical balances, and narrowly authenticated kernel transitions.
interface ISeriesMarket {
    function payoutRelay() external view returns (PayoutRelay);
    function isSeries(address account) external view returns (bool);
    function balanceOf(address holder, uint256 id) external view returns (uint256);
    function totalSupply(uint256 id) external view returns (uint256);
    function coreSeriesTransfer(address from, address to, uint256 quantity) external;
    function coreSeriesBurn(address holder, uint256 quantity) external;
    function mintSeriesReceipt(address recipient, uint256 quantity) external returns (uint256 id);
}
