// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {Market} from "../../src/Market.sol";
import {Actions, IActionsMetadata} from "../../src/Actions.sol";
import {Order, OrderSpec, OrderState} from "../../src/Order.sol";
import {FeeConfig} from "../../actions/FeeConfig.sol";
import {ExchangeAction} from "../../actions/ExchangeAction.sol";
import {Artwork} from "../../examples/Artwork.sol";
import {Scores} from "../../scores/Scores.sol";
import {ScoreRenderer} from "../../scores/ScoreRenderer.sol";

contract SecurityScoresArchiveTest is Test {
    function test_resoldRecordCannotRedirectArchiveClaim() public {
        vm.warp(1_000_000);
        Market market = new Market(IActionsMetadata(address(0)));
        Actions actions = market.actions();
        ExchangeAction exchange = new ExchangeAction(market, new FeeConfig(address(this), makeAddr("treasury")));
        Artwork art = new Artwork(address(this));
        Scores scores = new Scores(market, new ScoreRenderer());

        address seller = makeAddr("seller");
        address buyer = makeAddr("buyer");
        address collector = makeAddr("collector");
        art.mint(seller, 1);
        vm.prank(seller);
        art.approve(address(exchange), 1);
        ExchangeAction.Schedule memory schedule =
            ExchangeAction.Schedule(1 ether, 1 ether, uint64(block.timestamp), uint64(block.timestamp));
        bytes memory config = abi.encode(
            ExchangeAction.SaleConfig(ExchangeAction.Side.Sale, IERC721(address(art)), 1, schedule, 100, 10_000)
        );
        vm.prank(seller);
        Order order = market.create(OrderSpec(address(exchange), 0, config), address(0));
        vm.deal(buyer, 2 ether);
        vm.prank(buyer);
        order.execute{value: 1 ether}(abi.encode(ExchangeAction.SaleMode.BuyAndClaim, buyer, 1 ether, uint64(0)));

        assertEq(uint256(order.state()), uint256(OrderState.Completed));
        assertEq(order.residual(), buyer);
        uint256 actionId = order.tokenId();
        assertEq(actions.ownerOf(actionId), buyer);
        vm.prank(buyer);
        actions.transferFrom(buyer, collector, actionId);
        assertEq(actions.ownerOf(actionId), collector);
        assertEq(scores.archiveClaimant(address(order)), buyer);

        vm.prank(collector);
        vm.expectRevert(Scores.NotEntitled.selector);
        scores.claimExecutedAction(address(order), collector);
        vm.prank(seller);
        vm.expectRevert(Scores.NotEntitled.selector);
        scores.claimExecutedAction(address(order), seller);

        vm.prank(buyer);
        scores.claimExecutedAction(address(order), collector);
        assertEq(scores.ownerOf(uint256(uint160(address(order)))), collector);
        assertEq(scores.archiveClaimant(address(order)), address(0));
        vm.expectRevert(Scores.NotEntitled.selector);
        vm.prank(buyer);
        scores.claimExecutedAction(address(order), collector);
    }
}
