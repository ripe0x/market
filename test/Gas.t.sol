// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Base} from "./utils/Base.sol";
import {Order, OrderSpec} from "../src/Order.sol";
import {ExchangeAction} from "../actions/ExchangeAction.sol";
import {CoveredNFTPurchase} from "../actions/CoveredNFTPurchase.sol";

/// Deterministic gas snapshots for the main owned-order flows: a listing created (and bought) in
/// one call, a bid, a covered purchase and a credit withdrawal. Each flow also asserts where it
/// settled. Run with `--isolate` to refresh snapshots/GasTest.json.
contract GasTest is Base {
    function test_gas_lifecycle() public {
        uint256 price = 1 ether;
        nft.mint(seller, 1);
        nft.mint(seller, 1_000);
        vm.prank(seller);
        nft.setApprovalForAll(address(exchange), true);

        // ---- list in one call: the action pulls the seller's token in (D513) and mints ----
        vm.prank(seller);
        Order sale = market.create(_saleSpec(1, price), address(0));
        vm.snapshotGasLastCall("list, first token");
        vm.prank(seller);
        market.create(_saleSpec(1_000, price), address(0));
        vm.snapshotGasLastCall("list, warm");
        assertEq(sale.owner(), seller);
        assertEq(nft.ownerOf(1), address(sale));

        // ---- sale: execute. Proceeds to the owner, fee to the treasury ----
        vm.prank(buyer);
        sale.execute{value: price}(abi.encode(buyer, price, uint64(0)));
        vm.snapshotGasLastCall("sale execute");
        assertEq(nft.ownerOf(1), buyer);
        assertEq(seller.balance, 1_000 ether + price - price / 100);
        assertEq(treasury.balance, price / 100);

        // ---- bid: created live and funded in one call ----
        OrderSpec memory bidSpec = _spec(
            address(exchange), 0, _bidConfig(address(nft), true, 0, _fixed(2 ether), 1, 0)
        );
        vm.prank(bidder);
        Order bid = market.create{value: 2 ether}(bidSpec, address(0));
        vm.snapshotGasLastCall("bid create, first token");

        // ---- bid: execute. The bought token goes to the owner (bidder) ----
        nft.mint(seller, 2);
        vm.startPrank(seller);
        nft.approve(address(exchange), 2);
        bid.execute(abi.encode(uint256(2), uint256(0), seller));
        vm.snapshotGasLastCall("bid execute");
        vm.stopPrank();
        assertEq(nft.ownerOf(2), bidder);

        // ---- covered: issue in one call (pull + activate), then execute ----
        nft.mint(issuer, 3);
        vm.startPrank(issuer);
        nft.approve(address(covered), 3);
        Order cov = market.create(
            _spec(address(covered), uint64(T0 + 10 days), _coveredConfig(address(nft), 3, 3 ether, 10_000)),
            address(0)
        );
        vm.snapshotGasLastCall("covered issue, first token");
        cov.execute{value: 3 ether}(abi.encode(issuer));
        vm.snapshotGasLastCall("covered execute");
        vm.stopPrank();
        assertEq(nft.ownerOf(3), issuer);
        assertEq(cov.creditOf(issuer), 3 ether);

        // ---- credit withdrawal ----
        cov.releaseCredit(issuer);
        vm.snapshotGasLastCall("credit withdrawal");
        assertEq(issuer.balance, 1_000 ether - 3 ether + 3 ether);
    }

    function _saleSpec(uint256 id, uint256 price) internal view returns (OrderSpec memory) {
        return _spec(address(exchange), 0, _saleConfig(address(nft), id, _fixed(price), 10_000));
    }
}
