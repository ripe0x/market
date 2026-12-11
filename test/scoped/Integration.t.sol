// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;
import {Test} from "forge-std/Test.sol";
import {ScopedMarket} from "../../contracts/scoped/ScopedMarket.sol";
import {Action} from "../../contracts/scoped/Action.sol";
import {Spec,Word,Source} from "../../contracts/scoped/Types.sol";
import {ReservedMint} from "../../examples/scoped/ReservedMint.sol";
import {ArtworkPermission} from "../../examples/scoped/ArtworkPermission.sol";
import {MintBuyer} from "../../examples/scoped/MintBuyer.sol";

contract ScopedIntegrationTest is Test {
    ScopedMarket m;
    address alice=makeAddr("issuer");
    address bob=makeAddr("buyer");
    address carol=makeAddr("secondary buyer");
    function setUp() public {
        m=new ScopedMarket(address(0));
        vm.deal(alice,100 ether); vm.deal(bob,100 ether); vm.deal(carol,100 ether);
    }
    function mintSpec(ReservedMint t,uint256 supply) private view returns(Spec memory s) {
        s.target=address(t); s.targetHash=s.target.codehash; s.selector=t.mintReserved.selector;
        s.words=new Word[](2); s.words[0]=Word(Source.Units,0); s.words[1]=Word(Source.Beneficiary,0);
        s.supply=supply; s.maxUnits=supply>16?16:supply; s.consumable=true; s.cancelable=true;
        s.deadline=uint64(block.timestamp+1000); s.backingPerUnit=t.price(); s.backingSpentPerUnit=t.price();
        s.valuePerUnit=t.price(); s.surplusTo=alice; s.gasLimit=1_500_000;
        s.policy=address(t); s.policyHash=s.policy.codehash;
    }
    function testKnownResourceToNativeBuyAndMintWithNoModule() public {
        ReservedMint t=new ReservedMint(m,alice,100,0.1 ether);
        MintBuyer consumer=new MintBuyer();
        Spec memory s=mintSpec(t,100);
        vm.prank(alice); uint256 id=m.create{value:10 ether}(s,alice);
        vm.prank(alice); vm.expectRevert(); m.ask(id,100,0.2 ether,0);
        vm.prank(bob); vm.expectRevert(); t.grant(id);
        vm.prank(alice); t.grant(id);
        vm.prank(alice); m.ask(id,100,0.2 ether,0.2 ether);
        vm.prank(bob); uint256 receiptId=consumer.acquire{value:0.6 ether}(t,3,0.6 ether,bob);
        assertEq(consumer.receiptOwner(address(m),receiptId),bob);
        vm.prank(carol); vm.expectRevert(); consumer.claimReceipt(m,receiptId,carol);
        vm.prank(bob); consumer.claimReceipt(m,receiptId,bob);
        assertEq(m.balanceOf(bob,receiptId),1);
        assertEq(consumer.receiptOwner(address(m),receiptId),address(0));
        assertEq(t.ownerOf(1),bob); assertEq(t.ownerOf(3),bob); assertEq(t.totalMinted(),3);
        assertEq(m.totalSupply(id),97); assertEq(t.totalReserved(),97);
        assertEq(address(m.actionOf(id)).balance,9.7 ether);
        assertEq(m.payments().creditOf(alice),0.6 ether);
        vm.prank(alice); m.cancel(id,30);
        assertEq(m.totalSupply(id),67);
        assertEq(m.payments().creditOf(alice),3.6 ether);
        t.reconcile(id); assertEq(t.totalReserved(),67);
        vm.warp(s.deadline);
        t.reconcile(id); assertEq(t.totalReserved(),0);
        vm.prank(alice); m.claim(id,67);
        assertEq(m.payments().creditOf(alice),10.3 ether);
        assertEq(address(m.actionOf(id)).balance,0);
    }
    function testSameMintTargetSupportsSupplyOneAndMany() public {
        ReservedMint t=new ReservedMint(m,alice,100,0.1 ether);
        Spec memory s=mintSpec(t,1);
        vm.prank(alice); uint256 one=m.create{value:0.1 ether}(s,alice);
        vm.prank(alice); t.grant(one);
        vm.prank(alice); m.execute(one,1,bob,0);
        assertEq(t.ownerOf(1),bob); assertEq(m.totalSupply(one),0);
        s=mintSpec(t,10);
        vm.prank(alice); uint256 ten=m.create{value:1 ether}(s,alice);
        vm.prank(alice); t.grant(ten);
        vm.prank(alice); m.execute(ten,2,carol,0);
        assertEq(t.ownerOf(2),carol); assertEq(t.ownerOf(3),carol);
        assertEq(m.totalSupply(ten),8);
    }
    function testReusableArtworkUsesSameActionAndGrantReleasesAfterExpiry() public {
        ArtworkPermission t=new ArtworkPermission(m,alice);
        bytes32 key=keccak256("artwork");
        Spec memory s;
        s.target=address(t); s.targetHash=s.target.codehash; s.selector=t.update.selector;
        s.words=new Word[](3); s.words[0]=Word(Source.Fixed,key); s.words[1]=Word(Source.Number,0); s.words[2]=Word(Source.Holder,0);
        s.maxNumber=1000; s.supply=100; s.maxUnits=1; s.cancelable=true;
        s.deadline=uint64(block.timestamp+1000); s.surplusTo=alice; s.gasLimit=200_000;
        s.policy=address(t); s.policyHash=s.policy.codehash;
        vm.prank(alice); uint256 id=m.create(s,alice);
        vm.prank(alice); t.grant(id);
        vm.prank(alice); m.ask(id,100,0.1 ether,0);
        uint256 rev=m.askOf(id,alice).revision;
        vm.prank(bob); m.buy{value:0.1 ether}(id,alice,1,rev,0.1 ether,0);
        vm.prank(bob); m.execute(id,1,bob,123);
        vm.prank(bob); m.execute(id,1,bob,456);
        assertEq(t.valueOf(key),456); assertEq(t.lastHolder(key),bob);
        assertEq(m.balanceOf(bob,id),1); assertEq(m.totalSupply(id),100);
        vm.prank(bob); m.safeTransferFrom(bob,carol,id,1,"");
        vm.prank(bob); vm.expectRevert(); m.execute(id,1,bob,789);
        vm.prank(carol); m.execute(id,1,carol,789);
        uint64 oldDeadline=s.deadline;
        vm.warp(oldDeadline);
        // Avoid compiler assumptions about block.timestamp remaining fixed across cheatcodes.
        s.deadline=oldDeadline+1000;
        vm.prank(alice); uint256 next=m.create(s,alice);
        vm.prank(alice); t.grant(next);
        assertEq(t.actionForArtwork(key),next);
    }
}
