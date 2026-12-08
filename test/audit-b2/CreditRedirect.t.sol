// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Base} from "../utils/Base.sol";
import {ActionBase} from "../../actions/ActionBase.sol";
import {Order} from "../../src/Order.sol";
import {Market} from "../../src/Market.sol";
import {ReservedAction} from "../../actions/ReservedAction.sol";
import {IReservedActionTarget} from "../../reservations/IReservedActionTarget.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";

/// A genuine, caller-selected action for an Order that is itself a credit beneficiary. It escrows
/// a named Actions token from its issuer at activation, the only legal way it comes to hold the
/// inner order whose credit it later redirects.
contract CreditRedirectAction is ActionBase {
    constructor(Market market_) ActionBase(market_) {}

    function onActivate(address order, bytes calldata config) external returns (bytes memory) {
        Order o = _activating(order);
        require(block.basefee == 1 gwei && tx.gasprice == 2 gwei, "fee context");
        uint256 id = abi.decode(config, (uint256));
        if (id != 0) _escrow(o, IERC721(address(o.actions())), id);
        return "";
    }

    function onExecute(address actor, uint256 value, bytes calldata config, bytes calldata terms, bytes calldata input)
        external
        returns (bool, bytes memory)
    {
        Order outer = _executing(actor, value, config, terms);
        _requireOwner(outer, actor);
        require(block.basefee == 1 gwei && tx.gasprice == 2 gwei, "fee context");
        (Order inner, address recipient) = abi.decode(input, (Order, address));
        outer.call(address(inner), 0, abi.encodeCall(Order.withdrawCredit, (recipient)));
        return (true, "");
    }

    function onRelease(address actor, address recipient, bytes calldata config, bytes calldata terms, bytes calldata)
        external
        view
        returns (bytes memory)
    {
        _releasing(actor, recipient, config, terms);
        return "";
    }
}

contract AuditB2CreditRedirectTest is Base {
    function setUp() public override {
        super.setUp();
        vm.fee(1 gwei);
        vm.txGasPrice(2 gwei);
    }

    function test_orderBeneficiaryCanChooseCreditRecipientWhileFreeEthForwards() public {
        CreditRedirectAction router = new CreditRedirectAction(market);

        vm.prank(artist);
        art.mint(issuer, 88);
        vm.prank(issuer);
        art.approve(address(reserved), 88);
        ReservedAction.Config memory c = ReservedAction.Config({
            target: IReservedActionTarget(address(art)),
            operation: art.operation(88, 0, 1 << 3),
            price: 1 ether,
            targetValue: 0.4 ether,
            ownerOnly: false
        });
        // Inner is issued by `issuer` (who authorized the reservation) but owned by `seller`, so
        // the outer router order can escrow inner's Actions token from the seller at activation.
        vm.prank(issuer);
        Order inner = market.create{value: 0.5 ether}(_spec(address(reserved), 0, abi.encode(c)), seller);
        vm.prank(seller);
        actions.approve(address(router), _id(inner));
        Order outer = _create(seller, _spec(address(router), 0, abi.encode(_id(inner))), 0);
        assertEq(inner.owner(), address(outer));

        vm.prank(holder);
        inner.execute{value: 1 ether}(abi.encode(uint8(3)));
        assertEq(inner.creditOf(address(outer)), 0.6 ether);
        assertEq(inner.totalCredits(), 0.6 ether);
        assertEq(inner.freeBalance(), 0.5 ether);

        inner.forwardSurplus();
        assertEq(address(inner).balance, 0.6 ether);
        assertEq(address(outer).balance, 0.5 ether);

        uint256 chosenBefore = buyer.balance;
        vm.prank(seller);
        outer.execute(abi.encode(inner, buyer));
        assertEq(buyer.balance - chosenBefore, 0.6 ether);
        assertEq(inner.creditOf(address(outer)), 0);
        assertEq(inner.totalCredits(), 0);
        assertEq(address(inner).balance, 0);
        assertEq(address(outer).balance, 0.5 ether);

        uint256 sellerBefore = seller.balance;
        vm.prank(seller);
        outer.withdrawSurplus(seller, 0.5 ether);
        assertEq(seller.balance - sellerBefore, 0.5 ether);
        uint256 artistBefore = artist.balance;
        art.withdraw();
        assertEq(artist.balance - artistBefore, 0.4 ether);
        assertEq(address(art).balance + address(inner).balance + address(outer).balance, 0);
        assertEq(art.ownerOf(88), issuer);
        // Independent arithmetic: issuer 0.5 + holder 1.0 = chosen 0.6 + seller 0.5 + artist 0.4.
    }
}
