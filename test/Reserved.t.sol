// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Base} from "./utils/Base.sol";
import {Order, OrderSpec, OrderState} from "../src/Order.sol";
import {ReservedAction} from "../actions/ReservedAction.sol";
import {ActionBase} from "../actions/ActionBase.sol";
import {Artwork} from "../examples/Artwork.sol";
import {ReservedActionTarget} from "../reservations/ReservedActionTarget.sol";
import {IReservedActionTarget} from "../reservations/IReservedActionTarget.sol";

/// Tests for ReservedAction against the real Artwork target, under owned orders. The reservation
/// is made during activation (D513): ReservedAction calls `target.reserve(issuer, order, ...)`,
/// which requires the issuer to own the artwork resource and to have authorized ReservedAction on
/// the target (an ERC721 operator approval). The order then checks the recorded reservation and
/// credits the surplus to the issuer when `ownerOnly`, otherwise to the owner.
contract ReservedTest is Base {
    uint8 constant PALETTE = 0;
    uint8 constant RENDERER = 1;
    uint256 constant ALL = type(uint256).max;

    IReservedActionTarget target;

    function setUp() public override {
        super.setUp();
        target = IReservedActionTarget(address(art));
    }

    // ---- helpers ----

    function _mintArt(uint256 id, address to) internal {
        vm.prank(artist);
        art.mint(to, id);
    }

    function _cfg(bytes memory op, uint256 price, uint256 targetValue, bool ownerOnly)
        internal
        view
        returns (bytes memory)
    {
        return abi.encode(ReservedAction.Config(target, op, price, targetValue, ownerOnly));
    }

    /// The issuer owns artwork `tokenId`, authorizes ReservedAction, and creates a reserved order
    /// (owned by the issuer). Activation makes and checks the reservation in the same call.
    function _reserve(
        bool ownerOnly,
        uint256 tokenId,
        uint8 kind,
        uint256 allowed,
        uint256 price,
        uint256 targetValue,
        uint64 dl
    ) internal returns (Order o) {
        _mintArt(tokenId, issuer);
        vm.prank(issuer);
        art.setApprovalForAll(address(reserved), true);
        bytes memory op = art.operation(tokenId, kind, allowed);
        o = _create(issuer, _spec(address(reserved), dl, _cfg(op, price, targetValue, ownerOnly)), 0);
    }

    function _state(address executor) internal view returns (IReservedActionTarget.ReservationState s) {
        (,,, s) = target.reservationOf(executor);
    }

    // ---- 1. ownerOnly == false: anyone executes, surplus credited to the owner ----

    function test_publicPaletteByStrangerPaysOwner() public {
        Order o = _reserve(false, 1, PALETTE, ALL, 1 ether, 0, 0);
        // Move ownership to the holder so the payee (the owner) differs from the issuer.
        vm.prank(issuer);
        actions.transferFrom(issuer, holder, _id(o));
        // A stranger (not owner, not artwork owner) executes.
        vm.prank(attacker);
        o.execute{value: 1 ether}(abi.encode(uint8(42)));
        assertEq(art.colorOf(1), 42, "palette set");
        assertEq(uint8(o.state()), uint8(OrderState.Completed));
        assertEq(o.creditOf(holder), 1 ether, "ownerOnly false: surplus to the owner");
        assertEq(o.creditOf(issuer), 0, "issuer gets nothing when not owner");
        assertEq(uint8(_state(address(o))), uint8(IReservedActionTarget.ReservationState.Consumed));
    }

    // ---- 2. ownerOnly == true: only the owner executes, surplus credited to the issuer ----

    function test_ownerOnlyRendererByOwnerPaysIssuer() public {
        Order o = _reserve(true, 1, RENDERER, ALL, 2 ether, 0, 0);
        assertEq(actions.ownerOf(_id(o)), issuer, "owned by issuer");
        // A non-owner cannot execute an ownerOnly reserved action.
        vm.prank(attacker);
        vm.expectRevert(ActionBase.NotOwner.selector);
        o.execute{value: 2 ether}(abi.encode(uint8(9)));
        // The owner executes.
        vm.prank(issuer);
        o.execute{value: 2 ether}(abi.encode(uint8(9)));
        assertEq(art.rendererOf(1), 9, "renderer set");
        assertEq(uint8(o.state()), uint8(OrderState.Completed));
        assertEq(o.creditOf(issuer), 2 ether, "ownerOnly true: surplus to the issuer");
    }

    // ---- 3. exact target value forwarded; proceeds credited ----

    function test_targetValueForwardedProceedsCredited() public {
        Order o = _reserve(false, 1, PALETTE, ALL, 1 ether, 0.3 ether, 0);
        vm.prank(attacker);
        o.execute{value: 1 ether}(abi.encode(uint8(5)));
        assertEq(address(art).balance, 0.3 ether, "targetValue forwarded to target");
        // owner is the issuer here (not transferred), so the issuer is the payee.
        assertEq(o.creditOf(issuer), 0.7 ether, "credit = price - targetValue");
        vm.prank(artist);
        art.withdraw();
        assertEq(artist.balance, 0.3 ether, "artist collected the target value");
    }

    // ---- 4. the reservation recorded at activation matches the deadline and value ----

    function test_reservationMatchesDeadlineAndValue() public {
        uint64 dl = uint64(T0 + 5000);
        Order o = _reserve(false, 1, PALETTE, ALL, 1 ether, 0.3 ether, dl);
        (bytes32 opHash, uint64 end, uint256 value, IReservedActionTarget.ReservationState s) =
            target.reservationOf(address(o));
        assertEq(opHash, keccak256(art.operation(1, PALETTE, ALL)), "operation hash");
        assertEq(end, dl, "reservation deadline == order deadline");
        assertEq(value, 0.3 ether, "reserved value == config targetValue");
        assertEq(uint8(s), uint8(IReservedActionTarget.ReservationState.Reserved));
    }

    // ---- 5. a stranger's order cannot reserve another account's artwork (owner argument) ----

    function test_strangerCannotReserveAnothersArtwork() public {
        // The artwork belongs to the holder, who even approves ReservedAction for all its tokens.
        _mintArt(1, holder);
        vm.prank(holder);
        art.setApprovalForAll(address(reserved), true);
        // The attacker issues a reserved order over the holder's token. Activation passes the
        // issuer (the attacker) as the reservation owner, which does not match ownerOf, so the
        // target refuses and the whole create reverts.
        bytes memory op = art.operation(1, PALETTE, ALL);
        vm.prank(attacker);
        vm.expectRevert(Artwork.NotAllowed.selector);
        market.create(_spec(address(reserved), 0, _cfg(op, 1 ether, 0, false)), address(0));
    }

    // ---- 6. a reservation that fails reverts the whole create ----

    function test_failingReservationRevertsCreate() public {
        // The scope is already occupied by a prior direct reservation, so the activation reserve
        // reverts ScopeReserved and the create unwinds entirely.
        _mintArt(1, issuer);
        bytes memory op = art.operation(1, PALETTE, ALL);
        vm.prank(issuer);
        art.reserve(issuer, attacker, op, 0, 0); // occupies the scope
        vm.prank(issuer);
        art.setApprovalForAll(address(reserved), true);
        vm.prank(issuer);
        vm.expectRevert(ReservedActionTarget.ScopeReserved.selector);
        market.create(_spec(address(reserved), 0, _cfg(op, 1 ether, 0, false)), address(0));
    }

    // ---- 7. the target enforces exact value on a direct call ----

    function test_targetRejectsWrongValue() public {
        _mintArt(1, holder);
        bytes memory op = art.operation(1, PALETTE, ALL);
        vm.prank(holder);
        art.reserve(holder, attacker, op, 0, 0.3 ether);
        vm.prank(attacker);
        vm.expectRevert(abi.encodeWithSelector(ReservedActionTarget.WrongValue.selector, 0.3 ether, 0.2 ether));
        art.performAction{value: 0.2 ether}(op, abi.encode(uint8(5)));
    }

    // ---- 8. a live grant cannot be overwritten; a second grant in the scope is refused ----

    function test_scopeReservedBlocksSecondGrant() public {
        _mintArt(1, holder);
        bytes memory op = art.operation(1, PALETTE, ALL);
        vm.prank(holder);
        art.reserve(holder, buyer, op, 0, 0);
        vm.prank(holder);
        vm.expectRevert(ReservedActionTarget.ScopeReserved.selector);
        art.reserve(holder, attacker, op, 0, 0);
        assertTrue(art.isScopeReserved(art.scopeOf(1, PALETTE)), "original grant intact");
    }

    // ---- 9. a reservation survives an artwork transfer ----

    function test_reservationSurvivesTransfer() public {
        Order o = _reserve(false, 1, PALETTE, ALL, 1 ether, 0, 0);
        vm.prank(issuer);
        art.transferFrom(issuer, attacker, 1); // new artwork owner
        assertTrue(art.isReservationLive(address(o)), "reservation still live after transfer");
        vm.prank(buyer);
        o.execute{value: 1 ether}(abi.encode(uint8(7)));
        assertEq(art.colorOf(1), 7);
    }

    // ---- 10. burning the artwork is blocked while a reservation is live ----

    function test_burnBlockedWhileReserved() public {
        _reserve(false, 1, PALETTE, ALL, 1 ether, 0, 0);
        vm.prank(issuer);
        vm.expectRevert(ReservedActionTarget.ScopeReserved.selector);
        art.burn(1);
    }

    // ---- 11. target-enforced expiry; the order also refuses past its deadline ----

    function test_expiryBlocksTargetAndOrder() public {
        uint64 dl = uint64(T0 + 1000);
        Order o = _reserve(false, 1, PALETTE, ALL, 1 ether, 0, dl);
        vm.warp(dl);
        bytes memory op = art.operation(1, PALETTE, ALL);
        // The target refuses even the executor once its clock passes the deadline.
        vm.prank(address(o));
        vm.expectRevert(ReservedActionTarget.NotReserved.selector);
        art.performAction(op, abi.encode(uint8(1)));
        // The order refuses too.
        vm.prank(attacker);
        vm.expectRevert(Order.DeadlinePassed.selector);
        o.execute{value: 1 ether}(abi.encode(uint8(1)));
    }

    // ---- 12. a consumed grant cannot be reused ----

    function test_consumedGrantNotReusable() public {
        Order o = _reserve(false, 1, PALETTE, ALL, 1 ether, 0, 0);
        vm.prank(attacker);
        o.execute{value: 1 ether}(abi.encode(uint8(3)));
        // The order is Completed; a second execution is refused by the order.
        vm.prank(attacker);
        vm.expectRevert(Order.WrongState.selector);
        o.execute{value: 1 ether}(abi.encode(uint8(4)));
        // The target refuses a direct replay too.
        bytes memory op = art.operation(1, PALETTE, ALL);
        vm.prank(address(o));
        vm.expectRevert(ReservedActionTarget.NotReserved.selector);
        art.performAction(op, abi.encode(uint8(4)));
    }

    // ---- 13. executor address reuse rejected ----

    function test_executorReuseRejected() public {
        _mintArt(1, holder);
        _mintArt(2, holder);
        bytes memory op1 = art.operation(1, PALETTE, ALL);
        bytes memory op2 = art.operation(2, RENDERER, ALL);
        vm.prank(holder);
        art.reserve(holder, attacker, op1, 0, 0);
        // Same executor, a different scope: refused because each address reserves once ever.
        vm.prank(holder);
        vm.expectRevert(ReservedActionTarget.ExecutorUsed.selector);
        art.reserve(holder, attacker, op2, 0, 0);
    }

    // ---- 14. malformed operation rejected at reserve ----

    function test_malformedOperationRejectedAtReserve() public {
        _mintArt(1, holder);
        bytes memory badKind = art.operation(1, 2, ALL); // kind > RENDERER
        bytes memory emptyAllowed = art.operation(1, PALETTE, 0); // empty allowed set
        vm.prank(holder);
        vm.expectRevert(Artwork.NotAllowed.selector);
        art.reserve(holder, attacker, badKind, 0, 0);
        vm.prank(holder);
        vm.expectRevert(Artwork.NotAllowed.selector);
        art.reserve(holder, attacker, emptyAllowed, 0, 0);
    }

    // ---- 15. empty operation config rejected at activation (reverts the create) ----

    function test_emptyOperationRejectedAtActivation() public {
        vm.prank(issuer);
        vm.expectRevert(ReservedAction.InvalidConfig.selector);
        market.create(_spec(address(reserved), 0, _cfg("", 1 ether, 0, false)), address(0));
    }

    // ---- 16. a choice outside the allowed set reverts; the reservation rolls back to Reserved ----

    function test_choiceOutsideAllowedRollsBack() public {
        uint256 allowed = uint256(1) << 5; // only choice 5
        Order o = _reserve(false, 1, PALETTE, allowed, 1 ether, 0, 0);
        vm.prank(attacker);
        vm.expectRevert(abi.encodeWithSelector(Artwork.ChoiceNotAllowed.selector, uint8(3)));
        o.execute{value: 1 ether}(abi.encode(uint8(3)));
        // Everything rolled back: the order is still Live, the reservation still Reserved.
        assertEq(uint8(o.state()), uint8(OrderState.Live));
        assertEq(uint8(_state(address(o))), uint8(IReservedActionTarget.ReservationState.Reserved));
        assertTrue(art.isScopeReserved(art.scopeOf(1, PALETTE)));
        // A later allowed execution still succeeds.
        vm.prank(attacker);
        o.execute{value: 1 ether}(abi.encode(uint8(5)));
        assertEq(art.colorOf(1), 5);
        assertEq(uint8(o.state()), uint8(OrderState.Completed));
    }

    // ---- 17. an old order's cleanup must not clear a newer grant in the same scope ----

    function test_oldCleanupDoesNotClearNewerGrant() public {
        _mintArt(1, issuer);
        vm.prank(issuer);
        art.setApprovalForAll(address(reserved), true);
        bytes memory op = art.operation(1, PALETTE, ALL);
        uint64 dl1 = uint64(T0 + 1000);

        // order1: reserves the scope with a deadline.
        Order order1 = _create(issuer, _spec(address(reserved), dl1, _cfg(op, 1 ether, 0, false)), 0);

        // Deadline passes; the scope frees on the target's clock.
        vm.warp(T0 + 2000);
        assertFalse(art.isScopeReserved(art.scopeOf(1, PALETTE)));

        // order2: a fresh grant in the same scope under a new executor (a new order address).
        uint64 dl2 = uint64(T0 + 3000);
        Order order2 = _create(issuer, _spec(address(reserved), dl2, _cfg(op, 1 ether, 0, false)), 0);
        assertTrue(art.isReservationLive(address(order2)));

        // Cleaning up the OLD (now expired) order must not clear the newer grant.
        order1.finalizeExpiry();
        vm.prank(issuer);
        order1.release(issuer, "");
        assertEq(uint8(_state(address(order1))), uint8(IReservedActionTarget.ReservationState.Released));
        assertTrue(art.isReservationLive(address(order2)), "newer grant untouched");
        assertEq(art.scopeExecutor(art.scopeOf(1, PALETTE)), address(order2), "scope still owned by order2");
    }

    // ---- 18. terminal release by anyone, and idempotent ----

    function test_terminalReleaseByAnyoneIdempotent() public {
        uint64 dl = uint64(T0 + 1000);
        Order o = _reserve(false, 1, PALETTE, ALL, 1 ether, 0, dl);
        vm.warp(dl);
        o.finalizeExpiry();
        assertEq(uint8(o.state()), uint8(OrderState.Expired));
        // Anyone may clean up a terminal order (routing to the residual).
        vm.prank(attacker);
        o.release(issuer, "");
        assertEq(uint8(_state(address(o))), uint8(IReservedActionTarget.ReservationState.Released));
        // Idempotent: a second release does nothing and does not revert.
        vm.prank(buyer);
        o.release(issuer, "");
        assertEq(uint8(_state(address(o))), uint8(IReservedActionTarget.ReservationState.Released));
    }

    // ---- 19. release works after the artwork is burned (post reservation expiry) ----

    function test_releaseAfterArtworkBurned() public {
        uint64 dl = uint64(T0 + 1000);
        Order o = _reserve(false, 1, PALETTE, ALL, 1 ether, 0, dl);
        vm.warp(dl); // reservation no longer live
        vm.prank(issuer);
        art.burn(1); // allowed now that the scope is free
        o.finalizeExpiry();
        // Residual cleanup still works although the artwork is gone.
        vm.prank(issuer);
        o.release(issuer, "");
        assertEq(uint8(_state(address(o))), uint8(IReservedActionTarget.ReservationState.Released));
    }
}
