// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Test} from "forge-std/Test.sol";
import {ERC1155Holder} from "@openzeppelin/contracts/token/ERC1155/utils/ERC1155Holder.sol";
import {ScopedMarket} from "../../contracts/scoped/ScopedMarket.sol";
import {Action} from "../../contracts/scoped/Action.sol";
import {Payments} from "../../contracts/scoped/Payments.sol";
import {Spec, Word, Source, Context, IPolicy, Payout} from "../../contracts/scoped/Types.sol";
import {Order, OrderBook} from "../../contracts/scoped/OrderBook.sol";

contract AdversarialTarget is ERC1155Holder {
    uint256 public calls;
    address public caller;
    function run() external payable { ++calls; caller = msg.sender; }
    function fail() external pure { revert("refusal"); }
    function cross(ScopedMarket m, uint256 id) external { m.cancel(id,1); }
}

contract ReentryReceiver is ERC1155Holder {
    ScopedMarket private market;
    uint256 private purchased;
    uint256 private other;
    bool private armed;
    bool public sameIdRejected;
    bool public otherCanceled;
    function post(ScopedMarket m, uint256 id) external payable {
        m.bid{value:msg.value}(id,1,msg.value);
    }
    function buy(ScopedMarket m, uint256 id, uint256 otherId, address seller, uint256 rev)
        external payable
    {
        market = m; purchased = id; other = otherId; armed = true;
        m.buyAndExecute{value:msg.value}(id,seller,1,rev,msg.value,0,1,address(this),0);
        armed = false;
    }
    function onERC1155Received(address, address, uint256 id, uint256, bytes memory)
        public override returns (bytes4)
    {
        if (armed && id == purchased) {
            (bool ok,) = address(market).call(abi.encodeCall(market.execute,(id,1,address(this),0)));
            sameIdRejected = !ok;
            market.cancelBid(other);
            otherCanceled = true;
        }
        return this.onERC1155Received.selector;
    }
}
contract WithdrawalReceiver {
    Payments public immutable p;
    bool public repeatRejected;
    constructor(Payments payments) { p = payments; }
    function withdraw() external { p.withdraw(address(this),1 ether); }
    receive() external payable {
        (bool ok,) = address(p).call(abi.encodeCall(p.withdraw,(address(this),1 ether)));
        repeatRejected = !ok;
    }
}

// Deliberately declares view functions through an interface while attempting SSTORE at runtime.
// The policy receives no mutable callback and cannot affect its own or another account's state.
contract HostilePolicy {
    uint256 public touched;
    bool public deny;
    function setDeny(bool d) external { deny = d; }
    function validate(address) external pure returns (bool) { return true; }
    function backed(address) external returns (bool) {
        if (deny) { ++touched; }
        return true;
    }
    function verify(address,Context calldata,bytes32) external pure returns (bool) { return false; }
    function royaltyInfo(address,uint256) external pure returns(address,uint256) { return (address(0),0); }
    function payouts(address,address,address,uint256,uint256) external pure returns (Payout[2] memory p) { return p; }
}
contract HeapHarness {
    using OrderBook for OrderBook.Book;
    OrderBook.Book private book;
    function put(address who,uint256 price,uint256 rev,bool high) external {
        book.put(who,Order(3,price,0,rev,rev),high);
    }
    function remove(address who,bool high) external { book.remove(who,high); }
    function fill(address who,uint256 q,uint256 rev,bool high) external { book.fill(who,q,rev,high); }
    function best() external view returns(address,Order memory) { return book.best(); }
    function get(address who) external view returns(Order memory) { return book.get(who); }
    function page() external view returns(address[] memory ids,uint256 next) { return book.page(0,64); }
}
contract ScopedAdversarialTest is Test, ERC1155Holder {
    ScopedMarket m;
    AdversarialTarget t;
    Payments p;
    address alice = makeAddr("alice");
    address bob = makeAddr("bob");
    address carol = makeAddr("carol");

    function setUp() public {
        m = new ScopedMarket(address(0)); p = m.payments(); t = new AdversarialTarget();
        vm.deal(alice,100 ether); vm.deal(bob,100 ether); vm.deal(address(this),100 ether);
    }
    function spec(uint256 q) private view returns(Spec memory s) {
        s.target=address(t); s.targetHash=s.target.codehash; s.selector=t.run.selector;
        s.words=new Word[](0); s.supply=q; s.maxUnits=q; s.consumable=true; s.cancelable=true;
        s.surplusTo=alice; s.gasLimit=150_000;
    }
    function create(uint256 q) private returns(uint256 id) {
        Spec memory s=spec(q); vm.prank(alice); id=m.create(s,alice);
    }
    function testPredictedAddressCannotBeHijackedByDifferentIssuer() public {
        Spec memory s=spec(1);
        address predicted=m.predictAction(alice,alice,s,0);
        vm.prank(bob); uint256 front=m.create(s,alice);
        assertTrue(address(uint160(front))!=predicted);
        vm.prank(alice); uint256 id=m.create(s,alice);
        assertEq(address(uint160(id)),predicted);
        assertEq(m.actionOf(id).issuer(),alice);
    }
    function testReceiverCannotReenterSameIdButIndependentCancellationWorks() public {
        uint256 first=create(1); uint256 second=create(1);
        ReentryReceiver r=new ReentryReceiver();
        r.post{value:2 ether}(m,second);
        vm.prank(alice); m.ask(first,1,1 ether,0);
        uint256 rev=m.askOf(first,alice).revision;
        r.buy{value:1 ether}(m,first,second,alice,rev);
        assertTrue(r.sameIdRejected()); assertTrue(r.otherCanceled());
        assertEq(m.totalSupply(first),0); assertEq(m.totalSupply(second),1);
        assertEq(p.creditOf(alice),1 ether); assertEq(p.creditOf(address(r)),2 ether);
        assertEq(m.totalBidEscrow(),0); assertEq(address(m).balance,0); assertEq(t.calls(),1);
    }
    function testWithdrawDebitsBeforeReceiverReentry() public {
        WithdrawalReceiver r=new WithdrawalReceiver(p);
        p.depositFor{value:1 ether}(address(r));
        p.depositFor{value:3 ether}(alice);
        r.withdraw();
        assertTrue(r.repeatRejected()); assertEq(address(r).balance,1 ether);
        assertEq(p.creditOf(address(r)),0); assertEq(p.creditOf(alice),3 ether);
        assertEq(p.totalCredits(),3 ether); assertEq(address(p).balance,3 ether);
    }
    function testPolicyCannotMutateOrUndoIndependentRefund() public {
        HostilePolicy h=new HostilePolicy();
        Spec memory s=spec(1); s.policy=address(h); s.policyHash=s.policy.codehash;
        s.backingPerUnit=1 ether;
        vm.prank(alice); uint256 id=m.create{value:1 ether}(s,alice);
        h.setDeny(true);
        vm.prank(alice); vm.expectRevert(); m.ask(id,1,1 ether,0);
        assertEq(h.touched(),0);
        h.setDeny(false);
        // A false postcondition undoes the target effect and the unit burn.
        vm.prank(alice); vm.expectRevert(); m.execute(id,1,alice,0);
        assertEq(t.calls(),0); assertEq(m.totalSupply(id),1);
        vm.etch(address(h),"");
        vm.prank(alice); m.cancel(id,1);
        assertEq(p.creditOf(alice),1 ether);
    }
    function testOperatorCannotExerciseCancelListOrCancelAnotherBid() public {
        uint256 id=create(2);
        vm.prank(alice); m.setApprovalForAll(bob,true);
        vm.prank(bob); vm.expectRevert(); m.execute(id,1,bob,0);
        vm.prank(bob); vm.expectRevert(); m.cancel(id,1);
        vm.prank(bob); vm.expectRevert(); m.ask(id,1,1 ether,0);
        vm.prank(alice); m.bid{value:1 ether}(id,1,1 ether);
        vm.prank(bob); vm.expectRevert(); m.cancelBid(id);
        vm.prank(bob); m.safeTransferFrom(alice,bob,id,1,"");
        vm.prank(bob); m.execute(id,1,bob,0);
        assertEq(m.balanceOf(alice,id),1); assertEq(t.calls(),1);
    }
    function testDuplicateBatchAndZeroTransfersDoNotLeaveOverstatedAsk() public {
        uint256 id=create(3);
        vm.prank(alice); m.ask(id,3,1 ether,0);
        uint256 rev=m.askOf(id,alice).revision;
        vm.prank(alice); m.safeTransferFrom(alice,bob,id,0,"");
        assertEq(m.askOf(id,alice).revision,rev);
        uint256[] memory ids=new uint256[](2); ids[0]=id; ids[1]=id;
        uint256[] memory q=new uint256[](2); q[0]=2; q[1]=2;
        vm.prank(alice); vm.expectRevert(); m.safeBatchTransferFrom(alice,bob,ids,q,"");
        assertEq(m.askOf(id,alice).revision,rev);
        q[1]=1;
        vm.prank(alice); m.safeBatchTransferFrom(alice,bob,ids,q,"");
        assertEq(m.balanceOf(bob,id),3); assertEq(m.askOf(id,alice).quantity,0);
        assertEq(m.totalSupply(id),3);
    }
    function testUnsolicitedFundsAreNotExecutionBudget() public {
        Spec memory s=spec(2); s.backingPerUnit=1 ether; s.backingSpentPerUnit=0.5 ether; s.valuePerUnit=1 ether;
        vm.prank(alice); uint256 id=m.create{value:2 ether}(s,alice);
        address account=address(m.actionOf(id));
        vm.deal(account,7 ether);
        vm.prank(alice); vm.expectRevert(); m.execute(id,1,alice,0);
        vm.prank(alice); m.execute{value:0.5 ether}(id,1,alice,0);
        assertEq(address(t).balance,1 ether); assertEq(account.balance,6 ether);
        m.sweepSurplus(id);
        assertEq(account.balance,1 ether); assertEq(p.creditOf(alice),5.5 ether);
    }
    function testFuzz_IndexedHeapAgainstIndependentReference(uint256 seed,bool high) public {
        HeapHarness h=new HeapHarness();
        uint256[8] memory price;
        uint256[8] memory qty;
        uint256[8] memory priority;
        uint256[8] memory revision;
        for(uint256 i;i<32;++i) {
            uint256 r=uint256(keccak256(abi.encode(seed,i)));
            uint256 k=r%8; address who=address(uint160(k+100));
            uint256 op=(r>>8)%3;
            if(op==0) {
                price[k]=(r>>16)%16; qty[k]=3; priority[k]=i+1; revision[k]=i+1;
                h.put(who,price[k],i+1,high);
            } else if(op==1) {
                h.remove(who,high); qty[k]=0;
            } else if(qty[k]!=0) {
                h.fill(who,1,i+1,high); --qty[k]; revision[k]=i+1;
            }
            uint256 expected=8; uint256 size;
            for(uint256 j;j<8;++j) {
                Order memory o=h.get(address(uint160(j+100)));
                assertEq(o.quantity,qty[j]);
                if(qty[j]==0) continue;
                ++size; assertEq(o.price,price[j]); assertEq(o.priority,priority[j]); assertEq(o.revision,revision[j]);
                if(expected==8 || (price[j]==price[expected] ? priority[j]<priority[expected] : (high ? price[j]>price[expected] : price[j]<price[expected]))) expected=j;
            }
            (address best,Order memory root)=h.best();
            (address[] memory ids,uint256 next)=h.page();
            assertEq(ids.length,size); assertEq(next,0);
            for(uint256 j;j<ids.length;++j) {
                assertGt(h.get(ids[j]).quantity,0);
                for(uint256 k2;k2<j;++k2) assertTrue(ids[j]!=ids[k2]);
            }
            if(expected==8) { assertEq(best,address(0)); assertEq(root.quantity,0); }
            else { assertEq(best,address(uint160(expected+100))); assertEq(root.quantity,qty[expected]); }
        }
    }
}
