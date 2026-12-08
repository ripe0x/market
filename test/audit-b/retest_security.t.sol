// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {ERC721Royalty} from "@openzeppelin/contracts/token/ERC721/extensions/ERC721Royalty.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {Market} from "../../src/Market.sol";
import {Order, OrderSpec, OrderState} from "../../src/Order.sol";
import {Actions, IActionsMetadata} from "../../src/Actions.sol";
import {ActionBase} from "../../actions/ActionBase.sol";
import {ExchangeAction} from "../../actions/ExchangeAction.sol";
import {FeeConfig} from "../../actions/FeeConfig.sol";
import {Artwork} from "../../examples/Artwork.sol";

// An untrusted action bound to a genuine Market order tries to burn through that order's call power.
contract RetestBurnAction is ActionBase {
    Actions private immutable actions;

    constructor(Market market_) ActionBase(market_) {
        actions = market_.actions();
    }

    function onActivate(address order, bytes calldata) external returns (bytes memory) {
        _activating(order);
        return "";
    }

    function onExecute(address actor, uint256 value, bytes calldata config, bytes calldata terms, bytes calldata input)
        external
        returns (bool, bytes memory)
    {
        Order order = _executing(actor, value, config, terms);
        address moveTo = abi.decode(input, (address));
        if (moveTo != address(0)) order.transferOwnership(moveTo);
        order.call(address(actions), 0, abi.encodeCall(Actions.burn, (order.tokenId())));
        return (false, "");
    }

    function onRelease(address actor, address recipient, bytes calldata config, bytes calldata terms, bytes calldata)
        external
        returns (bytes memory)
    {
        Order order = _releasing(actor, recipient, config, terms);
        order.call(address(actions), 0, abi.encodeCall(Actions.burn, (order.tokenId())));
        return "";
    }
}

// A creator-selected ERC-721 collection can vary its ERC-2981 recipient.
contract RetestRoyaltyNFT is ERC721Royalty {
    constructor() ERC721("Royalty Retest", "RRT") {}

    function mint(address to, uint256 id) external {
        _mint(to, id);
    }

    function setRoyalty(uint256 id, address to, uint96 bps) external {
        _setTokenRoyalty(id, to, bps);
    }
}

contract RetestFeeReceiver {
    uint256 public received;

    receive() external payable {
        require(block.basefee == 1 gwei && tx.gasprice == 2 gwei, "fee context");
        received += msg.value;
    }
}

contract RetestBuyer {
    uint256 public received;

    function buy(Order order) external {
        _context();
        order.execute{value: 1 ether}(
            abi.encode(ExchangeAction.SaleMode.BuyAndClaim, address(this), 1 ether, uint64(0))
        );
    }

    function withdraw(Order order, uint256 amount) external {
        _context();
        order.withdrawSurplus(address(this), amount);
    }

    receive() external payable {
        _context();
        received += msg.value;
    }

    function _context() private view {
        require(block.basefee == 1 gwei && tx.gasprice == 2 gwei, "actor context");
    }
}

// A terminal outer order's residual tries cleanup from a bid's fee callback while the bid is busy.
contract RetestBusyResidual {
    Order public outer;
    bytes4 public releaseError;
    uint256 public received;

    function setOuter(Order outer_) external {
        outer = outer_;
    }

    function cancelOuter() external {
        outer.cancel();
    }

    function releaseOuter() external {
        outer.release(address(this), "");
    }

    receive() external payable {
        require(block.basefee == 1 gwei && tx.gasprice == 2 gwei, "fee context");
        received += msg.value;
        try outer.release(address(this), "") {}
        catch (bytes memory reason) {
            if (reason.length >= 4) {
                bytes4 selector;
                assembly ("memory-safe") {
                    selector := mload(add(reason, 0x20))
                }
                releaseError = selector;
            }
        }
    }
}

contract RetestFunder {
    function fund(Order order, uint256 amount) external {
        require(block.basefee == 1 gwei && tx.gasprice == 2 gwei, "fund context");
        (bool ok,) = address(order).call{value: amount}("");
        require(ok, "fund failed");
    }
}

contract RetestSecurityTest is Test {
    uint64 private constant START = 1_800_000_000;

    function _environment() private {
        vm.warp(START);
        vm.fee(1 gwei);
        vm.txGasPrice(2 gwei);
    }

    function _sale(ExchangeAction exchange, IERC721 nft, uint256 id, uint64 end)
        private
        view
        returns (OrderSpec memory)
    {
        ExchangeAction.Schedule memory schedule = ExchangeAction.Schedule(1 ether, 1 ether, START, START);
        ExchangeAction.SaleConfig memory c = ExchangeAction.SaleConfig({
            side: ExchangeAction.Side.Sale,
            nft: nft,
            tokenId: id,
            schedule: schedule,
            maxFeeBps: 100,
            maxRoyaltyBps: 500
        });
        return OrderSpec(address(exchange), end, abi.encode(c));
    }

    function test_s1MoveThenBurnRollsBackAndTerminalBurnsKeepBalancesCoherent() external {
        _environment();
        Market market = new Market(IActionsMetadata(address(0)));
        Actions actions = market.actions();
        RetestBurnAction action = new RetestBurnAction(market);
        address owner = address(0xB0B);
        address collector = address(0xC011EC7);

        Order canceled = market.create(OrderSpec(address(action), 0, ""), owner);
        uint256 canceledId = canceled.tokenId();
        assertEq(actions.ownerOf(canceledId), owner);
        assertEq(actions.balanceOf(owner), 1);
        vm.expectRevert(Actions.NotOrder.selector);
        canceled.execute(abi.encode(collector));
        assertEq(uint256(canceled.state()), uint256(OrderState.Live));
        assertEq(actions.ownerOf(canceledId), owner);
        assertEq(actions.balanceOf(owner), 1);
        assertEq(actions.balanceOf(collector), 0);
        vm.prank(owner);
        canceled.cancel();
        assertEq(uint256(canceled.state()), uint256(OrderState.Canceled));
        assertEq(actions.balanceOf(owner), 0);
        vm.expectRevert();
        actions.ownerOf(canceledId);
        vm.expectRevert(Actions.NotOrder.selector);
        canceled.release(owner, "");
        assertEq(actions.balanceOf(owner), 0);

        Order expired = market.create(OrderSpec(address(action), START + 100, ""), owner);
        uint256 expiredId = expired.tokenId();
        assertEq(actions.balanceOf(owner), 1);
        vm.warp(START + 100);
        expired.finalizeExpiry();
        assertEq(uint256(expired.state()), uint256(OrderState.Expired));
        assertEq(expired.residual(), owner);
        assertEq(actions.balanceOf(owner), 0);
        vm.expectRevert();
        actions.ownerOf(expiredId);
        vm.expectRevert(Actions.NotOrder.selector);
        expired.release(owner, "");
        assertEq(actions.balanceOf(owner), 0);
    }

    function test_e1OrderRoyaltyRejectedButBuyerRoyaltyRebateAllowed() external {
        _environment();
        Market market = new Market(IActionsMetadata(address(0)));
        RetestFeeReceiver feeTo = new RetestFeeReceiver();
        FeeConfig fees = new FeeConfig(address(this), address(feeTo));
        ExchangeAction exchange = new ExchangeAction(market, fees);
        RetestRoyaltyNFT nft = new RetestRoyaltyNFT();
        RetestBuyer buyer = new RetestBuyer();
        address seller = address(0xB0B);
        nft.mint(address(this), 1);
        nft.approve(address(exchange), 1);
        Order order = market.create(_sale(exchange, nft, 1, 0), seller);
        vm.deal(address(buyer), 2 ether);

        nft.setRoyalty(1, address(order), 500);
        vm.expectRevert(ExchangeAction.BadRoyalty.selector);
        buyer.buy(order);
        assertEq(address(buyer).balance, 2 ether);
        assertEq(nft.ownerOf(1), address(order));
        assertEq(address(order).balance, 0);
        assertEq(seller.balance, 0);
        assertEq(feeTo.received(), 0);

        nft.setRoyalty(1, address(buyer), 500);
        buyer.buy(order);
        assertEq(nft.ownerOf(1), address(buyer));
        assertEq(address(order).balance, 0);
        assertEq(seller.balance, 0.94 ether);
        assertEq(feeTo.received(), 0.01 ether);
        assertEq(buyer.received(), 0.05 ether);
        assertEq(address(buyer).balance, 1.05 ether);
    }

    function test_e1FeeRecipientOrderRebatesItsFeeToCompletionBuyer() external {
        _environment();
        Market market = new Market(IActionsMetadata(address(0)));
        FeeConfig fees = new FeeConfig(address(this), address(0xFEE));
        ExchangeAction exchange = new ExchangeAction(market, fees);
        Artwork nft = new Artwork(address(this));
        RetestBuyer buyer = new RetestBuyer();
        address seller = address(0xB0B);
        nft.mint(address(this), 1);
        nft.approve(address(exchange), 1);
        Order order = market.create(_sale(exchange, nft, 1, 0), seller);
        fees.setRecipient(address(order));
        vm.deal(address(buyer), 2 ether);

        buyer.buy(order);
        assertEq(nft.ownerOf(1), address(buyer));
        assertEq(order.residual(), address(buyer));
        assertEq(seller.balance, 0.99 ether);
        assertEq(address(order).balance, 0.01 ether);
        assertEq(address(buyer).balance, 1 ether);
        buyer.withdraw(order, 0.01 ether);
        assertEq(address(order).balance, 0);
        assertEq(address(buyer).balance, 1.01 ether);
    }

    function test_e6ExpiredInnerSaleReleasesBackingAndForwardsSurplus() external {
        _environment();
        Market market = new Market(IActionsMetadata(address(0)));
        Actions actions = market.actions();
        FeeConfig fees = new FeeConfig(address(this), address(0xFEE));
        ExchangeAction exchange = new ExchangeAction(market, fees);
        Artwork nft = new Artwork(address(this));
        nft.mint(address(this), 1);
        nft.approve(address(exchange), 1);
        Order inner = market.create(_sale(exchange, nft, 1, START + 100), address(0));
        RetestFunder funder = new RetestFunder();
        vm.deal(address(funder), 1 ether);
        funder.fund(inner, 1 ether);
        assertEq(address(inner).balance, 1 ether);
        actions.approve(address(exchange), inner.tokenId());
        Order outer = market.create(_sale(exchange, actions, inner.tokenId(), START + 1000), address(0));
        assertEq(actions.ownerOf(inner.tokenId()), address(outer));
        vm.warp(START + 100);
        outer.cancel();
        address gift = address(0xCAFE);
        vm.prank(address(0xA11CE));
        vm.expectRevert(ActionBase.NotAuthorized.selector);
        outer.release(address(this), "");
        assertEq(nft.ownerOf(1), address(inner));

        outer.release(gift, "");
        assertEq(uint256(inner.state()), uint256(OrderState.Expired));
        assertEq(inner.residual(), address(outer));
        assertEq(uint256(outer.state()), uint256(OrderState.Canceled));
        assertEq(outer.residual(), address(this));
        assertEq(nft.ownerOf(1), gift);
        assertEq(address(inner).balance, 1 ether);
        assertEq(inner.totalCredits(), 0);
        assertEq(actions.balanceOf(address(outer)), 0);
        uint256 innerId = inner.tokenId();
        vm.expectRevert();
        actions.ownerOf(innerId);
        vm.prank(gift);
        vm.expectRevert(Order.Unauthorized.selector);
        inner.withdrawSurplus(gift, 1 ether);

        // D522: the inner order's free ETH forwards to its residual, the outer order, whose
        // residual (this test) withdraws it to the same recipient.
        inner.forwardSurplus();
        assertEq(address(inner).balance, 0);
        outer.withdrawSurplus(gift, 1 ether);
        assertEq(gift.balance, 1 ether);
        assertEq(address(outer).balance, 0);
    }

    function test_e6EscrowedBidCannotFillUntilOuterReleases() external {
        _environment();
        Market market = new Market(IActionsMetadata(address(0)));
        Actions actions = market.actions();
        RetestBusyResidual residual = new RetestBusyResidual();
        FeeConfig fees = new FeeConfig(address(this), address(residual));
        ExchangeAction exchange = new ExchangeAction(market, fees);
        Artwork nft = new Artwork(address(this));
        ExchangeAction.Schedule memory schedule = ExchangeAction.Schedule(1 ether, 1 ether, START, START);
        ExchangeAction.BidConfig memory b = ExchangeAction.BidConfig({
            side: ExchangeAction.Side.Bid,
            nft: nft,
            anyToken: true,
            tokenId: 0,
            schedule: schedule,
            maxFeeBps: 100,
            maxExecutions: 1,
            minActionTimeLeft: 0
        });
        vm.deal(address(this), 2 ether);
        Order inner = market.create{value: 2 ether}(OrderSpec(address(exchange), 0, abi.encode(b)), address(0));
        actions.approve(address(exchange), inner.tokenId());
        Order outer = market.create(_sale(exchange, actions, inner.tokenId(), 0), address(residual));
        residual.setOuter(outer);
        residual.cancelOuter();
        assertEq(outer.residual(), address(residual));

        nft.mint(address(this), 1);
        nft.approve(address(exchange), 1);
        address proceedsTo = address(0xB0B);
        // D522: the canceled outer order still holds the bid's Actions token, so the bid cannot
        // deliver an NFT to it.
        vm.expectRevert(ExchangeAction.OrderRecipient.selector);
        inner.execute(abi.encode(uint256(1), uint256(0), proceedsTo));

        residual.releaseOuter();
        assertEq(actions.ownerOf(inner.tokenId()), address(residual));
        // The fee callback still tries to reenter the outer release; the token has already left.
        inner.execute(abi.encode(uint256(1), uint256(0), proceedsTo));
        assertEq(residual.received(), 0.01 ether);
        assertEq(proceedsTo.balance, 0.99 ether);
        assertEq(nft.ownerOf(1), address(residual));
        assertEq(address(inner).balance, 1 ether);
        assertEq(inner.residual(), address(residual));
        assertEq(uint256(inner.state()), uint256(OrderState.Completed));
    }
}
