// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Base} from "../utils/Base.sol";
import {ActionBase} from "../../actions/ActionBase.sol";
import {Order, OrderState} from "../../src/Order.sol";
import {Market} from "../../src/Market.sol";
import {Actions} from "../../src/Actions.sol";
import {ExchangeAction} from "../../actions/ExchangeAction.sol";
import {ReservedAction} from "../../actions/ReservedAction.sol";
import {IReservedActionTarget} from "../../reservations/IReservedActionTarget.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";

/// A real, caller-selected action that escrows a named Actions token from its issuer at
/// activation: the one legal way an order comes to hold another order's Actions token, which makes
/// that inner order's owner (and so its credit beneficiary and residual) this order.
contract EscrowAction is ActionBase {
    constructor(Market market_) ActionBase(market_) {}

    function onActivate(address order, bytes calldata config) external returns (bytes memory) {
        Order o = _activating(order);
        uint256 id = abi.decode(config, (uint256));
        if (id != 0) _escrow(o, IERC721(address(o.actions())), id);
        return "";
    }

    function onExecute(address actor, uint256 value, bytes calldata config, bytes calldata terms, bytes calldata)
        external
        returns (bool, bytes memory)
    {
        _executing(actor, value, config, terms);
        return (true, "");
    }

    function onRelease(address actor, address recipient, bytes calldata config, bytes calldata terms, bytes calldata)
        external
        returns (bytes memory)
    {
        _releasing(actor, recipient, config, terms);
        return "";
    }
}

/// D522 economic pass through the deployed Market, Order and action paths.
contract D522EconomicFlowsTest is Base {
    uint64 constant END = T0 + 100;
    EscrowAction escrowAct;

    function setUp() public override {
        super.setUp();
        vm.fee(1 gwei);
        vm.txGasPrice(2 gwei);
        assertEq(block.basefee, 1 gwei);
        assertEq(tx.gasprice, 2 gwei);
        escrowAct = new EscrowAction(market);
    }

    function _ownedBid(address who, address owner_, uint64 end, uint256 funding) private returns (Order o) {
        vm.prank(who);
        o = market.create{value: funding}(
            _spec(address(exchange), end, _bidConfig(address(nft), true, 0, _fixed(1 ether), 1, 0)), owner_
        );
    }

    /// An outer order owned by `issuer_` that escrows `innerId` at activation, so the inner order's
    /// owner becomes this outer order. The issuer must hold `innerId`.
    function _escrowOrder(address issuer_, uint256 innerId) private returns (Order o) {
        vm.prank(issuer_);
        actions.approve(address(escrowAct), innerId);
        vm.prank(issuer_);
        o = market.create(_spec(address(escrowAct), 0, abi.encode(innerId)), issuer_);
    }

    /// D523 refuses creating an order owned by another order. The one legal way an order holds
    /// another order's Actions token is an ExchangeAction sale of that token, and such a sale
    /// cannot be bought once the inner order has ended, which is the precondition for forwarding
    /// its surplus. So a buyer cannot take a surplus forwarded into a live sale: it is unreachable.
    function test_forwardIntoLiveSaleThenBuyerTakesSurplus_isUnreachable() public {
        Order owned = _listSale(seller, 3, 1 ether);
        vm.expectRevert(Actions.InvalidTransfer.selector);
        _ownedBid(issuer, address(owned), END, 2 ether);

        Order inner = _ownedBid(issuer, issuer, END, 2 ether);
        vm.prank(issuer);
        actions.approve(address(exchange), _id(inner));
        Order sale = _create(
            issuer,
            _spec(address(exchange), 0, _saleConfig(address(actions), _id(inner), _fixed(1 ether), 10_000)),
            0
        );
        assertEq(actions.ownerOf(_id(inner)), address(sale)); // escrowed at the sale's activation
        vm.warp(END);
        inner.finalizeExpiry();
        assertEq(inner.residual(), address(sale));
        vm.prank(attacker);
        inner.forwardSurplus();
        assertEq(address(inner).balance, 0);
        assertEq(address(sale).balance, 2 ether);

        // The sale of an ended order's Actions token cannot be bought, so no buyer takes the 2 ETH.
        vm.prank(buyer);
        vm.expectRevert(ExchangeAction.ActionNotLive.selector);
        sale.execute{value: 1 ether}(
            abi.encode(ExchangeAction.SaleMode.BuyAndClaim, buyer, uint256(1 ether), uint64(0))
        );
        assertEq(address(sale).balance, 2 ether);
    }

    function test_forwardExcludesCredit_butCreditCanBeReleasedToOrder() public {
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
        // Inner is created owned by its issuer, then the outer order escrows inner's Actions token
        // at its own activation, so inner's owner (its credit beneficiary) becomes outer.
        vm.prank(issuer);
        Order inner = market.create{value: 0.5 ether}(_spec(address(reserved), 0, abi.encode(c)), issuer);
        Order outer = _escrowOrder(issuer, _id(inner));
        assertEq(inner.owner(), address(outer));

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
        vm.prank(issuer);
        outer.cancel();
        uint256 issuerBefore = issuer.balance;
        vm.prank(issuer);
        outer.withdrawSurplus(issuer, 1.1 ether);
        assertEq(issuer.balance - issuerBefore, 1.1 ether);
        assertEq(address(outer).balance, 0);
    }

    function test_creditReleasedAfterOuterSale_flowsToBuyerResidual() public {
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
        // Inner owned by its issuer; outer escrows inner at activation, so inner's credit
        // beneficiary is outer.
        vm.prank(issuer);
        Order inner = market.create{value: 0.5 ether}(_spec(address(reserved), 0, abi.encode(c)), issuer);
        Order outer = _escrowOrder(issuer, _id(inner));
        vm.prank(holder);
        inner.execute{value: 1 ether}(abi.encode(uint8(3)));
        assertEq(inner.creditOf(address(outer)), 0.6 ether);
        assertEq(inner.freeBalance(), 0.5 ether);
        inner.forwardSurplus();
        assertEq(address(outer).balance, 0.5 ether);

        // Outer (the credit beneficiary) is sold: its Actions token is listed, buyer buys it, then
        // buyer cancels outer, so outer's residual becomes buyer.
        vm.prank(issuer);
        actions.approve(address(exchange), _id(outer));
        Order top = _create(
            issuer,
            _spec(address(exchange), 0, _saleConfig(address(actions), _id(outer), _fixed(1 ether), 10_000)),
            0
        );
        uint256 issuerBefore = issuer.balance;
        uint256 feeBefore = treasury.balance;
        uint256 buyerBefore = buyer.balance;
        vm.prank(buyer);
        top.execute{value: 1 ether}(
            abi.encode(ExchangeAction.SaleMode.BuyAndClaim, buyer, uint256(1 ether), uint64(0))
        );
        assertEq(actions.ownerOf(_id(outer)), buyer);
        assertEq(issuer.balance - issuerBefore, 0.99 ether);
        assertEq(treasury.balance - feeBefore, 0.01 ether);
        vm.prank(buyer);
        outer.cancel();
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
