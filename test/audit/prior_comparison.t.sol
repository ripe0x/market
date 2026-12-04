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

    function test_deepNestedRoyaltyMustReachOriginalArtist() public {
        Order[9] memory chain;
        chain[0] = _list(IERC721(address(nft)), 1, 0);
        for (uint256 i; i < 8; ++i) {
            chain[i + 1] = _list(IERC721(address(actions)), uint256(uint160(address(chain[i]))), 0);
        }
        Order current = chain[8];
        (address receiver, uint256 amount) = actions.royaltyInfo(uint256(uint160(address(current))), 1 ether);
        assertEq(receiver, address(0), "depth exhausts the royalty adapter");
        assertEq(amount, 0);
        uint256 sellerBefore = seller.balance;
        vm.prank(buyer);
        current.execute{value: 1 ether}(abi.encode(ExchangeAction.SaleMode.BuyAndClaim, buyer, 1 ether, uint64(0)));
        assertEq(uint256(current.state()), uint256(OrderState.Completed));
        assertEq(seller.balance - sellerBefore, 0.99 ether);
        for (uint256 i = 8; i > 0; --i) {
            vm.prank(buyer);
            chain[i - 1].execute(abi.encode(ExchangeAction.SaleMode.Claim, buyer, uint256(0), uint64(0)));
        }
        assertEq(nft.ownerOf(1), buyer, "buyer eventually unwraps every layer");
        assertEq(artist.balance, 0.05 ether, "underlying artist should receive the 5% royalty");
    }

    function test_expiredInnerBackingCanBeReleasedAfterOuterCancel() public {
        uint64 deadline = uint64(block.timestamp + 1 days);
        Order inner = _list(IERC721(address(nft)), 1, deadline);
        Order outer =
            _list(IERC721(address(actions)), uint256(uint160(address(inner))), uint64(block.timestamp + 30 days));
        assertEq(actions.ownerOf(uint256(uint160(address(inner)))), address(outer));
        vm.warp(uint256(deadline));
        inner.finalizeExpiry();
        assertEq(uint256(inner.state()), uint256(OrderState.Expired));
        assertEq(inner.residual(), address(outer));
        vm.prank(seller);
        outer.cancel();
        vm.prank(seller);
        try outer.release(seller, "") {} catch {}
        assertEq(nft.ownerOf(1), address(inner));
        vm.expectRevert();
        inner.release(address(outer), "");
        assertEq(nft.ownerOf(1), address(inner), "outer order cannot call inner release as residual");
        assertEq(nft.ownerOf(1), seller, "inner backing should be recoverable after outer closeout");
    }
}
