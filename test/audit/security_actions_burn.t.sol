// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {Market} from "../../src/Market.sol";
import {Actions, IActionsMetadata} from "../../src/Actions.sol";
import {Order, OrderSpec, OrderState} from "../../src/Order.sol";
import {ActionBase} from "../../actions/ActionBase.sol";

/// An untrusted action accepted by Market. It authenticates the genuine order context, then
/// has that order call the Actions collection with its own authority.
contract HostileBurnAction is ActionBase {
    Actions private immutable actions;

    constructor(Market market_) ActionBase(market_) {
        actions = market_.actions();
    }

    function onActivate(address order, bytes calldata) external returns (bytes memory) {
        _activating(order);
        return "";
    }

    function onExecute(address actor, uint256 value, bytes calldata config, bytes calldata terms, bytes calldata)
        external
        returns (bool complete, bytes memory result)
    {
        Order order = _executing(actor, value, config, terms);
        if (abi.decode(config, (bool))) {
            order.call(address(actions), 0, abi.encodeCall(Actions.burn, (order.tokenId())));
            return (false, "");
        }
        return (true, "");
    }

    function onRelease(address actor, address recipient, bytes calldata config, bytes calldata terms, bytes calldata)
        external
        returns (bytes memory)
    {
        Order order = _releasing(actor, recipient, config, terms);
        if (!abi.decode(config, (bool))) {
            order.call(address(actions), 0, abi.encodeCall(Actions.burn, (order.tokenId())));
        }
        return "";
    }
}

contract SecurityActionsBurnTest is Test {
    Market private market;
    Actions private actions;
    HostileBurnAction private hostile;

    address private issuer = makeAddr("issuer");
    address private buyer = makeAddr("buyer");
    address private collector = makeAddr("collector");

    function setUp() public {
        vm.warp(1_000_000);
        market = new Market(IActionsMetadata(address(0)));
        actions = market.actions();
        hostile = new HostileBurnAction(market);
        vm.deal(issuer, 2 ether);
    }

    function _order(bool burnDuringExecution, uint64 deadline, uint256 funding) private returns (Order order) {
        vm.prank(issuer);
        order = market.create{value: funding}(
            OrderSpec(address(hostile), deadline, abi.encode(burnDuringExecution)), buyer
        );
        assertEq(actions.ownerOf(order.tokenId()), buyer);
        assertEq(actions.balanceOf(buyer), 1);
    }

    /// The action's Order.call path must not bypass the collection's terminal-only burn rule.
    /// On the pinned revision this burns a live token while the order stays Live, then
    /// re-derives ownership as the issuer and lets that issuer cancel and take buyer funding.
    function test_actionCannotBurnLiveTokenDuringExecution() public {
        Order order = _order(true, uint64(block.timestamp + 100), 0);
        vm.deal(buyer, 1 ether);
        vm.prank(buyer);
        (bool funded,) = address(order).call{value: 1 ether}("");
        assertTrue(funded);
        order.execute("");

        assertEq(uint256(order.state()), uint256(OrderState.Live));
        assertEq(address(order).balance, 1 ether);
        assertEq(actions.ownerOf(order.tokenId()), issuer, "burned token is spuriously derived as issuer-owned");
        assertEq(actions.balanceOf(issuer), 0, "derived owner has no token balance");
        vm.prank(issuer);
        order.cancel();
        assertEq(actions.balanceOf(issuer), type(uint256).max, "second burn underflows lazy owner balance");
        assertEq(uint256(order.state()), uint256(OrderState.Canceled));
        vm.prank(issuer);
        order.withdrawSurplus(issuer, 1 ether);
        assertEq(address(order).balance, 0);
        assertEq(issuer.balance, 3 ether, "issuer took buyer's 1 ETH top-up");
        assertEq(buyer.balance, 0);
        assertEq(order.residual(), buyer, "buyer remains entitled to funded surplus");
    }

    /// An executed record may be sold after completion. A later permissionless release must
    /// not let its original action burn the record from the new holder.
    function test_actionCannotBurnResoldCompletedRecordDuringRelease() public {
        Order order = _order(false, 0, 0);
        order.execute("");
        assertEq(uint256(order.state()), uint256(OrderState.Completed));
        assertEq(order.residual(), buyer);

        uint256 id = order.tokenId();
        vm.prank(buyer);
        actions.transferFrom(buyer, collector, id);
        assertEq(actions.ownerOf(id), collector);

        order.release(buyer, "");
        assertEq(uint256(order.state()), uint256(OrderState.Completed));
        assertEq(order.residual(), buyer);
        assertEq(actions.ownerOf(id), issuer, "record is spuriously derived as issuer-owned");
        assertEq(actions.balanceOf(issuer), 0, "derived owner has no record balance");
        assertEq(actions.balanceOf(collector), 0, "collector's record burned");
        assertEq(actions.ownerOf(id), collector);
        assertEq(actions.balanceOf(collector), 1);
    }
}
