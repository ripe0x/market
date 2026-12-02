// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ProbeBase, ProbeAction, runComplete, encodeRun, oneStep, OP_CALLRAW} from "./Core.t.sol";
import {Actions} from "../src/Actions.sol";
import {Order, OrderSpec, OrderState} from "../src/Order.sol";
import {IERC721Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";

/// @dev Contract owner that, from a callback the action makes mid-execute, tries to move its own
/// Actions token. Proves a transfer during execution is blocked even for the genuine owner.
contract HolderContract {
    Actions immutable actions;
    Order public order;

    constructor(Actions a) {
        actions = a;
    }

    function setOrder(Order o) external {
        order = o;
    }

    function exec(bytes calldata input) external {
        order.execute(input);
    }

    function doTransfer(address to) external {
        actions.transferFrom(address(this), to, order.tokenId());
    }

    function onERC721Received(address, address, uint256, bytes calldata) external pure returns (bytes4) {
        return this.onERC721Received.selector;
    }
}

/// @notice Mechanics of the Actions ERC721: lazy owner, transfer guards, mint/burn authority and
/// burning on cancel and expiry (execution keeps the token). Uses the probe action (anyone may execute) so these tests
/// isolate the token from any action's own executor rule.
contract ActionsTokenTest is ProbeBase {
    uint64 constant DL = T0 + 1 days;
    address operator = makeAddr("operator");

    /// A live probe order, issued and owned by `who`.
    function _live(address who) internal returns (Order o) {
        vm.prank(who);
        o = market.create(_probeSpec(0), address(0));
    }

    // ===================== terminal burns =====================

    /// Execution keeps the Actions token as a transferable record. Holding it gives no authority:
    /// the order cannot run again, and its leftovers stay with the owner at execution.
    function test_executionKeepsToken_asARecordWithNoAuthority() public {
        Order o = _live(issuer);
        vm.deal(address(o), 1 ether); // leftover ETH the residual controls
        vm.prank(attacker);
        o.execute(runComplete(true));
        assertEq(uint8(o.state()), uint8(OrderState.Completed));
        assertEq(actions.ownerOf(_id(o)), issuer, "kept by the owner at execution");
        assertEq(actions.balanceOf(issuer), 1);
        assertFalse(actions.isLive(_id(o)));
        (address r, uint256 a) = actions.royaltyInfo(_id(o), 1 ether);
        assertEq(r, address(0));
        assertEq(a, 0);

        vm.prank(issuer);
        actions.transferFrom(issuer, attacker, _id(o));
        assertEq(actions.ownerOf(_id(o)), attacker);
        assertEq(actions.balanceOf(issuer), 0);
        assertEq(o.owner(), attacker);
        assertEq(o.residual(), issuer, "the residual stays the owner at execution");

        vm.startPrank(attacker);
        vm.expectRevert(Order.WrongState.selector);
        o.cancel();
        vm.expectRevert(Order.WrongState.selector);
        o.execute(runComplete(true));
        vm.expectRevert(Order.Unauthorized.selector);
        o.withdrawSurplus(attacker, 1 ether);
        vm.expectRevert(Order.Unauthorized.selector);
        o.release(attacker, "");
        vm.expectRevert(Actions.InvalidTransfer.selector);
        actions.transferFrom(attacker, address(o), _id(o));
        vm.stopPrank();

        uint256 i0 = issuer.balance;
        vm.prank(issuer);
        o.withdrawSurplus(issuer, 1 ether);
        assertEq(issuer.balance - i0, 1 ether, "the leftover goes to the owner at execution");
        assertEq(actions.ownerOf(_id(o)), attacker, "and the record stays with its holder");
    }

    /// An order owned by someone other than its issuer keeps its stored owner after execution.
    function test_executionKeepsAStoredOwner() public {
        vm.prank(issuer);
        Order o = market.create(_probeSpec(0), operator);
        vm.prank(attacker);
        o.execute(runComplete(true));
        assertEq(actions.ownerOf(_id(o)), operator);
        assertEq(o.residual(), operator);
        vm.prank(operator);
        actions.transferFrom(operator, issuer, _id(o));
        assertEq(actions.ownerOf(_id(o)), issuer);
        assertEq(o.residual(), operator);
    }

    function test_cancelBurnsToken() public {
        Order o = _live(issuer);
        vm.prank(issuer);
        o.cancel();
        assertEq(uint8(o.state()), uint8(OrderState.Canceled));
        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721NonexistentToken.selector, _id(o)));
        actions.ownerOf(_id(o));
    }

    function test_expiryBurnsToken() public {
        vm.prank(issuer);
        Order o = market.create(_probeSpec(DL), address(0));
        assertEq(actions.ownerOf(_id(o)), issuer);
        vm.warp(DL + 1);
        vm.prank(attacker);
        o.finalizeExpiry();
        assertEq(uint8(o.state()), uint8(OrderState.Expired));
        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721NonexistentToken.selector, _id(o)));
        actions.ownerOf(_id(o));
    }

    // ===================== cancel authority follows the owner =====================

    /// An approved operator can move the token but cannot cancel until it owns the token.
    function test_operatorCannotCancelUntilItOwnsTheToken() public {
        Order o = _live(issuer);
        vm.prank(issuer);
        actions.approve(operator, _id(o));

        // Operator is not the owner: cancel is refused.
        vm.prank(operator);
        vm.expectRevert(Order.Unauthorized.selector);
        o.cancel();

        // But the operator may move the live token to itself ...
        vm.prank(operator);
        actions.transferFrom(issuer, operator, _id(o));
        assertEq(actions.ownerOf(_id(o)), operator);

        // ... and then cancel as the new owner.
        vm.prank(operator);
        o.cancel();
        assertEq(uint8(o.state()), uint8(OrderState.Canceled));
    }

    function test_approvalForAllOperatorCannotCancel() public {
        Order o = _live(issuer);
        vm.prank(issuer);
        actions.setApprovalForAll(operator, true);
        vm.prank(operator);
        vm.expectRevert(Order.Unauthorized.selector);
        o.cancel();
    }

    // ===================== transfer guards =====================

    function test_transferDuringExecutionReverts() public {
        HolderContract hc = new HolderContract(actions);
        vm.prank(address(hc));
        Order o = market.create(_spec(address(probe), 0, bytes("hc-cfg")), address(0));
        hc.setOrder(o);
        assertEq(actions.ownerOf(_id(o)), address(hc));

        // Action, mid-execute, calls back into the owner which tries to move the token.
        bytes memory cb = abi.encodeCall(HolderContract.doTransfer, (buyer));
        bytes memory input = encodeRun(oneStep(OP_CALLRAW, address(hc), 0, cb), true, false);
        vm.expectRevert(Actions.InvalidTransfer.selector);
        hc.exec(input);
    }

    function test_transferToOrderItselfReverts() public {
        Order o = _live(issuer);
        vm.prank(issuer);
        vm.expectRevert(Actions.InvalidTransfer.selector);
        actions.transferFrom(issuer, address(o), _id(o));
    }

    /// Once expired (but not yet finalized) the order is no longer live, so its token cannot move.
    function test_transferAfterDeadlineRevertsWithNoKeeperTx() public {
        vm.prank(issuer);
        Order o = market.create(_probeSpec(DL), address(0));
        vm.warp(DL); // expired, but finalizeExpiry NOT called
        vm.prank(issuer);
        vm.expectRevert(Actions.InvalidTransfer.selector);
        actions.transferFrom(issuer, buyer, _id(o));
    }

    // ===================== mint / burn authority =====================

    function test_mintByNonOrderReverts() public {
        Order o = _live(issuer); // token already minted
        vm.prank(attacker);
        vm.expectRevert(Actions.NotOrder.selector);
        actions.mint(attacker, _id(o));
    }

    function test_burnByNonOrderReverts() public {
        Order o = _live(issuer);
        vm.prank(attacker);
        vm.expectRevert(Actions.NotOrder.selector);
        actions.burn(_id(o));
    }

    function test_mintForNonOrderIdReverts() public {
        uint256 bogus = uint256(uint160(address(0xA11CE)));
        vm.prank(attacker);
        vm.expectRevert(Actions.NotOrder.selector);
        actions.mint(attacker, bogus);
    }

    function test_burnForNonOrderIdReverts() public {
        uint256 bogus = uint256(uint160(address(0xA11CE)));
        vm.prank(attacker);
        vm.expectRevert(Actions.NotOrder.selector);
        actions.burn(bogus);
    }
}
