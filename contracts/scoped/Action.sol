// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Spec, Word, Source, Context, Payout, IPolicy, ILedger} from "./Types.sol";
import {Bounded} from "./Bounded.sol";
import {Payments} from "./Payments.sol";

/// @notice One fixed invocation from one address. A clone has no general call endpoint.
/// @dev Market is the only caller of state-changing methods; target and policy are untrusted.
contract Action {
    address public immutable market;
    Payments public immutable payments;
    bool private initialized;
    address public issuer;
    Spec private terms;
    bool private hasNumber;
    bytes32 public commitment;
    error Unauthorized();
    error InvalidSpec();
    error InvalidContext();
    error Unavailable();
    error WrongValue();
    error Insolvent();
    error PolicyRejected();

    constructor(Payments p) {
        market = msg.sender;
        payments = p;
        initialized = true; // lock implementation; clones begin with empty storage
    }
    modifier onlyMarket() {
        if (msg.sender != market) revert Unauthorized();
        _;
    }
    function initialize(Spec calldata s, address issuer_) external payable onlyMarket {
        if (initialized || issuer_ == address(0)) revert InvalidSpec();
        if (!Bounded.codeMatches(s.target, s.targetHash) || s.target == address(this)
            || s.supply == 0 || s.maxUnits == 0 || s.maxUnits > s.supply
            || s.words.length > 8 || s.policyConfig.length > 512
            || (s.deadline != 0 && s.deadline <= block.timestamp)
            || s.gasLimit < 10_000 || s.gasLimit > 2_000_000
            || !payments.validRecipient(s.surplusTo) || s.surplusTo == address(this)
            || (s.refundTo != address(0) && (!payments.validRecipient(s.refundTo) || s.refundTo == address(this)))
            || s.backingSpentPerUnit > s.backingPerUnit || s.backingSpentPerUnit > s.valuePerUnit
            || (!s.consumable && s.backingSpentPerUnit != 0)
            || (s.backingPerUnit != 0 && !s.cancelable && s.deadline == 0)
            || (s.backingPerUnit != 0 && s.supply > type(uint256).max / s.backingPerUnit)
            || (s.valuePerUnit != 0 && s.supply > type(uint256).max / s.valuePerUnit)
        ) revert InvalidSpec();
        if (s.policy == address(0)) {
            if (s.policyHash != bytes32(0) || s.policyConfig.length != 0) revert InvalidSpec();
        } else if (!Bounded.codeMatches(s.policy, s.policyHash)) revert InvalidSpec();
        for (uint256 i; i < s.words.length; ++i) {
            Word calldata w = s.words[i];
            if (w.source != Source.Fixed && w.value != bytes32(0)) revert InvalidSpec();
            if (w.source == Source.Number) {
                if (hasNumber || s.minNumber > s.maxNumber) revert InvalidSpec();
                hasNumber = true;
            }
        }
        if (!hasNumber && (s.minNumber != 0 || s.maxNumber != 0)) revert InvalidSpec();
        if (msg.value != s.supply * s.backingPerUnit) revert WrongValue();
        initialized = true;
        issuer = issuer_;
        terms = s;
        commitment = keccak256(abi.encode(block.chainid, market, address(this), issuer_, s));
        if (s.policy != address(0)) _requireTrue(abi.encodeCall(IPolicy.validate, (address(this))));
    }
    function spec() external view returns (Spec memory) { return terms; }
    function id() public view returns (uint256) { return uint256(uint160(address(this))); }
    function liveSupply() public view returns (uint256) { return ILedger(market).totalSupply(id()); }
    function expired() public view returns (bool) { return terms.deadline != 0 && block.timestamp >= terms.deadline; }
    function live() external view returns (bool) { return issuer != address(0) && !expired() && liveSupply() != 0; }
    function funding(uint256 q) external view returns (uint256 callerValue, uint256 targetValue) {
        if (q == 0 || q > terms.maxUnits) revert InvalidContext();
        return (q * (terms.valuePerUnit - terms.backingSpentPerUnit), q * terms.valuePerUnit);
    }
    function preview(Context calldata c) external view returns (bytes memory) { return _calldata(c); }
    function _calldata(Context calldata c) private view returns (bytes memory) {
        if (c.units == 0 || c.units > terms.maxUnits || c.holder == address(0)
            || !payments.validRecipient(c.beneficiary) || c.beneficiary == address(this)
            || (hasNumber ? (c.number < terms.minNumber || c.number > terms.maxNumber) : c.number != 0)
        ) revert InvalidContext();
        bytes32[] memory values = new bytes32[](terms.words.length);
        for (uint256 i; i < values.length; ++i) {
            Word storage w = terms.words[i];
            Source k = w.source;
            if (k == Source.Fixed) values[i] = w.value;
            else if (k == Source.Self) values[i] = bytes32(uint256(uint160(address(this))));
            else if (k == Source.Holder) values[i] = bytes32(uint256(uint160(c.holder)));
            else if (k == Source.Beneficiary) values[i] = bytes32(uint256(uint160(c.beneficiary)));
            else if (k == Source.Units) values[i] = bytes32(c.units);
            else values[i] = bytes32(c.number);
        }
        return abi.encodePacked(terms.selector, values);
    }
    function _requireTrue(bytes memory data) private view {
        if (!Bounded.codeMatches(terms.policy, terms.policyHash)) revert Unavailable();
        bytes memory out = Bounded.query(terms.policy, data, 500_000, 32);
        if (abi.decode(out, (uint256)) != 1) revert PolicyRejected();
    }
    // No policy means unknown external backing, not a certification.
    function requireBacked() external view {
        if (!Bounded.codeMatches(terms.target, terms.targetHash)) revert Unavailable();
        if (terms.policy != address(0)) _requireTrue(abi.encodeCall(IPolicy.backed, (address(this))));
    }
    function royaltyInfo(uint256 gross) external view returns (address receiver, uint256 amount) {
        if (terms.policy == address(0)) return (address(0), 0);
        if (!Bounded.codeMatches(terms.policy, terms.policyHash)
            || !Bounded.codeMatches(terms.target, terms.targetHash)) revert Unavailable();
        (receiver, amount) = abi.decode(Bounded.query(
            terms.policy, abi.encodeCall(IPolicy.royaltyInfo, (address(this), gross)), 500_000, 64
        ), (address, uint256));
        if (amount != 0 && receiver == address(0)) revert PolicyRejected();
        if (amount > gross) amount = gross;
    }
    function salePayouts(address seller, address buyer, uint256 q, uint256 gross)
        external view returns (Payout[2] memory p)
    {
        if (terms.policy == address(0)) return p;
        if (!Bounded.codeMatches(terms.policy, terms.policyHash)) revert Unavailable();
        p = abi.decode(Bounded.query(
            terms.policy, abi.encodeCall(IPolicy.payouts, (address(this), seller, buyer, q, gross)), 500_000, 128
        ), (Payout[2]));
    }
    // For consumable use the ledger has already burned exactly c.units.
    function perform(Context calldata c) external payable onlyMarket returns (bytes32 resultHash) {
        if (expired() || issuer == address(0) || !Bounded.codeMatches(terms.target, terms.targetHash)) revert Unavailable();
        bytes memory data = _calldata(c);
        uint256 callerValue = c.units * (terms.valuePerUnit - terms.backingSpentPerUnit);
        if (msg.value != callerValue) revert WrongValue();
        uint256 released = terms.consumable ? c.units * terms.backingPerUnit : 0;
        uint256 reserveAfter = liveSupply() * terms.backingPerUnit;
        if (address(this).balance - msg.value < reserveAfter + released) revert Insolvent();
        resultHash = Bounded.invoke(terms.target, c.units * terms.valuePerUnit, data, terms.gasLimit);
        if (terms.policy != address(0)) _requireTrue(abi.encodeCall(IPolicy.verify, (address(this), c, resultHash)));
        _refund(c.holder, released - c.units * terms.backingSpentPerUnit);
        if (address(this).balance < reserveAfter) revert Insolvent();
    }
    // Independent of target/policy code and availability. Ledger burns first.
    function refund(address holder, uint256 q) external onlyMarket {
        uint256 amount = q * terms.backingPerUnit;
        if (address(this).balance < liveSupply() * terms.backingPerUnit + amount) revert Insolvent();
        _refund(holder, amount);
    }
    function _refund(address holder, uint256 amount) private {
        if (amount != 0) payments.depositFor{value: amount}(terms.refundTo == address(0) ? holder : terms.refundTo);
    }
    function sweepSurplus() external onlyMarket {
        uint256 amount = address(this).balance - liveSupply() * terms.backingPerUnit;
        if (amount != 0) payments.depositFor{value: amount}(terms.surplusTo);
    }
    receive() external payable {}
}
