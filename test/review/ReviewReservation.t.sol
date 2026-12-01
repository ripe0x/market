// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {IActionsMetadata} from "../../src/Actions.sol";
import {Test} from "forge-std/Test.sol";
import {Market} from "../../src/Market.sol";
import {Order, OrderSpec} from "../../src/Order.sol";
import {ReservedAction} from "../../actions/ReservedAction.sol";
import {ReservedActionTarget} from "../../reservations/ReservedActionTarget.sol";
import {IReservedActionTarget} from "../../reservations/IReservedActionTarget.sol";
import {Artwork} from "../../examples/Artwork.sol";

/// Review angle for ReservedAction under owned orders.
///
/// The old "executor poisoning" attack (a third party reserves a predictable future order address
/// against the target, permanently bricking it with ExecutorUsed) is structurally eliminated by
/// the redesign: orders are deployed with plain CREATE (no salt, no address prediction, D5) and
/// the reservation is made atomically inside activation by ReservedAction for the order's own,
/// not-yet-known address (D7/D513). No third party can learn or occupy that executor address
/// beforehand, so the poisoning test is dropped as a test of a removed feature.
contract ReviewReservation is Test {
    Market market;
    ReservedAction reserved;
    Artwork art;

    address artist = address(0xA27);
    address victim = address(0x5151);

    function setUp() public {
        market = new Market(IActionsMetadata(address(0)));
        reserved = new ReservedAction(market);
        art = new Artwork(artist);
    }

    // The resource owner authorizes ReservedAction, creates the order, and activation makes and
    // checks the reservation in one call; anyone can then execute a non-ownerOnly reserved action.
    function test_reservation_happy_path() public {
        vm.prank(artist);
        art.mint(victim, 1);
        vm.prank(victim);
        art.setApprovalForAll(address(reserved), true);

        uint64 dl = uint64(block.timestamp + 1 days);
        bytes memory op = art.operation(1, art.PALETTE(), uint256(0x2)); // allow choice 1
        ReservedAction.Config memory c = ReservedAction.Config({
            target: IReservedActionTarget(address(art)),
            operation: op,
            price: 0,
            targetValue: 0,
            ownerOnly: false
        });
        OrderSpec memory spec = OrderSpec({action: address(reserved), deadline: dl, config: abi.encode(c)});

        vm.prank(victim);
        Order o = market.create(spec, address(0));

        // The reservation is bound to the order's own address, recorded during activation.
        (,,, IReservedActionTarget.ReservationState s0) = art.reservationOf(address(o));
        assertEq(uint8(s0), uint8(IReservedActionTarget.ReservationState.Reserved), "reserved at activation");

        o.execute(abi.encode(uint8(1)));
        assertEq(art.colorOf(1), 1, "palette changed via the reserved action");
        (,,, IReservedActionTarget.ReservationState s) = art.reservationOf(address(o));
        assertEq(uint8(s), uint8(IReservedActionTarget.ReservationState.Consumed));
    }
}
