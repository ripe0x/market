// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {ERC1155Holder} from "@openzeppelin/contracts/token/ERC1155/utils/ERC1155Holder.sol";

import {StdInvariant} from "forge-std/StdInvariant.sol";
import {Test} from "forge-std/Test.sol";
import {CoreBase, CoreProbe} from "./helpers/CoreFixtures.sol";
import {Market} from "../../contracts/Market.sol";
import {ActionAccount} from "../../contracts/ActionAccount.sol";
import {
    CreateSpec,
    AskParams,
    BuyLimits,
    AccountState,
    AccountPhase,
    ExecutionAccess,
    EthRecoveryMode
} from "../../contracts/MarketTypes.sol";

/// @dev A small independent ledger model. Every selected operation is valid by construction;
/// its expected capital, individual credits and holder are updated separately from the kernel.
contract AccountingSequence is Test, ERC1155Holder {
    Market public immutable market;
    CoreProbe public immutable probe;
    ActionAccount public account;
    address[4] public participants;
    mapping(address => uint256) public modeledCredit;
    uint256 public modeledCapital;
    uint256 public modeledTotalCredits;
    address public modeledTokenOwner;
    address public modeledClosingHolder;
    AccountState public modeledState;
    bytes32 public originalCommitment;
    uint256 public successfulOperations;

    constructor(Market market_, CoreProbe probe_) {
        market = market_;
        probe = probe_;
        participants[0] = address(this);
        participants[1] = address(0xA11CE);
        participants[2] = address(0xB0B);
        participants[3] = address(0xCAFE);
    }

    function initialize() external payable {
        require(address(account) == address(0));
        CoreProbe.Config memory config;
        config.expectedQuoteCapital = type(uint256).max;
        CreateSpec memory spec = CreateSpec({
            module: address(probe),
            deadline: 0,
            executionAccess: ExecutionAccess.OwnerOnly,
            holderMayCancel: true,
            ethRecoveryMode: EthRecoveryMode.HolderAtClose,
            fixedEthRecoveryBeneficiary: address(0),
            config: abi.encode(config)
        });
        account = market.create{value: msg.value}(spec, address(this));
        modeledCapital = msg.value;
        modeledTokenOwner = address(this);
        modeledState = AccountState.Active;
        originalCommitment = account.commitmentHash();
    }

    function donate(uint96 seed) external {
        uint256 amount = bound(uint256(seed), 0, 1 ether);
        vm.deal(address(this), address(this).balance + amount);
        (bool ok,) = address(account).call{value: amount}("");
        require(ok);
        modeledCapital += amount;
        ++successfulOperations;
    }

    function allocateCredit(uint96 seed, uint8 who) external {
        if (modeledState != AccountState.Active) return;
        uint256 amount = bound(uint256(seed), 0, modeledCapital);
        address payee = participants[who % 4];
        bytes memory input = _input(CoreProbe.Operation.Credit, payee, amount, false);
        vm.prank(modeledTokenOwner);
        account.execute(input);
        modeledCapital -= amount;
        modeledCredit[payee] += amount;
        modeledTotalCredits += amount;
        ++successfulOperations;
    }

    function withdrawCredit(uint8 who) external {
        address payee = participants[who % 4];
        uint256 amount = modeledCredit[payee];
        vm.prank(payee);
        account.withdrawCredit(payee);
        modeledCredit[payee] = 0;
        modeledTotalCredits -= amount;
        ++successfulOperations;
    }

    function listAndBuy(uint96 priceSeed, uint96 refundSeed, uint8 who) external {
        if (modeledState != AccountState.Active) return;
        uint256 price = bound(uint256(priceSeed), 0, 1 ether);
        uint256 refund = bound(uint256(refundSeed), 0, 0.1 ether);
        address seller = modeledTokenOwner;
        address buyer = participants[1 + who % 2];
        if (buyer == seller) buyer = buyer == participants[1] ? participants[2] : participants[1];
        vm.prank(seller);
        account.setAsk(AskParams(price, 0, price, ""));
        (,, bytes32 hash) = account.offer();
        vm.deal(buyer, buyer.balance + price + refund);
        vm.deal(address(this), address(this).balance + price + refund);
        vm.prank(buyer);
        account.buy{value: price + refund}(BuyLimits(hash, price, 0));
        modeledCredit[seller] += price;
        modeledCredit[buyer] += refund;
        modeledTotalCredits += price + refund;
        modeledTokenOwner = buyer;
        ++successfulOperations;
    }

    function transfer(uint8 who) external {
        if (modeledState != AccountState.Active && modeledState != AccountState.Completed) return;
        address next = participants[who % 4];
        address previous = modeledTokenOwner;
        vm.prank(previous);
        market.safeTransferFrom(previous, next, uint256(uint160(address(account))), 1, "");
        modeledTokenOwner = next;
        ++successfulOperations;
    }

    function partialExecution() external {
        if (modeledState != AccountState.Active) return;
        bytes memory input = _input(CoreProbe.Operation.Observe, address(0), 0, false);
        vm.prank(modeledTokenOwner);
        account.execute(input);
        ++successfulOperations;
    }

    function close(uint8 seed, bool complete) external {
        if (modeledState != AccountState.Active || seed % 8 != 0) return;
        address holder = modeledTokenOwner;
        bytes memory input = _input(CoreProbe.Operation.Observe, address(0), 0, true);
        vm.prank(holder);
        if (complete) account.execute(input);
        else account.cancel();
        modeledClosingHolder = holder;
        modeledState = complete ? AccountState.Completed : AccountState.Canceled;
        if (!complete) modeledTokenOwner = address(0);
        ++successfulOperations;
    }

    function recover(uint96 seed) external {
        if (modeledState == AccountState.Active) return;
        uint256 amount = bound(uint256(seed), 0, modeledCapital);
        address holder = modeledClosingHolder;
        vm.prank(holder);
        account.withdrawUnallocatedEth(holder, amount);
        modeledCapital -= amount;
        ++successfulOperations;
    }

    function _input(CoreProbe.Operation op, address payee, uint256 amount, bool complete)
        private
        pure
        returns (bytes memory)
    {
        return abi.encode(CoreProbe.Input(op, payee, amount, complete, ""));
    }

    receive() external payable {}
}

contract InvariantTest is StdInvariant, CoreBase {
    AccountingSequence internal sequence;

    function setUp() public override {
        super.setUp();
        sequence = new AccountingSequence(market, probe);
        sequence.initialize{value: 10 ether}();
        bytes4[] memory selectors = new bytes4[](8);
        selectors[0] = sequence.donate.selector;
        selectors[1] = sequence.allocateCredit.selector;
        selectors[2] = sequence.withdrawCredit.selector;
        selectors[3] = sequence.listAndBuy.selector;
        selectors[4] = sequence.transfer.selector;
        selectors[5] = sequence.partialExecution.selector;
        selectors[6] = sequence.close.selector;
        selectors[7] = sequence.recover.selector;
        targetContract(address(sequence));
        targetSelector(FuzzSelector({addr: address(sequence), selectors: selectors}));
    }

    /// forge-config: default.invariant.fail-on-revert = true
    function invariantAccountingAndAuthorityMatchIndependentModel() public view {
        ActionAccount account = sequence.account();
        uint256 credits = sequence.modeledTotalCredits();
        uint256 capital = sequence.modeledCapital();
        assertEq(account.totalCredits(), credits);
        assertEq(account.availableCapital(), capital);
        assertEq(address(account).balance, credits + capital);
        uint256 sum;
        for (uint256 i; i < 4; ++i) {
            address participant = sequence.participants(i);
            uint256 expected = sequence.modeledCredit(participant);
            assertEq(account.creditOf(participant), expected);
            sum += expected;
        }
        assertEq(sum, credits);
        assertEq(account.creditOf(address(account)), 0);
        assertEq(account.creditOf(address(0)), 0);
        assertEq(account.tokenOwner(), sequence.modeledTokenOwner());
        assertEq(uint256(account.state()), uint256(sequence.modeledState()));
        if (sequence.modeledState() == AccountState.Active) {
            assertEq(account.controller(), sequence.modeledTokenOwner());
        } else {
            assertEq(account.controller(), address(0));
            assertEq(account.closingHolder(), sequence.modeledClosingHolder());
            assertEq(account.resolvedEthRecoveryBeneficiary(), sequence.modeledClosingHolder());
            (, bool available,) = account.offer();
            assertFalse(available);
        }
        assertEq(account.commitmentHash(), sequence.originalCommitment());
        assertEq(uint256(account.phase()), uint256(AccountPhase.Idle));
        assertEq(account.reservedBudget(), 0);
        assertEq(account.actor(), address(0));
        assertEq(account.suppliedValue(), 0);
        assertEq(account.inputHash(), bytes32(0));
    }
}
