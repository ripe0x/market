// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Test} from "forge-std/Test.sol";
import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {ERC2981} from "@openzeppelin/contracts/token/common/ERC2981.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {Market} from "../../../src/Market.sol";
import {Order, OrderSpec, OrderState, Phase} from "../../../src/Order.sol";
import {Actions, IActionsMetadata} from "../../../src/Actions.sol";
import {ExchangeAction} from "../../../actions/ExchangeAction.sol";
import {FeeConfig} from "../../../actions/FeeConfig.sol";

/// Royalty collection whose transfer reenters the Market during E6 recovery.
contract ReentrantRoyaltyNFT is ERC721, ERC2981 {
    Order public outer;
    Order public inner;
    bool public tried;
    bool public reenterSucceeded;
    constructor(address artist) ERC721("RR", "RR") { _setDefaultRoyalty(artist, 500); }
    function mint(address to, uint256 id) external { _mint(to, id); }
    function arm(Order outer_, Order inner_) external { outer = outer_; inner = inner_; }
    function supportsInterface(bytes4 id) public view override(ERC721, ERC2981) returns (bool) {
        return super.supportsInterface(id);
    }
    function _update(address to, uint256 id, address auth) internal override returns (address) {
        if (!tried && address(outer) != address(0)) {
            tried = true;
            // Try to reenter the outer order's release while it is mid-release.
            try outer.release(address(this), "") { reenterSucceeded = true; } catch {}
            try inner.release(address(this), "") { reenterSucceeded = true; } catch {}
        }
        return super._update(to, id, auth);
    }
}

contract D521AdversarialTest is Test {
    address seller = makeAddr("seller");
    address buyer = makeAddr("buyer");
    address artist = makeAddr("artist");
    Market market;
    Actions actions;
    ExchangeAction exchange;

    function setUp() public {
        vm.warp(1_800_000_000);
        market = new Market(IActionsMetadata(address(0)));
        actions = market.actions();
        exchange = new ExchangeAction(market, new FeeConfig(address(this), makeAddr("fee")));
        vm.deal(buyer, 10 ether);
    }

    function _list(IERC721 collection, uint256 id, uint64 deadline) internal returns (Order o) {
        ExchangeAction.Schedule memory ask = ExchangeAction.Schedule(1 ether, 1 ether, 0, 0);
        vm.startPrank(seller);
        collection.approve(address(exchange), id);
        o = market.create(
            OrderSpec(address(exchange), deadline,
                abi.encode(ExchangeAction.SaleConfig(ExchangeAction.Side.Sale, collection, id, ask, 100, 10_000))),
            address(0));
        vm.stopPrank();
    }

    /// E6 recovery with a reentrant inner collection: the NFT still reaches the recipient and the
    /// reentry into release is blocked by the phase guard.
    function test_e6RecoverySurvivesReentrantCollection() public {
        ReentrantRoyaltyNFT rr = new ReentrantRoyaltyNFT(artist);
        rr.mint(seller, 1);
        uint64 d = uint64(block.timestamp + 1 days);
        Order inner = _list(IERC721(address(rr)), 1, d);
        Order outer = _list(IERC721(address(actions)), uint256(uint160(address(inner))), uint64(block.timestamp + 30 days));
        rr.arm(outer, inner);
        vm.warp(uint256(d));
        vm.prank(seller);
        outer.cancel();
        vm.prank(seller);
        outer.release(seller, "");
        assertEq(rr.ownerOf(1), seller, "NFT recovered despite reentrancy attempt");
        assertTrue(rr.tried(), "reentry path executed");
        assertFalse(rr.reenterSucceeded(), "reentry into release was blocked");
    }

    /// A non-residual cannot trigger E6 recovery to seize the inner NFT.
    function test_e6NonResidualCannotSeize() public {
        ReentrantRoyaltyNFT rr = new ReentrantRoyaltyNFT(artist);
        rr.mint(seller, 1);
        uint64 d = uint64(block.timestamp + 1 days);
        Order inner = _list(IERC721(address(rr)), 1, d);
        Order outer = _list(IERC721(address(actions)), uint256(uint160(address(inner))), uint64(block.timestamp + 30 days));
        vm.warp(uint256(d));
        vm.prank(seller);
        outer.cancel();
        // attacker tries to release to themselves
        vm.prank(buyer);
        vm.expectRevert();
        outer.release(buyer, "");
        // even forcing recipient == residual, a non-residual actor is rejected by onRelease
        vm.prank(buyer);
        vm.expectRevert();
        outer.release(seller, "");
        // only the residual itself can recover
        vm.prank(seller);
        outer.release(seller, "");
        assertEq(rr.ownerOf(1), seller);
    }
}
