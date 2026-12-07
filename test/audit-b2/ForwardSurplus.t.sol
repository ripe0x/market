// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Base} from "../utils/Base.sol";
import {ActionBase} from "../../actions/ActionBase.sol";
import {ExchangeAction} from "../../actions/ExchangeAction.sol";
import {Market} from "../../src/Market.sol";
import {Actions} from "../../src/Actions.sol";
import {Order, OrderState, Phase} from "../../src/Order.sol";
import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";

/// A collection accepted by ExchangeAction. It forwards an already ended inner order while
/// ExchangeAction calls transferFrom from the outer sale's account.
contract ForwardingNFT is ERC721 {
    Order public inner;
    Order public outer;
    bool public forwarded;

    constructor() ERC721("Forwarding", "FWD") {}

    function mint(address to, uint256 id) external {
        _mint(to, id);
    }

    function configure(Order inner_, Order outer_) external {
        inner = inner_;
        outer = outer_;
    }

    function transferFrom(address from, address to, uint256 id) public override {
        if (from == address(outer) && address(inner) != address(0)) {
            require(block.basefee == 1 gwei && tx.gasprice == 2 gwei, "fee context");
            require(outer.phase() == Phase.Executing, "outer phase");
            forwarded = true;
            inner.forwardSurplus();
        }
        super.transferFrom(from, to, id);
    }
}

/// A real, caller-selected action. It can escrow a named Actions token from its issuer at
/// activation (the only legal way one order comes to hold another order's Actions token), credit
/// an execution's beneficiary and, when instructed, make an ended inner order forward to this
/// order during execute or release.
contract ForwardProbeAction is ActionBase {
    struct Terms {
        address beneficiary;
        uint256 credit;
        bool complete;
        /// Actions token id escrowed into this order at activation; zero escrows nothing.
        uint256 escrowId;
    }

    constructor(Market market_) ActionBase(market_) {}

    function onActivate(address order, bytes calldata config) external returns (bytes memory) {
        Order o = _activating(order);
        require(block.basefee == 1 gwei && tx.gasprice == 2 gwei, "fee context");
        uint256 escrowId = abi.decode(config, (Terms)).escrowId;
        if (escrowId != 0) _escrow(o, IERC721(address(o.actions())), escrowId);
        return "";
    }

    function onExecute(address actor, uint256 value, bytes calldata config, bytes calldata terms, bytes calldata input)
        external
        returns (bool, bytes memory)
    {
        Order order = _executing(actor, value, config, terms);
        require(block.basefee == 1 gwei && tx.gasprice == 2 gwei, "fee context");
        Terms memory t = abi.decode(config, (Terms));
        if (t.credit != 0) order.credit(t.beneficiary, t.credit);
        if (input.length != 0) {
            (Order inner, address payout, uint256 amount) = abi.decode(input, (Order, address, uint256));
            if (address(inner) != address(0)) inner.forwardSurplus();
            if (amount != 0) order.call(payout, amount, "");
        }
        return (t.complete, "");
    }

    function onRelease(
        address actor,
        address recipient,
        bytes calldata config,
        bytes calldata terms,
        bytes calldata input
    ) external returns (bytes memory) {
        _releasing(actor, recipient, config, terms);
        require(block.basefee == 1 gwei && tx.gasprice == 2 gwei, "fee context");
        if (input.length != 0) abi.decode(input, (Order)).forwardSurplus();
        return "";
    }
}

contract ForwardSurplusD522Test is Base {
    ForwardProbeAction probe;

    function setUp() public override {
        super.setUp();
        vm.fee(1 gwei);
        vm.txGasPrice(2 gwei);
        probe = new ForwardProbeAction(market);
    }

    function _probe(address issuer_, address owner_, uint256 funding, uint64 end, uint256 credit, address beneficiary)
        internal
        returns (Order order)
    {
        bytes memory terms = abi.encode(ForwardProbeAction.Terms(beneficiary, credit, true, 0));
        vm.prank(issuer_);
        order = market.create{value: funding}(_spec(address(probe), end, terms), owner_);
    }

    /// Creates an outer probe owned by `issuer_` that escrows `escrowId` (an Actions token the
    /// issuer holds) at its own activation, the one legal way an order comes to hold another
    /// order's Actions token. The issuer must have approved `probe` for that token first.
    function _escrowProbe(address issuer_, uint256 funding, uint64 end, uint256 escrowId) internal returns (Order order) {
        bytes memory terms = abi.encode(ForwardProbeAction.Terms(address(0), 0, true, escrowId));
        vm.prank(issuer_);
        order = market.create{value: funding}(_spec(address(probe), end, terms), issuer_);
    }

    function _finish(Order order) internal {
        order.execute("");
        assertEq(uint256(order.state()), uint256(OrderState.Completed));
    }

    /// D523 refuses creating an order owned by another order, and the one legal way an order holds
    /// another order's Actions token (an ExchangeAction sale of that token) cannot be sold once the
    /// inner order has ended, which is the precondition for forwarding its surplus. So a third party
    /// cannot inflate a live sale's balance for a buyer to take: the outcome is unreachable.
    function test_forwardIntoLiveSaleThenBuyerTakesIt_isUnreachable() public {
        Order owned = _listSale(seller, 11, 1);
        vm.expectRevert(Actions.InvalidTransfer.selector);
        _probe(bidder, address(owned), 100 ether, 0, 0, address(0));

        Order inner = _probe(bidder, bidder, 100 ether, 0, 0, address(0));
        vm.prank(bidder);
        actions.approve(address(exchange), _id(inner));
        Order sale = _create(
            bidder,
            _spec(address(exchange), 0, _saleConfig(address(actions), _id(inner), _fixed(1), 10_000)),
            0
        );
        assertEq(actions.ownerOf(_id(inner)), address(sale)); // escrowed at the sale's activation
        _finish(inner);
        assertEq(inner.residual(), address(sale));

        vm.prank(attacker);
        inner.forwardSurplus();
        assertEq(address(inner).balance, 0);
        assertEq(address(sale).balance, 100 ether);

        // The sale of an ended order's Actions token cannot be bought, so no buyer takes the 100 ETH.
        vm.prank(buyer);
        vm.expectRevert(ExchangeAction.ActionNotLive.selector);
        sale.execute{value: 1}(abi.encode(ExchangeAction.SaleMode.BuyAndClaim, buyer, uint256(1), uint64(0)));
        assertEq(address(sale).balance, 100 ether);
    }

    /// The collection-callback forward relied on an inner order owned by the sale order. D523
    /// refuses creating an order owned by another order, so that inner order cannot exist and the
    /// live-sale surplus multiplication is unreachable.
    function test_collectionCallbackForwardingIntoOwnerOrderIsRefused() public {
        ForwardingNFT collection = new ForwardingNFT();
        collection.mint(seller, 12);
        Order outer = _listToken(seller, address(collection), 12, _fixed(1 ether), 0);
        vm.expectRevert(Actions.InvalidTransfer.selector);
        _probe(bidder, address(outer), 1 ether, 0, 0, address(0));
        assertEq(collection.ownerOf(12), address(outer)); // the sale's NFT stays escrowed, sale intact
    }

    function test_forwardMovesOnlyFreeBalanceAndLeavesCreditClaimable() public {
        Order inner = _probe(seller, seller, 2 ether, 0, 0.6 ether, creator);
        vm.prank(seller);
        actions.approve(address(probe), _id(inner));
        Order outer = _escrowProbe(seller, 0, 0, _id(inner));
        _finish(inner);
        assertEq(inner.residual(), address(outer));
        assertEq(inner.totalCredits(), 0.6 ether);
        assertEq(inner.creditOf(creator), 0.6 ether);
        assertEq(inner.freeBalance(), 1.4 ether);

        vm.prank(attacker);
        inner.forwardSurplus();
        assertEq(address(inner).balance, 0.6 ether);
        assertEq(inner.totalCredits(), 0.6 ether);
        assertEq(address(outer).balance, 1.4 ether);

        uint256 creatorBefore = creator.balance;
        vm.prank(attacker);
        inner.releaseCredit(creator);
        assertEq(creator.balance - creatorBefore, 0.6 ether);
        assertEq(address(inner).balance, 0);
        assertEq(inner.totalCredits(), 0);

        vm.prank(seller);
        outer.cancel();
        uint256 sellerBefore = seller.balance;
        vm.prank(seller);
        outer.withdrawSurplus(seller, 1.4 ether);
        assertEq(seller.balance - sellerBefore, 1.4 ether);
        assertEq(address(outer).balance, 0);
    }

    function test_forwardDuringOuterExecuteIsSpendableByOuterAction() public {
        Order inner = _probe(seller, seller, 1 ether, 0, 0, address(0));
        vm.prank(seller);
        actions.approve(address(probe), _id(inner));
        Order outer = _escrowProbe(seller, 0, 0, _id(inner));
        _finish(inner);
        assertEq(inner.residual(), address(outer));
        uint256 attackerBefore = attacker.balance;
        outer.execute(abi.encode(inner, attacker, uint256(1 ether)));
        assertEq(address(inner).balance, 0);
        assertEq(address(outer).balance, 0);
        assertEq(attacker.balance - attackerBefore, 1 ether);
        assertEq(uint256(outer.state()), uint256(OrderState.Completed));
        assertEq(outer.residual(), seller);
        assertEq(uint256(outer.phase()), uint256(Phase.Idle));
    }

    function test_forwardDuringOuterReleaseReachesItsResidual() public {
        Order inner = _probe(seller, seller, 1 ether, 0, 0, address(0));
        vm.prank(seller);
        actions.approve(address(probe), _id(inner));
        Order outer = _escrowProbe(seller, 0, 0, _id(inner));
        _finish(inner);
        assertEq(inner.residual(), address(outer));
        vm.prank(seller);
        outer.cancel();
        assertEq(uint256(outer.state()), uint256(OrderState.Canceled));

        vm.prank(seller);
        outer.release(seller, abi.encode(inner));
        assertEq(address(inner).balance, 0);
        assertEq(address(outer).balance, 1 ether);
        uint256 sellerBefore = seller.balance;
        vm.prank(seller);
        outer.withdrawSurplus(seller, 1 ether);
        assertEq(seller.balance - sellerBefore, 1 ether);
        assertEq(address(outer).balance, 0);
    }

    function test_sameOrderCannotForwardWhileExecutingOrReleasing() public {
        Order order = _probe(seller, seller, 1 ether, 0, 0, address(0));
        vm.expectRevert(Order.Busy.selector);
        order.execute(abi.encode(order, address(0), uint256(0)));
        assertEq(uint256(order.state()), uint256(OrderState.Live));
        assertEq(address(order).balance, 1 ether);

        vm.prank(seller);
        order.cancel();
        vm.prank(seller);
        vm.expectRevert(Order.Busy.selector);
        order.release(seller, abi.encode(order));
        assertEq(uint256(order.state()), uint256(OrderState.Canceled));
        assertEq(address(order).balance, 1 ether);

        uint256 before = seller.balance;
        vm.prank(seller);
        order.withdrawSurplus(seller, 1 ether);
        assertEq(seller.balance - before, 1 ether);
    }

    function test_endedAndExpiredResidualsAcceptForwardButOnlyEndedCanWithdraw() public {
        Order a = _probe(seller, seller, 1 ether, 0, 0, address(0));
        vm.prank(seller);
        actions.approve(address(probe), _id(a));
        Order ended = _escrowProbe(seller, 0, 0, _id(a));
        _finish(a);
        assertEq(a.residual(), address(ended));
        vm.prank(seller);
        ended.cancel();
        a.forwardSurplus();
        assertEq(address(ended).balance, 1 ether);
        vm.prank(seller);
        ended.withdrawSurplus(seller, 1 ether);
        assertEq(address(ended).balance, 0);

        Order b = _probe(seller, seller, 2 ether, 0, 0, address(0));
        vm.prank(seller);
        actions.approve(address(probe), _id(b));
        Order expired = _escrowProbe(seller, 0, T0 + 100, _id(b));
        _finish(b);
        assertEq(b.residual(), address(expired));
        vm.warp(T0 + 100);
        assertTrue(expired.isExpired());
        b.forwardSurplus();
        assertEq(address(expired).balance, 2 ether);
        vm.prank(seller);
        vm.expectRevert(Order.WrongState.selector);
        expired.withdrawSurplus(seller, 2 ether);
        expired.finalizeExpiry();
        uint256 before = seller.balance;
        vm.prank(seller);
        expired.withdrawSurplus(seller, 2 ether);
        assertEq(seller.balance - before, 2 ether);
        assertEq(address(expired).balance, 0);
    }

    function test_fiveLevelNonExchangeChainForwardsFourEtherToLastResidual() public {
        // Each level escrows the one below it at its own activation, so level[i]'s residual is
        // level[i+1]. Built bottom-up: level[0] holds the 4 ETH, level[4] is the top owned by seller.
        Order[5] memory level;
        level[0] = _probe(seller, seller, 4 ether, 0, 0, address(0));
        for (uint256 i = 1; i < 5; ++i) {
            vm.prank(seller);
            actions.approve(address(probe), _id(level[i - 1]));
            level[i] = _escrowProbe(seller, 0, 0, _id(level[i - 1]));
        }
        for (uint256 i; i < 4; ++i) {
            _finish(level[i]);
        }
        vm.prank(seller);
        level[4].cancel();
        for (uint256 i; i < 4; ++i) {
            assertEq(level[i].residual(), address(level[i + 1]));
            level[i].forwardSurplus();
            assertEq(address(level[i]).balance, 0);
            assertEq(address(level[i + 1]).balance, 4 ether);
        }
        uint256 before = seller.balance;
        vm.prank(seller);
        level[4].withdrawSurplus(seller, 4 ether);
        assertEq(seller.balance - before, 4 ether);
        assertEq(address(level[4]).balance, 0);
    }

    /// The residual cycle required moving each sale's Actions token into the other order. D523
    /// refuses an Actions token entering any order except as that order's activation escrow, so no
    /// cycle forms and the seller keeps control of both sales.
    function test_crossOwnedResidualCycleIsRefused() public {
        nft.mint(seller, 31);
        nft.mint(seller, 32);
        Order a = _listToken(seller, address(nft), 31, _fixed(1 ether), T0 + 100);
        Order b = _listToken(seller, address(nft), 32, _fixed(1 ether), T0 + 100);
        vm.startPrank(seller);
        vm.expectRevert(Actions.InvalidTransfer.selector);
        actions.transferFrom(seller, address(b), _id(a));
        vm.expectRevert(Actions.InvalidTransfer.selector);
        actions.safeTransferFrom(seller, address(a), _id(b));
        vm.stopPrank();
        assertEq(actions.ownerOf(_id(a)), seller);
        assertEq(actions.ownerOf(_id(b)), seller);
        assertEq(nft.ownerOf(31), address(a));
        assertEq(nft.ownerOf(32), address(b));

        // Seller still owns both sales and recovers both NFTs.
        vm.startPrank(seller);
        a.cancel();
        a.release(seller, "");
        b.cancel();
        b.release(seller, "");
        vm.stopPrank();
        assertEq(nft.ownerOf(31), seller);
        assertEq(nft.ownerOf(32), seller);
    }
}
