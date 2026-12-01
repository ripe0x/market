// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Base} from "../utils/Base.sol";
import {RoyaltyNFT} from "../utils/Mocks.sol";
import {Market} from "../../src/Market.sol";
import {Actions} from "../../src/Actions.sol";
import {Order, OrderSpec, OrderState} from "../../src/Order.sol";
import {ExchangeAction} from "../../actions/ExchangeAction.sol";
import {CoveredNFTPurchase} from "../../actions/CoveredNFTPurchase.sol";
import {ReservedAction} from "../../actions/ReservedAction.sol";
import {Artwork} from "../../examples/Artwork.sol";
import {IReservedActionTarget} from "../../reservations/IReservedActionTarget.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";

/// Independent adversarial/economic review PoCs for the D514 owned-orders redesign (commit 4eb98f1).
contract OwnedOrdersReview is Base {
    // ---------------------------------------------------------------------
    // PoC 1: sale proceeds follow the OWNER at execution, after a transfer.
    // Absolute-amount economic trace. fee <= 1%, royalty capped.
    // ---------------------------------------------------------------------
    function test_PoC1_saleProceedsFollowOwnerAfterTransfer() public {
        RoyaltyNFT r = new RoyaltyNFT();
        r.setRoyalty(creator, 500); // 5%
        uint256 id = 7;
        r.mint(seller, id);

        uint256 price = 1 ether;
        vm.prank(seller);
        r.approve(address(exchange), id);
        bytes memory cfg =
            abi.encode(ExchangeAction.SaleConfig(ExchangeAction.Side.Sale, IERC721(address(r)), id, _fixed(price), 100, 10_000));
        Order o = _create(seller, _spec(address(exchange), 0, cfg), 0);

        // seller hands the order to `holder` before anyone buys.
        vm.prank(seller);
        actions.transferFrom(seller, holder, _id(o));
        assertEq(o.owner(), holder, "owner is the transferee");

        uint256 holder0 = holder.balance;
        uint256 seller0 = seller.balance;
        uint256 treasury0 = treasury.balance;
        uint256 creator0 = creator.balance;

        vm.prank(buyer);
        o.execute{value: price}(abi.encode(buyer, price, uint64(0)));

        // fee = 1% = 0.01; royalty = 5% = 0.05; proceeds = 0.94
        assertEq(r.ownerOf(id), buyer, "NFT delivered to buyer");
        assertEq(treasury.balance - treasury0, 0.01 ether, "fee 1% to fee recipient");
        assertEq(creator.balance - creator0, 0.05 ether, "royalty 5% to royalty receiver");
        assertEq(holder.balance - holder0, 0.94 ether, "proceeds to NEW owner, not seller");
        assertEq(seller.balance, seller0, "original seller gets nothing after transfer");
        assertEq(uint8(o.state()), uint8(OrderState.Completed));
    }

    // ---------------------------------------------------------------------
    // PoC 2: cancel round trip. The ending owner (transferee) controls the
    // escrowed NFT return, not the issuer/original seller.
    // ---------------------------------------------------------------------
    function test_PoC2_cancelReturnsNFTToEndingOwner() public {
        Order o = _listSale(seller, 1, 1 ether);
        vm.prank(seller);
        actions.transferFrom(seller, holder, _id(o));

        // holder (owner) cancels; residual becomes holder.
        vm.prank(holder);
        o.cancel();
        assertEq(o.residual(), holder, "ending owner is residual");

        // holder pulls the escrowed NFT to itself.
        vm.prank(holder);
        o.release(holder, "");
        assertEq(nft.ownerOf(1), holder, "escrowed NFT returns to ending owner");
    }

    // ---------------------------------------------------------------------
    // PoC 3: covered collateral ALWAYS returns to the issuer even when a
    // different owner ends the order. One-way flow traced as a round trip.
    // ---------------------------------------------------------------------
    function test_PoC3_coveredCollateralAlwaysToIssuer() public {
        nft.mint(issuer, 42);
        Order o = _issueCovered(address(nft), 42, 1 ether, 0);
        // issuer sells/hands the order to holder.
        vm.prank(issuer);
        actions.transferFrom(issuer, holder, _id(o));

        // holder (owner) cancels: residual = holder.
        vm.prank(holder);
        o.cancel();
        assertEq(o.residual(), holder);

        // Anyone may trigger release with recipient == residual; NFT still goes to issuer.
        o.release(holder, "");
        assertEq(nft.ownerOf(42), issuer, "collateral returns to issuer, never the holder");
    }

    // ---------------------------------------------------------------------
    // PoC 4: owner-only execution is enforced by the action (_requireOwner),
    // since the core no longer gates execution. A non-owner is rejected.
    // ---------------------------------------------------------------------
    function test_PoC4_coveredOwnerOnlyEnforced() public {
        nft.mint(issuer, 9);
        Order o = _issueCovered(address(nft), 9, 2 ether, 0);
        vm.prank(issuer);
        actions.transferFrom(issuer, holder, _id(o));

        // attacker is not the owner: reverts.
        vm.deal(attacker, 10 ether);
        vm.prank(attacker);
        vm.expectRevert();
        o.execute{value: 2 ether}(abi.encode(attacker));

        // owner executes: issuer credited the price (no royalty here).
        uint256 before = covered.market() == market ? 0 : 0; // no-op, keep import used
        vm.prank(holder);
        o.execute{value: 2 ether}(abi.encode(buyer));
        assertEq(nft.ownerOf(9), buyer, "NFT delivered to owner's chosen recipient");
        assertEq(o.creditOf(issuer), 2 ether, "price credited to issuer");
        before; // silence
    }

    // ---------------------------------------------------------------------
    // PoC 5: ReservedAction reserve-on-behalf cannot reserve another
    // account's resource, even if that account also approved ReservedAction.
    // ---------------------------------------------------------------------
    function test_PoC5_reserveCannotTouchVictimToken() public {
        // victim owns artwork token 1 and (foolishly) approves ReservedAction.
        address victim = makeAddr("victim");
        vm.prank(artist);
        art.mint(victim, 1);
        vm.prank(victim);
        art.setApprovalForAll(address(reserved), true);

        // attacker (issuer) also approves ReservedAction and tries to reserve victim's token 1.
        vm.prank(issuer);
        art.setApprovalForAll(address(reserved), true);
        bytes memory op = art.operation(1, art.PALETTE(), 0xFF);
        bytes memory cfg = abi.encode(ReservedAction.Config(IReservedActionTarget(address(art)), op, 0, 0, false));

        vm.prank(issuer);
        vm.expectRevert(); // Artwork.NotAllowed: ownerOf(1) != issuer
        market.create(_spec(address(reserved), 0, cfg), address(0));

        // Positive control: issuer reserves its OWN token.
        vm.prank(artist);
        art.mint(issuer, 2);
        vm.prank(issuer);
        bytes memory op2 = art.operation(2, art.PALETTE(), 0xFF);
        bytes memory cfg2 = abi.encode(ReservedAction.Config(IReservedActionTarget(address(art)), op2, 0, 0, false));
        vm.prank(issuer);
        Order o = market.create(_spec(address(reserved), 0, cfg2), address(0));
        (,,, IReservedActionTarget.ReservationState s) = art.reservationOf(address(o));
        assertEq(uint8(s), uint8(IReservedActionTarget.ReservationState.Reserved), "own token reserved");
    }

    // ---------------------------------------------------------------------
    // PoC 6: lazy-mint accounting. balanceOf / ownerOf consistent through
    // mint -> transfer -> burn; no double count, no strand.
    // ---------------------------------------------------------------------
    function test_PoC6_lazyMintAccounting() public {
        Order o = _listSale(seller, 3, 1 ether);
        uint256 tid = _id(o);
        // lazy: owner derived as issuer, balance written.
        assertEq(actions.ownerOf(tid), seller);
        assertEq(actions.balanceOf(seller), 1, "lazy mint credits balance");

        vm.prank(seller);
        actions.transferFrom(seller, holder, tid);
        assertEq(actions.ownerOf(tid), holder);
        assertEq(actions.balanceOf(seller), 0, "balance moves off issuer on transfer");
        assertEq(actions.balanceOf(holder), 1);

        vm.prank(holder);
        o.cancel(); // burns
        assertEq(actions.balanceOf(holder), 0, "burn clears balance");
        vm.expectRevert();
        actions.ownerOf(tid); // nonexistent after burn
    }

    // ---------------------------------------------------------------------
    // PoC 7: bid round trip with leftover ETH. Owner receives the NFT;
    // leftover free balance returns to the ending owner. Absolute amounts.
    // ---------------------------------------------------------------------
    function test_PoC7_bidRoundTripLeftover() public {
        // bidder funds 2 ETH, price 1 ETH, up to 2 buys.
        Order o = _bid(1 ether, 2, 2 ether);
        assertEq(o.owner(), bidder);

        // a seller supplies one NFT at execution.
        address s2 = makeAddr("s2");
        nft.mint(s2, 100);
        vm.prank(s2);
        nft.approve(address(exchange), 100);
        uint256 s2before = s2.balance;

        vm.prank(s2);
        o.execute(abi.encode(uint256(100), uint256(0), s2)); // id, minProceeds, proceedsTo
        assertEq(nft.ownerOf(100), bidder, "bought NFT to owner (bidder)");
        // proceeds = 1 - fee(0.01) - royalty(0) = 0.99 to seller
        assertEq(s2.balance - s2before, 0.99 ether, "seller proceeds 0.99");
        assertEq(treasury.balance, 0.01 ether, "fee 0.01");
        assertEq(o.freeBalance(), 1 ether, "one buy left funded");

        // bidder cancels and reclaims the remaining 1 ETH.
        uint256 b0 = bidder.balance;
        vm.prank(bidder);
        o.cancel();
        vm.prank(bidder);
        o.withdrawSurplus(bidder, 1 ether);
        assertEq(bidder.balance - b0, 1 ether, "leftover to ending owner");
    }
}

/// Owner contract that, on receiving sale proceeds, tries to transfer its order token
/// away (to redirect ownership mid-execution) and swallows the revert.
contract ReentrantOwner {
    Actions public immutable actions;
    uint256 public tokenId;
    address public sink;
    bool public transferReverted;

    constructor(Actions a) { actions = a; }
    function arm(uint256 id, address s) external { tokenId = id; sink = s; }

    receive() external payable {
        if (tokenId == 0) return;
        try actions.transferFrom(address(this), sink, tokenId) {
            transferReverted = false;
        } catch {
            transferReverted = true;
        }
    }
}

contract OwnedOrdersReentrancy is Base {
    function test_PoC8_ownerCannotChangeMidExecution() public {
        ReentrantOwner ro = new ReentrantOwner(actions);
        // seller lists, hands the order to the reentrant owner contract.
        Order o = _listSale(seller, 5, 1 ether);
        vm.prank(seller);
        actions.transferFrom(seller, address(ro), _id(o));
        ro.arm(_id(o), attacker);

        uint256 ro0 = address(ro).balance;
        vm.prank(buyer);
        o.execute{value: 1 ether}(abi.encode(buyer, uint256(1 ether), uint64(0)));

        assertTrue(ro.transferReverted(), "mid-execution token transfer is blocked");
        assertEq(actions.balanceOf(attacker), 0, "attacker never received the token");
        // proceeds (0.99 after 1% fee, no royalty) landed with the real owner.
        assertEq(address(ro).balance - ro0, 0.99 ether, "proceeds to the captured owner");
        assertEq(uint8(o.state()), uint8(OrderState.Completed));
    }
}
