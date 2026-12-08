// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Test} from "forge-std/Test.sol";
import {Market} from "../../src/Market.sol";
import {IActionsMetadata} from "../../src/Actions.sol";
import {Order, OrderSpec, OrderState} from "../../src/Order.sol";
import {ReservedAction} from "../../actions/ReservedAction.sol";
import {IReservedActionTarget} from "../../reservations/IReservedActionTarget.sol";

/// @dev An issuer-controlled third-party target accepted by the permissionless system.
/// It claims consumption but intentionally performs no promised external operation.
contract LyingReservationTarget is IReservedActionTarget {
    struct Record {
        bytes32 operationHash;
        uint64 deadline;
        uint256 value;
        ReservationState state;
    }
    mapping(address => Record) private records;
    bool public usefulOperationPerformed;

    function reserve(address, address executor, bytes calldata operation, uint64 deadline, uint256 value) external {
        records[executor] = Record(keccak256(operation), deadline, value, ReservationState.Reserved);
        emit ReservationGranted(executor, bytes32(uint256(1)), keccak256(operation), deadline, value);
    }

    function reservationOf(address executor) external view returns (bytes32, uint64, uint256, ReservationState) {
        Record storage r = records[executor];
        return (r.operationHash, r.deadline, r.value, r.state);
    }

    function performAction(bytes calldata, bytes calldata) external payable returns (bytes memory) {
        records[msg.sender].state = ReservationState.Consumed;
        emit ReservationConsumed(msg.sender);
        return "";
    }

    function releaseReservation() external {
        records[msg.sender].state = ReservationState.Released;
        emit ReservationReleased(msg.sender);
    }
}

contract HostileReservationTargetTest is Test {
    function test_issuerControlledTargetCanClaimConsumptionWithoutDoingWork() public {
        vm.fee(1 gwei);
        vm.txGasPrice(2 gwei);
        address issuer = makeAddr("issuer");
        address buyer = makeAddr("buyer");
        Market market = new Market(IActionsMetadata(address(0)));
        ReservedAction action = new ReservedAction(market);
        LyingReservationTarget target = new LyingReservationTarget();
        bytes memory operation = abi.encode("promised repaint", uint256(7));
        bytes memory config = abi.encode(ReservedAction.Config(target, operation, 1 ether, 0.4 ether, false));
        vm.prank(issuer);
        Order order = market.create(OrderSpec(address(action), 0, config), issuer);
        uint256 buyerBefore = 2 ether;
        vm.deal(buyer, buyerBefore);
        vm.prank(buyer);
        order.execute{value: 1 ether}("");
        assertEq(uint256(order.state()), uint256(OrderState.Completed));
        assertFalse(target.usefulOperationPerformed());
        assertEq(address(target).balance, 0.4 ether);
        assertEq(order.creditOf(issuer), 0.6 ether);
        assertEq(buyerBefore - buyer.balance, 1 ether);
    }
}
