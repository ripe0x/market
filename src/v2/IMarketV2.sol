// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {PayoutRelay} from "./PayoutRelay.sol";

interface IMarketV2 {
    function payoutRelay() external view returns (PayoutRelay);
    function isAccount(address account) external view returns (bool);
    function tokenOwner(address account) external view returns (address);
    function coreTransfer(address to) external;
    function finalizeAccount() external;
}
