// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {AccountState, AccountPhase} from "./MarketTypes.sol";

/// @notice Shared lifecycle text for rendered and structural fallback metadata.
library ActionMetadataV2 {
    function describe(AccountState state, AccountPhase phase, bool expired)
        internal
        pure
        returns (string memory status, string memory description)
    {
        // Completion remains a receipt even after its former execution deadline.
        if (state == AccountState.Completed) {
            return (
                "completed",
                "A transferable historical receipt of a completed Market action. Receipt ownership grants no live execution authority, previously allocated credits, or frozen recovery rights."
            );
        }
        if (state == AccountState.Canceled) {
            return (
                "canceled",
                "A canceled Market action whose ownership token has been burned. Recorded credits and frozen recovery rights remain with their beneficiaries."
            );
        }
        if (state == AccountState.Expired) {
            return (
                "expired",
                "An expired Market action whose ownership token has been burned. Recorded credits and frozen recovery rights remain with their beneficiaries."
            );
        }
        if (expired) {
            return (
                "expired",
                "An expired Market action awaiting finalization. It cannot be executed or transferred. Finalization burns the ownership token."
            );
        }
        if (state == AccountState.None) {
            return ("activating", "A Market action being activated. It is not yet available for execution or transfer.");
        }
        return (
            phase == AccountPhase.Idle ? "active" : "busy",
            "A transferable Market action with committed onchain execution rules. Execution is subject to its current state, module, and target conditions."
        );
    }
}
