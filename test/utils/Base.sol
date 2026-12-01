// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {IActionsMetadata} from "../../src/Actions.sol";
import {Test} from "forge-std/Test.sol";
import {Market} from "../../src/Market.sol";
import {Actions} from "../../src/Actions.sol";
import {Order, OrderSpec, OrderState} from "../../src/Order.sol";
import {FeeConfig} from "../../actions/FeeConfig.sol";
import {ExchangeAction} from "../../actions/ExchangeAction.sol";
import {CoveredNFTPurchase} from "../../actions/CoveredNFTPurchase.sol";
import {ReservedAction} from "../../actions/ReservedAction.sol";
import {AcquireAndExecute} from "../../periphery/AcquireAndExecute.sol";
import {Artwork} from "../../examples/Artwork.sol";
import {TestNFT, RoyaltyNFT} from "./Mocks.sol";

/// Deploys the full system and offers builders. Tests never mock Market, Order, Actions or the
/// action implementations; hostile parties are real contracts defined in each test file.
abstract contract Base is Test {
    Market market;
    Actions actions;
    FeeConfig fees;
    ExchangeAction exchange;
    CoveredNFTPurchase covered;
    ReservedAction reserved;
    AcquireAndExecute acquire;
    Artwork art;
    TestNFT nft;
    RoyaltyNFT rnft;

    address seller = makeAddr("seller");
    address buyer = makeAddr("buyer");
    address bidder = makeAddr("bidder");
    address issuer = makeAddr("issuer");
    address holder = makeAddr("holder");
    address attacker = makeAddr("attacker");
    address creator = makeAddr("creator");
    address treasury = makeAddr("treasury");
    address feeAdmin = makeAddr("feeAdmin");
    address artist = makeAddr("artist");

    uint64 constant T0 = 1_000_000;

    function setUp() public virtual {
        vm.warp(T0);
        market = new Market(IActionsMetadata(address(0)));
        actions = market.actions();
        fees = new FeeConfig(feeAdmin, treasury);
        exchange = new ExchangeAction(market, fees);
        covered = new CoveredNFTPurchase(market);
        reserved = new ReservedAction(market);
        acquire = new AcquireAndExecute(market, exchange, covered);
        art = new Artwork(artist);
        nft = new TestNFT();
        rnft = new RoyaltyNFT();
        address[6] memory funded = [seller, buyer, bidder, issuer, holder, attacker];
        for (uint256 i; i < funded.length; ++i) vm.deal(funded[i], 1_000 ether);
    }

    // ---- specs ----

    function _spec(address action, uint64 deadline, bytes memory config) internal pure returns (OrderSpec memory) {
        return OrderSpec(action, deadline, config);
    }

    function _fixed(uint256 price) internal view returns (ExchangeAction.Schedule memory) {
        return ExchangeAction.Schedule(price, price, uint64(block.timestamp), uint64(block.timestamp));
    }

    function _saleConfig(address token, uint256 id, ExchangeAction.Schedule memory s, uint16 maxRoyaltyBps)
        internal
        pure
        returns (bytes memory)
    {
        return abi.encode(ExchangeAction.SaleConfig(ExchangeAction.Side.Sale, TestNFT(token), id, s, 100, maxRoyaltyBps));
    }

    function _bidConfig(
        address token,
        bool anyToken,
        uint256 id,
        ExchangeAction.Schedule memory s,
        uint64 maxExecutions,
        uint64 minActionTimeLeft
    ) internal pure returns (bytes memory) {
        return abi.encode(
            ExchangeAction.BidConfig(
                ExchangeAction.Side.Bid, TestNFT(token), anyToken, id, s, 100, maxExecutions, minActionTimeLeft
            )
        );
    }

    function _coveredConfig(address token, uint256 id, uint256 price, uint16 maxRoyaltyBps)
        internal
        pure
        returns (bytes memory)
    {
        return abi.encode(CoveredNFTPurchase.Config(TestNFT(token), id, price, maxRoyaltyBps));
    }

    // ---- creation ----

    /// Creates a live order issued by `who` and owned by `who`.
    function _create(address who, OrderSpec memory spec, uint256 value) internal returns (Order o) {
        vm.prank(who);
        o = market.create{value: value}(spec, address(0));
    }

    /// Mints `id` of `nft` to `owner` and lists it in a live fixed-price sale owned by `owner`.
    function _listSale(address owner, uint256 id, uint256 price) internal returns (Order o) {
        nft.mint(owner, id);
        o = _listToken(owner, address(nft), id, _fixed(price), 0);
    }

    /// Lists an existing token `owner` holds; the sale pulls it in with a single-token approval.
    function _listToken(address owner, address token, uint256 id, ExchangeAction.Schedule memory s, uint64 deadline)
        internal
        returns (Order o)
    {
        vm.prank(owner);
        TestNFT(token).approve(address(exchange), id);
        o = _create(owner, _spec(address(exchange), deadline, _saleConfig(token, id, s, 10_000)), 0);
    }

    /// A live bid by `bidder`, funded with `funding`, for `maxExecutions` tokens of `nft` (any token).
    function _bid(uint256 price, uint64 maxExecutions, uint256 funding) internal returns (Order o) {
        o = _create(
            bidder, _spec(address(exchange), 0, _bidConfig(address(nft), true, 0, _fixed(price), maxExecutions, 0)), funding
        );
    }

    /// A live covered purchase over `id` of `token`, issued and owned by `issuer`.
    function _issueCovered(address token, uint256 id, uint256 price, uint64 deadline) internal returns (Order o) {
        vm.prank(issuer);
        TestNFT(token).approve(address(covered), id);
        o = _create(issuer, _spec(address(covered), deadline, _coveredConfig(token, id, price, 10_000)), 0);
    }

    function _id(Order o) internal pure returns (uint256) {
        return uint256(uint160(address(o)));
    }
}
