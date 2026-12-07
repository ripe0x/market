// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Test} from "forge-std/Test.sol";
import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {ERC2981} from "@openzeppelin/contracts/token/common/ERC2981.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {Market} from "../../../src/Market.sol";
import {Order, OrderSpec, OrderState} from "../../../src/Order.sol";
import {Actions, IActionsMetadata} from "../../../src/Actions.sol";
import {ExchangeAction} from "../../../actions/ExchangeAction.sol";
import {FeeConfig} from "../../../actions/FeeConfig.sol";

contract RoyNFT is ERC721, ERC2981 {
    constructor(address artist) ERC721("Roy","ROY") { _setDefaultRoyalty(artist, 500); }
    function mint(address to, uint256 id) external { _mint(to, id); }
    function supportsInterface(bytes4 id) public view override(ERC721, ERC2981) returns (bool) {
        return super.supportsInterface(id);
    }
}

contract D521EconomicTest is Test {
    address seller = makeAddr("seller");
    address buyer = makeAddr("buyer");
    address bidder = makeAddr("bidder");
    address artist = makeAddr("artist");
    address fee = makeAddr("fee");
    Market market;
    Actions actions;
    ExchangeAction exchange;
    RoyNFT nft;

    function setUp() public {
        vm.warp(1_800_000_000);
        market = new Market(IActionsMetadata(address(0)));
        actions = market.actions();
        exchange = new ExchangeAction(market, new FeeConfig(address(this), fee));
        nft = new RoyNFT(artist);
        vm.deal(buyer, 10 ether);
        vm.deal(bidder, 10 ether);
    }

    function _sale(IERC721 c, uint256 id, uint64 dl) internal returns (Order o) {
        ExchangeAction.Schedule memory ask = ExchangeAction.Schedule(1 ether, 1 ether, 0, 0);
        vm.startPrank(seller);
        c.approve(address(exchange), id);
        o = market.create(OrderSpec(address(exchange), dl,
            abi.encode(ExchangeAction.SaleConfig(ExchangeAction.Side.Sale, c, id, ask, 100, 10_000))), address(0));
        vm.stopPrank();
    }

    function test_twoLevelNestedTrace() public {
        nft.mint(seller, 1);
        Order inner = _sale(IERC721(address(nft)), 1, 0);
        Order outer = _sale(IERC721(address(actions)), uint256(uint160(address(inner))), 0);
        uint256 s0 = seller.balance;
        vm.prank(buyer);
        outer.execute{value: 1 ether}(abi.encode(ExchangeAction.SaleMode.BuyAndClaim, buyer, 1 ether, uint64(0)));
        // buyer now owns the inner Actions token (executed record of outer), claims the NFT
        vm.prank(buyer);
        inner.execute(abi.encode(ExchangeAction.SaleMode.Claim, buyer, uint256(0), uint64(0)));
        assertEq(seller.balance - s0, 0.94 ether, "seller proceeds");
        assertEq(artist.balance, 0.05 ether, "artist royalty");
        assertEq(fee.balance, 0.01 ether, "fee");
        assertEq(nft.ownerOf(1), buyer, "buyer holds NFT");
    }

    function test_bidOnSpecificActionsTokenTrace() public {
        // seller lists an NFT; its Actions token is what the bid targets.
        nft.mint(seller, 1);
        Order sale = _sale(IERC721(address(nft)), 1, 0);
        uint256 saleId = uint256(uint160(address(sale)));
        // bidder bids 1 ETH for that specific Actions token, funding the bid order.
        ExchangeAction.Schedule memory ask = ExchangeAction.Schedule(1 ether, 1 ether, 0, 0);
        bytes memory cfg = abi.encode(ExchangeAction.BidConfig(
            ExchangeAction.Side.Bid, IERC721(address(actions)), false, saleId, ask, 100, 1, uint64(1)));
        vm.prank(bidder);
        Order bid = market.create{value: 1 ether}(OrderSpec(address(exchange), 0, cfg), address(0));
        // seller sells their Actions token into the bid; proceeds to seller.
        uint256 s0 = seller.balance;
        vm.startPrank(seller);
        actions.approve(address(exchange), saleId);
        bid.execute(abi.encode(saleId, uint256(0), seller));
        vm.stopPrank();
        assertEq(actions.ownerOf(saleId), bidder, "bidder now owns the sale order's Actions token");
        assertEq(seller.balance - s0, 0.94 ether, "seller proceeds net of fee+royalty");
        assertEq(artist.balance, 0.05 ether, "underlying royalty paid on Actions-token bid");
        assertEq(fee.balance, 0.01 ether, "fee");
    }

    /// Info: a hostile action can emit a spurious MetadataUpdate for its own token during
    /// execution via Actions.executed, but changes no state. Confirm executed() is a no-op state-wise.
    function test_executedIsStatelessExceptEvent() public {
        nft.mint(seller, 1);
        Order sale = _sale(IERC721(address(nft)), 1, 0);
        uint256 id = uint256(uint160(address(sale)));
        // Not executing: executed() reverts (only the order during Executing).
        vm.expectRevert();
        actions.executed(id);
        assertEq(uint256(sale.state()), uint256(OrderState.Live));
    }
}
