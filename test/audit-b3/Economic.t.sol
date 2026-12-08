// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Base} from "../utils/Base.sol";
import {Order, OrderState} from "../../src/Order.sol";
import {Actions} from "../../src/Actions.sol";
import {ExchangeAction} from "../../actions/ExchangeAction.sol";
import {ReservedAction} from "../../actions/ReservedAction.sol";
import {IReservedActionTarget} from "../../reservations/IReservedActionTarget.sol";
import {ActionBase} from "../../actions/ActionBase.sol";
import {Market} from "../../src/Market.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";

/// A composable action that escrows one live Actions token at activation and releases it at end.
contract SingleEscrowAction is ActionBase {
    Actions immutable token;

    constructor(Market market_) ActionBase(market_) { token = market_.actions(); }

    function onActivate(address order, bytes calldata config) external returns (bytes memory) {
        Order o = _activating(order);
        _escrow(o, token, abi.decode(config, (uint256)));
        return "";
    }

    function onExecute(address actor, uint256 value, bytes calldata config, bytes calldata terms, bytes calldata)
        external view returns (bool, bytes memory)
    {
        _executing(actor, value, config, terms);
        return (false, "");
    }

    function onRelease(address actor, address recipient, bytes calldata config, bytes calldata terms, bytes calldata)
        external returns (bytes memory)
    {
        Order o = _releasing(actor, recipient, config, terms);
        o.call(address(token), 0, abi.encodeWithSelector(IERC721.transferFrom.selector, address(o), recipient, abi.decode(config, (uint256))));
        return "";
    }
}

/// A real outside venue that settles an Actions transfer without inspecting its backing.
contract OutsideActionsVenue {
    mapping(address => mapping(uint256 => uint256)) public askingPrice;

    function list(Actions token, uint256 id, uint256 price) external {
        require(price != 0, "zero price");
        require(token.ownerOf(id) == msg.sender, "not owner");
        askingPrice[address(token)][id] = price;
    }

    function buy(Actions token, address seller, uint256 id) external payable {
        require(msg.value == askingPrice[address(token)][id] && msg.value != 0, "wrong price");
        require(block.basefee == 1 gwei && tx.gasprice == 2 gwei, "fee environment");
        delete askingPrice[address(token)][id];
        (bool paid,) = seller.call{value: msg.value}("");
        require(paid, "seller refused");
        token.transferFrom(seller, msg.sender, id);
    }
}

/// Independent economic check of the D523 claim that a forwarded inner surplus cannot
/// follow a later buyer of its live ExchangeAction wrapper.
contract D523EconomicTest is Base {
    OutsideActionsVenue venue;
    SingleEscrowAction escrowAction;

    function setUp() public override {
        super.setUp();
        vm.fee(1 gwei);
        vm.txGasPrice(2 gwei);
        assertEq(block.basefee, 1 gwei);
        assertEq(tx.gasprice, 2 gwei);
        venue = new OutsideActionsVenue();
        escrowAction = new SingleEscrowAction(market);
    }

    function _reservedInner(uint256 tokenId, uint256 funding) private returns (Order inner) {
        vm.prank(artist);
        art.mint(issuer, tokenId);
        vm.prank(issuer);
        art.approve(address(reserved), tokenId);
        ReservedAction.Config memory c = ReservedAction.Config({
            target: IReservedActionTarget(address(art)),
            operation: art.operation(tokenId, 0, 1 << 3),
            price: 0,
            targetValue: 0,
            ownerOnly: false
        });
        inner = _create(issuer, _spec(address(reserved), 0, abi.encode(c)), funding);
    }

    function _outerSale(Order inner, uint256 ask) private returns (Order outer) {
        vm.prank(issuer);
        actions.approve(address(exchange), _id(inner));
        outer = _create(
            issuer,
            _spec(address(exchange), 0, _saleConfig(address(actions), _id(inner), _fixed(ask), 10_000)),
            0
        );
        assertEq(actions.ownerOf(_id(inner)), address(outer));
        assertEq(inner.owner(), address(outer));
    }

    function _runOutsideSale(uint256 artworkId, uint256 funding, uint256 outsidePrice) private {
        uint256 issuerBefore = issuer.balance;
        uint256 sellerBefore = issuer.balance;
        uint256 buyerBefore = buyer.balance;
        uint256 feeBefore = treasury.balance;
        uint256 artistBefore = artist.balance;
        uint256 executorBefore = attacker.balance;

        Order inner = _reservedInner(artworkId, funding);
        Order outer = _outerSale(inner, outsidePrice);
        vm.startPrank(issuer);
        actions.approve(address(venue), _id(outer));
        venue.list(actions, _id(outer), outsidePrice);
        vm.stopPrank();
        assertEq(venue.askingPrice(address(actions), _id(outer)), outsidePrice);
        assertEq(issuerBefore - issuer.balance, funding, "issuer funds exactly inner free ETH");
        assertEq(address(inner).balance, funding);
        assertEq(address(outer).balance, 0);

        vm.prank(attacker);
        inner.execute(abi.encode(uint8(3)));
        assertEq(uint256(inner.state()), uint256(OrderState.Completed));
        assertEq(art.colorOf(artworkId), 3);
        assertEq(art.ownerOf(artworkId), issuer);
        assertEq(inner.residual(), address(outer));
        assertEq(inner.totalCredits(), 0);
        assertEq(address(inner).balance, funding);

        vm.prank(attacker);
        inner.forwardSurplus();
        assertEq(address(inner).balance, 0);
        assertEq(address(outer).balance, funding);
        assertEq(outer.freeBalance(), funding);

        // The stated D523 native-sale check holds, but does not control an outside sale
        // of the live wrapper token, where its backing and forwarded ETH are invisible.
        vm.prank(buyer);
        vm.expectRevert(ExchangeAction.ActionNotLive.selector);
        outer.execute{value: outsidePrice}(
            abi.encode(ExchangeAction.SaleMode.BuyAndClaim, buyer, outsidePrice, uint64(0))
        );
        assertEq(buyer.balance, buyerBefore, "reverted native payment returned");
        assertEq(address(outer).balance, funding);

        vm.prank(buyer);
        venue.buy{value: outsidePrice}(actions, issuer, _id(outer));
        assertEq(venue.askingPrice(address(actions), _id(outer)), 0);
        assertEq(actions.ownerOf(_id(outer)), buyer);
        assertEq(issuer.balance, sellerBefore - funding + outsidePrice, "seller gets gross outside price");
        assertEq(buyer.balance, buyerBefore - outsidePrice);
        assertEq(address(venue).balance, 0);
        assertEq(treasury.balance, feeBefore, "outside venue pays no protocol fee");

        vm.prank(buyer);
        outer.cancel();
        assertEq(uint256(outer.state()), uint256(OrderState.Canceled));
        assertEq(outer.residual(), buyer);
        assertEq(actions.ownerOf(_id(inner)), address(outer), "inner record still escrowed");
        vm.prank(buyer);
        outer.withdrawSurplus(buyer, funding);
        vm.prank(buyer);
        outer.release(buyer, "");

        assertEq(address(outer).balance, 0);
        assertEq(address(inner).balance, 0);
        assertEq(address(venue).balance, 0);
        assertEq(buyer.balance, buyerBefore - outsidePrice + funding, "buyer claims full forwarded surplus");
        assertEq(issuer.balance, issuerBefore - funding + outsidePrice, "issuer sells record and loses funded ETH");
        assertEq(treasury.balance, feeBefore);
        assertEq(artist.balance, artistBefore, "no royalty or target-value payment");
        assertEq(attacker.balance, executorBefore, "executor pays no ETH");
        assertEq(address(art).balance, 0);
        assertEq(address(market).balance, 0);
        assertEq(address(actions).balance, 0);
        assertEq(address(exchange).balance, 0);
        assertEq(address(reserved).balance, 0);
        assertEq(address(fees).balance, 0);
        assertEq(uint256(inner.state()), uint256(OrderState.Completed));
        assertEq(uint256(outer.state()), uint256(OrderState.Canceled));
        assertEq(outer.residual(), buyer);
        assertEq(actions.ownerOf(_id(inner)), buyer, "buyer receives executed inner Actions record");
        assertEq(art.ownerOf(artworkId), issuer, "reservation never transferred underlying Artwork");
    }

    function test_outsideVenueBuysWrapperAndCapturesTwoEtherFromEndedReservedInner() public {
        _runOutsideSale(901, 2 ether, 1 ether);
    }

    function test_oneWeiWrapperPriceCapturesHundredEtherForward() public {
        _runOutsideSale(902, 100 ether, 1 wei);
    }

    function test_nativeTopSaleBuysLiveCustomWrapperAfterInnerForward() public {
        uint256 issuerBefore = issuer.balance;
        uint256 buyerBefore = buyer.balance;
        uint256 feeBefore = treasury.balance;
        Order inner = _reservedInner(903, 2 ether);
        vm.prank(issuer);
        actions.approve(address(escrowAction), _id(inner));
        Order wrapper = _create(issuer, _spec(address(escrowAction), 0, abi.encode(_id(inner))), 0);
        assertEq(actions.ownerOf(_id(inner)), address(wrapper));

        vm.prank(issuer);
        actions.approve(address(exchange), _id(wrapper));
        Order top = _create(issuer, _spec(address(exchange), 0, _saleConfig(address(actions), _id(wrapper), _fixed(1 ether), 10_000)), 0);
        assertEq(actions.ownerOf(_id(wrapper)), address(top));

        vm.prank(attacker);
        inner.execute(abi.encode(uint8(3)));
        assertEq(inner.residual(), address(wrapper));
        vm.prank(attacker);
        inner.forwardSurplus();
        assertEq(address(inner).balance, 0);
        assertEq(address(wrapper).balance, 2 ether);

        vm.prank(buyer);
        top.execute{value: 1 ether}(abi.encode(ExchangeAction.SaleMode.BuyAndClaim, buyer, uint256(1 ether), uint64(0)));
        assertEq(actions.ownerOf(_id(wrapper)), buyer);
        assertEq(actions.ownerOf(_id(top)), buyer);
        assertEq(issuer.balance, issuerBefore - 2 ether + 0.99 ether);
        assertEq(treasury.balance - feeBefore, 0.01 ether);
        assertEq(buyer.balance, buyerBefore - 1 ether);

        vm.prank(buyer);
        wrapper.cancel();
        vm.prank(buyer);
        wrapper.withdrawSurplus(buyer, 2 ether);
        vm.prank(buyer);
        wrapper.release(buyer, "");
        assertEq(buyer.balance - buyerBefore, 1 ether);
        assertEq(actions.ownerOf(_id(inner)), buyer);
        assertEq(actions.ownerOf(_id(top)), buyer, "top executed record stays with buyer");
        assertEq(art.ownerOf(903), issuer);
        assertEq(address(inner).balance + address(wrapper).balance + address(top).balance, 0);
        assertEq(address(exchange).balance + address(reserved).balance + address(market).balance + address(actions).balance, 0);
        assertEq(uint256(top.state()), uint256(OrderState.Completed));
        assertEq(uint256(wrapper.state()), uint256(OrderState.Canceled));
        assertEq(uint256(inner.state()), uint256(OrderState.Completed));
    }
}
