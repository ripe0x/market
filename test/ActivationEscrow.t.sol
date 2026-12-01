// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {IERC721Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";
import {Base} from "./utils/Base.sol";
import {TestNFT} from "./utils/Mocks.sol";
import {Market} from "../src/Market.sol";
import {Order, OrderSpec, OrderState, IAction} from "../src/Order.sol";
import {ActionBase} from "../actions/ActionBase.sol";
import {ExchangeAction} from "../actions/ExchangeAction.sol";
import {CoveredNFTPurchase} from "../actions/CoveredNFTPurchase.sol";

/// A collection that, while the action pulls its token into an order, tries every way back into
/// the system it can reach: the activating order's own entry points, the action's activation
/// hook, and a second creation that would pull someone else's approved token. It self-arms on the
/// first transfer into any Market order, so it needs no predicted address.
contract ReentrantNFT is TestNFT {
    Market immutable market;
    ExchangeAction immutable exchange;
    OrderSpec victimSpec;
    bytes targetConfig;
    bool armed;
    uint256 public succeeded;
    uint256 public attempted;

    constructor(Market m, ExchangeAction e) {
        market = m;
        exchange = e;
    }

    function arm(bytes memory cfg, OrderSpec memory victim) external {
        targetConfig = cfg;
        victimSpec = victim;
        armed = true;
    }

    function transferFrom(address from, address to, uint256 id) public override {
        if (armed && market.isOrder(to)) {
            armed = false;
            _try(to, abi.encodeCall(Order.execute, ("")));
            _try(to, abi.encodeCall(Order.cancel, ()));
            _try(to, abi.encodeCall(Order.finalizeExpiry, ()));
            _try(to, abi.encodeCall(Order.release, (address(this), "")));
            _try(address(exchange), abi.encodeCall(ExchangeAction.onActivate, (to, targetConfig)));
            _try(address(market), abi.encodeCall(Market.create, (victimSpec, address(0))));
        }
        super.transferFrom(from, to, id);
    }

    function _try(address to, bytes memory data) private {
        ++attempted;
        (bool ok,) = to.call(data);
        if (ok) ++succeeded;
    }
}

/// A collection that sends the token somewhere other than the requested order.
contract DivertingNFT is TestNFT {
    address immutable sink;

    constructor(address sink_) {
        sink = sink_;
    }

    function transferFrom(address from, address, uint256 id) public override {
        super.transferFrom(from, sink, id);
    }
}

/// Hostile action: during its own order's activation, tries to drive ExchangeAction's hook for a
/// victim's live ExchangeAction order and to re-activate that order.
contract HostileAction is IAction {
    ExchangeAction ex;
    address victim;
    bytes victimCfg;
    uint256 public succeeded;

    constructor(ExchangeAction e) {
        ex = e;
    }

    function arm(address v, bytes memory c) external {
        victim = v;
        victimCfg = c;
    }

    function onActivate(address, bytes calldata) external returns (bytes memory) {
        (bool a,) = address(ex).call(abi.encodeCall(ExchangeAction.onActivate, (victim, victimCfg)));
        (bool b,) = victim.call(abi.encodeCall(Order.activate, (address(this))));
        if (a) ++succeeded;
        if (b) ++succeeded;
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

/// Activation moves the issuer's own named token into its own order with the approval the issuer
/// granted the action (D513). Every other route to that approval must fail, and a failed
/// activation must leave the token where it was.
contract ActivationEscrowTest is Base {
    uint256 constant ID = 42;

    function _saleSpec(address token, uint256 id, uint16 maxFeeBps) internal view returns (OrderSpec memory) {
        bytes memory cfg = abi.encode(
            ExchangeAction.SaleConfig(ExchangeAction.Side.Sale, TestNFT(token), id, _fixed(1 ether), maxFeeBps, 10_000)
        );
        return _spec(address(exchange), 0, cfg);
    }

    // ---- the one-transaction listing ----

    function test_approveAll_listsInOneCall() public {
        nft.mint(seller, ID);
        vm.prank(seller);
        nft.setApprovalForAll(address(exchange), true);
        Order o = _create(seller, _saleSpec(address(nft), ID, 100), 0);
        assertEq(nft.ownerOf(ID), address(o), "escrowed");
        assertTrue(o.isLive(), "live");
        assertEq(abi.decode(o.activationTerms(), (uint256)), 100, "fee snapshot");
    }

    function test_perTokenApproval_listsInOneCall() public {
        nft.mint(seller, ID);
        vm.prank(seller);
        nft.approve(address(exchange), ID);
        Order o = _create(seller, _saleSpec(address(nft), ID, 100), 0);
        assertEq(nft.ownerOf(ID), address(o));
        assertTrue(o.isLive());
    }

    function test_noApproval_revertsAndCreatesNothing() public {
        nft.mint(seller, ID);
        vm.prank(seller);
        vm.expectRevert(
            abi.encodeWithSelector(IERC721Errors.ERC721InsufficientApproval.selector, address(exchange), ID)
        );
        market.create(_saleSpec(address(nft), ID, 100), address(0));
        assertEq(nft.ownerOf(ID), seller, "token untouched");
    }

    /// The listing made in one call sells and settles like any other.
    function test_pulledListing_sells() public {
        nft.mint(seller, ID);
        vm.prank(seller);
        nft.setApprovalForAll(address(exchange), true);
        Order o = _create(seller, _saleSpec(address(nft), ID, 100), 0);
        uint256 before = seller.balance;
        vm.prank(buyer);
        o.execute{value: 1 ether}(abi.encode(buyer, uint256(1 ether), uint64(0)));
        assertEq(nft.ownerOf(ID), buyer);
        assertEq(seller.balance - before, 0.99 ether, "proceeds = price - 1% fee");
        assertEq(treasury.balance, 0.01 ether, "fee");
    }

    /// Canceled after a one-call listing, the token comes back through the usual release.
    function test_pulledListing_cancelAndRelease() public {
        nft.mint(seller, ID);
        vm.prank(seller);
        nft.setApprovalForAll(address(exchange), true);
        Order o = _create(seller, _saleSpec(address(nft), ID, 100), 0);
        vm.startPrank(seller);
        o.cancel();
        o.release(seller, "");
        vm.stopPrank();
        assertEq(nft.ownerOf(ID), seller);
    }

    // ---- nobody else's token (D513: only the issuer's own token) ----

    /// A victim who approved the action cannot have a token pulled by someone else's order: the
    /// pull takes only from the order's issuer, never using another account's approval.
    function test_strangerCannotPullApprovedToken() public {
        nft.mint(seller, ID);
        vm.prank(seller);
        nft.setApprovalForAll(address(exchange), true);
        vm.prank(attacker);
        vm.expectRevert(ActionBase.NotEscrowed.selector);
        market.create(_saleSpec(address(nft), ID, 100), address(0)); // issuer = attacker
        assertEq(nft.ownerOf(ID), seller);
    }

    /// Nor through the many-call entry point.
    function test_strangerCannotPullThroughMany() public {
        nft.mint(seller, ID);
        vm.prank(seller);
        nft.setApprovalForAll(address(exchange), true);
        OrderSpec[] memory specs = new OrderSpec[](1);
        specs[0] = _saleSpec(address(nft), ID, 100);
        vm.prank(attacker);
        vm.expectRevert(ActionBase.NotEscrowed.selector);
        market.createMany(specs, address(0));
        assertEq(nft.ownerOf(ID), seller);
    }

    /// A token held by someone other than the issuer is never pulled, even if its holder approved
    /// the action.
    function test_holderOtherThanIssuer_notPulled() public {
        nft.mint(buyer, ID);
        vm.prank(buyer);
        nft.setApprovalForAll(address(exchange), true);
        vm.prank(seller);
        vm.expectRevert(ActionBase.NotEscrowed.selector);
        market.create(_saleSpec(address(nft), ID, 100), address(0));
        assertEq(nft.ownerOf(ID), buyer);
    }

    /// An ERC721 operator of the issuer still cannot have the issuer's token pulled into a
    /// stranger's order: the pull uses the order issuer's identity, not an operator approval.
    function test_operatorCannotPullOwnersToken() public {
        nft.mint(seller, 1);
        vm.startPrank(seller);
        nft.setApprovalForAll(address(exchange), true);
        nft.setApprovalForAll(attacker, true); // attacker is a full ERC721 operator for seller
        vm.stopPrank();
        vm.prank(attacker);
        vm.expectRevert(ActionBase.NotEscrowed.selector);
        market.create(_saleSpec(address(nft), 1, 100), address(0));
        assertEq(nft.ownerOf(1), seller);
    }

    /// The activation hook answers nobody but the genuine activating order.
    function test_directHookCall_refused() public {
        nft.mint(seller, ID);
        vm.prank(seller);
        nft.approve(address(exchange), ID);
        OrderSpec memory spec = _saleSpec(address(nft), ID, 100);
        Order o = _create(seller, spec, 0); // live; token already escrowed
        vm.prank(attacker);
        vm.expectRevert(ActionBase.NotAuthorized.selector);
        exchange.onActivate(address(o), spec.config);
        vm.prank(address(o));
        vm.expectRevert(ActionBase.NotAuthorized.selector);
        exchange.onActivate(address(o), spec.config);
        assertEq(nft.ownerOf(ID), address(o));
    }

    // ---- failed activation undoes the pull ----

    /// Covered royalty is checked after the pull; rejecting it leaves the NFT with the issuer.
    function test_rejectedAfterPull_tokenStays() public {
        rnft.mint(issuer, ID);
        rnft.setRoyalty(artist, 1000);
        vm.prank(issuer);
        rnft.setApprovalForAll(address(covered), true);
        OrderSpec memory spec = _spec(address(covered), 0, _coveredConfig(address(rnft), ID, 1 ether, 500));
        vm.prank(issuer);
        vm.expectRevert(CoveredNFTPurchase.RoyaltyAboveLimit.selector);
        market.create(spec, address(0));
        assertEq(rnft.ownerOf(ID), issuer);
    }

    function test_feeAboveCap_tokenStays() public {
        nft.mint(seller, ID);
        vm.prank(seller);
        nft.setApprovalForAll(address(exchange), true);
        vm.prank(seller);
        vm.expectRevert(abi.encodeWithSelector(ExchangeAction.FeeAboveMax.selector, 100, 50));
        market.create(_saleSpec(address(nft), ID, 50), address(0));
        assertEq(nft.ownerOf(ID), seller);
    }

    // ---- covered rights and Actions tokens ----

    function test_coveredRight_issuedInOneCall() public {
        nft.mint(issuer, ID);
        vm.prank(issuer);
        nft.setApprovalForAll(address(covered), true);
        OrderSpec memory spec = _spec(address(covered), 0, _coveredConfig(address(nft), ID, 1 ether, 10_000));
        vm.prank(issuer);
        Order o = market.create(spec, address(0));
        assertEq(nft.ownerOf(ID), address(o));
        assertEq(actions.ownerOf(_id(o)), issuer, "right minted to issuer");
    }

    /// Reselling a held right: the Actions token is pulled into the resale order.
    function test_actionsTokenResale_pulled() public {
        nft.mint(issuer, ID);
        Order right = _issueCovered(address(nft), ID, 1 ether, 0);
        vm.prank(issuer);
        actions.setApprovalForAll(address(exchange), true);
        Order sale = _create(issuer, _saleSpec(address(actions), _id(right), 100), 0);
        assertEq(actions.ownerOf(_id(right)), address(sale));
        assertTrue(sale.isLive());
    }

    // ---- hostile collections ----

    function test_reentrantCollection_getsNothing() public {
        ReentrantNFT bad = new ReentrantNFT(market, exchange);
        bad.mint(seller, ID);
        nft.mint(buyer, 5);
        vm.prank(buyer);
        nft.setApprovalForAll(address(exchange), true);
        vm.prank(seller);
        bad.setApprovalForAll(address(exchange), true);

        OrderSpec memory spec = _saleSpec(address(bad), ID, 100);
        // the victim spec a reentrant create would try: a sale of the buyer's approved token.
        bad.arm(spec.config, _saleSpec(address(nft), 5, 100));
        Order o = _create(seller, spec, 0);

        assertEq(bad.attempted(), 6);
        assertEq(bad.succeeded(), 0, "no re-entry succeeded");
        assertTrue(o.isLive());
        assertEq(bad.ownerOf(ID), address(o));
        assertEq(nft.ownerOf(5), buyer, "victim's approved token untouched");
    }

    function test_divertingCollection_reverts() public {
        DivertingNFT bad = new DivertingNFT(attacker);
        bad.mint(seller, ID);
        vm.prank(seller);
        bad.setApprovalForAll(address(exchange), true);
        vm.prank(seller);
        vm.expectRevert(ActionBase.NotEscrowed.selector);
        market.create(_saleSpec(address(bad), ID, 100), address(0));
        assertEq(bad.ownerOf(ID), seller);
    }

    function test_hostileActionCannotDriveVictimOrder() public {
        nft.mint(seller, 2);
        vm.prank(seller);
        nft.setApprovalForAll(address(exchange), true);
        OrderSpec memory vs = _saleSpec(address(nft), 2, 100);
        Order victim = _create(seller, vs, 0); // live, token escrowed

        HostileAction h = new HostileAction(exchange);
        h.arm(address(victim), vs.config);
        vm.prank(attacker);
        market.create(_spec(address(h), 0, hex"01"), address(0));
        assertEq(h.succeeded(), 0);
        assertEq(nft.ownerOf(2), address(victim), "victim still holds its escrowed token");
        assertTrue(victim.isLive());
    }

    // ---- createMany ----

    function test_createMany_listsAllToGivenOwner() public {
        for (uint256 i; i < 3; ++i) nft.mint(seller, 100 + i);
        vm.prank(seller);
        nft.setApprovalForAll(address(exchange), true);
        address owner = makeAddr("manyOwner");
        OrderSpec[] memory specs = new OrderSpec[](3);
        for (uint256 i; i < 3; ++i) specs[i] = _saleSpec(address(nft), 100 + i, 100);
        vm.prank(seller);
        Order[] memory orders = market.createMany(specs, owner);
        assertEq(orders.length, 3);
        for (uint256 i; i < 3; ++i) {
            assertEq(nft.ownerOf(100 + i), address(orders[i]), "escrowed");
            assertTrue(orders[i].isLive());
            assertEq(orders[i].issuer(), seller, "issuer is the caller");
            assertEq(actions.ownerOf(_id(orders[i])), owner, "minted to the given owner, not the issuer");
        }
    }

    /// All or nothing: one unescrowable spec reverts the whole batch and leaves every token put.
    function test_createMany_allOrNothing() public {
        for (uint256 i; i < 3; ++i) nft.mint(seller, 100 + i);
        nft.mint(buyer, 103); // the 4th token is not the issuer's
        vm.prank(seller);
        nft.setApprovalForAll(address(exchange), true);
        OrderSpec[] memory specs = new OrderSpec[](4);
        for (uint256 i; i < 4; ++i) specs[i] = _saleSpec(address(nft), 100 + i, 100);
        vm.prank(seller);
        vm.expectRevert(ActionBase.NotEscrowed.selector);
        market.createMany(specs, address(0));
        for (uint256 i; i < 3; ++i) assertEq(nft.ownerOf(100 + i), seller, "rolled back");
        assertEq(nft.ownerOf(103), buyer);
    }

    function test_createMany_rejectsEth() public {
        OrderSpec[] memory specs = new OrderSpec[](1);
        specs[0] = _saleSpec(address(nft), 100, 100);
        vm.prank(seller);
        (bool ok,) = address(market).call{value: 1}(abi.encodeCall(Market.createMany, (specs, address(0))));
        assertFalse(ok, "non-payable");
    }

    // ---- covered round trips: collateral always returns to the issuer ----

    function test_coveredPull_expiry_release_roundTrip() public {
        nft.mint(issuer, 3);
        vm.prank(issuer);
        nft.setApprovalForAll(address(covered), true);
        OrderSpec memory spec =
            _spec(address(covered), uint64(block.timestamp + 100), _coveredConfig(address(nft), 3, 1 ether, 10_000));
        vm.prank(issuer);
        Order o = market.create(spec, address(0));
        assertEq(nft.ownerOf(3), address(o));
        vm.prank(issuer);
        actions.transferFrom(issuer, holder, _id(o));
        skip(200);
        o.finalizeExpiry(); // ending owner is the holder
        // the holder (residual) triggers release; the collateral still returns to the issuer.
        vm.prank(holder);
        o.release(holder, "");
        assertEq(nft.ownerOf(3), issuer, "issuer recovers after expiry");
        assertEq(actions.balanceOf(holder), 0);
    }

    function test_coveredPull_ownerCancel_release() public {
        nft.mint(issuer, 4);
        vm.prank(issuer);
        nft.setApprovalForAll(address(covered), true);
        OrderSpec memory spec = _spec(address(covered), 0, _coveredConfig(address(nft), 4, 1 ether, 10_000));
        vm.prank(issuer);
        Order o = market.create(spec, address(0));
        vm.prank(issuer);
        actions.transferFrom(issuer, holder, _id(o));

        // a stranger can neither cancel nor release
        vm.prank(attacker);
        vm.expectRevert(Order.Unauthorized.selector);
        o.cancel();
        // the holder now owns the order and cancels it
        vm.prank(holder);
        o.cancel();
        vm.prank(attacker);
        vm.expectRevert(Order.Unauthorized.selector);
        o.release(attacker, "");
        // release returns the collateral to the issuer, never to the holder
        vm.prank(holder);
        o.release(holder, "");
        assertEq(nft.ownerOf(4), issuer);
    }
}
