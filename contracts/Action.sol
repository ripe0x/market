// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Spec, Word, Source, Context, Payout, IPolicy, ILedger} from "./Types.sol";
import {Bounded} from "./Bounded.sol";
import {Clones} from "@openzeppelin/contracts/proxy/Clones.sol";
import {Payments} from "./Payments.sol";

/// @notice One fixed invocation from one address. A clone has no general call endpoint.
/// @dev Market is the only caller of state-changing methods; target and policy are untrusted.
contract Action {
    address public immutable market;
    Payments public immutable payments;
    address private immutable implementationSelf = address(this);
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
    }
    modifier onlyMarket() {
        if (msg.sender != market) revert Unauthorized();
        _;
    }
    /// @notice Validate the immutable payload and exact issuance funding before the factory mints.
    /// This function writes no storage and is never reachable through an arbitrary factory call.
    function validateCreation() external payable onlyMarket {
        (address issuer_, uint256 chainId, Spec memory s) = _configuration();
        if (issuer_ == address(0) || chainId != block.chainid) revert InvalidSpec();
        bool hasNumber;
        if (!Bounded.codeMatches(s.target, s.targetHash) || s.target == address(this)
            || s.supply == 0 || s.maxUnits == 0 || s.maxUnits > s.supply
            || s.words.length > 8 || s.policyConfig.length > 512
            || (s.deadline != 0 && s.deadline <= block.timestamp)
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
            Word memory w = s.words[i];
            if (w.source != Source.Fixed && w.value != bytes32(0)) revert InvalidSpec();
            if (w.source == Source.Number) {
                if (hasNumber || s.minNumber > s.maxNumber) revert InvalidSpec();
                hasNumber = true;
            }
        }
        if (!hasNumber && (s.minNumber != 0 || s.maxNumber != 0)) revert InvalidSpec();
        if (msg.value != s.supply * s.backingPerUnit) revert WrongValue();
        if (s.policy != address(0)) _requireTrue(s, abi.encodeCall(IPolicy.validate, (address(this))));
    }
    function _configuration() private view returns (address who, uint256 chainId, Spec memory s) {
        if (address(this) == implementationSelf) revert Unauthorized();
        return abi.decode(Clones.fetchCloneArgs(address(this)), (address, uint256, Spec));
    }
    function spec() public view returns (Spec memory s) { (,,s) = _configuration(); }
    // OpenZeppelin's pinned immutable-argument clone appends the ordinary ABI
    // encoding after its 45-byte proxy. The outer tuple's 3-word head is fixed;
    // Spec has its ordinary 19-word ABI head, including the two dynamic offsets.
    // Read only the required head words, with no alternative encoding or storage.
    uint256 private constant ARGS_START = 45;
    uint256 private constant SPEC_START = ARGS_START + 3 * 32;
    function _head(uint256 offset, uint256 size) private view returns (bytes memory out) {
        if (address(this) == implementationSelf || address(this).code.length < offset + size)
            revert Unauthorized();
        out = new bytes(size);
        assembly ("memory-safe") { extcodecopy(address(), add(out, 32), offset, size) }
    }
    function issuer() public view returns (address) { return abi.decode(_head(ARGS_START, 32), (address)); }
    function commitment() external view returns (bytes32) {
        (address who, uint256 chainId, Spec memory s) = _configuration();
        return keccak256(abi.encode(chainId, market, address(this), who, s));
    }
    function id() public view returns (uint256) { return uint256(uint160(address(this))); }
    function liveSupply() public view returns (uint256) { return ILedger(market).totalSupply(id()); }
    function _expired(uint64 deadline) private view returns (bool) {
        return deadline != 0 && block.timestamp >= deadline;
    }
    function expired() public view returns (bool) {
        return _expired(abi.decode(_head(SPEC_START + 10 * 32, 32), (uint64)));
    }
    function consumable() external view returns (bool) {
        return abi.decode(_head(SPEC_START + 8 * 32, 32), (bool));
    }
    function maySurrender() external view returns (bool) {
        (bool cancelable, uint64 deadline) = abi.decode(_head(SPEC_START + 9 * 32, 64), (bool, uint64));
        return cancelable || _expired(deadline);
    }
    function funding(uint256 q) external view returns (uint256 callerValue, uint256 targetValue) {
        (uint256 maxUnits,,,,,uint256 spent,uint256 value) =
            abi.decode(_head(SPEC_START + 7 * 32, 7 * 32), (uint256,bool,bool,uint64,uint256,uint256,uint256));
        if (q == 0 || q > maxUnits) revert InvalidContext();
        return (q * (value - spent), q * value);
    }
    function preview(Context calldata c) external view returns (bytes memory) { return _calldata(c, spec()); }
    function _calldata(Context calldata c, Spec memory terms) private view returns (bytes memory) {
        if (c.units == 0 || c.units > terms.maxUnits || c.holder == address(0)
            || !payments.validRecipient(c.beneficiary) || c.beneficiary == address(this)
            || (c.number < terms.minNumber || c.number > terms.maxNumber)
        ) revert InvalidContext();
        bytes32[] memory values = new bytes32[](terms.words.length);
        for (uint256 i; i < values.length; ++i) {
            Word memory w = terms.words[i];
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
    function _requireTrue(Spec memory terms, bytes memory data) private view {
        if (!Bounded.codeMatches(terms.policy, terms.policyHash)) revert Unavailable();
        bytes memory out = Bounded.query(terms.policy, data, 500_000, 32);
        if (abi.decode(out, (uint256)) != 1) revert PolicyRejected();
    }
    // No policy means unknown external backing, not a certification.
    function requireBacked() external view {
        Spec memory terms = spec();
        if (!Bounded.codeMatches(terms.target, terms.targetHash)) revert Unavailable();
        if (terms.policy != address(0)) _requireTrue(terms, abi.encodeCall(IPolicy.backed, (address(this))));
    }
    function royaltyInfo(uint256 gross) external view returns (address receiver, uint256 amount) {
        Spec memory terms = spec();
        if (terms.policy == address(0)) return (address(0), 0);
        if (!Bounded.codeMatches(terms.policy, terms.policyHash)
            || !Bounded.codeMatches(terms.target, terms.targetHash)) revert Unavailable();
        (receiver, amount) = abi.decode(Bounded.query(
            terms.policy, abi.encodeCall(IPolicy.royaltyInfo, (address(this), gross)), 500_000, 64
        ), (address, uint256));
        if (amount != 0 && receiver == address(0)) revert PolicyRejected();
        if (amount > gross) amount = gross;
    }
    function salePayouts(uint256 q, uint256 gross)
        external view returns (Payout[2] memory p)
    {
        Spec memory terms = spec();
        if (terms.policy == address(0)) return p;
        if (!Bounded.codeMatches(terms.policy, terms.policyHash)) revert Unavailable();
        p = abi.decode(Bounded.query(
            terms.policy, abi.encodeCall(IPolicy.payouts, (address(this), q, gross)), 500_000, 128
        ), (Payout[2]));
    }
    // For consumable use the ledger has already burned exactly c.units.
    function perform(Context calldata c) external payable onlyMarket returns (bytes32 resultHash) {
        (address who,,Spec memory terms) = _configuration();
        if (_expired(terms.deadline) || who == address(0)
            || !Bounded.codeMatches(terms.target, terms.targetHash)) revert Unavailable();
        bytes memory data = _calldata(c, terms);
        uint256 callerValue = c.units * (terms.valuePerUnit - terms.backingSpentPerUnit);
        if (msg.value != callerValue) revert WrongValue();
        uint256 released = terms.consumable ? c.units * terms.backingPerUnit : 0;
        uint256 reserveAfter = liveSupply() * terms.backingPerUnit;
        if (address(this).balance - msg.value < reserveAfter + released) revert Insolvent();
        resultHash = Bounded.invokeUncapped(terms.target, c.units * terms.valuePerUnit, data);
        if (terms.policy != address(0)) _requireTrue(terms, abi.encodeCall(IPolicy.verify, (address(this), c, resultHash)));
        _refund(terms, c.holder, released - c.units * terms.backingSpentPerUnit);
        if (address(this).balance < reserveAfter) revert Insolvent();
    }
    // Independent of target/policy code and availability. Ledger burns first.
    function refund(address holder, uint256 q) external onlyMarket {
        Spec memory terms = spec();
        uint256 amount = q * terms.backingPerUnit;
        if (address(this).balance < liveSupply() * terms.backingPerUnit + amount) revert Insolvent();
        _refund(terms, holder, amount);
    }
    function _refund(Spec memory terms, address holder, uint256 amount) private {
        if (amount != 0) payments.depositFor{value: amount}(terms.refundTo == address(0) ? holder : terms.refundTo);
    }
    function sweepSurplus() external onlyMarket {
        Spec memory terms = spec();
        uint256 amount = address(this).balance - liveSupply() * terms.backingPerUnit;
        if (amount != 0) payments.depositFor{value: amount}(terms.surplusTo);
    }
    receive() external payable {}
}
