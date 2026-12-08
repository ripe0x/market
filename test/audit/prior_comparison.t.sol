// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Test} from "forge-std/Test.sol";
import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {ERC2981} from "@openzeppelin/contracts/token/common/ERC2981.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {Market} from "../../src/Market.sol";
import {Order, OrderSpec, OrderState} from "../../src/Order.sol";
import {Actions, IActionsMetadata} from "../../src/Actions.sol";
import {ExchangeAction} from "../../actions/ExchangeAction.sol";
import {FeeConfig} from "../../actions/FeeConfig.sol";

contract ComparisonNFT is ERC721, ERC2981 {
    constructor(address artist) ERC721("Comparison", "CMP") {
        _setDefaultRoyalty(artist, 500);
    }

    function mint(address to, uint256 id) external {
        _mint(to, id);
    }

    function supportsInterface(bytes4 id) public view override(ERC721, ERC2981) returns (bool) {
        return super.supportsInterface(id);
    }
}

contract PriorComparisonTest is Test {
    address private seller = makeAddr("seller");
    address private buyer = makeAddr("buyer");
    address private artist = makeAddr("artist");
    Market private market;
    Actions private actions;
    ExchangeAction private exchange;
    ComparisonNFT private nft;

    function setUp() public {
        vm.warp(1_800_000_000);
        vm.fee(1 gwei);
        vm.txGasPrice(2 gwei);
        market = new Market(IActionsMetadata(address(0)));
        actions = market.actions();
        exchange = new ExchangeAction(market, new FeeConfig(address(this), makeAddr("fee")));
        nft = new ComparisonNFT(artist);
        nft.mint(seller, 1);
        vm.deal(buyer, 3 ether);
    }

    function _list(IERC721 collection, uint256 id, uint64 deadline) private returns (Order order) {
        ExchangeAction.Schedule memory ask = ExchangeAction.Schedule(1 ether, 1 ether, 0, 0);
        vm.startPrank(seller);
        collection.approve(address(exchange), id);
        order = market.create(
            OrderSpec(
                address(exchange),
                deadline,
                abi.encode(ExchangeAction.SaleConfig(ExchangeAction.Side.Sale, collection, id, ask, 100, 10_000))
            ),
            address(0)
        );
        vm.stopPrank();
    }

    /// E5: eight nested sale orders over one NFT. The sale pays the underlying 5% royalty; the
    /// Actions ERC-2981 answer (gas-limited, for outside venues) is not consulted.
    function test_deepNestedRoyaltyReachesOriginalArtist() public {
        Order[9] memory chain;
        chain[0] = _list(IERC721(address(nft)), 1, 0);
        for (uint256 i; i < 8; ++i) {
            chain[i + 1] = _list(IERC721(address(actions)), uint256(uint160(address(chain[i]))), 0);
        }
        Order current = chain[8];
        uint256 sellerBefore = seller.balance;
        vm.prank(buyer);
        current.execute{value: 1 ether}(abi.encode(ExchangeAction.SaleMode.BuyAndClaim, buyer, 1 ether, uint64(0)));
        assertEq(uint256(current.state()), uint256(OrderState.Completed));
        assertEq(seller.balance - sellerBefore, 0.94 ether);
        assertEq(artist.balance, 0.05 ether, "underlying artist receives the 5% royalty");
        assertEq(makeAddr("fee").balance, 0.01 ether);
        for (uint256 i = 8; i > 0; --i) {
            vm.prank(buyer);
            chain[i - 1].execute(abi.encode(ExchangeAction.SaleMode.Claim, buyer, uint256(0), uint64(0)));
        }
        assertEq(nft.ownerOf(1), buyer, "buyer unwraps every layer");
        assertEq(artist.balance, 0.05 ether, "claims pay no further royalty");
    }

    /// E6: the inner order expires (finalized by anyone) while the outer order holds its token.
    /// After the outer order ends, its release returns the NFT to the recipient its residual names.
    function test_expiredInnerBackingIsReleasedAfterOuterCancel() public {
        uint64 deadline = uint64(block.timestamp + 1 days);
        Order inner = _list(IERC721(address(nft)), 1, deadline);
        Order outer =
            _list(IERC721(address(actions)), uint256(uint160(address(inner))), uint64(block.timestamp + 30 days));
        vm.warp(uint256(deadline));
        inner.finalizeExpiry();
        assertEq(inner.residual(), address(outer));
        // A stranger cannot release the inner order to the outer one and take over.
        vm.expectRevert();
        inner.release(address(outer), "");
        vm.prank(seller);
        outer.cancel();
        vm.prank(buyer);
        vm.expectRevert();
        outer.release(buyer, "");
        vm.prank(seller);
        outer.release(seller, "");
        assertEq(nft.ownerOf(1), seller, "inner backing recovered by the outer residual");
    }

    /// E6, unfinalized: the inner order's deadline has passed but nobody finalized it. The outer
    /// order's expiry and release finalize it and return the NFT.
    function test_unfinalizedInnerIsFinalizedByOuterRelease() public {
        uint64 deadline = uint64(block.timestamp + 1 days);
        Order inner = _list(IERC721(address(nft)), 1, deadline);
        Order outer =
            _list(IERC721(address(actions)), uint256(uint160(address(inner))), uint64(block.timestamp + 2 days));
        vm.warp(uint256(deadline) + 1 days);
        outer.finalizeExpiry();
        assertEq(uint256(inner.state()), uint256(OrderState.Live));
        vm.prank(seller);
        outer.release(seller, "");
        assertEq(uint256(inner.state()), uint256(OrderState.Expired));
        assertEq(nft.ownerOf(1), seller);
    }
}
