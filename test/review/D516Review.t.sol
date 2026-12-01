// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {ERC2981} from "@openzeppelin/contracts/token/common/ERC2981.sol";
import {IActionsMetadata} from "../../src/Actions.sol";
import {Market} from "../../src/Market.sol";
import {Actions} from "../../src/Actions.sol";
import {Order, OrderSpec, OrderState} from "../../src/Order.sol";
import {ExchangeAction} from "../../actions/ExchangeAction.sol";
import {FeeConfig} from "../../actions/FeeConfig.sol";

/// Independent royalty NFT (not the repo's test mock), per holistic-verification.
contract RNFT is ERC721, ERC2981 {
    constructor() ERC721("R", "R") {}

    function mint(address to, uint256 id) external {
        _mint(to, id);
    }

    function setRoyalty(address to, uint96 bps) external {
        _setDefaultRoyalty(to, bps);
    }

    function supportsInterface(bytes4 id) public view override(ERC721, ERC2981) returns (bool) {
        return super.supportsInterface(id);
    }
}

/// D516 independent adversarial + economic review of af33093..fb59e72.
contract D516Review is Test {
    Market market;
    Actions actions;
    ExchangeAction exchange;
    FeeConfig fees;
    RNFT nft;

    address feeAdmin = address(0xFEE0);
    address treasury = address(0xFEE1);
    address artist = address(0xA27);
    address seller = address(0x5E11E7);
    address alice = address(0xA11CE);
    address bob = address(0xB0B);
    address operator = address(0x09E7A704);

    uint64 constant T0 = 1_000_000;

    function setUp() public {
        vm.warp(T0);
        market = new Market(IActionsMetadata(address(0)));
        actions = market.actions();
        fees = new FeeConfig(feeAdmin, treasury); // default feeBps = 100 (1%)
        exchange = new ExchangeAction(market, fees);
        nft = new RNFT();
        nft.setRoyalty(artist, 500); // 5%
        vm.deal(alice, 100 ether);
        vm.deal(bob, 100 ether);
    }

    function _id(Order o) internal pure returns (uint256) {
        return uint256(uint160(address(o)));
    }

    function _fixed(uint256 p) internal view returns (ExchangeAction.Schedule memory) {
        return ExchangeAction.Schedule(p, p, uint64(block.timestamp), uint64(block.timestamp));
    }

    function _saleCfg(address token, uint256 id, uint256 price, uint16 maxRoyaltyBps)
        internal
        view
        returns (bytes memory)
    {
        return abi.encode(
            ExchangeAction.SaleConfig(ExchangeAction.Side.Sale, ERC721(token), id, _fixed(price), 100, maxRoyaltyBps)
        );
    }

    function _list(address who, uint256 id, uint256 price, uint64 deadline) internal returns (Order o) {
        nft.mint(who, id);
        vm.prank(who);
        nft.approve(address(exchange), id);
        vm.prank(who);
        o = market.create(OrderSpec(address(exchange), deadline, _saleCfg(address(nft), id, price, 10_000)), address(0));
    }

    function _in(ExchangeAction.SaleMode m, address r, uint256 maxPrice) internal pure returns (bytes memory) {
        return abi.encode(m, r, maxPrice, uint64(0));
    }

    // =====================================================================
    // FINDING: a third-party BUYER of a nested listing is permanently
    // stranded if the underlying order expires before they claim.
    // Owner requirement: "a buyer must never be stranded (paid but unable
    // to get the NFT)."
    // =====================================================================
    /// Regression for the review's Medium: a nested sale bought without claiming could strand the
    /// buyer once the inner order expired. A nested sale now refuses Buy (ClaimRequired).
    function test_FIXED_nestedListing_buyWithoutClaimRefused() public {
        Order u = _list(seller, 1, 1 ether, uint64(T0 + 1 days));
        uint256 innerTok = _id(u);
        vm.prank(seller);
        actions.approve(address(exchange), innerTok);
        vm.prank(seller);
        Order l = market.create(
            OrderSpec(address(exchange), uint64(T0 + 30 days), _saleCfg(address(actions), innerTok, 1 ether, 10_000)),
            address(0)
        );
        vm.prank(alice);
        vm.expectRevert(ExchangeAction.ClaimRequired.selector);
        l.execute{value: 1 ether}(_in(ExchangeAction.SaleMode.Buy, alice, 1 ether));

        // Buy and claim makes Alice the inner owner, so inner expiry releases to her.
        vm.prank(alice);
        l.execute{value: 1 ether}(_in(ExchangeAction.SaleMode.BuyAndClaim, alice, 1 ether));
        vm.warp(T0 + 1 days);
        u.finalizeExpiry();
        assertEq(u.residual(), alice);
        vm.prank(alice);
        u.release(alice, "");
        assertEq(nft.ownerOf(1), alice);
    }

    // Control: BuyAndClaim on the same nested listing is safe (Alice gets the
    // inner Actions token directly, before any expiry can bite).
    function test_nestedListing_buyAndClaim_isSafe() public {
        Order u = _list(seller, 2, 1 ether, uint64(T0 + 1 days));
        uint256 innerTok = _id(u);
        vm.prank(seller);
        actions.approve(address(exchange), innerTok);
        vm.prank(seller);
        Order l = market.create(
            OrderSpec(address(exchange), uint64(T0 + 30 days), _saleCfg(address(actions), innerTok, 1 ether, 10_000)),
            address(0)
        );
        vm.prank(alice);
        l.execute{value: 1 ether}(_in(ExchangeAction.SaleMode.BuyAndClaim, alice, 1 ether));
        assertEq(actions.ownerOf(innerTok), alice, "Alice directly holds the inner Actions token");
        assertEq(uint256(l.state()), uint256(OrderState.Completed));
    }

    // =====================================================================
    // Economic: independent conservation over list -> buy -> resell ->
    // buy-and-claim at launch scale (1 ETH, 5% royalty, 1% fee).
    // =====================================================================
    function test_economic_fullCycle_conservation() public {
        Order o = _list(seller, 3, 1 ether, 0);
        uint256 s0 = seller.balance;
        uint256 art0 = artist.balance;
        uint256 t0 = treasury.balance;

        // Alice buys the Actions token (no claim).
        uint256 a0 = alice.balance;
        vm.prank(alice);
        o.execute{value: 1 ether}(_in(ExchangeAction.SaleMode.Buy, alice, 1 ether));
        assertEq(artist.balance - art0, 0.05 ether, "royalty 5% of 1");
        assertEq(treasury.balance - t0, 0.01 ether, "fee 1% of 1");
        assertEq(seller.balance - s0, 0.94 ether, "proceeds to seller");
        assertEq(a0 - alice.balance, 1 ether);
        assertEq(address(o).balance, 0, "order holds no ETH after push settlement");

        // Alice reprices to 2 ETH; Bob buys and claims.
        vm.prank(alice);
        exchange.setAsk(o, _fixed(2 ether), 0, 10_000);
        uint256 b0 = bob.balance;
        uint256 a1 = alice.balance;
        vm.prank(bob);
        o.execute{value: 2 ether}(_in(ExchangeAction.SaleMode.BuyAndClaim, bob, 2 ether));
        assertEq(artist.balance - art0, 0.05 ether + 0.1 ether, "royalty 5% of 2 added");
        assertEq(treasury.balance - t0, 0.01 ether + 0.02 ether, "fee 1% of 2 added");
        assertEq(alice.balance - a1, 1.88 ether, "resale proceeds to Alice");
        assertEq(b0 - bob.balance, 2 ether);
        assertEq(nft.ownerOf(3), bob, "Bob holds the NFT");
        assertEq(uint256(o.state()), uint256(OrderState.Completed));
        assertEq(address(o).balance, 0, "order ends empty");

        // Absolute conservation: the two buyers paid 3 ETH in total, and it
        // landed exactly as royalty (0.15) + fee (0.03) + seller proceeds
        // (0.94) + Alice resale proceeds (1.88) = 3 ETH.
        uint256 distributed =
            (artist.balance - art0) + (treasury.balance - t0) + (seller.balance - s0) + (alice.balance - a1);
        assertEq(distributed, 3 ether, "all buyer ETH conserved to the four parties");
    }

    // =====================================================================
    // Price binding: a current owner's price is the only price. An operator
    // (ERC721 approval) cannot set a price, and a plain-transfer recipient
    // inherits none.
    // =====================================================================
    function test_priceBinding_operatorCannotSet_recipientInheritsNone() public {
        Order o = _list(seller, 4, 1 ether, 0);

        // Seller approves an operator for the Actions token; the operator is
        // not the owner, so cannot set an ask.
        vm.prank(seller);
        actions.setApprovalForAll(operator, true);
        vm.prank(operator);
        vm.expectRevert(); // NotOwner
        exchange.setAsk(o, _fixed(0.1 ether), 0, 10_000);

        // Seller gifts the token to Bob by plain transfer. Bob has no price.
        vm.prank(seller);
        actions.transferFrom(seller, bob, _id(o));
        (,,, bool active,) = exchange.askOf(o);
        assertFalse(active, "recipient of a gift inherits no asking price");
        vm.prank(alice);
        vm.expectRevert(ExchangeAction.NotForSale.selector);
        o.execute{value: 1 ether}(_in(ExchangeAction.SaleMode.Buy, alice, 1 ether));
    }

    // =====================================================================
    // Core authority: transferOwnership / move are reachable only by the
    // bound action while Executing.
    // =====================================================================
    function test_authority_transferOwnership_move() public {
        Order o = _list(seller, 5, 1 ether, 0);
        vm.prank(alice);
        vm.expectRevert(Order.Unauthorized.selector);
        o.transferOwnership(alice);
        vm.prank(address(exchange)); // the action, but phase is Idle
        vm.expectRevert(Order.Unauthorized.selector);
        o.transferOwnership(alice);
        vm.prank(alice);
        vm.expectRevert(Actions.NotOrder.selector);
        actions.move(_id(o), alice);
        vm.prank(address(o)); // the order, but phase is Idle (not Executing)
        vm.expectRevert(Actions.NotOrder.selector);
        actions.move(_id(o), alice);
    }

    // INFO: the 100k gas cap on Actions.royaltyInfo is generous enough that
    // even a 2-level nested listing (an order selling another order's Actions
    // token) resolves the underlying NFT royalty correctly for an external
    // ERC-2981 reader. Deeper nests would eventually exhaust the forwarded
    // budget and fail open to zero (fail-open is the intended degradation).
    function test_INFO_nestedExternalRoyalty_resolvesAtTwoLevels() public {
        Order u = _list(seller, 7, 1 ether, 0);
        uint256 innerTok = _id(u);
        vm.prank(seller);
        actions.approve(address(exchange), innerTok);
        vm.prank(seller);
        Order l = market.create(
            OrderSpec(address(exchange), 0, _saleCfg(address(actions), innerTok, 1 ether, 10_000)), address(0)
        );

        // Simple (non-nested) listing: external royalty resolves correctly.
        (address r1, uint256 a1) = actions.royaltyInfo(innerTok, 1 ether);
        assertEq(r1, artist);
        assertEq(a1, 0.05 ether, "simple listing: external 2981 pays artist 5%");

        // 2-level nested listing read externally via the 100k-capped path:
        // still resolves to the underlying NFT's artist.
        (address r2, uint256 a2) = actions.royaltyInfo(_id(l), 1 ether);
        assertEq(r2, artist, "nested listing: external 2981 still resolves the artist");
        assertEq(a2, 0.05 ether);

        // The internal nested sale path pays the artist too (uncapped).
        uint256 art0 = artist.balance;
        vm.prank(alice);
        l.execute{value: 1 ether}(_in(ExchangeAction.SaleMode.BuyAndClaim, alice, 1 ether));
        assertEq(artist.balance - art0, 0.05 ether, "internal nested sale pays the NFT royalty");
    }

    // Balance bookkeeping: moving a token still lazily owned by the issuer
    // (never transferred) updates balances correctly.
    function test_move_fromLazyIssuer_balancesConsistent() public {
        Order o = _list(seller, 6, 1 ether, 0);
        assertEq(actions.balanceOf(seller), 1, "lazy issuer balance");
        vm.prank(alice);
        o.execute{value: 1 ether}(_in(ExchangeAction.SaleMode.Buy, alice, 1 ether));
        assertEq(actions.ownerOf(_id(o)), alice);
        assertEq(actions.balanceOf(seller), 0, "seller balance decremented");
        assertEq(actions.balanceOf(alice), 1, "buyer balance incremented");
    }
}
