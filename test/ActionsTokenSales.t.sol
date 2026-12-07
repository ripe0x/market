// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Base} from "./utils/Base.sol";
import {Market} from "../src/Market.sol";
import {Actions} from "../src/Actions.sol";
import {Order, OrderSpec, OrderState} from "../src/Order.sol";
import {ExchangeAction} from "../actions/ExchangeAction.sol";
import {ActionBase} from "../actions/ActionBase.sol";
import {RoyaltyNFT} from "./utils/Mocks.sol";

/// An action anyone may execute once to complete its order.
contract OneShotAction is ActionBase {
    constructor(Market m) ActionBase(m) {}

    function onActivate(address order, bytes calldata) external view returns (bytes memory) {
        _activating(order);
        return "";
    }

    function onExecute(address, uint256, bytes calldata, bytes calldata, bytes calldata)
        external
        pure
        returns (bool, bytes memory)
    {
        return (true, "");
    }

    function onRelease(address, address, bytes calldata, bytes calldata, bytes calldata)
        external
        pure
        returns (bytes memory)
    {
        return "";
    }
}

/// An action whose royalty answer burns all its gas. Activates with nothing, never completes.
contract GasBombRoyaltyAction is ActionBase {
    constructor(Market m) ActionBase(m) {}

    function onActivate(address order, bytes calldata) external view returns (bytes memory) {
        _activating(order);
        return "";
    }

    function onExecute(address, uint256, bytes calldata, bytes calldata, bytes calldata)
        external
        pure
        returns (bool, bytes memory)
    {
        return (false, "");
    }

    function onRelease(address, address, bytes calldata, bytes calldata, bytes calldata)
        external
        pure
        returns (bytes memory)
    {
        return "";
    }

    function royaltyOf(address, uint256) external pure returns (address, uint256) {
        while (true) {}
        return (address(0), 0);
    }
}

/// A seller contract that, when paid, tries to move the order's Actions token away, change the
/// asking price and claim the NFT, all inside the buyer's execution. Records what succeeded and
/// never reverts, so the sale itself goes through.
contract GreedySeller {
    Market immutable market;
    ExchangeAction immutable exchange;
    Actions immutable actions;
    Order public order;
    address public friend;
    bool public moved;
    bool public repriced;
    bool public claimed;

    constructor(Market m, ExchangeAction e, address friend_) {
        market = m;
        exchange = e;
        actions = m.actions();
        friend = friend_;
    }

    function list(RoyaltyNFT nft, uint256 id, bytes calldata config) external {
        nft.approve(address(exchange), id);
        order = market.create(OrderSpec(address(exchange), 0, config), address(0));
    }

    receive() external payable {
        if (address(order) == address(0)) return;
        uint256 id = uint256(uint160(address(order)));
        try actions.transferFrom(address(this), friend, id) {
            moved = true;
        } catch {}
        try exchange.setAsk(order, ExchangeAction.Schedule(1, 1, 0, 0), 0, 10_000) {
            repriced = true;
        } catch {}
        try order.execute(abi.encode(ExchangeAction.SaleMode.Claim, address(this), uint256(0), uint64(0))) {
            claimed = true;
        } catch {}
    }

    function onERC721Received(address, address, uint256, bytes calldata) external pure returns (bytes4) {
        return this.onERC721Received.selector;
    }
}

/// D516: a sale order's Actions token is what is sold; its owner claims the NFT.
contract ActionsTokenSalesTest is Base {
    address alice = makeAddr("alice");
    address bob = makeAddr("bob");
    address carol = makeAddr("carol");

    function setUp() public override {
        super.setUp();
        rnft.setRoyalty(artist, 500); // 5%
        vm.deal(alice, 100 ether);
        vm.deal(bob, 100 ether);
        vm.deal(carol, 100 ether);
    }

    // ---- helpers ----

    function _listR(uint256 id, uint256 price, uint64 deadline) internal returns (Order o) {
        rnft.mint(seller, id);
        o = _listToken(seller, address(rnft), id, _fixed(price), deadline);
    }

    function _in(ExchangeAction.SaleMode mode, address recipient, uint256 maxPrice) internal pure returns (bytes memory) {
        return abi.encode(mode, recipient, maxPrice, uint64(0));
    }

    function _buy(Order o, address who, uint256 price, ExchangeAction.SaleMode mode) internal {
        vm.prank(who);
        o.execute{value: price}(_in(mode, who, price));
    }

    // ---- the round trip, with every party's absolute ETH ----

    function test_listBuyResellClaim_roundTrip() public {
        Order o = _listR(1, 1 ether, 0);
        uint256 s0 = seller.balance;
        uint256 a0 = alice.balance;
        uint256 b0 = bob.balance;

        // Alice buys only the order's Actions token.
        _buy(o, alice, 1 ether, ExchangeAction.SaleMode.Buy);
        assertEq(actions.ownerOf(_id(o)), alice, "alice owns the order's Actions token");
        assertEq(rnft.ownerOf(1), address(o), "the NFT stays in the order");
        assertEq(uint256(o.state()), uint256(OrderState.Live));
        // 1 ETH: 0.05 royalty, 0.01 fee, 0.94 to the seller.
        assertEq(artist.balance, 0.05 ether);
        assertEq(treasury.balance, 0.01 ether);
        assertEq(seller.balance - s0, 0.94 ether);
        assertEq(a0 - alice.balance, 1 ether);
        (,,, bool active,) = exchange.askOf(o);
        assertFalse(active, "the buyer starts with no asking price");

        // Alice asks 2 ETH; Bob buys and claims.
        vm.prank(alice);
        exchange.setAsk(o, _fixed(2 ether), 0, 10_000);
        _buy(o, bob, 2 ether, ExchangeAction.SaleMode.BuyAndClaim);
        assertEq(rnft.ownerOf(1), bob);
        assertEq(uint256(o.state()), uint256(OrderState.Completed));
        // 2 ETH: 0.1 royalty, 0.02 fee, 1.88 to Alice.
        assertEq(artist.balance, 0.15 ether);
        assertEq(treasury.balance, 0.03 ether);
        assertEq(alice.balance, a0 - 1 ether + 1.88 ether);
        assertEq(b0 - bob.balance, 2 ether);
        assertEq(address(o).balance, 0, "nothing left in the order");
        assertEq(actions.ownerOf(_id(o)), bob, "the buyer keeps the executed record");
        assertEq(o.residual(), bob, "and is the residual of an order holding nothing");
    }

    function test_buyAndClaim_matchesAPlainSale() public {
        Order o = _listR(2, 1 ether, 0);
        uint256 s0 = seller.balance;
        _buy(o, alice, 1 ether, ExchangeAction.SaleMode.BuyAndClaim);
        assertEq(rnft.ownerOf(2), alice);
        assertEq(seller.balance - s0, 0.94 ether);
        assertEq(uint256(o.state()), uint256(OrderState.Completed));
    }

    function test_ownerClaims_free_andOnlyOwner() public {
        Order o = _listR(3, 1 ether, 0);
        _buy(o, alice, 1 ether, ExchangeAction.SaleMode.Buy);

        vm.prank(seller);
        vm.expectRevert(ActionBase.NotOwner.selector);
        o.execute(_in(ExchangeAction.SaleMode.Claim, seller, 0));

        vm.prank(alice);
        vm.expectRevert(ExchangeAction.UnexpectedValue.selector);
        o.execute{value: 1}(_in(ExchangeAction.SaleMode.Claim, alice, 0));

        uint256 a0 = alice.balance;
        vm.prank(alice);
        o.execute(_in(ExchangeAction.SaleMode.Claim, carol, 0));
        assertEq(rnft.ownerOf(3), carol);
        assertEq(alice.balance, a0);
        assertEq(uint256(o.state()), uint256(OrderState.Completed));
    }

    function test_ownerCannotBuy_andRefundsExcess() public {
        Order o = _listR(4, 1 ether, 0);
        vm.prank(seller);
        vm.expectRevert(ExchangeAction.OwnerBuys.selector);
        o.execute{value: 1 ether}(_in(ExchangeAction.SaleMode.Buy, seller, 1 ether));

        uint256 a0 = alice.balance;
        vm.prank(alice);
        o.execute{value: 3 ether}(_in(ExchangeAction.SaleMode.Buy, alice, 1 ether));
        assertEq(a0 - alice.balance, 1 ether, "excess returned");
    }

    function test_badRecipients() public {
        Order o = _listR(5, 1 ether, 0);
        vm.startPrank(alice);
        vm.expectRevert(ExchangeAction.ZeroAddress.selector);
        o.execute{value: 1 ether}(_in(ExchangeAction.SaleMode.Buy, address(0), 1 ether));
        vm.expectRevert(ExchangeAction.OrderRecipient.selector);
        o.execute{value: 1 ether}(_in(ExchangeAction.SaleMode.Buy, address(o), 1 ether));
        vm.stopPrank();
    }

    // ---- asking prices ----

    function test_askIsBoundToItsSetter() public {
        Order o = _listR(6, 1 ether, 0);
        vm.prank(seller);
        actions.transferFrom(seller, holder, _id(o));

        // The issuer's config price does not follow the order's Actions token to a new owner.
        vm.prank(alice);
        vm.expectRevert(ExchangeAction.NotForSale.selector);
        o.execute{value: 1 ether}(_in(ExchangeAction.SaleMode.Buy, alice, 1 ether));

        vm.prank(holder);
        exchange.setAsk(o, _fixed(0.5 ether), 0, 10_000);
        uint256 h0 = holder.balance;
        _buy(o, alice, 0.5 ether, ExchangeAction.SaleMode.Buy);
        assertEq(holder.balance - h0, 0.47 ether); // 0.5 - 0.025 royalty - 0.005 fee
    }

    /// An app creating a listing for its user: the config price belongs to the named owner.
    function test_listingCreatedForAnotherOwner_sellsForThatOwner() public {
        rnft.mint(seller, 17);
        vm.prank(seller);
        rnft.approve(address(exchange), 17);
        vm.prank(seller);
        Order o = market.create(
            _spec(address(exchange), 0, _saleConfig(address(rnft), 17, _fixed(1 ether), 10_000)), holder
        );
        (, address s,, bool active,) = exchange.askOf(o);
        assertEq(s, holder);
        assertTrue(active);
        assertEq(o.activationOwner(), address(0), "transient, cleared after activation");

        uint256 h0 = holder.balance;
        uint256 s0 = seller.balance;
        _buy(o, alice, 1 ether, ExchangeAction.SaleMode.Buy);
        assertEq(holder.balance - h0, 0.94 ether);
        assertEq(seller.balance, s0, "the issuer is not paid");

        // The issuer never had a price on this order, even if the order's Actions token reaches it.
        vm.prank(alice);
        actions.transferFrom(alice, seller, _id(o));
        (,,, active,) = exchange.askOf(o);
        assertFalse(active);
    }

    /// Documented behaviour: an asking price applies again if the order's Actions token returns
    /// to the account that set it.
    function test_askRevivesWhenTokenReturnsToSetter() public {
        Order o = _listR(7, 1 ether, 0);
        vm.prank(seller);
        actions.transferFrom(seller, holder, _id(o));
        vm.prank(holder);
        actions.transferFrom(holder, seller, _id(o));
        (,,, bool active,) = exchange.askOf(o);
        assertTrue(active);
    }

    function test_cancelAsk_stopsSales_notClaims() public {
        Order o = _listR(8, 1 ether, 0);
        vm.prank(seller);
        exchange.cancelAsk(o);
        vm.prank(alice);
        vm.expectRevert(ExchangeAction.NotForSale.selector);
        o.execute{value: 1 ether}(_in(ExchangeAction.SaleMode.BuyAndClaim, alice, 1 ether));
        vm.prank(seller);
        o.execute(_in(ExchangeAction.SaleMode.Claim, seller, 0));
        assertEq(rnft.ownerOf(8), seller);
    }

    function test_askExpiry() public {
        Order o = _listR(9, 1 ether, 0);
        vm.prank(seller);
        exchange.setAsk(o, _fixed(1 ether), uint64(T0 + 1 days), 10_000);
        vm.warp(T0 + 1 days);
        vm.prank(alice);
        vm.expectRevert(ExchangeAction.NotForSale.selector);
        o.execute{value: 1 ether}(_in(ExchangeAction.SaleMode.Buy, alice, 1 ether));

        vm.prank(seller);
        vm.expectRevert(ExchangeAction.InvalidConfig.selector);
        exchange.setAsk(o, _fixed(1 ether), uint64(T0 + 1 days), 10_000);
    }

    function test_setAsk_authorization() public {
        Order o = _listR(10, 1 ether, 0);
        vm.prank(attacker);
        vm.expectRevert(ActionBase.NotOwner.selector);
        exchange.setAsk(o, _fixed(1), 0, 10_000);
        vm.prank(attacker);
        vm.expectRevert(ActionBase.NotOwner.selector);
        exchange.cancelAsk(o);

        Order b = _bid(0.1 ether, 1, 0.1 ether);
        vm.prank(bidder);
        vm.expectRevert(ExchangeAction.NotSale.selector);
        exchange.setAsk(b, _fixed(1), 0, 10_000);

        GasBombRoyaltyAction other = new GasBombRoyaltyAction(market);
        Order x = _create(seller, _spec(address(other), 0, ""), 0);
        vm.prank(seller);
        vm.expectRevert(ActionBase.NotAuthorized.selector);
        exchange.setAsk(x, _fixed(1), 0, 10_000);

        vm.prank(seller);
        o.execute(_in(ExchangeAction.SaleMode.Claim, seller, 0));
        vm.prank(seller);
        vm.expectRevert(ExchangeAction.ActionNotLive.selector);
        exchange.setAsk(o, _fixed(1), 0, 10_000);
    }

    function test_feeRateIsTheActivationSnapshot_forResales() public {
        Order o = _listR(11, 1 ether, 0);
        _buy(o, alice, 1 ether, ExchangeAction.SaleMode.Buy);
        vm.prank(feeAdmin);
        fees.setFee(0);
        vm.prank(alice);
        exchange.setAsk(o, _fixed(1 ether), 0, 10_000);
        uint256 t0 = treasury.balance;
        _buy(o, bob, 1 ether, ExchangeAction.SaleMode.BuyAndClaim);
        assertEq(treasury.balance - t0, 0.01 ether);
    }

    /// Each asking price carries its setter's royalty limit; the config's applies to the first.
    function test_royaltyLimitBelongsToEachAskingPrice() public {
        rnft.mint(seller, 18);
        vm.prank(seller);
        rnft.approve(address(exchange), 18);
        Order o = _create(seller, _spec(address(exchange), 0, _saleConfig(address(rnft), 18, _fixed(1 ether), 100)), 0);
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(ExchangeAction.RoyaltyAboveLimit.selector, 0.05 ether, 0.01 ether));
        o.execute{value: 1 ether}(_in(ExchangeAction.SaleMode.Buy, alice, 1 ether));

        // The seller accepts the collection's 5% with a new asking price; the sale goes through.
        vm.prank(seller);
        exchange.setAsk(o, _fixed(1 ether), 0, 500);
        _buy(o, alice, 1 ether, ExchangeAction.SaleMode.Buy);

        // Alice's own limit governs her resale, not the issuer's config.
        vm.prank(alice);
        exchange.setAsk(o, _fixed(1 ether), 0, 499);
        vm.prank(bob);
        vm.expectRevert(abi.encodeWithSelector(ExchangeAction.RoyaltyAboveLimit.selector, 0.05 ether, 0.0499 ether));
        o.execute{value: 1 ether}(_in(ExchangeAction.SaleMode.Buy, bob, 1 ether));

        vm.prank(alice);
        vm.expectRevert(ExchangeAction.InvalidConfig.selector);
        exchange.setAsk(o, _fixed(1 ether), 0, 10_001);
    }

    // ---- deadline never strands a buyer ----

    function test_expiredUnclaimedOrder_releasesToBuyer() public {
        Order o = _listR(12, 1 ether, uint64(T0 + 1 days));
        _buy(o, alice, 1 ether, ExchangeAction.SaleMode.Buy);
        vm.warp(T0 + 1 days);
        o.finalizeExpiry();
        assertEq(o.residual(), alice);
        vm.prank(seller);
        vm.expectRevert(Order.Unauthorized.selector);
        o.release(seller, "");
        vm.prank(alice);
        o.release(alice, "");
        assertEq(rnft.ownerOf(12), alice);
    }

    // ---- hostile seller inside the buyer's execution ----

    function test_greedySeller_cannotInterfere() public {
        GreedySeller g = new GreedySeller(market, exchange, attacker);
        rnft.mint(address(g), 13);
        g.list(rnft, 13, _saleConfig(address(rnft), 13, _fixed(1 ether), 10_000));
        Order o = g.order();
        _buy(o, alice, 1 ether, ExchangeAction.SaleMode.Buy);
        assertFalse(g.moved());
        assertFalse(g.repriced());
        assertFalse(g.claimed());
        assertEq(actions.ownerOf(_id(o)), alice);
        assertEq(rnft.ownerOf(13), address(o));
        assertEq(address(g).balance, 0.94 ether);
    }

    // ---- core authority ----

    function test_onlyBoundActionMovesOwnership_onlyWhileExecuting() public {
        Order o = _listR(14, 1 ether, 0);
        vm.prank(attacker);
        vm.expectRevert(Order.Unauthorized.selector);
        o.transferOwnership(attacker);
        vm.prank(address(exchange));
        vm.expectRevert(Order.Unauthorized.selector);
        o.transferOwnership(attacker);
        vm.prank(attacker);
        vm.expectRevert(Actions.NotOrder.selector);
        actions.move(_id(o), attacker);
        vm.prank(address(o));
        vm.expectRevert(Actions.NotOrder.selector);
        actions.move(_id(o), attacker);
    }

    // ---- ERC-2981 on Actions ----

    function test_royaltyInfo_routesToTheAction() public {
        Order o = _listR(15, 1 ether, 0);
        (address r, uint256 a) = actions.royaltyInfo(_id(o), 2 ether);
        assertEq(r, artist);
        assertEq(a, 0.1 ether);
        assertTrue(actions.supportsInterface(0x2a55205a));

        Order b = _bid(0.1 ether, 1, 0.1 ether);
        (r, a) = actions.royaltyInfo(_id(b), 1 ether);
        assertEq(r, address(0));
        assertEq(a, 0);

        GasBombRoyaltyAction bomb = new GasBombRoyaltyAction(market);
        Order x = _create(seller, _spec(address(bomb), 0, ""), 0);
        (r, a) = actions.royaltyInfo{gas: 1_000_000}(_id(x), 1 ether);
        assertEq(r, address(0));
        assertEq(a, 0);
    }

    /// Selling an order's Actions token through another sale order pays the NFT's royalty, and
    /// while it sits in that order nobody can buy the inner order directly.
    function test_nestedSale_paysNftRoyalty_andBlocksDirectSale() public {
        Order inner = _listR(16, 1 ether, 0);
        vm.prank(seller);
        actions.approve(address(exchange), _id(inner));
        Order outer = _create(
            seller, _spec(address(exchange), 0, _saleConfig(address(actions), _id(inner), _fixed(0.5 ether), 10_000)), 0
        );
        assertEq(actions.ownerOf(_id(inner)), address(outer));

        vm.prank(alice);
        vm.expectRevert(ExchangeAction.NotForSale.selector);
        inner.execute{value: 1 ether}(_in(ExchangeAction.SaleMode.BuyAndClaim, alice, 1 ether));

        uint256 art0 = artist.balance;
        _buy(outer, alice, 0.5 ether, ExchangeAction.SaleMode.BuyAndClaim);
        assertEq(artist.balance - art0, 0.025 ether, "5% of 0.5 to the NFT's artist");
        assertEq(actions.ownerOf(_id(inner)), alice);
        vm.prank(alice);
        inner.execute(_in(ExchangeAction.SaleMode.Claim, alice, 0));
        assertEq(rnft.ownerOf(16), alice);
    }

    /// An order executed while a sale holds its Actions token leaves a record: nobody can buy it
    /// as a live order, and the sale's ending owner gets it back.
    function test_executedInnerOrder_cannotBeSold_returnsOnRelease() public {
        OneShotAction once = new OneShotAction(market);
        Order inner = _create(seller, _spec(address(once), 0, ""), 0);
        vm.prank(seller);
        actions.approve(address(exchange), _id(inner));
        Order outer = _create(
            seller, _spec(address(exchange), 0, _saleConfig(address(actions), _id(inner), _fixed(0.5 ether), 10_000)), 0
        );
        vm.prank(attacker);
        inner.execute("");
        assertEq(uint256(inner.state()), uint256(OrderState.Completed));
        assertEq(actions.ownerOf(_id(inner)), address(outer), "the record stays in the sale");

        uint256 a0 = alice.balance;
        vm.prank(alice);
        vm.expectRevert(ExchangeAction.ActionNotLive.selector);
        outer.execute{value: 0.5 ether}(_in(ExchangeAction.SaleMode.BuyAndClaim, alice, 0.5 ether));
        assertEq(alice.balance, a0);

        vm.startPrank(seller);
        outer.cancel();
        outer.release(seller, "");
        vm.stopPrank();
        assertEq(actions.ownerOf(_id(inner)), seller);
    }
}
