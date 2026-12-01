// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Base} from "./utils/Base.sol";
import {Rejecter} from "./utils/Mocks.sol";
import {Market} from "../src/Market.sol";
import {Actions} from "../src/Actions.sol";
import {IAction, Order, OrderSpec, OrderState, Phase} from "../src/Order.sol";
import {ActionBase} from "../actions/ActionBase.sol";
import {ExchangeAction} from "../actions/ExchangeAction.sol";
import {CoveredNFTPurchase} from "../actions/CoveredNFTPurchase.sol";
import {Clones} from "@openzeppelin/contracts/proxy/Clones.sol";
import {Vm} from "forge-std/Vm.sol";
import {IERC721Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";

// ---------------------------------------------------------------------------
// Scripted test action ("ProbeAction")
//
// A real IAction implementation (extends the shipped ActionBase so every callback runs the
// genuine authentication path). It does nothing on its own; each `execute`/`release` carries an
// encoded list of steps the probe performs AS the order, so the tests can drive core semantics
// (credit, call, reentry) without leaning on the shipped trading actions. Anyone may execute it.
// ---------------------------------------------------------------------------

uint8 constant OP_CREDIT = 1; // o.credit(addr, amount)
uint8 constant OP_PAY = 2; // o.call(addr, amount, "")
uint8 constant OP_CALLRAW = 3; // o.call(addr, amount, data)
uint8 constant OP_RE_EXECUTE = 4; // o.execute("")
uint8 constant OP_RE_CANCEL = 5; // o.cancel()
uint8 constant OP_RE_RELEASE = 7; // o.release(addr, "")
uint8 constant OP_RE_WSURPLUS = 8; // o.withdrawSurplus(addr, amount)
uint8 constant OP_RE_RCREDIT = 9; // o.releaseCredit(addr)
uint8 constant OP_RE_WCREDIT = 10; // o.withdrawCredit(addr)

struct Step {
    uint8 op;
    address addr;
    uint256 amount;
    bytes data;
}

/// @dev Encode the full input the probe reads: an ordered step list, the completion flag and a
/// revert-at-end switch (for atomicity tests).
function encodeRun(Step[] memory steps, bool complete, bool doRevert) pure returns (bytes memory) {
    return abi.encode(steps, complete, doRevert);
}

function noSteps() pure returns (Step[] memory s) {
    s = new Step[](0);
}

function oneStep(uint8 op, address addr, uint256 amount, bytes memory data) pure returns (Step[] memory s) {
    s = new Step[](1);
    s[0] = Step(op, addr, amount, data);
}

function twoSteps(Step memory a, Step memory b) pure returns (Step[] memory s) {
    s = new Step[](2);
    s[0] = a;
    s[1] = b;
}

/// @dev Plain "finish now" / "stay live" input with no side effects.
function runComplete(bool complete) pure returns (bytes memory) {
    return encodeRun(noSteps(), complete, false);
}

contract ProbeAction is ActionBase {
    bytes internal constant TERMS = hex"5052"; // constant activation terms ("PR")

    error ProbeRevert();

    constructor(Market market_) ActionBase(market_) {}

    function onActivate(address order, bytes calldata) external view returns (bytes memory) {
        _activating(order);
        return TERMS;
    }

    function onExecute(address actor, uint256 value, bytes calldata config, bytes calldata terms, bytes calldata input)
        external
        returns (bool, bytes memory)
    {
        Order o = _executing(actor, value, config, terms);
        (Step[] memory steps, bool complete, bool doRevert) = _decode(input);
        _run(o, steps);
        if (doRevert) revert ProbeRevert();
        return (complete, "");
    }

    function onRelease(
        address actor,
        address recipient,
        bytes calldata config,
        bytes calldata terms,
        bytes calldata input
    ) external returns (bytes memory) {
        Order o = _releasing(actor, recipient, config, terms);
        (Step[] memory steps,, bool doRevert) = _decode(input);
        _run(o, steps);
        if (doRevert) revert ProbeRevert();
        return "";
    }

    function _decode(bytes calldata input) private pure returns (Step[] memory steps, bool complete, bool doRevert) {
        if (input.length == 0) return (noSteps(), false, false);
        (steps, complete, doRevert) = abi.decode(input, (Step[], bool, bool));
    }

    function _run(Order o, Step[] memory steps) private {
        for (uint256 i; i < steps.length; ++i) {
            Step memory s = steps[i];
            if (s.op == OP_CREDIT) o.credit(s.addr, s.amount);
            else if (s.op == OP_PAY) o.call(s.addr, s.amount, "");
            else if (s.op == OP_CALLRAW) o.call(s.addr, s.amount, s.data);
            else if (s.op == OP_RE_EXECUTE) o.execute("");
            else if (s.op == OP_RE_CANCEL) o.cancel();
            else if (s.op == OP_RE_RELEASE) o.release(s.addr, "");
            else if (s.op == OP_RE_WSURPLUS) o.withdrawSurplus(s.addr, s.amount);
            else if (s.op == OP_RE_RCREDIT) o.releaseCredit(s.addr);
            else if (s.op == OP_RE_WCREDIT) o.withdrawCredit(s.addr);
            else revert("probe: bad op");
        }
    }
}

/// @dev A contract owner whose ERC721 receive hook always reverts. Proves `mint` never calls it.
contract RevertingReceiver {
    function onERC721Received(address, address, uint256, bytes calldata) external pure returns (bytes4) {
        revert("no receive");
    }
}

/// @dev Owner that reenters the order from a callback the action makes mid-execute.
contract Reenterer {
    Order public order;

    function setOrder(Order o) external {
        order = o;
    }

    function reCancel() external {
        order.cancel();
    }

    function reWithdraw(address to) external {
        order.withdrawSurplus(to, 1);
    }

    receive() external payable {}
}

/// @dev Executes two independent orders inside one transaction.
contract Composer {
    function execBoth(Order a, Order b, bytes calldata ia, bytes calldata ib) external {
        a.execute(ia);
        b.execute(ib);
    }
}

/// @notice Shared setup for every probe-driven suite.
abstract contract ProbeBase is Base {
    ProbeAction probe;

    function setUp() public virtual override {
        super.setUp();
        probe = new ProbeAction(market);
    }

    function _probeSpec(uint64 dl) internal view returns (OrderSpec memory) {
        return _spec(address(probe), dl, bytes("probe-config"));
    }

    /// A live probe order, issued and owned by `issuer`, optionally funded.
    function _liveProbe(uint64 dl, uint256 value) internal returns (Order o) {
        o = _create(issuer, _probeSpec(dl), value);
    }

    /// A live probe order, issued and owned by `issuer`, then canceled, so it is ended and its
    /// residual is the issuer.
    function _endedProbe(uint256 value) internal returns (Order o) {
        o = _liveProbe(0, value);
        vm.prank(issuer);
        o.cancel();
    }
}

contract CoreTest is ProbeBase {
    uint64 constant DL = T0 + 1 days; // 1_086_400

    // ===================== factory: creation =====================

    function test_createIsLiveAndRegistered() public {
        OrderSpec memory spec = _probeSpec(0);
        vm.prank(issuer);
        Order o = market.create(spec, address(0));
        assertTrue(market.isOrder(address(o)), "isOrder not set");
        assertFalse(market.isOrder(address(0xdead)), "isOrder true for stranger");
        assertEq(uint8(o.state()), uint8(OrderState.Live), "not live after create");
        assertEq(o.issuer(), issuer, "issuer is the caller");
        assertEq(actions.ownerOf(_id(o)), issuer, "owner defaults to issuer");
    }

    /// Two identical specs from one issuer deploy two distinct, independent live orders.
    function test_twoIdenticalSpecsDistinctOrders() public {
        OrderSpec memory spec = _probeSpec(0);
        vm.prank(issuer);
        Order a = market.create(spec, address(0));
        vm.prank(issuer);
        Order b = market.create(spec, address(0));
        assertTrue(address(a) != address(b), "identical specs collided");
        assertTrue(market.isOrder(address(a)) && market.isOrder(address(b)));
        assertEq(actions.ownerOf(_id(a)), issuer);
        assertEq(actions.ownerOf(_id(b)), issuer);
        // Ending one leaves the other live.
        vm.prank(issuer);
        a.cancel();
        assertEq(uint8(a.state()), uint8(OrderState.Canceled));
        assertEq(uint8(b.state()), uint8(OrderState.Live));
        assertEq(actions.ownerOf(_id(b)), issuer);
    }

    /// Zero owner means the issuer; a non-issuer owner is stored at activation.
    function test_ownerArgument_zeroIsIssuer_nonIssuerStored() public {
        OrderSpec memory spec = _probeSpec(0);
        vm.prank(issuer);
        Order o0 = market.create(spec, address(0));
        assertEq(actions.ownerOf(_id(o0)), issuer, "zero owner != issuer");

        vm.prank(issuer);
        Order o1 = market.create(spec, holder);
        assertEq(actions.ownerOf(_id(o1)), holder, "non-issuer owner not honored");
        assertEq(o1.issuer(), issuer, "issuer is still the caller");
        assertEq(actions.balanceOf(holder), 1);
    }

    /// A contract owner receives no ERC721 callback when the token is minted to it.
    function test_mintToContractOwner_noCallback() public {
        RevertingReceiver rr = new RevertingReceiver();
        OrderSpec memory spec = _probeSpec(0);
        // Non-issuer contract owner: a stored mint. _mint (not _safeMint) skips the hook.
        vm.prank(issuer);
        Order o = market.create(spec, address(rr));
        assertEq(actions.ownerOf(_id(o)), address(rr), "token not minted to contract owner");
    }

    function test_createdEventCarriesFullSpec() public {
        OrderSpec memory spec = _probeSpec(DL);
        vm.recordLogs();
        vm.prank(issuer);
        Order o = market.create(spec, address(0));
        Vm.Log[] memory logs = vm.getRecordedLogs();
        bool found;
        for (uint256 i; i < logs.length; ++i) {
            if (logs[i].topics[0] != Market.Created.selector) continue;
            found = true;
            assertEq(logs[i].topics[1], bytes32(uint256(uint160(address(o)))), "order topic");
            assertEq(logs[i].topics[2], bytes32(uint256(uint160(issuer))), "issuer topic");
            assertEq(logs[i].topics[3], bytes32(uint256(uint160(address(probe)))), "action topic");
            OrderSpec memory got = abi.decode(logs[i].data, (OrderSpec));
            assertEq(got.action, spec.action);
            assertEq(got.deadline, spec.deadline);
            assertEq(got.config, spec.config);
        }
        assertTrue(found, "Created not emitted");
    }

    // ===================== factory: rejections =====================

    function test_rejectDeadlineAtOrBeforeNow() public {
        uint64[2] memory bad = [uint64(block.timestamp), uint64(block.timestamp - 1)];
        for (uint256 i; i < 2; ++i) {
            OrderSpec memory spec = _probeSpec(bad[i]);
            vm.prank(issuer);
            vm.expectRevert(Market.BadDeadline.selector);
            market.create(spec, address(0));
        }
    }

    function test_rejectCodelessAction() public {
        OrderSpec memory spec = _spec(makeAddr("nocode"), 0, bytes("x"));
        vm.prank(issuer);
        vm.expectRevert(Market.NoActionCode.selector);
        market.create(spec, address(0));
    }

    function test_reject7702DelegatedAction() public {
        // An EIP-7702 delegation designator is exactly 0xef0100 ++ 20-byte address (23 bytes).
        address eoa = makeAddr("eoa7702");
        vm.etch(eoa, abi.encodePacked(hex"ef0100", bytes20(uint160(0xBEEF))));
        assertEq(eoa.code.length, 23);
        OrderSpec memory spec = _spec(eoa, 0, bytes("x"));
        vm.prank(issuer);
        vm.expectRevert(Market.DelegatedAction.selector);
        market.create(spec, address(0));
    }

    function test_rejectOversizedConfig() public {
        // Clones refuses immutable args longer than 0x5fd3 bytes.
        OrderSpec memory spec = _probeSpec(0);
        spec.config = new bytes(0x6000);
        vm.prank(issuer);
        vm.expectRevert(Clones.CloneArgumentsTooLong.selector);
        market.create(spec, address(0));
    }

    function test_configReadableAfterTerminationAndBurn() public {
        Order o = _liveProbe(0, 0);
        assertEq(actions.ownerOf(_id(o)), issuer);
        vm.prank(issuer);
        o.execute(runComplete(true));
        assertEq(uint8(o.state()), uint8(OrderState.Completed));
        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721NonexistentToken.selector, _id(o)));
        actions.ownerOf(_id(o));
        assertEq(o.config(), bytes("probe-config"), "config lost after burn");
    }

    // ===================== action code identity =====================

    function test_codeChangeBlocksExecute() public {
        ProbeAction tmp = new ProbeAction(market);
        vm.prank(issuer);
        Order o = market.create(_spec(address(tmp), 0, bytes("c")), address(0));
        vm.etch(address(tmp), hex"600160005260206000f3"); // different runtime code
        vm.prank(buyer);
        vm.expectRevert(Order.ActionCodeChanged.selector);
        o.execute(runComplete(true));
    }

    function test_codeChangeBlocksRelease() public {
        ProbeAction tmp = new ProbeAction(market);
        vm.prank(issuer);
        Order o = market.create(_spec(address(tmp), 0, bytes("c")), address(0));
        vm.prank(issuer);
        o.cancel(); // ended: release is permitted by state
        vm.etch(address(tmp), hex"600160005260206000f3");
        vm.prank(issuer);
        vm.expectRevert(Order.ActionCodeChanged.selector);
        o.release(issuer, "");
    }

    // ===================== activation authenticity =====================

    /// `activate` is market-only and once: a stranger cannot reach it, and it cannot run twice.
    function test_activateOnlyMarketAndOnce() public {
        Order o = _liveProbe(0, 0);
        vm.prank(attacker);
        vm.expectRevert(Order.Unauthorized.selector);
        o.activate(attacker);
        // Even Market cannot re-activate a live order (state != None).
        vm.prank(address(market));
        vm.expectRevert(Order.Unauthorized.selector);
        o.activate(issuer);
    }

    function test_activationStoresActionTerms() public {
        Order o = _liveProbe(0, 0);
        assertEq(o.activationTerms(), hex"5052", "stored terms != action's");
    }

    /// onActivate answers only the genuine order inside its own activation: not a stranger, and
    /// not the order's address once it is live and idle.
    function test_onActivateOnlyDuringActivation() public {
        Order o = _liveProbe(0, 0);
        bytes memory cfg = o.config();
        vm.prank(attacker);
        vm.expectRevert(ActionBase.NotAuthorized.selector);
        probe.onActivate(address(o), cfg);
        vm.prank(address(o));
        vm.expectRevert(ActionBase.NotAuthorized.selector);
        probe.onActivate(address(o), cfg);
    }

    // ===================== execute + cancel =====================

    function test_repeatUntilComplete() public {
        Order o = _liveProbe(0, 0);
        vm.prank(buyer);
        o.execute(runComplete(false)); // stays Live
        assertEq(uint8(o.state()), uint8(OrderState.Live));
        vm.prank(bidder);
        o.execute(runComplete(true)); // now completes
        assertEq(uint8(o.state()), uint8(OrderState.Completed));
    }

    function test_cancelByOwner() public {
        Order o = _liveProbe(0, 0);
        vm.prank(issuer);
        o.cancel();
        assertEq(uint8(o.state()), uint8(OrderState.Canceled));
    }

    function test_cancelByNonOwnerReverts() public {
        Order o = _liveProbe(0, 0);
        vm.prank(attacker);
        vm.expectRevert(Order.Unauthorized.selector);
        o.cancel();
    }

    function test_cancelAfterDeadlineReverts() public {
        Order o = _liveProbe(DL, 0);
        vm.warp(DL);
        vm.prank(issuer);
        vm.expectRevert(Order.DeadlinePassed.selector);
        o.cancel();
    }

    // ===================== deadline boundary =====================

    function test_executeAtDeadlineMinusOneWorks() public {
        Order o = _liveProbe(DL, 0);
        vm.warp(DL - 1);
        vm.prank(buyer);
        o.execute(runComplete(true));
        assertEq(uint8(o.state()), uint8(OrderState.Completed));
    }

    function test_executeAtDeadlineReverts() public {
        Order o = _liveProbe(DL, 0);
        vm.warp(DL);
        vm.prank(buyer);
        vm.expectRevert(Order.DeadlinePassed.selector);
        o.execute(runComplete(true));
    }

    // ===================== finalizeExpiry =====================

    function test_finalizeExpiryByAnyone() public {
        Order o = _liveProbe(DL, 0);
        vm.warp(DL + 1);
        vm.prank(attacker);
        o.finalizeExpiry();
        assertEq(uint8(o.state()), uint8(OrderState.Expired));
    }

    function test_finalizeExpiryBeforeDeadlineReverts() public {
        Order o = _liveProbe(DL, 0);
        vm.prank(attacker);
        vm.expectRevert(Order.NotExpired.selector);
        o.finalizeExpiry();
    }

    function test_finalizeExpiryPerpetualReverts() public {
        Order o = _liveProbe(0, 0); // deadline 0
        vm.warp(T0 + 3650 days);
        vm.prank(attacker);
        vm.expectRevert(Order.NotExpired.selector);
        o.finalizeExpiry();
    }

    // ===================== release rules =====================

    function test_releaseLiveReverts() public {
        Order o = _liveProbe(0, 0);
        vm.prank(issuer);
        vm.expectRevert(Order.WrongState.selector);
        o.release(issuer, "");
    }

    function test_releaseZeroRecipientReverts() public {
        Order o = _endedProbe(0);
        vm.prank(issuer);
        vm.expectRevert(Order.ZeroAddress.selector);
        o.release(address(0), "");
    }

    function test_releaseStrangerMustTargetResidual() public {
        Order o = _endedProbe(0); // residual == issuer
        // stranger -> stranger: rejected
        vm.prank(attacker);
        vm.expectRevert(Order.Unauthorized.selector);
        o.release(attacker, "");
        // stranger -> residual: allowed (anyone may trigger cleanup to the residual)
        vm.prank(attacker);
        o.release(issuer, "");
    }

    function test_releaseResidualChoosesRecipient() public {
        Order o = _endedProbe(0);
        vm.prank(issuer); // residual chooses any recipient
        o.release(attacker, "");
    }

    function test_releaseCallCannotCarryValue() public {
        Order o = _endedProbe(1 ether); // funded, then canceled; balance stays
        assertEq(o.freeBalance(), 1 ether);
        bytes memory input = encodeRun(oneStep(OP_CALLRAW, attacker, 1, ""), false, false);
        vm.prank(issuer);
        vm.expectRevert(Order.Unauthorized.selector);
        o.release(issuer, input);
    }

    function test_releaseZeroValueCallWorks() public {
        Order o = _endedProbe(1 ether);
        bytes memory input = encodeRun(oneStep(OP_CALLRAW, attacker, 0, ""), false, false);
        vm.prank(issuer);
        o.release(issuer, input); // succeeds
    }

    // ===================== phase guard (reentrancy) =====================

    function test_reentryExecuteReverts() public {
        Order o = _liveProbe(0, 1 ether);
        vm.prank(buyer);
        vm.expectRevert(Order.Busy.selector);
        o.execute(encodeRun(oneStep(OP_RE_EXECUTE, address(0), 0, ""), false, false));
    }

    function test_reentryReleaseReverts() public {
        Order o = _liveProbe(0, 1 ether);
        vm.prank(buyer);
        vm.expectRevert(Order.Busy.selector);
        o.execute(encodeRun(oneStep(OP_RE_RELEASE, issuer, 0, ""), false, false));
    }

    function test_reentryReleaseCreditReverts() public {
        Order o = _liveProbe(0, 1 ether);
        vm.prank(buyer);
        vm.expectRevert(Order.Busy.selector);
        o.execute(encodeRun(oneStep(OP_RE_RCREDIT, issuer, 0, ""), false, false));
    }

    function test_reentryWithdrawCreditReverts() public {
        Order o = _liveProbe(0, 1 ether);
        vm.prank(buyer);
        vm.expectRevert(Order.Busy.selector);
        o.execute(encodeRun(oneStep(OP_RE_WCREDIT, issuer, 0, ""), false, false));
    }

    function test_reentryCancelReverts() public {
        // cancel checks Idle first, so Busy wins even when the reentrant caller is the owner.
        Reenterer re = new Reenterer();
        vm.prank(address(re));
        Order o = market.create(_probeSpec(0), address(0)); // issuer == owner == re
        re.setOrder(o);
        bytes memory cb = abi.encodeCall(Reenterer.reCancel, ());
        vm.prank(buyer);
        vm.expectRevert(Order.Busy.selector);
        o.execute(encodeRun(oneStep(OP_CALLRAW, address(re), 0, cb), false, false));
    }

    function test_reentryWithdrawSurplusReverts() public {
        Reenterer re = new Reenterer();
        vm.deal(address(re), 1 ether);
        vm.prank(address(re));
        Order o = market.create{value: 1 ether}(_probeSpec(0), address(0));
        re.setOrder(o);
        bytes memory cb = abi.encodeCall(Reenterer.reWithdraw, (attacker));
        vm.prank(buyer);
        vm.expectRevert(Order.Busy.selector);
        o.execute(encodeRun(oneStep(OP_CALLRAW, address(re), 0, cb), false, false));
    }

    function test_composabilityTwoOrdersOneTx() public {
        Order a = _liveProbe(0, 0);
        Order b = _liveProbe(0, 0);
        Composer composer = new Composer();
        composer.execBoth(a, b, runComplete(true), runComplete(true));
        assertEq(uint8(a.state()), uint8(OrderState.Completed));
        assertEq(uint8(b.state()), uint8(OrderState.Completed));
    }
}

/// @notice Owned-order lifecycle and hostile cases (replaces the removed ListingRecovery suite).
/// Exercises the real ExchangeAction / CoveredNFTPurchase actions through the owner.
contract OwnedLifecycleTest is Base {
    uint64 constant DL = T0 + 1 days;

    /// Local mirror of the ERC721 Transfer event (same signature as Actions emits) for expectEmit.
    event Transfer(address indexed from, address indexed to, uint256 indexed tokenId);

    // ---- owner follows the Actions token ----

    /// Transferring the listing token between listing and execution moves the proceeds to the new
    /// owner, and the old owner can no longer cancel.
    function test_ownerTransfer_proceedsToNewOwner_oldOwnerCannotCancel() public {
        Order sale = _listSale(seller, 1, 1 ether);
        // Seller hands the listing to `holder`.
        vm.prank(seller);
        actions.transferFrom(seller, holder, _id(sale));
        assertEq(sale.owner(), holder);

        // Old owner (seller) can no longer cancel.
        vm.prank(seller);
        vm.expectRevert(Order.Unauthorized.selector);
        sale.cancel();

        // Buyer executes; proceeds go to the new owner.
        uint256 holderBefore = holder.balance;
        vm.prank(buyer);
        sale.execute{value: 1 ether}(abi.encode(buyer, 1 ether, uint64(0)));
        assertEq(nft.ownerOf(1), buyer);
        assertEq(holder.balance, holderBefore + 0.99 ether, "proceeds not to new owner");
        assertEq(treasury.balance, 0.01 ether, "fee");
        assertEq(uint8(sale.state()), uint8(OrderState.Completed));
    }

    /// Buying a listing token, then canceling, lets the new owner release the escrowed NFT to
    /// itself (D2).
    function test_boughtListing_cancel_newOwnerReleasesNFTToSelf() public {
        Order sale = _listSale(seller, 1, 1 ether);
        vm.prank(seller);
        actions.transferFrom(seller, buyer, _id(sale));
        vm.prank(buyer);
        sale.cancel();
        assertEq(sale.residual(), buyer, "residual is the ending owner");
        vm.prank(buyer);
        sale.release(buyer, "");
        assertEq(nft.ownerOf(1), buyer, "NFT not released to new owner");
    }

    /// Same, via expiry rather than cancel.
    function test_boughtListing_expiry_newOwnerReleasesNFTToSelf() public {
        nft.mint(seller, 1);
        Order sale = _listToken(seller, address(nft), 1, _fixed(1 ether), DL);
        vm.prank(seller);
        actions.transferFrom(seller, buyer, _id(sale));
        vm.warp(DL + 1);
        sale.finalizeExpiry();
        assertEq(uint8(sale.state()), uint8(OrderState.Expired));
        assertEq(sale.residual(), buyer);
        vm.prank(buyer);
        sale.release(buyer, "");
        assertEq(nft.ownerOf(1), buyer);
    }

    // ---- refusing owner ----

    /// A sale whose owner refuses ETH cannot be executed, but a sibling sale with a paying owner
    /// still settles.
    function test_refusingOwnerBlocksOnlyItsOwnSale() public {
        Rejecter rejecter = new Rejecter();
        // Seller issues (holds the NFT) but makes the Rejecter the owner/proceeds recipient.
        nft.mint(seller, 1);
        vm.prank(seller);
        nft.approve(address(exchange), 1);
        vm.prank(seller);
        Order bad = market.create(_spec(address(exchange), 0, _saleConfig(address(nft), 1, _fixed(1 ether), 10_000)), address(rejecter));
        assertEq(bad.owner(), address(rejecter));

        vm.prank(buyer);
        vm.expectRevert(); // paying the rejecting owner fails, reverting the whole execution
        bad.execute{value: 1 ether}(abi.encode(buyer, 1 ether, uint64(0)));
        assertEq(nft.ownerOf(1), address(bad), "NFT should still be escrowed");

        // A sibling sale with a normal owner settles fine.
        Order good = _listSale(seller, 2, 1 ether);
        vm.prank(buyer);
        good.execute{value: 1 ether}(abi.encode(buyer, 1 ether, uint64(0)));
        assertEq(nft.ownerOf(2), buyer);
        assertEq(seller.balance, 1_000 ether + 0.99 ether);
    }

    // ---- owner-executed action: CoveredNFTPurchase ----

    /// Only the owner may execute a covered purchase; approved operators cannot.
    function test_ownerExecuted_rejectsNonOwnerAndOperator() public {
        nft.mint(issuer, 5);
        Order cov = _issueCovered(address(nft), 5, 3 ether, DL);
        vm.prank(issuer);
        actions.transferFrom(issuer, holder, _id(cov)); // holder is now the owner/buyer

        // A random actor cannot execute.
        vm.deal(attacker, 10 ether);
        vm.prank(attacker);
        vm.expectRevert(ActionBase.NotOwner.selector);
        cov.execute{value: 3 ether}(abi.encode(attacker));

        // An approved operator cannot execute (actor != owner).
        address operator = makeAddr("operator");
        vm.prank(holder);
        actions.approve(operator, _id(cov));
        vm.deal(operator, 10 ether);
        vm.prank(operator);
        vm.expectRevert(ActionBase.NotOwner.selector);
        cov.execute{value: 3 ether}(abi.encode(operator));

        // The owner executes.
        vm.prank(holder);
        cov.execute{value: 3 ether}(abi.encode(holder));
        assertEq(nft.ownerOf(5), holder);
        assertEq(cov.creditOf(issuer), 3 ether, "price credited to issuer");
    }

    /// A covered purchase that expires returns the collateral to the issuer, never the holder.
    function test_coveredExpiry_collateralToIssuer() public {
        nft.mint(issuer, 5);
        Order cov = _issueCovered(address(nft), 5, 3 ether, DL);
        vm.prank(issuer);
        actions.transferFrom(issuer, holder, _id(cov));
        vm.warp(DL + 1);
        cov.finalizeExpiry();
        // The residual (leftover-ETH controller) is the ending owner, the holder; but the escrowed
        // collateral is the issuer's and onRelease delivers it there regardless of the recipient.
        assertEq(cov.residual(), holder, "residual is the ending owner");
        vm.prank(holder);
        cov.release(holder, ""); // recipient ignored by CoveredNFTPurchase
        assertEq(nft.ownerOf(5), issuer, "collateral not returned to issuer");
    }

    // ---- lazy owner consistency ----

    /// ownerOf, balanceOf and Transfer events stay consistent through create, transfer and
    /// transfer back, and the token burns on cancel.
    function test_lazyOwner_transfersAndCancelBurn() public {
        OrderSpec memory spec = _spec(address(exchange), 0, _saleConfig(address(nft), 1, _fixed(1 ether), 10_000));
        nft.mint(seller, 1);
        vm.prank(seller);
        nft.approve(address(exchange), 1);

        // Create: the mint Transfer(0 -> seller) fires inside create.
        vm.recordLogs();
        vm.prank(seller);
        Order o = market.create(spec, address(0));
        _assertMintLog(o, seller);
        assertEq(actions.ownerOf(_id(o)), seller);
        assertEq(actions.balanceOf(seller), 1);

        // Transfer seller -> holder.
        vm.expectEmit(true, true, true, true, address(actions));
        emit Transfer(seller, holder, _id(o));
        vm.prank(seller);
        actions.transferFrom(seller, holder, _id(o));
        assertEq(actions.ownerOf(_id(o)), holder);
        assertEq(actions.balanceOf(seller), 0);
        assertEq(actions.balanceOf(holder), 1);

        // Transfer back holder -> seller.
        vm.expectEmit(true, true, true, true, address(actions));
        emit Transfer(holder, seller, _id(o));
        vm.prank(holder);
        actions.transferFrom(holder, seller, _id(o));
        assertEq(actions.ownerOf(_id(o)), seller);
        assertEq(actions.balanceOf(seller), 1);
        assertEq(actions.balanceOf(holder), 0);

        // Cancel burns: Transfer(seller -> 0), then no token readable.
        vm.expectEmit(true, true, true, true, address(actions));
        emit Transfer(seller, address(0), _id(o));
        vm.prank(seller);
        o.cancel();
        assertEq(actions.balanceOf(seller), 0);
        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721NonexistentToken.selector, _id(o)));
        actions.ownerOf(_id(o));
    }

    function test_lazyOwner_expiryBurns() public {
        nft.mint(seller, 1);
        Order o = _listToken(seller, address(nft), 1, _fixed(1 ether), DL);
        assertEq(actions.ownerOf(_id(o)), seller);
        vm.warp(DL + 1);
        o.finalizeExpiry();
        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721NonexistentToken.selector, _id(o)));
        actions.ownerOf(_id(o));
        assertEq(actions.balanceOf(seller), 0);
    }

    function test_lazyOwner_completionBurns() public {
        Order o = _listSale(seller, 1, 1 ether);
        vm.prank(buyer);
        o.execute{value: 1 ether}(abi.encode(buyer, 1 ether, uint64(0)));
        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721NonexistentToken.selector, _id(o)));
        actions.ownerOf(_id(o));
        assertEq(actions.balanceOf(seller), 0);
    }

    function _assertMintLog(Order o, address to) internal {
        Vm.Log[] memory logs = vm.getRecordedLogs();
        for (uint256 i; i < logs.length; ++i) {
            if (logs[i].topics[0] != Transfer.selector) continue;
            if (logs[i].topics[1] == bytes32(0) && logs[i].topics[3] == bytes32(_id(o))) {
                assertEq(logs[i].topics[2], bytes32(uint256(uint160(to))), "mint not to expected owner");
                return;
            }
        }
        revert("mint Transfer log not found");
    }
}
