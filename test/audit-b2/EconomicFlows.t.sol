// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Base} from "../utils/Base.sol";
import {Order, OrderState} from "../../src/Order.sol";
import {Actions} from "../../src/Actions.sol";
import {ExchangeAction} from "../../actions/ExchangeAction.sol";
import {ReservedAction} from "../../actions/ReservedAction.sol";
import {IReservedActionTarget} from "../../reservations/IReservedActionTarget.sol";

/// D522 economic pass through the deployed Market, Order and action paths.
contract D522EconomicFlowsTest is Base {
    uint64 constant END = T0 + 100;

    function setUp() public override {
        super.setUp();
        vm.fee(1 gwei);
        vm.txGasPrice(2 gwei);
        assertEq(block.basefee, 1 gwei);
        assertEq(tx.gasprice, 2 gwei);
    }

    function _ownedBid(address who, address owner_, uint64 end, uint256 funding) private returns (Order o) {
        vm.prank(who);
        o = market.create{value: funding}(
            _spec(address(exchange), end, _bidConfig(address(nft), true, 0, _fixed(1 ether), 1, 0)), owner_
        );
    }

    function test_forwardIntoLiveSale_thenBuyerTakesTwoEthSurplus() public {
        Order outer = _listSale(seller, 3, 1 ether);
        Order inner = _ownedBid(issuer, address(outer), END, 2 ether);
        assertEq(address(inner).balance, 2 ether);
        vm.warp(END);
        inner.finalizeExpiry();
        assertEq(inner.residual(), address(outer));
        vm.prank(attacker);
        inner.forwardSurplus();
        assertEq(address(inner).balance, 0);
        assertEq(address(outer).balance, 2 ether);

        uint256 sellerBefore = seller.balance;
        uint256 feeBefore = treasury.balance;
        uint256 buyerBefore = buyer.balance;
        vm.prank(buyer);
        outer.execute{value: 1 ether}(
            abi.encode(ExchangeAction.SaleMode.BuyAndClaim, buyer, uint256(1 ether), uint64(0))
        );
        assertEq(nft.ownerOf(3), buyer);
        assertEq(actions.ownerOf(_id(outer)), buyer);
        assertEq(outer.residual(), buyer);
        assertEq(seller.balance - sellerBefore, 0.99 ether);
        assertEq(treasury.balance - feeBefore, 0.01 ether);
        assertEq(address(outer).balance, 2 ether);
        vm.prank(buyer);
        outer.withdrawSurplus(buyer, 2 ether);
        assertEq(buyer.balance - buyerBefore, 1 ether); // prank does not debit transaction gas
        assertEq(address(inner).balance + address(outer).balance, 0);
    }

    function test_forwardExcludesCredit_butCreditCanBeReleasedToOrder() public {
        Order outer = _listSale(seller, 4, 1 ether);
        vm.prank(artist);
        art.mint(issuer, 77);
        vm.prank(issuer);
        art.approve(address(reserved), 77);
        ReservedAction.Config memory c = ReservedAction.Config({
            target: IReservedActionTarget(address(art)),
            operation: art.operation(77, 0, 1 << 3),
            price: 1 ether,
            targetValue: 0.4 ether,
            ownerOnly: false
        });
        vm.prank(issuer);
        Order inner = market.create{value: 0.5 ether}(_spec(address(reserved), 0, abi.encode(c)), address(outer));
        vm.prank(buyer);
        inner.execute{value: 1 ether}(abi.encode(uint8(3)));
        assertEq(art.colorOf(77), 3);
        assertEq(address(art).balance, 0.4 ether);
        assertEq(address(inner).balance, 1.1 ether);
        assertEq(inner.creditOf(address(outer)), 0.6 ether);
        assertEq(inner.totalCredits(), 0.6 ether);
        assertEq(inner.freeBalance(), 0.5 ether);

        inner.forwardSurplus();
        assertEq(address(inner).balance, 0.6 ether);
        assertEq(inner.totalCredits(), 0.6 ether);
        assertEq(address(outer).balance, 0.5 ether);
        inner.releaseCredit(address(outer));
        assertEq(address(inner).balance, 0);
        assertEq(inner.totalCredits(), 0);
        assertEq(address(outer).balance, 1.1 ether);
        uint256 artistBefore = artist.balance;
        art.withdraw();
        assertEq(artist.balance - artistBefore, 0.4 ether);
        vm.prank(seller);
        outer.cancel();
        uint256 sellerBefore = seller.balance;
        vm.prank(seller);
        outer.withdrawSurplus(seller, 1.1 ether);
        assertEq(seller.balance - sellerBefore, 1.1 ether);
        vm.prank(seller);
        outer.release(seller, "");
        assertEq(nft.ownerOf(4), seller);
        assertEq(address(outer).balance, 0);
    }

    function test_creditReleasedAfterOuterSale_flowsToBuyerResidual() public {
        Order outer = _listSale(seller, 6, 1 ether);
        vm.prank(artist);
        art.mint(issuer, 78);
        vm.prank(issuer);
        art.approve(address(reserved), 78);
        ReservedAction.Config memory c = ReservedAction.Config({
            target: IReservedActionTarget(address(art)),
            operation: art.operation(78, 0, 1 << 3),
            price: 1 ether,
            targetValue: 0.4 ether,
            ownerOnly: false
        });
        vm.prank(issuer);
        Order inner = market.create{value: 0.5 ether}(_spec(address(reserved), 0, abi.encode(c)), address(outer));
        vm.prank(holder);
        inner.execute{value: 1 ether}(abi.encode(uint8(3)));
        assertEq(inner.creditOf(address(outer)), 0.6 ether);
        assertEq(inner.freeBalance(), 0.5 ether);
        inner.forwardSurplus();
        assertEq(address(outer).balance, 0.5 ether);
        uint256 sellerBefore = seller.balance;
        uint256 feeBefore = treasury.balance;
        uint256 buyerBefore = buyer.balance;
        vm.prank(buyer);
        outer.execute{value: 1 ether}(
            abi.encode(ExchangeAction.SaleMode.BuyAndClaim, buyer, uint256(1 ether), uint64(0))
        );
        assertEq(nft.ownerOf(6), buyer);
        assertEq(seller.balance - sellerBefore, 0.99 ether);
        assertEq(treasury.balance - feeBefore, 0.01 ether);
        assertEq(outer.residual(), buyer);
        inner.releaseCredit(address(outer));
        assertEq(address(outer).balance, 1.1 ether);
        assertEq(inner.totalCredits(), 0);
        vm.prank(buyer);
        outer.withdrawSurplus(buyer, 1.1 ether);
        assertEq(buyer.balance - buyerBefore, 0.1 ether);
        assertEq(address(inner).balance + address(outer).balance, 0);
        assertEq(address(art).balance, 0.4 ether); // artist may withdraw independently
    }

    function test_nestedBidCannotFill_thenUnwrapAndReturnOneEth() public {
        Order inner = _ownedBid(bidder, bidder, 0, 2 ether);
        vm.prank(bidder);
        actions.approve(address(exchange), _id(inner));
        Order outer = _create(
            bidder, _spec(address(exchange), 0, _saleConfig(address(actions), _id(inner), _fixed(5 ether), 10_000)), 0
        );
        nft.mint(seller, 1);
        vm.startPrank(seller);
        nft.approve(address(exchange), 1);
        vm.expectRevert(ExchangeAction.OrderRecipient.selector);
        inner.execute(abi.encode(uint256(1), uint256(0), seller));
        vm.stopPrank();
        assertEq(nft.ownerOf(1), seller);
        assertEq(address(inner).balance, 2 ether);

        vm.startPrank(bidder);
        outer.cancel();
        outer.release(bidder, "");
        vm.stopPrank();
        assertEq(actions.ownerOf(_id(inner)), bidder);
        uint256 sellerBefore = seller.balance;
        uint256 feeBefore = treasury.balance;
        vm.prank(seller);
        inner.execute(abi.encode(uint256(1), uint256(0), seller));
        assertEq(nft.ownerOf(1), bidder);
        assertEq(seller.balance - sellerBefore, 0.99 ether);
        assertEq(treasury.balance - feeBefore, 0.01 ether);
        assertEq(address(inner).balance, 1 ether);
        uint256 bidderBefore = bidder.balance;
        vm.prank(bidder);
        inner.withdrawSurplus(bidder, 1 ether);
        assertEq(bidder.balance - bidderBefore, 1 ether);
        assertEq(address(inner).balance + address(outer).balance, 0);
    }

    function test_expiredNestedSale_nftAndOneEthReachSeller() public {
        nft.mint(seller, 2);
        Order inner = _listToken(seller, address(nft), 2, _fixed(1 ether), END);
        vm.prank(attacker);
        (bool funded,) = address(inner).call{value: 1 ether}("");
        assertTrue(funded);
        vm.prank(seller);
        actions.approve(address(exchange), _id(inner));
        Order outer = _create(
            seller, _spec(address(exchange), 0, _saleConfig(address(actions), _id(inner), _fixed(5 ether), 10_000)), 0
        );
        vm.warp(END);
        vm.startPrank(seller);
        outer.cancel();
        outer.release(seller, "");
        vm.stopPrank();
        assertEq(uint8(inner.state()), uint8(OrderState.Expired));
        assertEq(inner.residual(), address(outer));
        assertEq(nft.ownerOf(2), seller);
        assertEq(address(inner).balance, 1 ether);
        vm.prank(attacker);
        inner.forwardSurplus();
        assertEq(address(outer).balance, 1 ether);
        uint256 sellerBefore = seller.balance;
        vm.prank(seller);
        outer.withdrawSurplus(seller, 1 ether);
        assertEq(seller.balance - sellerBefore, 1 ether);
        assertEq(address(inner).balance + address(outer).balance, 0);
    }

    function test_accountResidualChoosesDestination_forHundredEth() public {
        Order bid = _ownedBid(bidder, bidder, 0, 100 ether);
        vm.prank(bidder);
        bid.cancel();
        vm.prank(attacker);
        vm.expectRevert(Order.Unauthorized.selector);
        bid.forwardSurplus();
        assertEq(address(bid).balance, 100 ether);
        vm.prank(bidder);
        bid.withdrawSurplus(holder, 100 ether);
        assertEq(holder.balance, 1_100 ether);
        assertEq(address(bid).balance, 0);
    }

    function test_selfOwnedHundredEthAskRevertsWithoutLockingNft() public {
        nft.mint(seller, 5);
        vm.prank(seller);
        nft.approve(address(exchange), 5);
        address predicted = vm.computeCreateAddress(address(market), vm.getNonce(address(market)));
        uint256 sellerBefore = seller.balance;
        vm.prank(seller);
        vm.expectRevert(Actions.InvalidTransfer.selector);
        market.create(_spec(address(exchange), END, _saleConfig(address(nft), 5, _fixed(100 ether), 10_000)), predicted);
        assertEq(nft.ownerOf(5), seller);
        assertEq(seller.balance, sellerBefore);
        assertFalse(market.isOrder(predicted));
    }
}
