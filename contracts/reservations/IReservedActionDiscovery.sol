// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {IERC165} from "@openzeppelin/contracts/utils/introspection/IERC165.sol";

/// @notice Optional discovery extension to IReservedActionTarget. The pointer may be stale
/// after expiry. Consumers must authenticate the executor and read its current reservation.
interface IReservedActionDiscovery is IERC165 {
    function scopeExecutor(bytes32 scope) external view returns (address);
}
