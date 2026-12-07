// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Base} from "./utils/Base.sol";
import {Order, OrderState} from "../src/Order.sol";
import {Actions} from "../src/Actions.sol";
import {ExchangeAction} from "../actions/ExchangeAction.sol";

/// D522: no order owns itself; an ended order's free ETH can be forwarded to a residual that is an
/// order; ExchangeAction never delivers an NFT to an order. Audit B S-B1, S-B2, E-B5.
contract D522Test is Base {
    uint64 constant DL = T0 + 100;

    function _bidA(uint64 deadline, uint256 funding) internal returns (Order a) {
        a = _create(
            bidder,
            _spec(address(exchange), deadline, _bidConfig(address(nft), true, 0, _fixed(1 ether), 2, 0)),
            funding
        );
    }

    /// Lists `inner`'s Actions token, held by `who`, in a new sale order.
    function _wrap(address who, Order inner) internal returns (Order outer) {
        vm.prank(who);
        actions.approve(address(exchange), _id(inner));
        outer = _create(who, _spec(address(exchange), 0, _saleConfig(address(actions), _id(inner), _fixed(5 ether), 10_000)), 0);
        assertEq(actions.ownerOf(_id(inner)), address(outer), "inner held by outer");
    }

    function _fill(Order bid, uint256 id) internal {
        nft.mint(seller, id);
        vm.startPrank(seller);
        nft.approve(address(exchange), id);
        bid.execute(abi.encode(id, uint256(0), seller));
        vm.stopPrank();
    }

    // ---- rule 1: no order owns itself ----

    function test_orderCannotBeCreatedOwningItself() public {
        address next = vm.computeCreateAddress(address(market), vm.getNonce(address(market)));
        vm.prank(bidder);
        vm.expectRevert(Actions.InvalidTransfer.selector);
        market.create{value: 1 ether}(
            _spec(address(exchange), 0, _bidConfig(address(nft), true, 0, _fixed(1 ether), 1, 0)), next
        );
    }

    // ---- rules 2 and 3: nested bid ----

    function test_listedBidCannotFill_thenFillsAfterUnwrap() public {
        Order a = _bidA(0, 2 ether);
        Order b = _wrap(bidder, a);

        nft.mint(seller, 1);
        vm.startPrank(seller);
        nft.approve(address(exchange), 1);
        vm.expectRevert(ExchangeAction.OrderRecipient.selector);
        a.execute(abi.encode(uint256(1), uint256(0), seller));
        vm.stopPrank();

        vm.startPrank(bidder);
        b.cancel();
        b.release(bidder, "");
        vm.stopPrank();
        assertEq(actions.ownerOf(_id(a)), bidder, "bid back with bidder");

        uint256 s0 = seller.balance;
        vm.prank(seller);
        a.execute(abi.encode(uint256(1), uint256(0), seller));
        assertEq(nft.ownerOf(1), bidder, "NFT to bidder");
        assertEq(seller.balance - s0, 0.99 ether, "seller proceeds");
        assertEq(address(a).balance, 1 ether, "one fill left funded");
    }

    function test_expiredListedBid_surplusReachesBidder() public {
        Order a = _bidA(DL, 2 ether);
        Order b = _wrap(bidder, a);
        vm.warp(DL);
        a.finalizeExpiry();
        assertEq(a.residual(), address(b), "outer is residual");

        vm.prank(attacker);
        vm.expectRevert(Order.Unauthorized.selector);
        a.withdrawSurplus(attacker, 2 ether);

        vm.prank(attacker); // anyone may forward, only to the residual order
        a.forwardSurplus();
        assertEq(address(a).balance, 0, "inner empty");
        assertEq(address(b).balance, 2 ether, "outer holds it");

        vm.prank(bidder);
        b.cancel();
        uint256 b0 = bidder.balance;
        vm.prank(bidder);
        b.withdrawSurplus(bidder, 2 ether);
        assertEq(bidder.balance - b0, 2 ether, "every wei back to bidder");
        assertEq(address(b).balance, 0, "outer empty");
    }

    function test_threeLevels_surplusFlowsThroughLiveMiddle() public {
        Order a = _bidA(DL, 1 ether);
        Order b = _wrap(bidder, a);
        Order c = _wrap(bidder, b);
        vm.warp(DL);
        a.finalizeExpiry();
        a.forwardSurplus();
        assertEq(address(b).balance, 1 ether, "middle (still live) holds it");
        assertEq(uint8(b.state()), uint8(OrderState.Live));

        vm.startPrank(bidder);
        c.cancel();
        c.release(bidder, "");
        b.cancel();
        uint256 b0 = bidder.balance;
        b.withdrawSurplus(bidder, 1 ether);
        vm.stopPrank();
        assertEq(bidder.balance - b0, 1 ether, "bidder recovers");
    }

    // ---- rules 2 and 3: nested sale ----

    function test_expiredListedSale_nftAndSpareEthReachSeller() public {
        nft.mint(seller, 7);
        Order a = _listToken(seller, address(nft), 7, _fixed(1 ether), DL);
        vm.prank(attacker);
        (bool ok,) = address(a).call{value: 1 ether}("");
        assertTrue(ok);
        Order b = _wrap(seller, a);
        vm.warp(DL);

        vm.startPrank(seller);
        b.cancel();
        b.release(seller, "");
        vm.stopPrank();
        assertEq(nft.ownerOf(7), seller, "NFT back (D521)");
        assertEq(a.residual(), address(b));

        a.forwardSurplus();
        uint256 s0 = seller.balance;
        vm.prank(seller);
        b.withdrawSurplus(seller, 1 ether);
        assertEq(seller.balance - s0, 1 ether, "spare ETH back");
        assertEq(address(a).balance + address(b).balance, 0, "both empty");
    }

    // ---- rule 2 boundaries ----

    function test_forwardSurplus_onlyToOrderResidual() public {
        Order a = _bidA(0, 1 ether);
        vm.expectRevert(Order.WrongState.selector); // live: no residual yet
        a.forwardSurplus();

        vm.prank(bidder);
        a.cancel();
        vm.prank(attacker); // an account residual keeps choosing its own recipient
        vm.expectRevert(Order.Unauthorized.selector);
        a.forwardSurplus();

        vm.prank(bidder);
        a.withdrawSurplus(treasury, 1 ether);
        assertEq(treasury.balance, 1 ether);
    }

    // ---- rule 3 boundaries ----

    function test_noNftDeliveryToAnOrder() public {
        Order other = _bidA(0, 0);
        Order s = _listSale(seller, 9, 1 ether);

        vm.prank(seller); // owner Claim to an order
        vm.expectRevert(ExchangeAction.OrderRecipient.selector);
        s.execute(abi.encode(ExchangeAction.SaleMode.Claim, address(other), uint256(0), uint64(0)));

        vm.prank(buyer); // purchase delivered to an order
        vm.expectRevert(ExchangeAction.OrderRecipient.selector);
        s.execute{value: 1 ether}(abi.encode(ExchangeAction.SaleMode.Buy, address(other), uint256(1 ether), uint64(0)));

        vm.startPrank(seller); // release by the residual to an order
        s.cancel();
        vm.expectRevert(ExchangeAction.OrderRecipient.selector);
        s.release(address(other), "");
        s.release(seller, "");
        vm.stopPrank();
        assertEq(nft.ownerOf(9), seller);
    }
}
