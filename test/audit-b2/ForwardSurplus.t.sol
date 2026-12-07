// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Base} from "../utils/Base.sol";
import {ActionBase} from "../../actions/ActionBase.sol";
import {ExchangeAction} from "../../actions/ExchangeAction.sol";
import {Market} from "../../src/Market.sol";
import {Order, OrderState, Phase} from "../../src/Order.sol";
import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";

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

/// A real, caller-selected action. It can credit an execution's beneficiary and, when instructed,
/// make an ended inner order forward to this order during execute or release.
contract ForwardProbeAction is ActionBase {
    struct Terms {
        address beneficiary;
        uint256 credit;
        bool complete;
    }

    constructor(Market market_) ActionBase(market_) {}

    function onActivate(address order, bytes calldata) external view returns (bytes memory) {
        _activating(order);
        require(block.basefee == 1 gwei && tx.gasprice == 2 gwei, "fee context");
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
        bytes memory terms = abi.encode(ForwardProbeAction.Terms(beneficiary, credit, true));
        vm.prank(issuer_);
        order = market.create{value: funding}(_spec(address(probe), end, terms), owner_);
    }

    function _finish(Order order) internal {
        order.execute("");
        assertEq(uint256(order.state()), uint256(OrderState.Completed));
    }

    function test_thirdPartyForwardsHundredEtherIntoLiveSaleThenBuyerTakesIt() public {
        Order outer = _listSale(seller, 11, 1);
        Order inner = _probe(bidder, address(outer), 100 ether, 0, 0, address(0));
        _finish(inner);
        assertEq(inner.residual(), address(outer));
        assertEq(nft.ownerOf(11), address(outer));
        assertEq(address(inner).balance, 100 ether);

        vm.prank(attacker);
        inner.forwardSurplus();
        assertEq(address(inner).balance, 0);
        assertEq(address(outer).balance, 100 ether);
        assertEq(uint256(outer.state()), uint256(OrderState.Live));

        uint256 buyerBefore = buyer.balance;
        uint256 sellerBefore = seller.balance;
        vm.prank(buyer);
        outer.execute{value: 1}(abi.encode(ExchangeAction.SaleMode.BuyAndClaim, buyer, uint256(1), uint64(0)));
        assertEq(nft.ownerOf(11), buyer);
        assertEq(outer.residual(), buyer);
        assertEq(seller.balance - sellerBefore, 1);
        assertEq(address(outer).balance, 100 ether);
        vm.prank(buyer);
        outer.withdrawSurplus(buyer, 100 ether);
        assertEq(buyer.balance, buyerBefore + 100 ether - 1);
        assertEq(address(outer).balance, 0);
        assertEq(treasury.balance, 0); // 1% of 1 wei rounds to zero.
        // The inner order's executed Actions record remains in the sale Order. D522 forwarded
        // its ETH, but this unrelated ERC-721 has no first-party exit from the completed sale.
        assertEq(actions.ownerOf(_id(inner)), address(outer));
    }

    function test_collectionCallbackForwardsDuringFirstPartyBuyAndClaim() public {
        ForwardingNFT collection = new ForwardingNFT();
        collection.mint(seller, 12);
        Order outer = _listToken(seller, address(collection), 12, _fixed(1 ether), 0);
        Order inner = _probe(bidder, address(outer), 1 ether, 0, 0, address(0));
        _finish(inner);
        collection.configure(inner, outer);

        uint256 buyerBefore = buyer.balance;
        uint256 sellerBefore = seller.balance;
        uint256 feeBefore = treasury.balance;
        vm.prank(buyer);
        outer.execute{value: 1 ether}(
            abi.encode(ExchangeAction.SaleMode.BuyAndClaim, buyer, uint256(1 ether), uint64(0))
        );
        assertTrue(collection.forwarded());
        assertEq(collection.ownerOf(12), buyer);
        assertEq(seller.balance - sellerBefore, 0.99 ether);
        assertEq(treasury.balance - feeBefore, 0.01 ether);
        assertEq(address(inner).balance, 0);
        assertEq(address(outer).balance, 1 ether);
        assertEq(outer.residual(), buyer);

        vm.prank(buyer);
        outer.withdrawSurplus(buyer, 1 ether);
        assertEq(buyer.balance, buyerBefore); // 1 ETH paid, 1 ETH forwarded back.
        assertEq(address(outer).balance, 0);
    }

    function test_forwardMovesOnlyFreeBalanceAndLeavesCreditClaimable() public {
        Order outer = _probe(seller, seller, 0, 0, 0, address(0));
        Order inner = _probe(bidder, address(outer), 2 ether, 0, 0.6 ether, creator);
        _finish(inner);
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
        Order outer = _probe(seller, seller, 0, 0, 0, address(0));
        Order inner = _probe(bidder, address(outer), 1 ether, 0, 0, address(0));
        _finish(inner);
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
        Order outer = _probe(seller, seller, 0, 0, 0, address(0));
        Order inner = _probe(bidder, address(outer), 1 ether, 0, 0, address(0));
        _finish(inner);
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
        Order ended = _probe(seller, seller, 0, 0, 0, address(0));
        Order a = _probe(bidder, address(ended), 1 ether, 0, 0, address(0));
        _finish(a);
        vm.prank(seller);
        ended.cancel();
        a.forwardSurplus();
        assertEq(address(ended).balance, 1 ether);
        vm.prank(seller);
        ended.withdrawSurplus(seller, 1 ether);
        assertEq(address(ended).balance, 0);

        Order expired = _probe(seller, seller, 0, T0 + 100, 0, address(0));
        Order b = _probe(bidder, address(expired), 2 ether, 0, 0, address(0));
        _finish(b);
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
        Order[5] memory level;
        level[4] = _probe(seller, seller, 0, 0, 0, address(0));
        for (uint256 i = 4; i > 0; --i) {
            level[i - 1] = _probe(bidder, address(level[i]), i == 1 ? 4 ether : 0, 0, 0, address(0));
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

    function test_crossOwnedFirstPartySalesFormResidualCycleThatForwardCannotExit() public {
        nft.mint(seller, 31);
        nft.mint(seller, 32);
        Order a = _listToken(seller, address(nft), 31, _fixed(1 ether), T0 + 100);
        Order b = _listToken(seller, address(nft), 32, _fixed(1 ether), T0 + 100);
        vm.startPrank(seller);
        actions.transferFrom(seller, address(b), _id(a));
        actions.safeTransferFrom(seller, address(a), _id(b));
        vm.stopPrank();
        assertEq(actions.ownerOf(_id(a)), address(b));
        assertEq(actions.ownerOf(_id(b)), address(a));
        vm.prank(attacker);
        (bool funded,) = address(a).call{value: 1 ether}("");
        assertTrue(funded);

        vm.warp(T0 + 100);
        a.finalizeExpiry();
        b.finalizeExpiry();
        assertEq(a.residual(), address(b));
        assertEq(b.residual(), address(a));
        assertEq(nft.ownerOf(31), address(a));
        assertEq(nft.ownerOf(32), address(b));

        a.forwardSurplus();
        assertEq(address(a).balance, 0);
        assertEq(address(b).balance, 1 ether);
        b.forwardSurplus();
        assertEq(address(a).balance, 1 ether);
        assertEq(address(b).balance, 0);

        vm.prank(seller);
        vm.expectRevert(Order.Unauthorized.selector);
        a.withdrawSurplus(seller, 1 ether);
        vm.prank(seller);
        vm.expectRevert(ActionBase.NotAuthorized.selector);
        a.release(address(b), "");
        vm.prank(seller);
        vm.expectRevert(ActionBase.NotAuthorized.selector);
        b.release(address(a), "");
        assertEq(nft.ownerOf(31), address(a));
        assertEq(nft.ownerOf(32), address(b));
        assertEq(address(a).balance, 1 ether);
    }
}
