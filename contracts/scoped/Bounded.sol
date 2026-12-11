// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

library Bounded {
    error ExternalFailure();
    error Oversize();
    error InsufficientGas();
    // No automatic copying of hostile return/revert data.
    function query(address target, bytes memory data, uint256 gasLimit, uint256 size)
        internal view returns (bytes memory out)
    {
        if (gasleft() < gasLimit + gasLimit / 63 + 20_000) revert InsufficientGas();
        bool ok;
        uint256 n;
        assembly ("memory-safe") {
            ok := staticcall(gasLimit, target, add(data, 32), mload(data), 0, 0)
            n := returndatasize()
        }
        if (!ok) revert ExternalFailure();
        if (n != size) revert Oversize();
        out = new bytes(n);
        assembly ("memory-safe") { returndatacopy(add(out, 32), 0, n) }
    }
    function invoke(address target, uint256 value, bytes memory data, uint256 gasLimit)
        internal returns (bytes32 resultHash)
    {
        if (gasleft() < gasLimit + gasLimit / 63 + 30_000) revert InsufficientGas();
        bool ok;
        uint256 n;
        assembly ("memory-safe") {
            ok := call(gasLimit, target, value, add(data, 32), mload(data), 0, 0)
            n := returndatasize()
        }
        if (!ok) revert ExternalFailure();
        if (n > 4096) revert Oversize();
        bytes memory out = new bytes(n);
        assembly ("memory-safe") { returndatacopy(add(out, 32), 0, n) }
        resultHash = keccak256(out);
    }
    function codeMatches(address target, bytes32 expected) internal view returns (bool) {
        if (target.code.length == 0 || target.codehash != expected) return false;
        // EIP-7702 delegation designations are not ordinary fixed contract code.
        return target.code.length != 23 || bytes3(target.code) != 0xef0100;
    }
}
