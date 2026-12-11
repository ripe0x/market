// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

// The word template describes emitted bytes, not a proof of target ABI semantics.
enum Source { Fixed, Self, Holder, Beneficiary, Units, Number }
struct Word { Source source; bytes32 value; }
struct Spec {
    address target;
    bytes32 targetHash;
    bytes4 selector;
    Word[] words;
    uint256 minNumber;
    uint256 maxNumber;
    uint256 supply;
    uint256 maxUnits;
    bool consumable;
    bool cancelable;
    uint64 deadline;
    uint256 backingPerUnit;
    uint256 backingSpentPerUnit;
    uint256 valuePerUnit;
    address refundTo; // zero = actual holder at burn
    address surplusTo;
    uint32 gasLimit;
    address policy;
    bytes32 policyHash;
    bytes policyConfig;
}
struct Context { address holder; address beneficiary; uint256 units; uint256 number; }
struct Payout { address recipient; uint256 amount; }
interface IPolicy {
    // Only bounded STATICCALLs. No authority over any account.
    function validate(address action) external view returns (bool);
    function backed(address action) external view returns (bool);
    function verify(address action, Context calldata context, bytes32 resultHash) external view returns (bool);
    // Explicit external royalty advertisement; unrelated deductions are not royalties.
    function royaltyInfo(address action, uint256 gross) external view returns (address, uint256);
    function payouts(address action, address seller, address buyer, uint256 units, uint256 gross)
        external view returns (Payout[2] memory);
}
interface ILedger {
    function totalSupply(uint256 id) external view returns (uint256);
}
