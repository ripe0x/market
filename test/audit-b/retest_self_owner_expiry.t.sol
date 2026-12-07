// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {Market} from "../../src/Market.sol";
import {Order, OrderSpec, OrderState} from "../../src/Order.sol";
import {Actions, IActionsMetadata} from "../../src/Actions.sol";
import {ExchangeAction} from "../../actions/ExchangeAction.sol";
import {FeeConfig} from "../../actions/FeeConfig.sol";
import {Artwork} from "../../examples/Artwork.sol";

contract RetestSelfOwnerExpiry is Test {
    function test_unsoldSelfOwnedSaleCannotReleaseNftAfterExpiry() external {
        vm.warp(1_800_000_000);
        vm.fee(1 gwei);
        vm.txGasPrice(2 gwei);
        assertEq(block.basefee, 1 gwei);
        assertEq(tx.gasprice, 2 gwei);

        Market market = new Market(IActionsMetadata(address(0)));
        FeeConfig fees = new FeeConfig(address(this), address(this));
        ExchangeAction exchange = new ExchangeAction(market, fees);
        Artwork art = new Artwork(address(this));
        art.mint(address(this), 1);
        art.approve(address(exchange), 1);

        address predicted = vm.computeCreateAddress(address(market), 3);
        ExchangeAction.Schedule memory schedule =
            ExchangeAction.Schedule(100 ether, 100 ether, 1_800_000_000, 1_800_000_000);
        ExchangeAction.SaleConfig memory sale = ExchangeAction.SaleConfig({
            side: ExchangeAction.Side.Sale, nft: art, tokenId: 1, schedule: schedule, maxFeeBps: 100, maxRoyaltyBps: 0
        });
        Order order = market.create(OrderSpec(address(exchange), 1_800_000_100, abi.encode(sale)), predicted);
        assertEq(address(order), predicted);
        assertEq(order.owner(), address(order));
        assertEq(art.ownerOf(1), address(order));

        vm.expectRevert(Order.Unauthorized.selector);
        order.cancel();
        vm.expectRevert();
        order.execute(abi.encode(ExchangeAction.SaleMode.Claim, address(this), 0, uint64(0)));

        vm.warp(1_800_000_100);
        order.finalizeExpiry();
        assertEq(uint256(order.state()), uint256(OrderState.Expired));
        assertEq(order.residual(), address(order));
        Actions actions = market.actions();
        uint256 tokenId = order.tokenId();
        vm.expectRevert();
        actions.ownerOf(tokenId);
        assertEq(actions.balanceOf(address(order)), 0);

        vm.expectRevert(Order.Unauthorized.selector);
        order.release(address(this), "");
        vm.expectRevert();
        order.release(address(order), "");
        assertEq(art.ownerOf(1), address(order));
    }
}
