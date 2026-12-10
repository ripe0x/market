// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

/// @notice The target caller is independent of the stable Market account.
enum ExecutionIdentity {
    Account,
    SharedExecutor,
    HolderWallet
}

struct ExecutionProfileConfig {
    ExecutionIdentity identity;
    address target;
    bytes32 operation;
    uint256 executionValue;
    uint256 maxChoice;
    bool completeOnSuccess;
}

/// @notice The beneficiary is authenticated separately by the account's executeTo context.
struct ExecutionProfileInput {
    uint256 choice;
}

library ExecutionProfileReceipt {
    function hash(
        address target,
        address account,
        bytes32 operation,
        address executor,
        address beneficiary,
        uint256 choice,
        uint256 sequence,
        uint256 value
    ) internal view returns (bytes32) {
        return keccak256(
            abi.encode(
                "MARKET_TYPED_OPERATION_V2",
                block.chainid,
                target,
                account,
                operation,
                executor,
                beneficiary,
                choice,
                sequence,
                value
            )
        );
    }
}
