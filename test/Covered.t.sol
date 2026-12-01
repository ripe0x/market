// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Base} from "./utils/Base.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {Order, OrderSpec, OrderState} from "../src/Order.sol";
import {CoveredNFTPurchase} from "../actions/CoveredNFTPurchase.sol";
import {ExchangeAction} from "../actions/ExchangeAction.sol";
import {ActionBase} from "../actions/ActionBase.sol";

/// Exact-receipt tests for CoveredNFTPurchase under owned orders. The issuer escrows one ordinary
/// ERC721 at creation (D513 pull) and keeps the claim to the price and the collateral; the order's
/// Actions token owner, and only the owner, executes (D37 / _requireOwner). Price minus the
/// activation-snapshotted ERC2981 royalty is credited to the issuer. Once the order ends, release
/// returns the collateral to the issuer whoever triggers it, never to the holder (D2).
contract CoveredTest is Base {
    // ---- helpers ----

    /// Issue + escrow + activate a covered order over `token` id in one call, owned by the issuer.
    function _covered(IERC721 token, uint256 id, uint256 price, uint16 maxBps, uint64 deadline)
        internal
        returns (Order o)
    {
        bytes memory cfg = abi.encode(CoveredNFTPurchase.Config(token, id, price, maxBps));
        vm.prank(issuer);
        token.approve(address(covered), id);
        o = _create(issuer, _spec(address(covered), deadline, cfg), 0);
        assertEq(token.ownerOf(id), address(o), "collateral pulled in at creation");
        assertEq(actions.ownerOf(_id(o)), issuer, "owned by issuer at activation");
    }

    // ---- 1. resale premium vs execution proceeds vs royalty, holder executes after buying ----

    function test_resalePremiumExecutionRoyaltyExact() public {
        rnft.mint(issuer, 1);
        rnft.setRoyalty(creator, 500); // 5% of 10 ether = 0.5 ether
        Order account = _covered(IERC721(address(rnft)), 1, 10 ether, 1000, 0);

        // Resale of the Actions token through an ExchangeAction fixed sale at 3 ether premium.
        Order listing = _listToken(issuer, address(actions), _id(account), _fixed(3 ether), 0);
        uint256 issuerBefore = issuer.balance;
        vm.prank(buyer);
        listing.execute{value: 3 ether}(abi.encode(buyer, 3 ether, uint64(0)));
        // Premium split: 1% fee to treasury, remainder to the listing's owner (issuer).
        assertEq(treasury.balance, 0.03 ether, "premium fee");
        assertEq(issuer.balance, issuerBefore + 2.97 ether, "premium proceeds");
        assertEq(actions.ownerOf(_id(account)), buyer, "purchase right now owned by buyer");

        // The holder of the purchase right executes at the exact covered price.
        vm.prank(buyer);
        account.execute{value: 10 ether}(abi.encode(buyer));
        assertEq(rnft.ownerOf(1), buyer, "nft delivered to buyer");
        assertEq(uint8(account.state()), uint8(OrderState.Completed));

        // Royalty and issuer proceeds credited exactly; covered charges no trading fee.
        assertEq(account.creditOf(creator), 0.5 ether, "royalty credit");
        assertEq(account.creditOf(issuer), 9.5 ether, "issuer credit = price - royalty");
        assertEq(account.totalCredits(), 10 ether);

        uint256 creatorBefore = creator.balance;
        account.releaseCredit(creator);
        account.releaseCredit(issuer);
        assertEq(creator.balance - creatorBefore, 0.5 ether);
        assertEq(address(account).balance, 0, "order drained");
    }

    // ---- 2. zero execution price allowed ----

    function test_zeroPriceAllowed() public {
        nft.mint(issuer, 1);
        Order account = _covered(IERC721(address(nft)), 1, 0, 10_000, 0);
        vm.prank(issuer); // issuer is the owner
        account.execute{value: 0}(abi.encode(buyer));
        assertEq(nft.ownerOf(1), buyer);
        assertEq(uint8(account.state()), uint8(OrderState.Completed));
        assertEq(account.totalCredits(), 0, "no credit at price 0");
    }

    // ---- 3. wrong payment ----

    function test_wrongPaymentReverts() public {
        nft.mint(issuer, 1);
        Order account = _covered(IERC721(address(nft)), 1, 5 ether, 10_000, 0);
        vm.prank(issuer);
        vm.expectRevert(abi.encodeWithSelector(CoveredNFTPurchase.WrongPayment.selector, 5 ether, 4 ether));
        account.execute{value: 4 ether}(abi.encode(buyer));
    }

    // ---- 4. zero / self recipient rejected ----

    function test_badRecipientRejected() public {
        nft.mint(issuer, 1);
        Order account = _covered(IERC721(address(nft)), 1, 1 ether, 10_000, 0);
        vm.prank(issuer);
        vm.expectRevert(CoveredNFTPurchase.BadRecipient.selector);
        account.execute{value: 1 ether}(abi.encode(address(0)));
        vm.prank(issuer);
        vm.expectRevert(CoveredNFTPurchase.BadRecipient.selector);
        account.execute{value: 1 ether}(abi.encode(address(account)));
        assertEq(nft.ownerOf(1), address(account), "NFT still escrowed");
    }

    // ---- 5. only the owner executes: a non-owner and an approved operator are rejected ----

    function test_nonOwnerCannotExecute() public {
        nft.mint(issuer, 1);
        Order account = _covered(IERC721(address(nft)), 1, 1 ether, 10_000, 0);
        // Sell the purchase right to the holder.
        vm.prank(issuer);
        actions.transferFrom(issuer, holder, _id(account));
        // The issuer is no longer the owner and cannot execute.
        vm.prank(issuer);
        vm.expectRevert(ActionBase.NotOwner.selector);
        account.execute{value: 1 ether}(abi.encode(buyer));
        // A stranger cannot execute either.
        vm.prank(attacker);
        vm.expectRevert(ActionBase.NotOwner.selector);
        account.execute{value: 1 ether}(abi.encode(buyer));
        assertEq(nft.ownerOf(1), address(account), "NFT still escrowed");
    }

    function test_approvedOperatorCannotExecute() public {
        nft.mint(issuer, 1);
        Order account = _covered(IERC721(address(nft)), 1, 1 ether, 10_000, 0);
        vm.prank(issuer);
        actions.transferFrom(issuer, holder, _id(account));
        // Holder approves an operator for all its Actions tokens.
        vm.prank(holder);
        actions.setApprovalForAll(attacker, true);
        // The operator may move the token but is not the owner, so it cannot execute.
        vm.prank(attacker);
        vm.expectRevert(ActionBase.NotOwner.selector);
        account.execute{value: 1 ether}(abi.encode(buyer));
        assertEq(nft.ownerOf(1), address(account), "NFT still escrowed");
    }

    // ---- 6. owner cancel then release returns collateral to the issuer, never the holder ----

    function test_ownerCancelReleaseReturnsToIssuerNotHolder() public {
        nft.mint(issuer, 1);
        Order account = _covered(IERC721(address(nft)), 1, 1 ether, 10_000, 0);
        // Sell the purchase right to the holder, who then owns and may cancel.
        vm.prank(issuer);
        actions.transferFrom(issuer, holder, _id(account));
        vm.prank(holder);
        account.cancel();
        assertEq(uint8(account.state()), uint8(OrderState.Canceled));
        assertEq(account.residual(), holder, "ending owner is the holder");
        assertEq(account.totalCredits(), 0, "cancel charges nothing");

        // The holder triggers release naming itself as recipient; the action ignores that and
        // returns the collateral to the issuer who funded it.
        vm.prank(holder);
        account.release(holder, "");
        assertEq(nft.ownerOf(1), issuer, "collateral to issuer, not holder");
    }

    // ---- 7. expiry likewise returns collateral to the issuer, never the holder ----

    function test_expiryReleaseReturnsToIssuerNotHolder() public {
        nft.mint(issuer, 1);
        uint64 dl = uint64(T0 + 1 days);
        Order account = _covered(IERC721(address(nft)), 1, 1 ether, 10_000, dl);
        vm.prank(issuer);
        actions.transferFrom(issuer, holder, _id(account));
        vm.warp(dl);
        account.finalizeExpiry();
        assertEq(uint8(account.state()), uint8(OrderState.Expired));
        assertEq(account.residual(), holder, "ending owner is the holder");
        // Holder routes release to itself; collateral still returns to the issuer.
        vm.prank(holder);
        account.release(holder, "");
        assertEq(nft.ownerOf(1), issuer, "collateral to issuer on expiry");
    }

    // ---- 8. canonical Actions token as collateral is refused, reverting the whole create ----

    function test_actionsCollateralRejectedAtCreate() public {
        // A1: a normal live covered order; its Actions token is a real, transferable token.
        nft.mint(issuer, 100);
        Order a1 = _covered(IERC721(address(nft)), 100, 1 ether, 10_000, 0);
        uint256 t1 = _id(a1);

        // Trying to escrow that Actions token as collateral: activation refuses it and, with no
        // Pending state, the whole create reverts, so no half-made order survives.
        bytes memory cfg = abi.encode(CoveredNFTPurchase.Config(IERC721(address(actions)), t1, 0, 0));
        vm.prank(issuer);
        actions.approve(address(covered), t1);
        vm.prank(issuer);
        vm.expectRevert(CoveredNFTPurchase.Unsupported.selector);
        market.create(_spec(address(covered), 0, cfg), address(0));
        // The Actions token never moved.
        assertEq(actions.ownerOf(t1), issuer, "collateral untouched");
    }

    // ---- 9. royalty above the issuer's cap reverts the whole create ----

    function test_royaltyTooHighRejectedAtCreate() public {
        rnft.mint(issuer, 1);
        rnft.setRoyalty(creator, 1000); // 10%
        // maxBps 500 (5%): royalty 1 ether > limit 0.5 ether.
        bytes memory cfg = abi.encode(CoveredNFTPurchase.Config(IERC721(address(rnft)), 1, 10 ether, 500));
        vm.prank(issuer);
        rnft.approve(address(covered), 1);
        vm.prank(issuer);
        vm.expectRevert(CoveredNFTPurchase.RoyaltyAboveLimit.selector);
        market.create(_spec(address(covered), 0, cfg), address(0));
        assertEq(rnft.ownerOf(1), issuer, "ordinary NFT untouched");
    }

    // ---- 10. a stranger cannot redirect the collateral away from the issuer ----

    function test_strangerCannotRedirectCollateral() public {
        nft.mint(issuer, 1);
        Order account = _covered(IERC721(address(nft)), 1, 1 ether, 10_000, 0);
        vm.prank(issuer);
        account.cancel(); // residual() == issuer
        // Stranger choosing itself as recipient: rejected by the order gate.
        vm.prank(attacker);
        vm.expectRevert(Order.Unauthorized.selector);
        account.release(attacker, "");
        assertEq(nft.ownerOf(1), address(account), "collateral retained");
        // A stranger may route release to the residual, but CoveredNFTPurchase ignores the
        // recipient and returns the collateral to the issuer who funded it, never the stranger.
        vm.prank(attacker);
        account.release(issuer, "");
        assertEq(nft.ownerOf(1), issuer, "collateral to the issuer, not the stranger");
    }

    // ---- 11. issuer buys the token back, cancels and recovers ----

    function test_issuerBuysBackCancelRecover() public {
        nft.mint(issuer, 7);
        Order account = _covered(IERC721(address(nft)), 7, 2 ether, 10_000, 0);
        // issuer sells the token to holder, then buys it back.
        vm.prank(issuer);
        actions.transferFrom(issuer, holder, _id(account));
        vm.prank(holder);
        actions.transferFrom(holder, issuer, _id(account));
        assertEq(actions.ownerOf(_id(account)), issuer);
        vm.prank(issuer);
        account.cancel();
        vm.prank(issuer);
        account.release(issuer, "");
        assertEq(nft.ownerOf(7), issuer);
    }

    // ---- 12. royalty snapshot unaffected by a later royalty change ----

    function test_royaltySnapshotFrozen() public {
        rnft.mint(issuer, 1);
        rnft.setRoyalty(creator, 500); // 5% at activation
        Order account = _covered(IERC721(address(rnft)), 1, 10 ether, 1000, 0);
        // Collection raises royalty and changes recipient after activation.
        rnft.setRoyalty(attacker, 1000);
        vm.prank(issuer);
        account.execute{value: 10 ether}(abi.encode(buyer));
        assertEq(account.creditOf(creator), 0.5 ether, "frozen royalty recipient+amount");
        assertEq(account.creditOf(attacker), 0, "new recipient gets nothing");
        assertEq(account.creditOf(issuer), 9.5 ether);
    }

    // ---- 13. credits survive termination; stranger releaseCredit; withdrawCredit redirect ----

    function test_creditsSurviveStrangerReleaseAndRedirect() public {
        rnft.mint(issuer, 1);
        rnft.setRoyalty(creator, 500);
        Order account = _covered(IERC721(address(rnft)), 1, 10 ether, 1000, 0);
        vm.prank(issuer);
        account.execute{value: 10 ether}(abi.encode(buyer));
        // Terminal (Completed), token burned, credits intact.
        assertEq(uint8(account.state()), uint8(OrderState.Completed));
        vm.expectRevert();
        actions.ownerOf(_id(account)); // burned
        // A stranger may pay a beneficiary; the destination is fixed to the beneficiary.
        uint256 creatorBefore = creator.balance;
        vm.prank(attacker);
        account.releaseCredit(creator);
        assertEq(creator.balance - creatorBefore, 0.5 ether);
        // The beneficiary redirects its own credit elsewhere.
        address sink = makeAddr("sink");
        vm.prank(issuer);
        account.withdrawCredit(sink);
        assertEq(sink.balance, 9.5 ether);
        assertEq(account.creditOf(issuer), 0);
        assertEq(account.totalCredits(), 0);
    }

    // ---- 14. post-termination recovery using only onchain reads ----

    function test_postBurnRecoveryFromReads() public {
        nft.mint(issuer, 5);
        Order account = _covered(IERC721(address(nft)), 5, 1 ether, 10_000, 0);
        vm.prank(issuer);
        account.cancel(); // burns the Actions token
        // Reconstruct recovery inputs purely from the order's code.
        CoveredNFTPurchase.Config memory c = abi.decode(account.config(), (CoveredNFTPurchase.Config));
        assertEq(address(c.nft), address(nft));
        assertEq(c.tokenId, 5);
        address r = account.residual();
        assertEq(r, issuer);
        vm.prank(r);
        account.release(r, "");
        assertEq(nft.ownerOf(5), issuer);
    }
}
