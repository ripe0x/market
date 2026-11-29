// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {IERC721Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";
import {Base} from "./utils/Base.sol";
import {TestNFT, RoyaltyNFT} from "./utils/Mocks.sol";
import {Market} from "../src/Market.sol";
import {Admission, Order, OrderSpec, OrderState, IAction} from "../src/Order.sol";
import {ActionBase} from "../actions/ActionBase.sol";
import {ExchangeAction} from "../actions/ExchangeAction.sol";
import {CoveredNFTPurchase} from "../actions/CoveredNFTPurchase.sol";

/// A collection that, while the action pulls its token into an order, tries every way back into
/// the system it can reach: the activating order's own entry points, the action's activation
/// hook, and a second activation that would pull someone else's approved token.
contract ReentrantNFT is TestNFT {
    Market immutable market;
    ExchangeAction immutable exchange;
    address target;
    bytes targetConfig;
    OrderSpec victimSpec;
    bool armed;
    uint256 public succeeded;
    uint256 public attempted;

    constructor(Market m, ExchangeAction e) {
        market = m;
        exchange = e;
    }

    function arm(address order, bytes memory cfg, OrderSpec memory victim) external {
        target = order;
        targetConfig = cfg;
        victimSpec = victim;
        armed = true;
    }

    function transferFrom(address from, address to, uint256 id) public override {
        if (armed && to == target) {
            armed = false;
            _try(target, abi.encodeCall(Order.activate, ()));
            _try(target, abi.encodeCall(Order.cancel, ()));
            _try(target, abi.encodeCall(Order.finalizeExpiry, ()));
            _try(target, abi.encodeCall(Order.release, (address(this), "")));
            _try(address(exchange), abi.encodeCall(ExchangeAction.onActivate, (target, targetConfig)));
            _try(address(market), abi.encodeCall(Market.createAndActivate, (victimSpec, bytes32(uint256(7)))));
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

/// Hostile action: during its own order's activation, tries to drive ExchangeAction's hook for
/// a victim's pending ExchangeAction order and to activate that order.
contract HostileAction is IAction {
    ExchangeAction ex;
    address victim;
    bytes victimCfg;
    uint256 public succeeded;
    constructor(ExchangeAction e) { ex = e; }
    function arm(address v, bytes memory c) external { victim = v; victimCfg = c; }
    function onActivate(address, bytes calldata) external returns (bytes memory) {
        (bool a,) = address(ex).call(abi.encodeCall(ExchangeAction.onActivate, (victim, victimCfg)));
        (bool b,) = victim.call(abi.encodeCall(Order.activate, ()));
        if (a) ++succeeded;
        if (b) ++succeeded;
        return "";
    }
    function onExecute(address, uint256, bytes calldata, bytes calldata, bytes calldata) external pure returns (bool, bytes memory) { return (true, ""); }
    function onRelease(address, address, bytes calldata, bytes calldata, bytes calldata) external pure returns (bytes memory) { return ""; }
}

/// Activation moves the issuer's own named token into its own order with the approval the issuer
/// granted the action (D513). Every other route to that approval must fail, and a failed
/// activation must leave the token where it was.
contract ActivationEscrowTest is Base {
    uint256 constant ID = 42;

    function _sale(address who, address token, uint256 id, uint16 maxFeeBps) internal view returns (OrderSpec memory) {
        bytes memory cfg = abi.encode(
            ExchangeAction.Config(
                ExchangeAction.Side.Sale,
                TestNFT(token),
                _fixed(1 ether),
                maxFeeBps,
                abi.encode(ExchangeAction.SaleTerms(id, who, 10_000))
            )
        );
        return _spec(address(exchange), Admission.Public, 0, who, cfg);
    }

    function _listInOne(address who, OrderSpec memory spec, bytes32 s) internal returns (Order o) {
        vm.prank(who);
        o = market.createAndActivate(spec, s);
    }

    // ---- the one-transaction listing ----

    function test_approveAll_listsInOneCall() public {
        nft.mint(seller, ID);
        vm.prank(seller);
        nft.setApprovalForAll(address(exchange), true);
        Order o = _listInOne(seller, _sale(seller, address(nft), ID, 100), bytes32(uint256(1)));
        assertEq(nft.ownerOf(ID), address(o), "escrowed");
        assertTrue(o.isLive(), "live");
        assertEq(abi.decode(o.activationTerms(), (uint256)), 100, "fee snapshot");
    }

    function test_perTokenApproval_listsInOneCall() public {
        nft.mint(seller, ID);
        vm.prank(seller);
        nft.approve(address(exchange), ID);
        Order o = _listInOne(seller, _sale(seller, address(nft), ID, 100), bytes32(uint256(1)));
        assertEq(nft.ownerOf(ID), address(o));
        assertTrue(o.isLive());
    }

    function test_noApproval_revertsAndCreatesNothing() public {
        nft.mint(seller, ID);
        OrderSpec memory spec = _sale(seller, address(nft), ID, 100);
        address predicted = market.orderAddress(seller, spec, bytes32(uint256(1)));
        vm.prank(seller);
        vm.expectRevert(
            abi.encodeWithSelector(IERC721Errors.ERC721InsufficientApproval.selector, address(exchange), ID)
        );
        market.createAndActivate(spec, bytes32(uint256(1)));
        assertEq(nft.ownerOf(ID), seller);
        assertEq(predicted.code.length, 0, "no order deployed");
    }

    /// The three-step path needs no approval: the order already holds the token.
    function test_alreadyEscrowed_needsNoApproval() public {
        _listSale(seller, ID, 1 ether);
        assertFalse(nft.isApprovedForAll(seller, address(exchange)));
    }

    /// The listing made in one call sells and settles like any other.
    function test_pulledListing_sells() public {
        nft.mint(seller, ID);
        vm.prank(seller);
        nft.setApprovalForAll(address(exchange), true);
        Order o = _listInOne(seller, _sale(seller, address(nft), ID, 100), bytes32(uint256(1)));
        uint256 before = seller.balance;
        vm.prank(buyer);
        o.execute{value: 1 ether}(abi.encode(buyer, 1 ether, uint64(0)));
        assertEq(nft.ownerOf(ID), buyer);
        assertEq(seller.balance - before, 0.99 ether, "proceeds = price - 1% fee");
        assertEq(treasury.balance, 0.01 ether, "fee");
    }

    /// Canceled after a one-call listing, the token comes back through the usual release.
    function test_pulledListing_cancelAndRelease() public {
        nft.mint(seller, ID);
        vm.prank(seller);
        nft.setApprovalForAll(address(exchange), true);
        Order o = _listInOne(seller, _sale(seller, address(nft), ID, 100), bytes32(uint256(1)));
        vm.startPrank(seller);
        o.cancel();
        o.release(seller, "");
        vm.stopPrank();
        assertEq(nft.ownerOf(ID), seller);
    }

    // ---- nobody else's token ----

    /// A victim who approved the action for bids cannot have a token pulled by someone else's
    /// order: the pull takes only from the order's issuer.
    function test_strangerCannotPullApprovedToken() public {
        nft.mint(seller, ID);
        vm.prank(seller);
        nft.setApprovalForAll(address(exchange), true);
        vm.prank(attacker);
        vm.expectRevert(ActionBase.NotEscrowed.selector);
        market.createAndActivate(_sale(attacker, address(nft), ID, 100), bytes32(uint256(1)));
        assertEq(nft.ownerOf(ID), seller);
    }

    /// Nor through the many-call entry point.
    function test_strangerCannotPullThroughMany() public {
        nft.mint(seller, ID);
        vm.prank(seller);
        nft.setApprovalForAll(address(exchange), true);
        OrderSpec[] memory specs = new OrderSpec[](1);
        specs[0] = _sale(attacker, address(nft), ID, 100);
        bytes32[] memory salts = new bytes32[](1);
        vm.prank(attacker);
        vm.expectRevert(ActionBase.NotEscrowed.selector);
        market.createAndActivateMany(specs, salts);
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
        market.createAndActivate(_sale(seller, address(nft), ID, 100), bytes32(uint256(1)));
        assertEq(nft.ownerOf(ID), buyer);
    }

    /// The activation hook answers nobody but the genuine activating order.
    function test_directHookCall_refused() public {
        nft.mint(seller, ID);
        vm.prank(seller);
        nft.setApprovalForAll(address(exchange), true);
        OrderSpec memory spec = _sale(seller, address(nft), ID, 100);
        Order o = _create(seller, spec, 0);
        vm.prank(attacker);
        vm.expectRevert(ActionBase.NotAuthorized.selector);
        exchange.onActivate(address(o), spec.config);
        vm.prank(address(o));
        vm.expectRevert(ActionBase.NotAuthorized.selector);
        exchange.onActivate(address(o), spec.config);
        assertEq(nft.ownerOf(ID), seller);
    }

    /// Only the issuer activates; a stranger cannot trigger the issuer's pull on its Pending order.
    function test_strangerCannotActivateIssuersOrder() public {
        nft.mint(seller, ID);
        vm.prank(seller);
        nft.setApprovalForAll(address(exchange), true);
        Order o = _create(seller, _sale(seller, address(nft), ID, 100), 0);
        vm.prank(attacker);
        vm.expectRevert(Order.Unauthorized.selector);
        o.activate();
        assertEq(nft.ownerOf(ID), seller);
    }

    // ---- failed activation undoes the pull ----

    /// Covered royalty is checked after the pull; rejecting it leaves the NFT with the issuer.
    function test_rejectedAfterPull_tokenStays() public {
        rnft.mint(issuer, ID);
        rnft.setRoyalty(artist, 1000);
        vm.prank(issuer);
        rnft.setApprovalForAll(address(covered), true);
        OrderSpec memory spec = _spec(
            address(covered), Admission.Holder, 0, issuer, _coveredConfig(address(rnft), ID, 1 ether, issuer, 500)
        );
        vm.prank(issuer);
        vm.expectRevert(CoveredNFTPurchase.RoyaltyAboveLimit.selector);
        market.createAndActivate(spec, bytes32(uint256(1)));
        assertEq(rnft.ownerOf(ID), issuer);
    }

    function test_feeAboveCap_tokenStays() public {
        nft.mint(seller, ID);
        vm.prank(seller);
        nft.setApprovalForAll(address(exchange), true);
        vm.prank(seller);
        vm.expectRevert(abi.encodeWithSelector(ExchangeAction.FeeAboveMax.selector, 100, 50));
        market.createAndActivate(_sale(seller, address(nft), ID, 50), bytes32(uint256(1)));
        assertEq(nft.ownerOf(ID), seller);
    }

    // ---- covered rights and Actions tokens ----

    function test_coveredRight_issuedInOneCall() public {
        nft.mint(issuer, ID);
        vm.prank(issuer);
        nft.setApprovalForAll(address(covered), true);
        OrderSpec memory spec =
            _spec(address(covered), Admission.Holder, 0, issuer, _coveredConfig(address(nft), ID, 1 ether, issuer, 10_000));
        vm.prank(issuer);
        Order o = market.createAndActivate(spec, bytes32(uint256(1)));
        assertEq(nft.ownerOf(ID), address(o));
        assertEq(actions.ownerOf(_id(o)), issuer, "right minted to issuer");
    }

    /// Reselling a held right: the Actions token is pulled into the resale order.
    function test_actionsTokenResale_pulled() public {
        nft.mint(issuer, ID);
        Order right = _issueCovered(address(nft), ID, 1 ether, 0);
        vm.prank(issuer);
        actions.setApprovalForAll(address(exchange), true);
        Order sale = _listInOne(issuer, _sale(issuer, address(actions), _id(right), 100), bytes32(uint256(9)));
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

        OrderSpec memory spec = _sale(seller, address(bad), ID, 100);
        bytes32 s = bytes32(uint256(1));
        address predicted = market.orderAddress(seller, spec, s);
        bad.arm(predicted, spec.config, _sale(address(bad), address(nft), 5, 100));
        Order o = _listInOne(seller, spec, s);

        assertEq(bad.attempted(), 6);
        assertEq(bad.succeeded(), 0, "no re-entry succeeded");
        assertEq(address(o), predicted);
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
        market.createAndActivate(_sale(seller, address(bad), ID, 100), bytes32(uint256(1)));
        assertEq(bad.ownerOf(ID), seller);
    }

    // ---- many ----

    function _many(address who, uint256 n, uint256 firstId) internal view returns (OrderSpec[] memory specs, bytes32[] memory salts) {
        specs = new OrderSpec[](n);
        salts = new bytes32[](n);
        for (uint256 i; i < n; ++i) {
            specs[i] = _sale(who, address(nft), firstId + i, 100);
            salts[i] = bytes32(firstId + i);
        }
    }

    function test_many_listsAll() public {
        for (uint256 i; i < 5; ++i) nft.mint(seller, 100 + i);
        vm.prank(seller);
        nft.setApprovalForAll(address(exchange), true);
        (OrderSpec[] memory specs, bytes32[] memory salts) = _many(seller, 5, 100);
        vm.prank(seller);
        Order[] memory orders = market.createAndActivateMany(specs, salts);
        assertEq(orders.length, 5);
        for (uint256 i; i < 5; ++i) {
            assertEq(address(orders[i]), market.orderAddress(seller, specs[i], salts[i]));
            assertEq(nft.ownerOf(100 + i), address(orders[i]));
            assertTrue(orders[i].isLive());
            assertEq(orders[i].issuer(), seller);
        }
    }

    function test_many_allOrNothing() public {
        for (uint256 i; i < 3; ++i) nft.mint(seller, 100 + i);
        nft.mint(buyer, 103);
        vm.prank(seller);
        nft.setApprovalForAll(address(exchange), true);
        (OrderSpec[] memory specs, bytes32[] memory salts) = _many(seller, 4, 100);
        vm.prank(seller);
        vm.expectRevert(ActionBase.NotEscrowed.selector);
        market.createAndActivateMany(specs, salts);
        for (uint256 i; i < 3; ++i) {
            assertEq(nft.ownerOf(100 + i), seller);
            assertEq(market.orderAddress(seller, specs[i], salts[i]).code.length, 0);
        }
    }

    function test_many_lengthMismatch() public {
        (OrderSpec[] memory specs,) = _many(seller, 2, 100);
        vm.prank(seller);
        vm.expectRevert(Market.LengthMismatch.selector);
        market.createAndActivateMany(specs, new bytes32[](1));
    }

    function test_many_rejectsEth() public {
        (OrderSpec[] memory specs, bytes32[] memory salts) = _many(seller, 1, 100);
        vm.prank(seller);
        (bool ok,) = address(market).call{value: 1}(abi.encodeCall(Market.createAndActivateMany, (specs, salts)));
        assertFalse(ok, "non-payable");
    }

    function _saleSpec(address who, uint256 id, uint64 deadline) internal view returns (OrderSpec memory) {
        return _spec(address(exchange), Admission.Public, deadline, who, _saleConfig(address(nft), id, _fixed(1 ether), who, 10_000));
    }

    // ---- from the independent review: operators, a hostile action, covered round trips ----

    function test_operatorCannotPullOwnersToken() public {
        nft.mint(seller, 1);
        vm.startPrank(seller);
        nft.setApprovalForAll(address(exchange), true);
        nft.setApprovalForAll(attacker, true); // attacker is a full ERC721 operator for seller
        vm.stopPrank();
        vm.prank(attacker);
        vm.expectRevert(ActionBase.NotEscrowed.selector);
        market.createAndActivate(_saleSpec(attacker, 1, 0), bytes32(uint256(1)));
        assertEq(nft.ownerOf(1), seller);
    }

    function test_hostileActionCannotDriveVictimActivation() public {
        nft.mint(seller, 2);
        vm.prank(seller);
        nft.setApprovalForAll(address(exchange), true);
        OrderSpec memory vs = _saleSpec(seller, 2, 0);
        vm.prank(seller);
        Order victim = market.create(vs, bytes32(uint256(5)));
        HostileAction h = new HostileAction(exchange);
        h.arm(address(victim), vs.config);
        vm.prank(attacker);
        market.createAndActivate(_spec(address(h), Admission.Public, 0, attacker, hex"01"), bytes32(uint256(6)));
        assertEq(h.succeeded(), 0);
        assertEq(nft.ownerOf(2), seller);
        assertEq(uint8(victim.state()), uint8(OrderState.Pending));
    }

    function test_coveredPull_expiry_release_roundTrip() public {
        nft.mint(issuer, 3);
        vm.prank(issuer);
        nft.setApprovalForAll(address(covered), true);
        OrderSpec memory spec = _spec(address(covered), Admission.Holder, uint64(block.timestamp + 100), issuer, _coveredConfig(address(nft), 3, 1 ether, issuer, 10_000));
        vm.prank(issuer);
        Order o = market.createAndActivate(spec, bytes32(uint256(1)));
        assertEq(nft.ownerOf(3), address(o));
        vm.prank(issuer);
        actions.transferFrom(issuer, holder, _id(o));
        skip(200);
        o.finalizeExpiry();
        vm.prank(issuer);
        o.release(issuer, "");
        assertEq(nft.ownerOf(3), issuer, "issuer recovers after expiry");
        assertEq(actions.balanceOf(holder), 0);
    }

    function test_coveredPull_holderSurrender_release() public {
        nft.mint(issuer, 4);
        vm.prank(issuer);
        nft.setApprovalForAll(address(covered), true);
        OrderSpec memory spec = _spec(address(covered), Admission.Holder, 0, issuer, _coveredConfig(address(nft), 4, 1 ether, issuer, 10_000));
        vm.prank(issuer);
        Order o = market.createAndActivate(spec, bytes32(uint256(1)));
        vm.prank(issuer);
        actions.transferFrom(issuer, holder, _id(o));
        vm.prank(attacker);
        vm.expectRevert();
        o.release(attacker, "");
        vm.prank(holder);
        o.surrender();
        vm.prank(attacker);
        vm.expectRevert();
        o.release(issuer, ""); // stranger to residual: action refuses non-residual actor
        vm.prank(issuer);
        o.release(issuer, "");
        assertEq(nft.ownerOf(4), issuer);
    }
}
