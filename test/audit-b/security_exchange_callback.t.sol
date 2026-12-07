// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {Market} from "../../src/Market.sol";
import {Order, OrderSpec} from "../../src/Order.sol";
import {IActionsMetadata} from "../../src/Actions.sol";
import {ExchangeAction} from "../../actions/ExchangeAction.sol";
import {FeeConfig} from "../../actions/FeeConfig.sol";
import {Artwork} from "../../examples/Artwork.sol";

// An untrusted fee recipient that becomes the order's owner before settlement finishes.
contract CallbackFeeRecipient {
    Order public order;
    uint256 public rejectedCalls;

    function setOrder(Order order_) external {
        order = order_;
    }

    receive() external payable {
        require(msg.sender == address(order), "wrong payer");
        require(block.basefee == 1 gwei && tx.gasprice == 2 gwei, "fee context");
        _expectBusy(abi.encodeCall(Order.cancel, ()));
        _expectBusy(abi.encodeCall(Order.execute, ("")));
        _expectBusy(abi.encodeCall(Order.withdrawSurplus, (address(this), 1)));
    }

    function _expectBusy(bytes memory data) private {
        (bool ok, bytes memory ret) = address(order).call(data);
        bytes4 selector;
        if (ret.length >= 4) {
            assembly ("memory-safe") {
                selector := mload(add(ret, 0x20))
            }
        }
        require(!ok && selector == Order.Busy.selector, "callback reached order");
        ++rejectedCalls;
    }
}

contract SecurityExchangeCallbackTest is Test {
    function test_newOwnerCannotReenterOrderDuringFeePayout() external {
        vm.warp(1_800_000_000);
        vm.fee(1 gwei);
        vm.txGasPrice(2 gwei);

        Market market = new Market(IActionsMetadata(address(0)));
        CallbackFeeRecipient recipient = new CallbackFeeRecipient();
        FeeConfig fees = new FeeConfig(address(this), address(recipient));
        ExchangeAction exchange = new ExchangeAction(market, fees);
        Artwork art = new Artwork(address(this));
        art.mint(address(this), 1);
        art.approve(address(exchange), 1);

        ExchangeAction.Schedule memory schedule =
            ExchangeAction.Schedule(1 ether, 1 ether, 1_800_000_000, 1_800_000_000);
        ExchangeAction.SaleConfig memory sale = ExchangeAction.SaleConfig({
            side: ExchangeAction.Side.Sale, nft: art, tokenId: 1, schedule: schedule, maxFeeBps: 100, maxRoyaltyBps: 0
        });
        address seller = address(0xB0B);
        Order order = market.create(OrderSpec(address(exchange), 0, abi.encode(sale)), seller);
        recipient.setOrder(order);
        address buyer = address(0xA11CE);
        vm.deal(buyer, 1 ether);
        vm.prank(buyer);
        order.execute{value: 1 ether}(
            abi.encode(ExchangeAction.SaleMode.BuyAndClaim, address(recipient), 1 ether, uint64(0))
        );

        assertEq(recipient.rejectedCalls(), 3);
        assertEq(art.ownerOf(1), address(recipient));
        assertEq(order.residual(), address(recipient));
        assertEq(seller.balance, 0.99 ether);
        assertEq(address(recipient).balance, 0.01 ether);
        assertEq(address(order).balance, 0);
    }
}
