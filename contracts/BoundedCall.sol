// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

/// @notice Copy successful static return data only after bounding its entire size.
library BoundedCall {
    function query(address target, bytes memory data, uint256 gasLimit, uint256 maxBytes)
        internal
        view
        returns (bool ok, bytes memory result)
    {
        uint256 size;
        assembly ("memory-safe") {
            ok := staticcall(gasLimit, target, add(data, 0x20), mload(data), 0, 0)
            size := returndatasize()
        }
        if (!ok || size > maxBytes) return (false, new bytes(0));
        result = new bytes(size);
        assembly ("memory-safe") { returndatacopy(add(result, 0x20), 0, size) }
    }
}
