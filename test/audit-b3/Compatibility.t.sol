// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Base} from "../utils/Base.sol";
import {Market} from "../../src/Market.sol";
import {Actions} from "../../src/Actions.sol";
import {Order} from "../../src/Order.sol";
import {ActionBase} from "../../actions/ActionBase.sol";
import {ExchangeAction} from "../../actions/ExchangeAction.sol";

/// A real contract owner: it can receive sale proceeds and authorize its own orders.
contract D523ContractOwner {
    uint256 public received;

    receive() external payable {
        require(block.basefee == 1 gwei && tx.gasprice == 2 gwei, "fee context");
        received += msg.value;
    }

    function claim(Order order) external {
        require(block.basefee == 1 gwei && tx.gasprice == 2 gwei, "fee context");
        order.execute(abi.encode(ExchangeAction.SaleMode.Claim, address(this), uint256(0), uint64(0)));
    }
}

/// A user-selected action that tries to acquire an Actions token after activation.
contract D523LateAcquireAction is ActionBase {
    constructor(Market market_) ActionBase(market_) {}

    function onActivate(address order, bytes calldata) external view returns (bytes memory) {
        _activating(order);
        return "";
    }

    function onExecute(address actor, uint256 value, bytes calldata config, bytes calldata terms, bytes calldata)
        external
        returns (bool, bytes memory)
    {
        Order order = _executing(actor, value, config, terms);
        _requireOwner(order, actor);
        market.actions().transferFrom(actor, address(order), abi.decode(config, (uint256)));
        return (false, "");
    }

    function onRelease(address actor, address recipient, bytes calldata config, bytes calldata terms, bytes calldata)
        external
        returns (bytes memory)
    {
        Order order = _releasing(actor, recipient, config, terms);
        market.actions().transferFrom(actor, address(order), abi.decode(config, (uint256)));
        return "";
    }
}

contract D523CompatibilityTest is Base {
    function setUp() public override {
        super.setUp();
        vm.fee(1 gwei);
        vm.txGasPrice(2 gwei);
    }

    /// An app/issuer may list its own NFT for a separate, ordinary contract-account owner. The
    /// initial ask belongs to that owner, and the seller receives the proceeds there.
    function test_createForContractOwner_andSellToBuyer() public {
        D523ContractOwner wallet = new D523ContractOwner();
        nft.mint(seller, 801);
        vm.prank(seller);
        nft.approve(address(exchange), 801);

        uint256 sellerBefore = seller.balance;
        vm.prank(seller);
        Order sale = market.create(
            _spec(address(exchange), 0, _saleConfig(address(nft), 801, _fixed(1 ether), 10_000)),
            address(wallet)
        );
        assertEq(actions.ownerOf(_id(sale)), address(wallet));
        assertEq(nft.ownerOf(801), address(sale));
        assertEq(seller.balance, sellerBefore);

        vm.prank(buyer);
        sale.execute{value: 1 ether}(
            abi.encode(ExchangeAction.SaleMode.BuyAndClaim, buyer, uint256(1 ether), uint64(0))
        );
        assertEq(wallet.received(), 0.99 ether);
        assertEq(address(wallet).balance, 0.99 ether);
        assertEq(treasury.balance, 0.01 ether);
        assertEq(seller.balance, sellerBefore);
        assertEq(address(sale).balance, 0);
        assertEq(nft.ownerOf(801), buyer);
        assertEq(actions.ownerOf(_id(sale)), buyer);
    }

    function test_contractOwnerCanClaimWithoutSelling() public {
        D523ContractOwner wallet = new D523ContractOwner();
        nft.mint(seller, 802);
        vm.prank(seller);
        nft.approve(address(exchange), 802);
        vm.prank(seller);
        Order sale = market.create(
            _spec(address(exchange), 0, _saleConfig(address(nft), 802, _fixed(1 ether), 10_000)),
            address(wallet)
        );
        wallet.claim(sale);
        assertEq(nft.ownerOf(802), address(wallet));
        assertEq(actions.ownerOf(_id(sale)), address(wallet));
        assertEq(address(sale).balance, 0);
        assertEq(treasury.balance, 0);
    }

    /// Even an approved action cannot fill an empty holder by buying a token later. Execution
    /// and release are both after the holder's activation.
    function test_customActionCannotAcquireActionsAfterActivation() public {
        Order child = _listSale(seller, 803, 1 ether);
        D523LateAcquireAction late = new D523LateAcquireAction(market);
        Order holderOrder = _create(seller, _spec(address(late), 0, abi.encode(_id(child))), 0);
        vm.prank(seller);
        actions.approve(address(late), _id(child));

        vm.prank(seller);
        vm.expectRevert(Actions.InvalidTransfer.selector);
        holderOrder.execute("");
        assertEq(actions.ownerOf(_id(child)), seller);
        assertEq(nft.ownerOf(803), address(child));

        vm.prank(seller);
        holderOrder.cancel();
        vm.prank(seller);
        vm.expectRevert(Actions.InvalidTransfer.selector);
        holderOrder.release(seller, "");
        assertEq(actions.ownerOf(_id(child)), seller);
        assertEq(nft.ownerOf(803), address(child));
        assertEq(address(holderOrder).balance, 0);
    }

    function test_cleanupRemovedExternalViewSelectors() public {
        (bool exchangeView,) = address(exchange).staticcall(abi.encodeWithSignature("ownerExecutes(address)", address(0)));
        (bool reservedView,) = address(reserved).staticcall(abi.encodeWithSignature("ownerExecutes(address)", address(0)));
        (bool targetView,) = address(art).staticcall(abi.encodeWithSignature("scopeOfReservation(address)", address(0)));
        assertFalse(exchangeView);
        assertFalse(reservedView);
        assertFalse(targetView);
    }
}
