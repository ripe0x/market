// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Base} from "./utils/Base.sol";
import {Market} from "../src/Market.sol";
import {Order} from "../src/Order.sol";
import {Actions} from "../src/Actions.sol";
import {ActionBase} from "../actions/ActionBase.sol";
import {ExchangeAction} from "../actions/ExchangeAction.sol";

/// An owner-only action that moves its own order's Actions token to an address named in the input.
contract MoveOwnershipAction is ActionBase {
    constructor(Market m) ActionBase(m) {}

    function onActivate(address order, bytes calldata) external view returns (bytes memory) {
        _activating(order);
        return "";
    }

    function onExecute(address actor, uint256 value, bytes calldata config, bytes calldata terms, bytes calldata input)
        external
        returns (bool, bytes memory)
    {
        Order o = _executing(actor, value, config, terms);
        _requireOwner(o, actor);
        o.transferOwnership(abi.decode(input, (address)));
        return (false, "");
    }

    function onRelease(address, address, bytes calldata, bytes calldata, bytes calldata) external pure returns (bytes memory) {
        return "";
    }
}

/// D523: an Actions token enters a Market order only as that order's escrow, while it activates,
/// moved by its own action. Audit B retest S-D522-1, S-D522-2, E-D522-1.
contract D523Test is Base {
    function test_createOwnedByAnotherOrderReverts() public {
        Order parent = _listSale(seller, 1, 1 ether);
        nft.mint(seller, 2);
        vm.prank(seller);
        nft.approve(address(exchange), 2);
        vm.prank(seller);
        vm.expectRevert(Actions.InvalidTransfer.selector);
        market.create(_spec(address(exchange), T0 + 100, _saleConfig(address(nft), 2, _fixed(1 ether), 10_000)), address(parent));
        assertEq(nft.ownerOf(2), seller, "NFT never left the seller");
    }

    function test_transferIntoAnotherOrderReverts() public {
        Order parent = _listSale(seller, 1, 1 ether);
        Order child = _listSale(seller, 2, 1 ether);
        vm.startPrank(seller);
        vm.expectRevert(Actions.InvalidTransfer.selector);
        actions.transferFrom(seller, address(parent), _id(child));
        vm.expectRevert(Actions.InvalidTransfer.selector);
        actions.safeTransferFrom(seller, address(parent), _id(child));
        vm.stopPrank();
        assertEq(actions.ownerOf(_id(child)), seller);
    }

    function test_cycleCannotForm() public {
        Order a = _listSale(seller, 31, 1 ether);
        Order b = _listSale(seller, 32, 1 ether);
        vm.startPrank(seller);
        vm.expectRevert(Actions.InvalidTransfer.selector);
        actions.transferFrom(seller, address(b), _id(a));
        vm.expectRevert(Actions.InvalidTransfer.selector);
        actions.safeTransferFrom(seller, address(a), _id(b));
        vm.stopPrank();
    }

    function test_buyerCannotPutPaidClaimIntoAnOrder() public {
        Order child = _listSale(seller, 21, 1 ether);
        Order other = _listSale(seller, 20, 1 ether);
        uint256 s0 = seller.balance;
        vm.prank(buyer);
        child.execute{value: 1 ether}(abi.encode(ExchangeAction.SaleMode.Buy, buyer, uint256(1 ether), uint64(0)));
        assertEq(seller.balance - s0, 0.99 ether);
        vm.prank(buyer);
        vm.expectRevert(Actions.InvalidTransfer.selector);
        actions.safeTransferFrom(buyer, address(other), _id(child));
        vm.prank(buyer);
        child.execute(abi.encode(ExchangeAction.SaleMode.Claim, buyer, uint256(0), uint64(0)));
        assertEq(nft.ownerOf(21), buyer, "buyer claims the backing it paid for");
    }

    function test_actionCannotMoveItsOrdersTokenIntoAnOrder() public {
        MoveOwnershipAction mover = new MoveOwnershipAction(market);
        Order o = _create(seller, _spec(address(mover), 0, ""), 0);
        Order other = _listSale(seller, 5, 1 ether);
        vm.prank(seller);
        vm.expectRevert(Actions.InvalidTransfer.selector);
        o.execute(abi.encode(address(other)));
        vm.prank(seller);
        o.execute(abi.encode(buyer));
        assertEq(actions.ownerOf(_id(o)), buyer, "to an account it moves");
    }

    /// The one way in still works: a nested sale escrows the inner Actions token at activation,
    /// then releases it to the seller.
    function test_nestedSaleEscrowStillWorks() public {
        Order inner = _listSale(seller, 7, 1 ether);
        vm.prank(seller);
        actions.approve(address(exchange), _id(inner));
        Order outer = _create(seller, _spec(address(exchange), 0, _saleConfig(address(actions), _id(inner), _fixed(2 ether), 10_000)), 0);
        assertEq(actions.ownerOf(_id(inner)), address(outer));

        uint256 s0 = seller.balance;
        vm.prank(buyer);
        outer.execute{value: 2 ether}(abi.encode(ExchangeAction.SaleMode.BuyAndClaim, buyer, uint256(2 ether), uint64(0)));
        assertEq(actions.ownerOf(_id(inner)), buyer);
        assertEq(seller.balance - s0, 1.98 ether);
        vm.prank(buyer);
        inner.execute(abi.encode(ExchangeAction.SaleMode.Claim, buyer, uint256(0), uint64(0)));
        assertEq(nft.ownerOf(7), buyer);
    }
}
