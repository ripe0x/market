// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

/// @notice Exact ETH forwarding without the caller account's execution identity.
/// No balance ledger, administrator, arbitrary calldata, or access to unrelated ETH.
contract PayoutRelay {
    error InvalidRecipient();
    error PaymentFailed();

    function pay(address recipient) external payable {
        if (recipient == address(0) || recipient == address(this)) revert InvalidRecipient();
        if (msg.value == 0) return;
        (bool ok,) = recipient.call{value: msg.value}("");
        if (!ok) revert PaymentFailed();
    }
}
