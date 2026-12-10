// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {StdInvariant} from "forge-std/StdInvariant.sol";
import {Test} from "forge-std/Test.sol";
import {Market} from "../../contracts/Market.sol";
import {SeriesAccount} from "../../contracts/SeriesAccount.sol";
import {ISeriesMarket} from "../../contracts/ISeriesMarket.sol";
import {AccountState, AccountPhase, ExecutionAccess} from "../../contracts/MarketTypes.sol";
import {UsageMode, SeriesSpec, SeriesAskParams, SeriesBuyLimits} from "../../contracts/SeriesTypes.sol";
import {MarketDeploy} from "./helpers/MarketDeploy.sol";
import {SeriesProbe, SeriesCounter} from "./helpers/SeriesFixtures.sol";

/// @dev Independent integer model of units, collateral, premiums, credits, spending and
/// withdrawals. Selected operations are valid by construction; any handler revert is a defect.
contract SeriesAccountingSequence is Test {
    uint256 public constant RESERVE = 0.1 ether;
    uint64 public constant END = 1_500_000;
    Market public immutable market;
    SeriesProbe public immutable probe;
    SeriesCounter public immutable counter;
    address public immutable residual = address(0xBEEF1);
    SeriesAccount public account;
    uint256 public id;
    address[4] public participants;
    uint256[4] public modeledUnits;
    uint256[4] public modeledCredit;
    uint256[4] public modeledClaimedUnits;
    uint256 public modeledTotalCredits;
    uint256 public modeledSurplus;
    uint256 public modeledOutstanding;
    uint256 public modeledConsumed;
    uint256 public modeledClaimed;
    uint256 public totalDeposited;
    uint256 public totalWithdrawn;
    uint256 public successfulOperations;
    bool public expired;
    bytes32 public originalCommitment;

    constructor(Market market_, SeriesProbe probe_, SeriesCounter counter_) {
        market = market_;
        probe = probe_;
        counter = counter_;
        participants = [address(0xA100), address(0xA101), address(0xA102), address(0xA103)];
    }

    function initialize() external payable {
        require(address(account) == address(0));
        SeriesProbe.Config memory c;
        c.target = address(counter);
        c.unitSpend = RESERVE;
        SeriesSpec memory s = SeriesSpec({
            module: address(probe),
            deadline: END,
            executionAccess: ExecutionAccess.OwnerOnly,
            usageMode: UsageMode.Consumable,
            holderMayCancel: true,
            supply: 100,
            refundPerUnit: RESERVE,
            residualBeneficiary: residual,
            config: abi.encode(c)
        });
        vm.deal(participants[0], participants[0].balance + msg.value);
        vm.prank(participants[0]);
        account = market.createSeries{value: msg.value}(s, participants[0]);
        id = account.tokenId();
        modeledUnits[0] = 100;
        modeledOutstanding = 100;
        totalDeposited = msg.value;
        originalCommitment = account.commitmentHash();
    }

    function donate(uint96 seed) external {
        uint256 amount = bound(uint256(seed), 0, 0.5 ether);
        vm.deal(address(this), address(this).balance + amount);
        (bool ok,) = address(account).call{value: amount}("");
        require(ok);
        modeledSurplus += amount;
        totalDeposited += amount;
        ++successfulOperations;
    }

    function listAndBuy(uint8 sellerSeed, uint8 buyerSeed, uint8 quantitySeed, uint96 priceSeed, uint96 refundSeed)
        external
    {
        if (!_active()) return;
        uint256 sellerIndex = uint256(sellerSeed) % 4;
        uint256 sellerUnits = modeledUnits[sellerIndex];
        if (sellerUnits == 0) return;
        uint256 buyerIndex = (sellerIndex + 1 + uint256(buyerSeed) % 3) % 4;
        uint256 amount = bound(uint256(quantitySeed), 1, sellerUnits);
        uint256 unitPrice = bound(uint256(priceSeed), 0, 0.02 ether);
        uint256 price = unitPrice * amount;
        uint256 refund = bound(uint256(refundSeed), 0, 0.03 ether);
        address seller = participants[sellerIndex];
        address buyer = participants[buyerIndex];
        vm.prank(seller);
        account.setAsk(SeriesAskParams(sellerUnits, unitPrice, unitPrice, 1, 0, ""));
        (,, bytes32 hash) = account.offer(seller);
        vm.deal(buyer, buyer.balance + price + refund);
        vm.deal(address(this), address(this).balance + price + refund);
        vm.prank(buyer);
        account.buyUnits{value: price + refund}(seller, amount, SeriesBuyLimits(hash, price, 0));
        modeledUnits[sellerIndex] -= amount;
        modeledUnits[buyerIndex] += amount;
        _credit(sellerIndex, price);
        _credit(buyerIndex, refund);
        totalDeposited += price + refund;
        ++successfulOperations;
    }

    function transfer(uint8 fromSeed, uint8 toSeed, uint8 quantitySeed) external {
        uint256 fromIndex = uint256(fromSeed) % 4;
        if (modeledUnits[fromIndex] == 0) return;
        uint256 toIndex = uint256(toSeed) % 4;
        uint256 amount = bound(uint256(quantitySeed), 0, modeledUnits[fromIndex]);
        address from = participants[fromIndex];
        vm.prank(from);
        market.safeTransferFrom(from, participants[toIndex], id, amount, "");
        modeledUnits[fromIndex] -= amount;
        modeledUnits[toIndex] += amount;
        ++successfulOperations;
    }

    function execute(uint8 whoSeed, uint8 quantitySeed, uint96 valueSeed) external {
        if (!_active()) return;
        uint256 index = uint256(whoSeed) % 4;
        if (modeledUnits[index] == 0) return;
        uint256 amount = bound(uint256(quantitySeed), 1, modeledUnits[index]);
        uint256 value = bound(uint256(valueSeed), 0, 0.03 ether);
        address owner = participants[index];
        vm.deal(owner, owner.balance + value);
        vm.deal(address(this), address(this).balance + value);
        vm.prank(owner);
        account.execute{value: value}(owner, amount, owner, "");
        modeledUnits[index] -= amount;
        modeledOutstanding -= amount;
        modeledConsumed += amount;
        // Spending is exactly amount*RESERVE; supplied value remains a credit to this payer/holder.
        _credit(index, value);
        totalDeposited += value;
        ++successfulOperations;
    }

    function cancel(uint8 whoSeed, uint8 quantitySeed) external {
        if (!_active()) return;
        uint256 index = uint256(whoSeed) % 4;
        if (modeledUnits[index] == 0) return;
        uint256 amount = bound(uint256(quantitySeed), 1, modeledUnits[index]);
        vm.prank(participants[index]);
        account.cancel(amount);
        _claimModel(index, amount);
        ++successfulOperations;
    }

    function expire(uint8 seed) external {
        if (expired || modeledOutstanding == 0 || seed % 16 != 0) return;
        vm.warp(END);
        account.finalizeExpiry();
        expired = true;
        ++successfulOperations;
    }

    function claim(uint8 whoSeed, uint8 quantitySeed) external {
        if (!expired) return;
        uint256 index = uint256(whoSeed) % 4;
        if (modeledUnits[index] == 0) return;
        uint256 amount = bound(uint256(quantitySeed), 1, modeledUnits[index]);
        vm.prank(participants[index]);
        account.claim(amount);
        _claimModel(index, amount);
        ++successfulOperations;
    }

    function withdrawCredit(uint8 seed) external {
        uint256 index = uint256(seed) % 4;
        address owner = participants[index];
        uint256 amount = modeledCredit[index];
        vm.prank(owner);
        account.withdrawCredit(owner);
        modeledCredit[index] = 0;
        modeledTotalCredits -= amount;
        totalWithdrawn += amount;
        ++successfulOperations;
    }

    function recover(uint96 seed) external {
        if (!expired && modeledOutstanding != 0) return;
        uint256 amount = bound(uint256(seed), 0, modeledSurplus);
        vm.prank(residual);
        account.withdrawUnallocatedEth(residual, amount);
        modeledSurplus -= amount;
        totalWithdrawn += amount;
        ++successfulOperations;
    }

    function _active() private view returns (bool) {
        return !expired && modeledOutstanding != 0;
    }

    function _claimModel(uint256 index, uint256 amount) private {
        modeledUnits[index] -= amount;
        modeledOutstanding -= amount;
        modeledClaimed += amount;
        modeledClaimedUnits[index] += amount;
        _credit(index, amount * RESERVE);
    }

    function _credit(uint256 index, uint256 amount) private {
        modeledCredit[index] += amount;
        modeledTotalCredits += amount;
    }
}

contract SeriesInvariantTest is StdInvariant, Test {
    Market internal market;
    SeriesAccountingSequence internal sequence;

    function setUp() public {
        vm.warp(1_000_000);
        vm.deal(address(this), 1_000 ether);
        market = MarketDeploy.deploy(address(0));
        SeriesCounter counter = new SeriesCounter();
        SeriesProbe probe = new SeriesProbe(ISeriesMarket(address(market)));
        sequence = new SeriesAccountingSequence(market, probe, counter);
        sequence.initialize{value: 10 ether}();
        bytes4[] memory selectors = new bytes4[](9);
        selectors[0] = sequence.donate.selector;
        selectors[1] = sequence.listAndBuy.selector;
        selectors[2] = sequence.transfer.selector;
        selectors[3] = sequence.execute.selector;
        selectors[4] = sequence.cancel.selector;
        selectors[5] = sequence.expire.selector;
        selectors[6] = sequence.claim.selector;
        selectors[7] = sequence.withdrawCredit.selector;
        selectors[8] = sequence.recover.selector;
        targetContract(address(sequence));
        targetSelector(FuzzSelector({addr: address(sequence), selectors: selectors}));
    }

    /// forge-config: default.invariant.fail-on-revert = true
    function invariantUnitsFundsCreditsAndSupplyMatchIndependentModel() public view {
        SeriesAccount account = sequence.account();
        uint256 outstanding = sequence.modeledOutstanding();
        uint256 consumed = sequence.modeledConsumed();
        uint256 claimed = sequence.modeledClaimed();
        uint256 credits = sequence.modeledTotalCredits();
        uint256 surplus = sequence.modeledSurplus();
        uint256 supplySum;
        uint256 creditSum;
        uint256 claimSum;
        for (uint256 i; i < 4; ++i) {
            address participant = sequence.participants(i);
            uint256 units = sequence.modeledUnits(i);
            uint256 credit = sequence.modeledCredit(i);
            assertEq(account.balanceOf(participant), units);
            assertEq(account.creditOf(participant), credit);
            uint256 participantClaims = sequence.modeledClaimedUnits(i);
            assertEq(account.claimedUnitsOf(participant), participantClaims);
            supplySum += units;
            creditSum += credit;
            claimSum += participantClaims;
        }
        assertEq(supplySum, outstanding);
        assertEq(creditSum, credits);
        assertEq(claimSum, claimed);
        assertEq(outstanding + consumed + claimed, 100);
        assertEq(account.outstandingSupply(), outstanding);
        assertEq(account.consumedQuantity(), consumed);
        assertEq(account.claimedQuantity(), claimed);
        assertEq(market.totalSupply(sequence.id()), outstanding);
        assertEq(account.refundLiability(), outstanding * sequence.RESERVE());
        assertEq(account.totalCredits(), credits);
        assertEq(account.availableCapital(), surplus);
        assertEq(address(account).balance, outstanding * sequence.RESERVE() + credits + surplus);
        assertEq(sequence.counter().received(), consumed * sequence.RESERVE());
        assertEq(
            address(account).balance + sequence.counter().received() + sequence.totalWithdrawn(),
            sequence.totalDeposited()
        );
        AccountState expected =
            outstanding == 0 ? AccountState.Completed : sequence.expired() ? AccountState.Expired : AccountState.Active;
        assertEq(uint256(account.state()), uint256(expected));
        assertEq(account.commitmentHash(), sequence.originalCommitment());
        assertEq(uint256(account.phase()), uint256(AccountPhase.Idle));
        assertEq(account.actor(), address(0));
        assertEq(account.holder(), address(0));
        assertEq(account.payer(), address(0));
        assertEq(account.beneficiary(), address(0));
        assertEq(account.quantity(), 0);
        assertEq(account.reservedBudget(), 0);
        assertEq(account.suppliedValue(), 0);
        assertEq(account.inputHash(), bytes32(0));
        assertEq(account.creditOf(address(0)), 0);
        assertEq(account.creditOf(address(account)), 0);
    }
}
