// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;
import {Test} from "forge-std/Test.sol";
import {Clones} from "@openzeppelin/contracts/proxy/Clones.sol";
import {Action} from "../../contracts/Action.sol";
import {Market} from "../../contracts/Market.sol";
import {Payments} from "../../contracts/Payments.sol";
import {Spec,Word,Source} from "../../contracts/Types.sol";

/// Compare two implementations of the same reads in the same immutable clone.
/// The reference functions preserve the previous full-decode algorithm.
contract ReadComparison is Action {
    constructor(Payments p) Action(p) {}
    function fullExpired() external view returns (bool) {
        Spec memory s=spec(); return s.deadline!=0 && block.timestamp>=s.deadline;
    }
    function fullConsumable() external view returns(bool) { return spec().consumable; }
    function fullMaySurrender() external view returns(bool) {
        Spec memory s=spec(); return s.cancelable || (s.deadline!=0 && block.timestamp>=s.deadline);
    }
    function fullFunding(uint256 q) external view returns(uint256,uint256) {
        Spec memory s=spec(); if(q==0||q>s.maxUnits) revert InvalidContext();
        return(q*(s.valuePerUnit-s.backingSpentPerUnit),q*s.valuePerUnit);
    }
}
contract NarrowReadTarget { function perform() external payable {} }
contract NarrowReadsTest is Test {
    ReadComparison impl;
    Market m;
    NarrowReadTarget target;
    address issuer=address(0xA11CE);
    function setUp() public {
        m=new Market(address(0)); target=new NarrowReadTarget();
        impl=new ReadComparison(m.payments());
    }
    function terms(uint256 words,uint256 configSize,uint64 deadline,bool consume,bool cancelable) private view returns(Spec memory s) {
        s.target=address(target); s.targetHash=s.target.codehash; s.selector=target.perform.selector;
        s.words=new Word[](words);
        for(uint256 i;i<words;++i)s.words[i]=Word(Source.Fixed,bytes32(i+1));
        s.supply=20;s.maxUnits=10;s.consumable=consume;s.cancelable=cancelable;s.deadline=deadline;
        s.backingPerUnit=7;s.backingSpentPerUnit=consume?3:0;s.valuePerUnit=11;
        s.surplusTo=issuer;s.policyConfig=new bytes(configSize);
        for(uint256 i;i<configSize;++i)s.policyConfig[i]=bytes1(uint8(i%251+1));
    }
    function clone(Spec memory s) private returns(ReadComparison a) {
        a=ReadComparison(payable(Clones.cloneWithImmutableArgs(address(impl),abi.encode(issuer,block.chainid,s))));
    }
    function testFuzz_NarrowReadsMatchOrdinaryAbi(uint8 wordCount,uint16 configSize,uint64 deadline,bool consume,bool cancelable,uint8 quantity) public {
        Spec memory s=terms(bound(wordCount,0,8),bound(configSize,0,512),deadline,consume,cancelable);
        ReadComparison a=clone(s);
        uint256 q=bound(quantity,1,s.maxUnits);
        assertEq(a.issuer(),issuer);
        assertEq(a.expired(),a.fullExpired());
        assertEq(a.consumable(),a.fullConsumable());
        assertEq(a.maySurrender(),a.fullMaySurrender());
        (uint256 v,uint256 total)=a.funding(q);
        (uint256 v2,uint256 total2)=a.fullFunding(q);
        assertEq(v,v2);assertEq(total,total2);
        assertEq(keccak256(abi.encode(a.spec())),keccak256(abi.encode(s)));
        vm.expectRevert();a.funding(0);
        vm.expectRevert();a.funding(s.maxUnits+1);
    }
    function testLifecycleBoundaryAndImplementationGuard() public {
        Spec memory s=terms(0,0,uint64(block.timestamp+100),false,false);
        vm.deal(issuer,100 ether);
        vm.prank(issuer);uint256 id=m.create{value:140}(s,issuer);
        Action a=m.actionOf(id);
        assertTrue(m.live(id));assertFalse(a.expired());assertFalse(a.maySurrender());
        vm.warp(s.deadline);
        assertFalse(m.live(id));assertTrue(a.expired());assertTrue(a.maySurrender());
        vm.prank(issuer);m.surrender(id,20);
        assertEq(m.totalSupply(id),0);assertFalse(m.live(id));
        vm.expectRevert();impl.expired();
        vm.expectRevert();impl.issuer();
        vm.expectRevert();impl.funding(1);
    }
    function testBenchNarrowReads() public {
        // Both algorithms read the same warm clone, same terms, same EVM transaction.
        ReadComparison a=clone(terms(8,512,uint64(block.timestamp+100),true,true));
        assertEq(a.fullExpired(),a.expired());
        uint256 g=gasleft(); bool e=a.fullExpired();uint256 oldGas=g-gasleft();
        g=gasleft();bool n=a.expired();uint256 newGas=g-gasleft();
        assertEq(e,n);emit log_named_uint("BENCH full.expired",oldGas);emit log_named_uint("BENCH narrow.expired",newGas);
        g=gasleft();e=a.fullConsumable();oldGas=g-gasleft();
        g=gasleft();n=a.consumable();newGas=g-gasleft();
        assertEq(e,n);emit log_named_uint("BENCH full.consumable",oldGas);emit log_named_uint("BENCH narrow.consumable",newGas);
        g=gasleft();e=a.fullMaySurrender();oldGas=g-gasleft();
        g=gasleft();n=a.maySurrender();newGas=g-gasleft();
        assertEq(e,n);emit log_named_uint("BENCH full.surrenderable",oldGas);emit log_named_uint("BENCH narrow.surrenderable",newGas);
        g=gasleft();(uint256 x,uint256 y)=a.fullFunding(5);oldGas=g-gasleft();
        g=gasleft();(uint256 x2,uint256 y2)=a.funding(5);newGas=g-gasleft();
        assertEq(x,x2);assertEq(y,y2);
        emit log_named_uint("BENCH full.funding",oldGas);emit log_named_uint("BENCH narrow.funding",newGas);
    }
}
