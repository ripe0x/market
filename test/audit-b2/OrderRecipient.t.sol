// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Base} from "../utils/Base.sol";
import {TestNFT} from "../utils/Mocks.sol";
import {Order} from "../../src/Order.sol";
import {Market} from "../../src/Market.sol";
import {Actions} from "../../src/Actions.sol";
import {ExchangeAction} from "../../actions/ExchangeAction.sol";
import {ActionBase} from "../../actions/ActionBase.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";

/// An accepted, adversarial NFT collection tries to move a bid's Actions token after the bid
/// reads its owner but during the collection transfer. The collection is approved as operator
/// by the bid owner, so only the order phase can stop this attempt.
contract OwnerShiftCollection is TestNFT {
    Actions public actions;
    uint256 public bidId;
    address public fromOwner;
    address public targetOrder;
    bool public attempted;
    bool public succeeded;

    function arm(Actions a, uint256 id, address from, address target) external {
        actions = a;
        bidId = id;
        fromOwner = from;
        targetOrder = target;
    }

    function transferFrom(address from, address to, uint256 id) public override {
        require(block.basefee == 1 gwei && tx.gasprice == 2 gwei, "fee context");
        super.transferFrom(from, to, id);
        if (address(actions) != address(0)) {
            attempted = true;
            try actions.transferFrom(fromOwner, targetOrder, bidId) {
                succeeded = true;
            } catch {}
        }
    }
}

/// A caller-selected action that genuinely escrows its issuer's NFT and deliberately sends it
/// to another order during execution. D522's destination check belongs to ExchangeAction only.
contract CustomDeliverAction is ActionBase {
    constructor(Market market_) ActionBase(market_) {}

    function onActivate(address order, bytes calldata config) external returns (bytes memory) {
        Order o = _activating(order);
        (IERC721 token, uint256 id) = abi.decode(config, (IERC721, uint256));
        _escrow(o, token, id);
        return "";
    }

    function onExecute(address actor, uint256 value, bytes calldata config, bytes calldata terms, bytes calldata input)
        external
        returns (bool, bytes memory)
    {
        Order o = _executing(actor, value, config, terms);
        _requireOwner(o, actor);
        (IERC721 token, uint256 id) = abi.decode(config, (IERC721, uint256));
        address recipient = abi.decode(input, (address));
        o.call(address(token), 0, abi.encodeCall(IERC721.transferFrom, (address(o), recipient, id)));
        return (true, "");
    }

    function onRelease(address actor, address recipient, bytes calldata config, bytes calldata terms, bytes calldata)
        external
        returns (bytes memory)
    {
        Order o = _releasing(actor, recipient, config, terms);
        (IERC721 token, uint256 id) = abi.decode(config, (IERC721, uint256));
        o.call(address(token), 0, abi.encodeCall(IERC721.transferFrom, (address(o), recipient, id)));
        return "";
    }
}

contract AccountRecipient {
    address public immutable controller;

    constructor(address controller_) {
        controller = controller_;
    }

    function buyAndClaim(Order sale) external payable {
        require(msg.sender == controller, "controller");
        require(block.basefee == 1 gwei && tx.gasprice == 2 gwei, "fee context");
        sale.execute{value: msg.value}(
            abi.encode(ExchangeAction.SaleMode.BuyAndClaim, address(this), msg.value, uint64(0))
        );
    }

    function send(IERC721 token, uint256 id, address to) external {
        require(msg.sender == controller, "controller");
        token.transferFrom(address(this), to, id);
    }
}

contract OwnerShiftFeeReceiver {
    Actions public actions;
    uint256 public bidId;
    address public owner;
    address public targetOrder;
    bool public attempted;
    bool public succeeded;

    function arm(Actions a, uint256 id, address from, address target) external {
        actions = a;
        bidId = id;
        owner = from;
        targetOrder = target;
    }

    receive() external payable {
        require(block.basefee == 1 gwei && tx.gasprice == 2 gwei, "fee context");
        attempted = true;
        try actions.transferFrom(owner, targetOrder, bidId) {
            succeeded = true;
        } catch {}
    }
}

contract AuditB2OrderRecipientTest is Base {
    uint64 constant END = T0 + 100;

    function setUp() public override {
        super.setUp();
        vm.fee(1 gwei);
        vm.txGasPrice(2 gwei);
    }

    function _childOwnedByOrder(Order parent, uint256 id) internal returns (Order child) {
        nft.mint(seller, id);
        vm.prank(seller);
        nft.approve(address(exchange), id);
        vm.prank(seller);
        child = market.create(
            _spec(address(exchange), END, _saleConfig(address(nft), id, _fixed(1 ether), 10_000)), address(parent)
        );
    }

    /// D522 rejects only self ownership. A different existing order can own a newly created
    /// sale. If the parent action holds another NFT, it has no call path to act as child owner.
    function test_existingOrderAsInitialOwnerStrandsChildNftOnExpiry() public {
        Order parent = _listSale(seller, 1, 100 ether);
        Order child = _childOwnedByOrder(parent, 2);
        assertEq(actions.ownerOf(_id(child)), address(parent));
        assertEq(nft.ownerOf(1), address(parent));
        assertEq(nft.ownerOf(2), address(child));
        assertEq(address(parent).balance + address(child).balance, 0);

        vm.prank(seller);
        vm.expectRevert(Order.Unauthorized.selector);
        child.cancel();
        vm.warp(END);
        child.finalizeExpiry();
        assertEq(child.residual(), address(parent));
        assertEq(actions.balanceOf(address(parent)), 0, "expired child token burned");

        // An outsider can invoke release only by naming the residual. That destination is now
        // refused by ExchangeAction. The seller cannot substitute an EOA recipient.
        vm.expectRevert(ActionBase.NotAuthorized.selector);
        child.release(address(parent), "");
        vm.prank(seller);
        vm.expectRevert(Order.Unauthorized.selector);
        child.release(seller, "");

        vm.startPrank(seller);
        parent.cancel();
        parent.release(seller, "");
        vm.stopPrank();
        assertEq(nft.ownerOf(1), seller, "parent's configured NFT returned");
        assertEq(nft.ownerOf(2), address(child), "child NFT still held");
        assertEq(address(parent).balance + address(child).balance, 0);
    }

    function _directDeposit(bool safe) internal {
        Order parent = _listSale(seller, 10, 100 ether);
        nft.mint(seller, 11);
        Order child = _listToken(seller, address(nft), 11, _fixed(1 ether), END);
        vm.prank(seller);
        if (safe) actions.safeTransferFrom(seller, address(parent), _id(child));
        else actions.transferFrom(seller, address(parent), _id(child));
        assertEq(actions.ownerOf(_id(child)), address(parent));
        assertEq(actions.balanceOf(address(parent)), 1);
        vm.warp(END);
        child.finalizeExpiry();
        assertEq(child.residual(), address(parent));
        vm.startPrank(seller);
        parent.cancel();
        parent.release(seller, "");
        vm.stopPrank();
        assertEq(nft.ownerOf(10), seller);
        assertEq(nft.ownerOf(11), address(child));
        vm.expectRevert(ActionBase.NotAuthorized.selector);
        child.release(address(parent), "");
        assertEq(address(parent).balance + address(child).balance, 0);
    }

    function test_ordinaryTransferFromIntoUnrelatedOrderStrandsBacking() public {
        _directDeposit(false);
    }

    function test_ordinarySafeTransferFromIntoUnrelatedOrderStrandsBacking() public {
        _directDeposit(true);
    }

    function test_buyThenOrdinaryTransferIntoUnrelatedOrderStrandsBacking() public {
        Order parent = _listSale(buyer, 20, 100 ether);
        nft.mint(seller, 21);
        Order child = _listToken(seller, address(nft), 21, _fixed(1 ether), END);
        uint256 sellerBefore = seller.balance;
        uint256 buyerBefore = buyer.balance;
        vm.prank(buyer);
        child.execute{value: 1 ether}(abi.encode(ExchangeAction.SaleMode.Buy, buyer, 1 ether, uint64(0)));
        assertEq(seller.balance - sellerBefore, 0.99 ether);
        assertEq(buyerBefore - buyer.balance, 1 ether);
        assertEq(treasury.balance, 0.01 ether);
        assertEq(actions.ownerOf(_id(child)), buyer);

        vm.prank(buyer);
        actions.safeTransferFrom(buyer, address(parent), _id(child));
        vm.warp(END);
        child.finalizeExpiry();
        vm.startPrank(buyer);
        parent.cancel();
        parent.release(buyer, "");
        vm.stopPrank();
        assertEq(nft.ownerOf(20), buyer);
        assertEq(nft.ownerOf(21), address(child), "paid-for backing is trapped");
        assertEq(address(parent).balance + address(child).balance, 0);
        vm.expectRevert(ActionBase.NotAuthorized.selector);
        child.release(address(parent), "");
    }

    function test_bidOwnerCannotMoveDuringCollectionCallback() public {
        OwnerShiftCollection evil = new OwnerShiftCollection();
        Order other = _bid(1 ether, 1, 0);
        Order bid = _create(
            bidder, _spec(address(exchange), 0, _bidConfig(address(evil), true, 0, _fixed(1 ether), 1, 0)), 1 ether
        );
        evil.mint(seller, 30);
        evil.arm(actions, _id(bid), bidder, address(other));
        vm.prank(bidder);
        actions.setApprovalForAll(address(evil), true);
        vm.prank(seller);
        evil.approve(address(exchange), 30);

        uint256 sellerBefore = seller.balance;
        vm.prank(seller);
        bid.execute(abi.encode(uint256(30), uint256(0), seller));
        assertTrue(evil.attempted());
        assertFalse(evil.succeeded());
        assertEq(actions.ownerOf(_id(bid)), bidder);
        assertEq(evil.ownerOf(30), bidder);
        assertEq(seller.balance - sellerBefore, 0.99 ether);
        assertEq(treasury.balance, 0.01 ether);
        assertEq(address(bid).balance, 0);
        assertEq(address(other).balance, 0);
    }

    function test_bidOwnerCannotMoveDuringFeeReceiverCallback() public {
        OwnerShiftFeeReceiver receiver = new OwnerShiftFeeReceiver();
        vm.prank(feeAdmin);
        fees.setRecipient(address(receiver));
        Order other = _bid(1 ether, 1, 0);
        Order bid = _bid(1 ether, 1, 1 ether);
        receiver.arm(actions, _id(bid), bidder, address(other));
        vm.prank(bidder);
        actions.setApprovalForAll(address(receiver), true);
        nft.mint(seller, 31);
        vm.prank(seller);
        nft.approve(address(exchange), 31);
        uint256 sellerBefore = seller.balance;
        vm.prank(seller);
        bid.execute(abi.encode(uint256(31), uint256(0), seller));
        assertTrue(receiver.attempted());
        assertFalse(receiver.succeeded());
        assertEq(actions.ownerOf(_id(bid)), bidder);
        assertEq(nft.ownerOf(31), bidder);
        assertEq(seller.balance - sellerBefore, 0.99 ether);
        assertEq(address(receiver).balance, 0.01 ether);
        assertEq(address(bid).balance + address(other).balance, 0);
    }

    function test_bidOwnerCannotMoveDuringRoyaltyReceiverCallback() public {
        OwnerShiftFeeReceiver receiver = new OwnerShiftFeeReceiver();
        Order other = _bid(1 ether, 1, 0);
        Order bid = _create(
            bidder, _spec(address(exchange), 0, _bidConfig(address(rnft), true, 0, _fixed(1 ether), 1, 0)), 1 ether
        );
        receiver.arm(actions, _id(bid), bidder, address(other));
        vm.prank(bidder);
        actions.setApprovalForAll(address(receiver), true);
        rnft.setRoyalty(address(receiver), 500);
        rnft.mint(seller, 32);
        vm.prank(seller);
        rnft.approve(address(exchange), 32);
        uint256 sellerBefore = seller.balance;
        vm.prank(seller);
        bid.execute(abi.encode(uint256(32), uint256(0), seller));
        assertTrue(receiver.attempted());
        assertFalse(receiver.succeeded());
        assertEq(actions.ownerOf(_id(bid)), bidder);
        assertEq(rnft.ownerOf(32), bidder);
        assertEq(seller.balance - sellerBefore, 0.94 ether);
        assertEq(address(receiver).balance, 0.05 ether);
        assertEq(treasury.balance, 0.01 ether);
        assertEq(address(bid).balance + address(other).balance, 0);
    }

    function test_customActionCanDeliverItsEscrowedNftToAnotherOrder() public {
        Order target = _listSale(seller, 35, 100 ether);
        nft.mint(seller, 36);
        CustomDeliverAction custom = new CustomDeliverAction(market);
        vm.prank(seller);
        nft.approve(address(custom), 36);
        Order source = _create(seller, _spec(address(custom), 0, abi.encode(IERC721(address(nft)), uint256(36))), 0);
        assertEq(nft.ownerOf(36), address(source));
        vm.prank(seller);
        source.execute(abi.encode(address(target)));
        assertEq(nft.ownerOf(36), address(target));
        vm.startPrank(seller);
        target.cancel();
        target.release(seller, "");
        vm.stopPrank();
        assertEq(nft.ownerOf(35), seller);
        assertEq(nft.ownerOf(36), address(target), "custom action deposited an unknown NFT");
        assertEq(address(source).balance + address(target).balance, 0);
    }

    function test_smartContractWalletThatIsNotOrderCanBuyAndClaim() public {
        Order sale = _listSale(seller, 37, 1 ether);
        AccountRecipient wallet = new AccountRecipient(address(this));
        uint256 sellerBefore = seller.balance;
        wallet.buyAndClaim{value: 1 ether}(sale);
        assertEq(nft.ownerOf(37), address(wallet));
        assertEq(actions.ownerOf(_id(sale)), address(wallet));
        assertEq(seller.balance - sellerBefore, 0.99 ether);
        assertEq(treasury.balance, 0.01 ether);
        assertEq(address(sale).balance, 0);
        wallet.send(nft, 37, buyer);
        assertEq(nft.ownerOf(37), buyer);
    }

    function test_buyAndClaimCannotNameMarketOrderAsRecipient() public {
        Order target = _bid(1 ether, 1, 0);
        Order sale = _listSale(seller, 38, 1 ether);
        uint256 buyerBefore = buyer.balance;
        uint256 sellerBefore = seller.balance;
        vm.prank(buyer);
        vm.expectRevert(ExchangeAction.OrderRecipient.selector);
        sale.execute{value: 1 ether}(
            abi.encode(ExchangeAction.SaleMode.BuyAndClaim, address(target), uint256(1 ether), uint64(0))
        );
        assertEq(buyer.balance, buyerBefore);
        assertEq(seller.balance, sellerBefore);
        assertEq(treasury.balance, 0);
        assertEq(nft.ownerOf(38), address(sale));
        assertEq(actions.ownerOf(_id(sale)), seller);
        assertEq(address(sale).balance, 0);
    }

    function test_nestedSaleAndBidOnActionsRemainUsableWhenRecipientIsNotOrder() public {
        nft.mint(seller, 40);
        Order childSale = _listToken(seller, address(nft), 40, _fixed(1 ether), 0);
        Order outerSale = _listToken(seller, address(actions), _id(childSale), _fixed(1 ether), 0);
        uint256 sellerBefore = seller.balance;
        vm.prank(buyer);
        outerSale.execute{value: 1 ether}(abi.encode(ExchangeAction.SaleMode.BuyAndClaim, buyer, 1 ether, uint64(0)));
        assertEq(actions.ownerOf(_id(childSale)), buyer);
        assertEq(seller.balance - sellerBefore, 0.99 ether);
        assertEq(treasury.balance, 0.01 ether);
        vm.prank(buyer);
        childSale.execute(abi.encode(ExchangeAction.SaleMode.Claim, buyer, uint256(0), uint64(0)));
        assertEq(nft.ownerOf(40), buyer);

        nft.mint(seller, 41);
        Order secondSale = _listToken(seller, address(nft), 41, _fixed(1 ether), 0);
        Order bid = _create(
            bidder,
            _spec(address(exchange), 0, _bidConfig(address(actions), false, _id(secondSale), _fixed(1 ether), 1, 0)),
            1 ether
        );
        vm.prank(seller);
        actions.approve(address(exchange), _id(secondSale));
        uint256 sellerMid = seller.balance;
        vm.prank(seller);
        bid.execute(abi.encode(_id(secondSale), uint256(0), seller));
        assertEq(actions.ownerOf(_id(secondSale)), bidder);
        assertEq(seller.balance - sellerMid, 0.99 ether);
        assertEq(treasury.balance, 0.02 ether);
        vm.prank(bidder);
        secondSale.execute(abi.encode(ExchangeAction.SaleMode.Claim, bidder, uint256(0), uint64(0)));
        assertEq(nft.ownerOf(41), bidder);
        assertEq(address(bid).balance, 0);
    }
}
