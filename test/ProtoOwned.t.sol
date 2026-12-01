// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {Market} from "../src/Market.sol";
import {Order, OrderSpec} from "../src/Order.sol";
import {FeeConfig} from "../actions/FeeConfig.sol";
import {ExchangeAction} from "../actions/ExchangeAction.sol";
import {CoveredNFTPurchase} from "../actions/CoveredNFTPurchase.sol";
import {TestNFT} from "./utils/Mocks.sol";

/// PROTOTYPE gas measurement for docs/proposals/OWNED_ORDERS.md. Same flows and NFT as
/// test/Gas.t.sol on main, plus checks that each flow settled where the proposal says.
contract OwnedGasTest is Test {
    Market market;
    FeeConfig fees;
    ExchangeAction exchange;
    CoveredNFTPurchase covered;
    TestNFT nft;
    address seller = makeAddr("seller");
    address buyer = makeAddr("buyer");
    address bidder = makeAddr("bidder");
    address issuer = makeAddr("issuer");
    address treasury = makeAddr("treasury");
    uint64 constant T0 = 1_000_000;

    function setUp() public {
        vm.warp(T0);
        market = new Market();
        fees = new FeeConfig(makeAddr("feeAdmin"), treasury);
        exchange = new ExchangeAction(market, fees);
        covered = new CoveredNFTPurchase(market);
        nft = new TestNFT();
        vm.deal(buyer, 100 ether);
        vm.deal(bidder, 100 ether);
        vm.deal(issuer, 100 ether);
    }

    function _fixed(uint256 p) internal view returns (ExchangeAction.Schedule memory) {
        return ExchangeAction.Schedule(p, p, uint64(block.timestamp), uint64(block.timestamp));
    }

    function _sale(uint256 id, uint256 price) internal view returns (OrderSpec memory) {
        return OrderSpec(
            address(exchange),
            0,
            abi.encode(ExchangeAction.SaleConfig(ExchangeAction.Side.Sale, nft, id, _fixed(price), 100, 10_000))
        );
    }

    function test_gas_owned() public {
        uint256 price = 1 ether;
        nft.mint(seller, 1);
        nft.mint(seller, 1_000);
        vm.prank(seller);
        nft.setApprovalForAll(address(exchange), true);

        vm.prank(seller);
        Order sale = market.create(_sale(1, price), address(0));
        vm.snapshotGasLastCall("list, first token");
        vm.prank(seller);
        market.create(_sale(1_000, price), address(0));
        vm.snapshotGasLastCall("list, warm");
        assertEq(sale.owner(), seller);
        assertEq(nft.ownerOf(1), address(sale));

        vm.prank(buyer);
        sale.execute{value: price}(abi.encode(buyer, price, uint64(0)));
        vm.snapshotGasLastCall("sale execute");
        assertEq(nft.ownerOf(1), buyer);
        assertEq(seller.balance, price - price / 100);
        assertEq(treasury.balance, price / 100);

        OrderSpec memory bidSpec = OrderSpec(
            address(exchange),
            0,
            abi.encode(
                ExchangeAction.BidConfig(ExchangeAction.Side.Bid, nft, true, 0, _fixed(2 ether), 100, 1, 0)
            )
        );
        vm.prank(bidder);
        Order bid = market.create{value: 2 ether}(bidSpec, address(0));
        vm.snapshotGasLastCall("bid create, first token");

        nft.mint(seller, 2);
        vm.startPrank(seller);
        nft.approve(address(exchange), 2);
        bid.execute(abi.encode(uint256(2), uint256(0), seller));
        vm.snapshotGasLastCall("bid execute");
        vm.stopPrank();
        assertEq(nft.ownerOf(2), bidder);

        nft.mint(issuer, 3);
        vm.startPrank(issuer);
        nft.approve(address(covered), 3);
        Order cov = market.create(
            OrderSpec(address(covered), uint64(T0 + 10 days), abi.encode(CoveredNFTPurchase.Config(nft, 3, 3 ether, 10_000))),
            address(0)
        );
        vm.snapshotGasLastCall("covered issue, first token");
        cov.execute{value: 3 ether}(abi.encode(issuer));
        vm.snapshotGasLastCall("covered execute");
        vm.stopPrank();
        assertEq(nft.ownerOf(3), issuer);

        cov.releaseCredit(issuer);
        vm.snapshotGasLastCall("credit withdrawal");
    }
}
