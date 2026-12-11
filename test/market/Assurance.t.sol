// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;
import {Test} from "forge-std/Test.sol";
import {Market} from "../../contracts/Market.sol";
import {Payments} from "../../contracts/Payments.sol";
import {Spec,Word,Source} from "../../contracts/Types.sol";

contract CollateralResource {
    uint256 public uses;
    address public recipient;
    function use(address beneficiary) external payable {
        require(msg.value==1 ether);
        ++uses;
        recipient=beneficiary;
    }
}
contract MarketAssuranceTest is Test {
    function testFixedRefundWithPartialBackingExpenditureAndSurrender() public {
        Market market=new Market(address(0));
        Payments p=market.payments();
        CollateralResource target=new CollateralResource();
        address issuer=makeAddr("collateral issuer");
        address buyer=makeAddr("collateral buyer");
        vm.deal(issuer,10 ether);
        vm.deal(buyer,10 ether);
        Spec memory s;
        s.target=address(target); s.targetHash=s.target.codehash; s.selector=target.use.selector;
        s.words=new Word[](1); s.words[0]=Word(Source.Beneficiary,0);
        s.supply=2; s.maxUnits=1; s.consumable=true; s.cancelable=true;
        s.backingPerUnit=1.5 ether; s.backingSpentPerUnit=1 ether; s.valuePerUnit=1 ether;
        s.refundTo=issuer; s.surplusTo=issuer;
        vm.prank(issuer); uint256 id=market.createAndAsk{value:3 ether}(s,issuer,0.2 ether,0.2 ether);
        uint256 orderId=market.askOf(id,issuer).orderId;
        vm.prank(buyer); market.buyAndExecute{value:0.2 ether}(id,issuer,1,orderId,0,1,buyer,0);
        assertEq(target.uses(),1); assertEq(target.recipient(),buyer);
        assertEq(address(target).balance,1 ether);
        assertEq(address(uint160(id)).balance,1.5 ether);
        assertEq(market.totalSupply(id),1);
        assertEq(p.creditOf(issuer),0.7 ether);
        assertEq(p.creditOf(buyer),0);
        assertEq(market.askOf(id,issuer).orderId,orderId);
        vm.prank(buyer); market.buy{value:0.2 ether}(id,issuer,1,orderId,0);
        vm.prank(buyer); market.surrender(id,1);
        assertEq(market.totalSupply(id),0);
        assertEq(address(uint160(id)).balance,0);
        assertEq(p.creditOf(issuer),2.4 ether);
        assertEq(p.creditOf(buyer),0);
        assertEq(address(p).balance,p.totalCredits());
        assertEq(address(market).balance,0);
        assertEq(address(target).balance+p.totalCredits(),3.4 ether);
    }
}
