// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {ScopedMarket} from "./ScopedMarket.sol";
import {Payments} from "./Payments.sol";
import {Spec, Word, Source} from "./Types.sol";

/// @notice Application, not a privileged execution module. Both roles are ordinary scoped actions.
contract FeePolicy {
    uint16 public constant MAX_RATE = 100;
    ScopedMarket public immutable market;
    address public immutable incomeOwner;
    address public immutable rateOwner;
    uint16 public rate;
    uint256 public incomeId;
    uint256 public rateId;
    bool public initialized;
    bool private initializing;
    error Unauthorized();
    error InvalidRate();
    error AlreadyInitialized();
    event Initialized(uint256 incomeId, uint256 rateId);
    event RateChanged(uint16 rate);

    constructor(ScopedMarket m, address income, address rateHolder, uint16 initialRate) {
        if (initialRate > MAX_RATE) revert InvalidRate();
        if (income == address(0) || rateHolder == address(0)) revert Unauthorized();
        market = m;
        incomeOwner = income;
        rateOwner = rateHolder;
        rate = initialRate;
    }
    /// @notice Permissionless one-time issuance to committed owners. No residual bootstrap authority.
    function initialize() external {
        if (initialized || initializing) revert AlreadyInitialized();
        initializing = true;
        Spec memory s;
        s.target = address(market.payments());
        s.targetHash = s.target.codehash;
        s.selector = Payments.moveAllCredit.selector;
        s.words = new Word[](2);
        s.words[0] = Word(Source.Beneficiary, bytes32(0));
        s.words[1] = Word(Source.Number, bytes32(0));
        s.maxNumber = type(uint256).max; // caller's minimum collected credit
        s.supply = 1;
        s.maxUnits = 1;
        s.surplusTo = incomeOwner;
        s.gasLimit = 200_000;
        incomeId = market.create(s, incomeOwner);

        s.target = address(this);
        s.targetHash = s.target.codehash;
        s.selector = this.setRate.selector;
        s.words = new Word[](1);
        s.words[0] = Word(Source.Number, bytes32(0));
        s.maxNumber = MAX_RATE;
        s.surplusTo = rateOwner;
        rateId = market.create(s, rateOwner);
        initialized = true;
        initializing = false;
        emit Initialized(incomeId, rateId);
    }
    function currentFee() external view returns (uint16, address) {
        if (!initialized) revert Unauthorized();
        return (rate, address(uint160(incomeId)));
    }
    function setRate(uint16 next) external {
        if (!initialized || msg.sender != address(uint160(rateId))) revert Unauthorized();
        if (next > MAX_RATE) revert InvalidRate();
        rate = next;
        emit RateChanged(next);
    }
}
