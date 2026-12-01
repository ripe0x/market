// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {IActionsMetadata} from "../../src/Actions.sol";
import {Test} from "forge-std/Test.sol";
import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {Market} from "../../src/Market.sol";
import {Actions} from "../../src/Actions.sol";
import {Order, OrderSpec, OrderState, IAction, Phase} from "../../src/Order.sol";
import {ExchangeAction} from "../../actions/ExchangeAction.sol";
import {FeeConfig} from "../../actions/FeeConfig.sol";

contract NFT is ERC721 {
    constructor() ERC721("N", "N") {}

    function mint(address to, uint256 id) external {
        _mint(to, id);
    }
}

// Minimal action to reach core-level branches. complete == returnComplete. Also exposes an
// attempt to make the order call an arbitrary target and to credit, to probe the core gates.
contract ProbeAction is IAction {
    Market public immutable market;
    bool public returnComplete;

    constructor(Market m) {
        market = m;
    }

    function setComplete(bool v) external {
        returnComplete = v;
    }

    function onActivate(address order, bytes calldata) external view returns (bytes memory) {
        require(msg.sender == order, "notorder");
        require(market.isOrder(order), "notmkt");
        return "";
    }

    function onExecute(address, uint256, bytes calldata, bytes calldata, bytes calldata)
        external
        view
        returns (bool, bytes memory)
    {
        return (returnComplete, "");
    }

    function onRelease(address, address, bytes calldata, bytes calldata, bytes calldata)
        external
        pure
        returns (bytes memory)
    {
        return "";
    }
}

// Tries to abuse Order.call / Order.credit from a non-action context.
contract Outsider {
    function tryCall(Order o, address t) external {
        o.call(t, 0, "");
    }

    function tryCredit(Order o) external {
        o.credit(address(this), 1);
    }
}

contract ReviewCore is Test {
    Market market;
    Actions actions;
    ProbeAction probe;
    ExchangeAction exchange;
    FeeConfig fees;

    address issuer = address(0xA11CE);
    address holder = address(0xB0B);
    address operator = address(0x0bba);

    function setUp() public {
        market = new Market(IActionsMetadata(address(0)));
        actions = market.actions();
        probe = new ProbeAction(market);
        fees = new FeeConfig(address(0xFEE0), address(0xFEE1));
        exchange = new ExchangeAction(market, fees);
    }

    function _probeOrder(uint64 deadline) internal returns (Order o) {
        OrderSpec memory spec = OrderSpec({action: address(probe), deadline: deadline, config: ""});
        vm.prank(issuer);
        o = market.create(spec, address(0));
    }

    function _tok(Order o) internal pure returns (uint256) {
        return uint256(uint160(address(o)));
    }

    // An execution that does not complete leaves the order Live and the token untouched (no
    // Incomplete error in the owned model; non-completing executions are ordinary, e.g. bids).
    function test_incomplete_leaves_live() public {
        Order o = _probeOrder(0);
        probe.setComplete(false);
        vm.prank(issuer);
        o.execute("");
        assertEq(uint8(o.state()), uint8(OrderState.Live));
        assertEq(actions.ownerOf(_tok(o)), issuer, "token still owned by issuer");
    }

    // Cancel is the owner's power: an approved operator cannot cancel, only the owner. Execution
    // is no longer gated by the core (D6) — the action decides — so a permissionless probe action
    // is executable by an operator; this test fixes that cancel stays owner-only.
    function test_operator_cannot_cancel() public {
        Order o = _probeOrder(0);
        probe.setComplete(true);
        vm.prank(issuer);
        actions.setApprovalForAll(operator, true);

        vm.prank(operator);
        vm.expectRevert(Order.Unauthorized.selector);
        o.cancel();

        // But the operator can transfer the token to itself and then cancel as the owner.
        vm.prank(operator);
        actions.transferFrom(issuer, operator, _tok(o));
        vm.prank(operator);
        o.cancel();
        assertEq(uint8(o.state()), uint8(OrderState.Canceled));
    }

    // Deadline is exclusive: execute at exactly the deadline reverts; cancel at/after the deadline
    // reverts DeadlinePassed (not a cancel); finalizeExpiry is the only path.
    function test_deadline_exclusive() public {
        uint64 dl = uint64(block.timestamp + 100);
        Order o = _probeOrder(dl);
        probe.setComplete(true);

        vm.warp(dl); // exactly at the deadline
        assertTrue(o.isExpired(), "expired at ==deadline");

        vm.prank(issuer);
        vm.expectRevert(Order.DeadlinePassed.selector);
        o.execute("");

        vm.prank(issuer);
        vm.expectRevert(Order.DeadlinePassed.selector);
        o.cancel();

        o.finalizeExpiry();
        assertEq(uint8(o.state()), uint8(OrderState.Expired));
        vm.expectRevert();
        actions.ownerOf(_tok(o)); // token burned
    }

    // Core authority: a non-action cannot make the order call out or credit.
    function test_outsider_cannot_call_or_credit() public {
        Order o = _probeOrder(0);
        Outsider out = new Outsider();
        vm.expectRevert(Order.Unauthorized.selector);
        out.tryCall(o, address(0xdead));
        vm.expectRevert(Order.Unauthorized.selector);
        out.tryCredit(o);
    }

    // Only the owner cancels: after the issuer transfers the token away it can no longer cancel,
    // but the new owner can.
    function test_nonowner_cannot_cancel() public {
        Order o = _probeOrder(0);
        vm.prank(issuer);
        actions.transferFrom(issuer, holder, _tok(o));
        vm.prank(issuer);
        vm.expectRevert(Order.Unauthorized.selector);
        o.cancel();
        vm.prank(holder);
        o.cancel();
        assertEq(uint8(o.state()), uint8(OrderState.Canceled));
    }

    // Bid scorecard + surplus recovery: fund 3 ETH for 3 execs @1 ETH, do 1, recover 2.
    function test_bid_scorecard_and_surplus_recovery() public {
        NFT nft = new NFT();
        address seller = address(0x5E11E7);
        nft.mint(seller, 42);

        ExchangeAction.Schedule memory sch =
            ExchangeAction.Schedule({startPrice: 1 ether, endPrice: 1 ether, startTime: 0, endTime: 0});
        ExchangeAction.BidConfig memory c = ExchangeAction.BidConfig({
            side: ExchangeAction.Side.Bid,
            nft: nft,
            anyToken: true,
            tokenId: 0,
            schedule: sch,
            maxFeeBps: 100,
            maxExecutions: 3,
            minActionTimeLeft: 0
        });
        OrderSpec memory spec = OrderSpec({action: address(exchange), deadline: 0, config: abi.encode(c)});
        vm.deal(issuer, 3 ether);
        vm.prank(issuer);
        Order o = market.create{value: 3 ether}(spec, address(0)); // owned by issuer
        assertEq(address(o).balance, 3 ether, "funded");

        // The seller approves the EXCHANGE, never the order.
        vm.prank(seller);
        nft.setApprovalForAll(address(exchange), true);

        uint256 feeBefore = address(0xFEE1).balance;
        // One execution; fee 1% => seller proceeds 0.99. NFT delivered to the owner (issuer).
        vm.prank(seller);
        o.execute(abi.encode(uint256(42), uint256(0), seller));

        assertEq(nft.ownerOf(42), issuer, "NFT to the bid owner");
        assertEq(seller.balance, 0.99 ether, "proceeds net of fee");
        assertEq(address(0xFEE1).balance - feeBefore, 0.01 ether, "fee");
        assertEq(exchange.executions(address(o)), 1);
        assertEq(address(o).balance, 2 ether, "2 ETH remains");
        assertEq(uint8(o.state()), uint8(OrderState.Live), "still live");

        // The owner cancels the bid and recovers the surplus.
        vm.prank(issuer);
        o.cancel();
        assertEq(uint8(o.state()), uint8(OrderState.Canceled));
        uint256 before = issuer.balance;
        vm.prank(issuer);
        o.withdrawSurplus(issuer, 2 ether);
        assertEq(issuer.balance - before, 2 ether, "surplus recovered");
        assertEq(address(o).balance, 0);
    }

    // A clone accepts a direct ETH top-up.
    function test_clone_receive_ok() public {
        Order o = _probeOrder(0);
        vm.deal(address(this), 1 ether);
        (bool ok,) = address(o).call{value: 1 ether}("");
        assertTrue(ok, "clone accepts ETH top-up");
        assertEq(address(o).balance, 1 ether);
    }
}

// Separate suite: bid-approval scope — a blanket approval to the shared ExchangeAction cannot be
// used by a different executor to pull the approver's token.
contract ReviewBidApprovalScope is Test {
    Market market;
    ExchangeAction exchange;
    FeeConfig fees;
    address issuer = address(0xB1D);

    function setUp() public {
        market = new Market(IActionsMetadata(address(0)));
        fees = new FeeConfig(address(0xFEE0), address(0xFEE1));
        exchange = new ExchangeAction(market, fees);
    }

    function test_cannot_pull_another_sellers_token_via_bid() public {
        NFT nft = new NFT();
        address victimSeller = address(0x5A1E);
        address attacker = address(0xBAD11);
        nft.mint(victimSeller, 100);
        // The victim approves the SHARED exchange for all tokens (the documented approval target).
        vm.prank(victimSeller);
        nft.setApprovalForAll(address(exchange), true);

        ExchangeAction.Schedule memory sch =
            ExchangeAction.Schedule({startPrice: 1 ether, endPrice: 1 ether, startTime: 0, endTime: 0});
        ExchangeAction.BidConfig memory c = ExchangeAction.BidConfig({
            side: ExchangeAction.Side.Bid,
            nft: nft,
            anyToken: true,
            tokenId: 0,
            schedule: sch,
            maxFeeBps: 100,
            maxExecutions: 5,
            minActionTimeLeft: 0
        });
        OrderSpec memory spec = OrderSpec({action: address(exchange), deadline: 0, config: abi.encode(c)});
        vm.deal(issuer, 5 ether);
        vm.prank(issuer);
        Order o = market.create{value: 5 ether}(spec, address(0));

        // The attacker (who approved nothing and owns nothing) tries to sell the victim's token.
        vm.prank(attacker);
        vm.expectRevert(ExchangeAction.NotHeld.selector);
        o.execute(abi.encode(uint256(100), uint256(0), attacker));

        // The victim still holds the token; no funds moved.
        assertEq(nft.ownerOf(100), victimSeller);
        assertEq(address(o).balance, 5 ether);
    }
}
