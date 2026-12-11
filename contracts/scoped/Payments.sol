// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

/// @notice Only settled ETH. No approvals, administration, generic calls, or access to backing.
contract Payments {
    address public immutable market;
    mapping(address => uint256) public creditOf;
    uint256 public totalCredits;
    error InvalidRecipient();
    error InsufficientCredit();
    error PaymentFailed();
    event Credited(address indexed source, address indexed recipient, uint256 amount);
    event Withdrawn(address indexed owner, address indexed recipient, uint256 amount);

    constructor() { market = msg.sender; }
    function validRecipient(address to) public view returns (bool) {
        return to != address(0) && to != address(this) && to != market;
    }
    function depositFor(address to) external payable {
        if (!validRecipient(to)) revert InvalidRecipient();
        creditOf[to] += msg.value;
        totalCredits += msg.value;
        emit Credited(msg.sender, to, msg.value);
    }
    function withdraw(address to, uint256 amount) external {
        if (!validRecipient(to)) revert InvalidRecipient();
        if (amount > creditOf[msg.sender]) revert InsufficientCredit();
        creditOf[msg.sender] -= amount;
        totalCredits -= amount;
        if (amount != 0) {
            bool ok;
            assembly ("memory-safe") { ok := call(gas(), to, amount, 0, 0, 0, 0) }
            if (!ok) revert PaymentFailed();
        }
        emit Withdrawn(msg.sender, to, amount);
    }
}
