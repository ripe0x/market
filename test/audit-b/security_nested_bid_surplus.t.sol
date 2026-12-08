// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {Market} from "../../src/Market.sol";
import {Order, OrderSpec} from "../../src/Order.sol";
import {Actions, IActionsMetadata} from "../../src/Actions.sol";
import {ExchangeAction} from "../../actions/ExchangeAction.sol";
import {ActionBase} from "../../actions/ActionBase.sol";
import {FeeConfig} from "../../actions/FeeConfig.sol";
import {Artwork} from "../../examples/Artwork.sol";

// A contract issuer follows the ordinary first-party create, approve, cancel, and release paths.
contract NestedBidIssuer {
    Market private immutable market;
    Actions private immutable actions;
    ExchangeAction private immutable exchange;

    constructor(Market market_, ExchangeAction exchange_) {
        market = market_;
        actions = market_.actions();
        exchange = exchange_;
    }

    function makeBid(Artwork art) external payable returns (Order) {
        _checkContext();
        ExchangeAction.Schedule memory schedule =
            ExchangeAction.Schedule(1 ether, 1 ether, 1_800_000_000, 1_800_000_000);
        ExchangeAction.BidConfig memory bid = ExchangeAction.BidConfig({
            side: ExchangeAction.Side.Bid,
            nft: art,
            anyToken: true,
            tokenId: 0,
            schedule: schedule,
            maxFeeBps: 100,
            maxExecutions: 1,
            minActionTimeLeft: 0
        });
        return
            market.create{value: msg.value}(OrderSpec(address(exchange), 1_800_000_100, abi.encode(bid)), address(this));
    }

    function makeSale(Order bid) external returns (Order) {
        _checkContext();
        actions.approve(address(exchange), uint160(address(bid)));
        ExchangeAction.Schedule memory schedule =
            ExchangeAction.Schedule(1 ether, 1 ether, 1_800_000_000, 1_800_000_000);
        ExchangeAction.SaleConfig memory sale = ExchangeAction.SaleConfig({
            side: ExchangeAction.Side.Sale,
            nft: actions,
            tokenId: uint160(address(bid)),
            schedule: schedule,
            maxFeeBps: 100,
            maxRoyaltyBps: 0
        });
        return market.create(OrderSpec(address(exchange), 0, abi.encode(sale)), address(this));
    }

    function cancelSale(Order sale) external {
        _checkContext();
        sale.cancel();
    }

    function releaseSale(Order sale) external {
        _checkContext();
        sale.release(address(this), "");
    }

    function withdrawBid(Order bid) external {
        _checkContext();
        bid.withdrawSurplus(address(this), 1 ether);
    }

    receive() external payable {}

    function _checkContext() private view {
        require(block.basefee == 1 gwei && tx.gasprice == 2 gwei, "fee context");
    }
}

contract NestedBidFeeReceiver {
    uint256 public received;

    receive() external payable {
        require(block.basefee == 1 gwei && tx.gasprice == 2 gwei, "fee context");
        received += msg.value;
    }
}

contract SecurityNestedBidSurplusTest is Test {
    function test_expiredEscrowedBidFundsForwardToIssuer() external {
        vm.warp(1_800_000_000);
        vm.fee(1 gwei);
        vm.txGasPrice(2 gwei);

        Market market = new Market(IActionsMetadata(address(0)));
        FeeConfig fees = new FeeConfig(address(this), address(0xFEE));
        ExchangeAction exchange = new ExchangeAction(market, fees);
        Artwork art = new Artwork(address(this));
        NestedBidIssuer issuer = new NestedBidIssuer(market, exchange);
        vm.deal(address(this), 1 ether);

        Order bid = issuer.makeBid{value: 1 ether}(art);
        Order sale = issuer.makeSale(bid);
        assertEq(market.actions().ownerOf(uint160(address(bid))), address(sale));
        assertEq(address(bid).balance, 1 ether);

        vm.warp(1_800_000_100);
        bid.finalizeExpiry();
        assertEq(bid.residual(), address(sale));
        assertEq(address(bid).balance, 1 ether);

        vm.expectRevert(Order.Unauthorized.selector);
        issuer.withdrawBid(bid);
        issuer.cancelSale(sale);
        vm.expectRevert(ExchangeAction.NothingToRelease.selector);
        issuer.releaseSale(sale);
        assertEq(address(bid).balance, 1 ether);
        assertEq(bid.totalCredits(), 0);

        // D522: anyone forwards the ended bid's free ETH to its residual order, whose own residual
        // (the issuer, after cancel) withdraws it.
        vm.prank(address(0xA11CE));
        bid.forwardSurplus();
        assertEq(address(bid).balance, 0);
        assertEq(address(sale).balance, 1 ether);
        issuer.withdrawBid(sale);
        assertEq(address(issuer).balance, 1 ether);
        assertEq(address(sale).balance, 0);
    }

    function test_escrowedBidCannotFillUntilUnwrapped() external {
        vm.warp(1_800_000_000);
        vm.fee(1 gwei);
        vm.txGasPrice(2 gwei);

        Market market = new Market(IActionsMetadata(address(0)));
        NestedBidFeeReceiver feeTo = new NestedBidFeeReceiver();
        FeeConfig fees = new FeeConfig(address(this), address(feeTo));
        ExchangeAction exchange = new ExchangeAction(market, fees);
        Artwork art = new Artwork(address(this));
        NestedBidIssuer issuer = new NestedBidIssuer(market, exchange);
        vm.deal(address(this), 2 ether);
        Order bid = issuer.makeBid{value: 2 ether}(art);
        Order sale = issuer.makeSale(bid);

        art.mint(address(this), 1);
        art.approve(address(exchange), 1);
        address proceedsTo = address(0xB0B);
        // D522: while an order holds the bid's Actions token, the bid cannot fill, so the NFT never
        // lands in the sale order.
        vm.expectRevert(ExchangeAction.OrderRecipient.selector);
        bid.execute(abi.encode(uint256(1), uint256(0), proceedsTo));

        issuer.cancelSale(sale);
        issuer.releaseSale(sale);
        assertEq(market.actions().ownerOf(uint160(address(bid))), address(issuer));
        bid.execute(abi.encode(uint256(1), uint256(0), proceedsTo));
        assertEq(art.ownerOf(1), address(issuer));
        assertEq(bid.residual(), address(issuer));
        assertEq(feeTo.received(), 0.01 ether);
        assertEq(proceedsTo.balance, 0.99 ether);
        issuer.withdrawBid(bid);
        assertEq(address(issuer).balance, 1 ether);
        assertEq(address(bid).balance, 0);
    }
}
