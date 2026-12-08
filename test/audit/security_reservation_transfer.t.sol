// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {Market} from "../../src/Market.sol";
import {IActionsMetadata} from "../../src/Actions.sol";
import {Order, OrderSpec, OrderState} from "../../src/Order.sol";
import {ReservedAction} from "../../actions/ReservedAction.sol";
import {IReservedActionTarget} from "../../reservations/IReservedActionTarget.sol";
import {ReservedActionTarget} from "../../reservations/ReservedActionTarget.sol";
import {Artwork} from "../../examples/Artwork.sol";

contract SecurityReservationTransferTest is Test {
    function test_artworkTransferAndIssuerCannotRevokeHeldReservation() public {
        vm.warp(1_000_000);
        Market market = new Market(IActionsMetadata(address(0)));
        ReservedAction action = new ReservedAction(market);
        Artwork art = new Artwork(address(this));
        address issuer = makeAddr("issuer");
        address holder = makeAddr("holder");
        address newArtOwner = makeAddr("newArtOwner");

        art.mint(issuer, 1);
        vm.prank(issuer);
        art.approve(address(action), 1);
        bytes memory operation = art.operation(1, art.PALETTE(), uint256(1) << 7);
        bytes memory config =
            abi.encode(ReservedAction.Config(IReservedActionTarget(address(art)), operation, 1 ether, 0.2 ether, true));
        vm.prank(issuer);
        Order order = market.create(OrderSpec(address(action), uint64(block.timestamp + 100), config), holder);
        assertTrue(art.isScopeReserved(art.scopeOf(1, art.PALETTE())));

        vm.prank(issuer);
        vm.expectRevert(Order.Unauthorized.selector);
        order.cancel();

        vm.prank(issuer);
        art.transferFrom(issuer, newArtOwner, 1);
        vm.prank(newArtOwner);
        vm.expectRevert(ReservedActionTarget.ScopeReserved.selector);
        art.burn(1);
        vm.prank(newArtOwner);
        vm.expectRevert(ReservedActionTarget.ScopeReserved.selector);
        art.reserve(newArtOwner, address(0xBEEF), operation, uint64(block.timestamp + 100), 0);

        vm.deal(holder, 2 ether);
        vm.prank(holder);
        order.execute{value: 1 ether}(abi.encode(uint8(7)));

        assertEq(uint256(order.state()), uint256(OrderState.Completed));
        assertEq(art.colorOf(1), 7);
        assertEq(art.ownerOf(1), newArtOwner);
        assertFalse(art.isScopeReserved(art.scopeOf(1, art.PALETTE())));
        (,,, IReservedActionTarget.ReservationState reservationState) = art.reservationOf(address(order));
        assertEq(uint256(reservationState), uint256(IReservedActionTarget.ReservationState.Consumed));
        assertEq(order.creditOf(issuer), 0.8 ether);
        assertEq(order.totalCredits(), 0.8 ether);
        assertEq(address(order).balance, 0.8 ether);
        assertEq(address(art).balance, 0.2 ether);
    }
}
