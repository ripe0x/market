// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Base} from "./utils/Base.sol";
import {Order, OrderState} from "../src/Order.sol";
import {ExchangeAction} from "../actions/ExchangeAction.sol";

contract SmokeTest is Base {
    function test_saleBidClaim() public {
        Order sale = _listSale(seller, 1, 1 ether);
        vm.prank(buyer);
        sale.execute{value: 1 ether}(abi.encode(ExchangeAction.SaleMode.BuyAndClaim, buyer, 1 ether, uint64(0)));
        assertEq(nft.ownerOf(1), buyer);
        assertEq(seller.balance, 1_000 ether + 0.99 ether);
        assertEq(treasury.balance, 0.01 ether);
        assertEq(uint8(sale.state()), uint8(OrderState.Completed));

        Order bid = _bid(2 ether, 1, 2 ether);
        vm.startPrank(buyer);
        nft.approve(address(exchange), 1);
        bid.execute(abi.encode(uint256(1), 1.98 ether, buyer));
        vm.stopPrank();
        assertEq(nft.ownerOf(1), bidder);

        // Buy the order's Actions token without claiming (order stays live), then claim it.
        Order listing = _listSale(issuer, 7, 3 ether);
        uint256 i0 = issuer.balance;
        vm.prank(holder);
        listing.execute{value: 3 ether}(abi.encode(ExchangeAction.SaleMode.Buy, holder, 3 ether, uint64(0)));
        assertEq(actions.ownerOf(_id(listing)), holder, "holder bought the Actions token");
        assertEq(nft.ownerOf(7), address(listing), "NFT stays escrowed, order still live");
        assertEq(uint8(listing.state()), uint8(OrderState.Live));
        assertEq(issuer.balance, i0 + 2.97 ether, "proceeds less fee to the seller");

        // holder, now the owner, claims the NFT for free.
        vm.prank(holder);
        listing.execute(abi.encode(ExchangeAction.SaleMode.Claim, holder, uint256(0), uint64(0)));
        assertEq(nft.ownerOf(7), holder);
        assertEq(uint8(listing.state()), uint8(OrderState.Completed));
    }
}
