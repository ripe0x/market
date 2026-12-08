// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {IActionsMetadata} from "../../src/Actions.sol";
import {Test} from "forge-std/Test.sol";
import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {ERC2981} from "@openzeppelin/contracts/token/common/ERC2981.sol";
import {Market} from "../../src/Market.sol";
import {Actions} from "../../src/Actions.sol";
import {Order, OrderSpec, OrderState} from "../../src/Order.sol";
import {ExchangeAction} from "../../actions/ExchangeAction.sol";
import {FeeConfig} from "../../actions/FeeConfig.sol";

// --- independent mocks (do not reuse repo's test mocks) ---

contract NFT is ERC721, ERC2981 {
    constructor() ERC721("N", "N") {}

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

// Owns the sale's proceeds (the order's owner) and tries to reenter execute() during settlement.
contract ReentrantReceiver {
    Order public target;
    bytes public input;
    bool public tried;
    bool public reentryReverted;

    function arm(Order t, bytes memory i) external {
        target = t;
        input = i;
    }

    receive() external payable {
        if (address(target) == address(0)) return;
        tried = true;
        try target.execute(input) {
            reentryReverted = false;
        } catch {
            reentryReverted = true;
        }
    }
}

contract ReviewScorecard is Test {
    Market market;
    Actions actions;
    ExchangeAction exchange;
    FeeConfig fees;

    address feeAdmin = address(0xFEE0);
    address feeTo = address(0xFEE1);
    address issuer = address(0xA11CE);
    address buyer = address(0xB0B);
    address royaltyTo = address(0x2981);

    function setUp() public {
        market = new Market(IActionsMetadata(address(0)));
        actions = market.actions();
        fees = new FeeConfig(feeAdmin, feeTo);
        exchange = new ExchangeAction(market, fees);
        // default fee is MAX_FEE_BPS = 100 (1%)
    }

    function _fixed(uint256 price) internal view returns (ExchangeAction.Schedule memory) {
        return ExchangeAction.Schedule(price, price, uint64(block.timestamp), uint64(block.timestamp));
    }

    function _saleConfig(NFT nft, uint256 id, uint16 maxRoyaltyBps) internal view returns (bytes memory) {
        return abi.encode(ExchangeAction.SaleConfig(ExchangeAction.Side.Sale, nft, id, _fixed(1 ether), 100, maxRoyaltyBps));
    }

    // ---------- ECONOMIC SCORECARD: public sale ----------
    // price 1 ETH, fee 1% = 0.01, royalty 5% = 0.05, proceeds = 0.94 (to the owner)
    function test_scorecard_sale() public {
        NFT nft = new NFT();
        nft.setRoyalty(royaltyTo, 500); // 5%
        nft.mint(issuer, 1);

        OrderSpec memory spec =
            OrderSpec({action: address(exchange), deadline: 0, config: _saleConfig(nft, 1, 1000)});
        vm.prank(issuer);
        nft.approve(address(exchange), 1);
        vm.prank(issuer);
        Order o = market.create(spec, address(0)); // owned by issuer
        assertEq(nft.ownerOf(1), address(o), "escrowed");

        vm.deal(buyer, 1.5 ether);
        uint256 issuerBefore = issuer.balance;
        uint256 feeBefore = feeTo.balance;
        uint256 royBefore = royaltyTo.balance;

        vm.prank(buyer);
        o.execute{value: 1.5 ether}(abi.encode(ExchangeAction.SaleMode.BuyAndClaim, buyer, uint256(1 ether), uint64(0)));

        assertEq(nft.ownerOf(1), buyer, "delivered");
        assertEq(uint8(o.state()), uint8(OrderState.Completed), "completed");
        assertEq(feeTo.balance - feeBefore, 0.01 ether, "fee 1%");
        assertEq(royaltyTo.balance - royBefore, 0.05 ether, "royalty 5%");
        assertEq(issuer.balance - issuerBefore, 0.94 ether, "proceeds to owner");
        assertEq(buyer.balance, 0.5 ether, "refund of overpay");
        assertEq(address(o).balance, 0, "order drained; nothing stranded");
        assertEq(o.totalCredits(), 0, "sale uses immediate settlement, no credits");
    }

    // ---------- ECONOMIC SCORECARD: buy a listing's Actions token (no claim) ----------
    // price 2 ETH, fee 1% = 0.02, royalty 5% = 0.1, proceeds 1.88 to the owner; immediate push.
    function test_scorecard_buy() public {
        NFT nft = new NFT();
        nft.setRoyalty(royaltyTo, 500);
        nft.mint(issuer, 7);

        OrderSpec memory spec = OrderSpec({
            action: address(exchange),
            deadline: 0,
            config: abi.encode(ExchangeAction.SaleConfig(ExchangeAction.Side.Sale, nft, 7, _fixed(2 ether), 100, 1000))
        });
        vm.prank(issuer);
        nft.approve(address(exchange), 7);
        vm.prank(issuer);
        Order o = market.create(spec, address(0)); // owned by issuer

        uint256 tok = uint256(uint160(address(o)));
        assertEq(actions.ownerOf(tok), issuer, "token to issuer");

        vm.deal(buyer, 2 ether);
        uint256 issuerBefore = issuer.balance;
        uint256 feeBefore = feeTo.balance;
        uint256 royBefore = royaltyTo.balance;

        vm.prank(buyer);
        o.execute{value: 2 ether}(abi.encode(ExchangeAction.SaleMode.Buy, buyer, uint256(2 ether), uint64(0)));

        // the order's Actions token moved to the buyer; the NFT stays escrowed and the order lives.
        assertEq(actions.ownerOf(tok), buyer, "Actions token to buyer");
        assertEq(nft.ownerOf(7), address(o), "NFT stays escrowed");
        assertEq(uint8(o.state()), uint8(OrderState.Live), "order still live");
        assertEq(feeTo.balance - feeBefore, 0.02 ether, "fee 1%");
        assertEq(royaltyTo.balance - royBefore, 0.1 ether, "royalty 5%");
        assertEq(issuer.balance - issuerBefore, 1.88 ether, "proceeds to owner");
        assertEq(address(o).balance, 0, "immediate settlement; nothing stranded");
        assertEq(o.totalCredits(), 0, "sale uses immediate settlement, no credits");
    }

    // ---------- Reentrancy: a malicious proceeds owner cannot re-execute ----------
    function test_reentrant_proceeds_owner_blocked() public {
        NFT nft = new NFT(); // no royalty
        nft.mint(issuer, 3);

        ReentrantReceiver evil = new ReentrantReceiver();

        OrderSpec memory spec =
            OrderSpec({action: address(exchange), deadline: 0, config: _saleConfig(nft, 3, 0)});
        vm.prank(issuer);
        nft.approve(address(exchange), 3);
        // The sale is owned by the evil contract, so proceeds flow to it at settlement.
        vm.prank(issuer);
        Order o = market.create(spec, address(evil));

        evil.arm(o, abi.encode(ExchangeAction.SaleMode.BuyAndClaim, buyer, uint256(1 ether), uint64(0)));
        // D516: an owner other than the issuer starts with no asking price.
        vm.prank(address(evil));
        exchange.setAsk(o, ExchangeAction.Schedule(1 ether, 1 ether, uint64(block.timestamp), uint64(block.timestamp)), 0, 10_000);

        vm.deal(buyer, 1 ether);
        vm.prank(buyer);
        o.execute{value: 1 ether}(abi.encode(ExchangeAction.SaleMode.BuyAndClaim, buyer, uint256(1 ether), uint64(0)));

        assertTrue(evil.tried(), "owner got control during settlement");
        assertTrue(evil.reentryReverted(), "reentrant execute() reverted (Busy)");
        assertEq(uint8(o.state()), uint8(OrderState.Completed));
        assertEq(nft.ownerOf(3), buyer);
    }

    // ---------- Edge: an Actions listing's release recovers the NFT after the underlying expires ----
    function test_actions_listing_release_after_underlying_expires() public {
        NFT nft = new NFT();
        nft.mint(issuer, 9);
        uint64 dl = uint64(block.timestamp + 1 days);
        OrderSpec memory uspec = OrderSpec({
            action: address(exchange),
            deadline: dl,
            config: abi.encode(ExchangeAction.SaleConfig(ExchangeAction.Side.Sale, nft, 9, _fixed(1 ether), 100, 0))
        });
        vm.prank(issuer);
        nft.approve(address(exchange), 9);
        vm.prank(issuer);
        Order u = market.create(uspec, address(0));
        uint256 actId = uint256(uint160(address(u)));
        assertEq(actions.ownerOf(actId), issuer);

        bytes memory lcfg =
            abi.encode(ExchangeAction.SaleConfig(ExchangeAction.Side.Sale, actions, actId, _fixed(1 ether), 100, 0));
        OrderSpec memory lspec =
            OrderSpec({action: address(exchange), deadline: uint64(block.timestamp + 2 days), config: lcfg});
        vm.prank(issuer);
        actions.approve(address(exchange), actId);
        vm.prank(issuer);
        Order l = market.create(lspec, address(0));
        assertEq(actions.ownerOf(actId), address(l), "listing holds the actions token");

        vm.warp(dl + 1);
        u.finalizeExpiry();
        assertEq(uint8(u.state()), uint8(OrderState.Expired));
        vm.expectRevert();
        actions.ownerOf(actId); // burned

        vm.prank(issuer);
        l.cancel();
        assertEq(uint8(l.state()), uint8(OrderState.Canceled));

        vm.prank(issuer);
        l.release(issuer, "");
        assertEq(nft.ownerOf(9), issuer, "the listing's residual recovers the underlying NFT");
    }
}
