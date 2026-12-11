// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Test} from "forge-std/Test.sol";
import {StdInvariant} from "forge-std/StdInvariant.sol";
import {ScopedMarket} from "../../contracts/scoped/ScopedMarket.sol";
import {Payments} from "../../contracts/scoped/Payments.sol";
import {Spec,Word,Source} from "../../contracts/scoped/Types.sol";
import {Order} from "../../contracts/scoped/OrderBook.sol";

contract AccountingTarget {
    uint256 public units;
    function run(uint256 q,address) external payable { units+=q; }
}

/// @dev Models only known actors, no production code reused for arithmetic or order priority.
/// Handler calls are valid by construction; any unexpected revert is a failure.
contract ScopedSequence is Test {
    ScopedMarket immutable m;
    Payments immutable p;
    AccountingTarget immutable t;
    uint256[2] public ids;
    address[3] public actors;
    struct Ref {uint256 q;uint256 price;uint256 priority;}
    mapping(uint256=>mapping(address=>Ref)) private asks;
    mapping(uint256=>mapping(address=>Ref)) private bids;
    mapping(uint256=>mapping(address=>uint256)) private units;
    mapping(uint256=>uint256) private supply;
    mapping(uint256=>uint256) private surplus;
    mapping(address=>uint256) private credits;
    uint256 private priority;
    uint256 private targetValue;
    uint256 private targetUnits;

    constructor(ScopedMarket m_,AccountingTarget t_,uint256[2] memory ids_,address[3] memory actors_) {
        m=m_; p=m_.payments(); t=t_; ids=ids_; actors=actors_;
        units[ids[0]][actors[0]]=20; supply[ids[0]]=20;
        units[ids[1]][actors[0]]=10; supply[ids[1]]=10;
    }

    function step(uint256 seed) external {
        uint256 id=ids[(seed>>8)%2];
        address who=actors[(seed>>16)%3];
        address other=actors[(seed>>24)%3];
        uint256 r=seed>>32;
        uint256 price=1+(r%20);
        uint256 n=units[id][who];
        uint256 q=n==0?0:1+(r%n);
        uint256 op=seed%12;
        if(op==0 && q!=0) {
            vm.prank(who); m.ask(id,q,price,price);
            asks[id][who]=Ref(q,price,++priority);
        } else if(op==1) {
            vm.prank(who); m.cancelAsk(id); delete asks[id][who];
        } else if(op==2 && supply[id]!=0 && bids[id][who].q==0) {
            q=1+(r%supply[id]);
            vm.prank(who); m.bid{value:q*price}(id,q,price);
            bids[id][who]=Ref(q,price,++priority);
        } else if(op==3 && bids[id][who].q!=0) {
            Ref memory b=bids[id][who];
            vm.prank(who); m.cancelBid(id);
            credits[who]+=b.q*b.price; delete bids[id][who];
        } else if(op==4 && who!=other && asks[id][other].q!=0) {
            Ref storage a=asks[id][other];
            q=1+(r%a.q);
            uint256 gross=q*a.price; uint256 rev=a.priority;
            vm.prank(who); m.buy{value:gross}(id,other,q,rev,0);
            units[id][other]-=q; units[id][who]+=q; credits[other]+=gross;
            a.q-=q; if(a.q==0) delete asks[id][other];
        } else if(op==5 && who!=other && q!=0 && bids[id][other].q!=0) {
            Ref storage b=bids[id][other]; if(q>b.q) q=b.q;
            uint256 gross=q*b.price; uint256 rev=b.priority;
            vm.prank(who); m.sell(id,other,q,rev,gross,0);
            units[id][who]-=q; units[id][other]+=q; credits[who]+=gross;
            b.q-=q; if(b.q==0) delete bids[id][other];
            delete asks[id][who];
        } else if(op==6 && q!=0) {
            vm.prank(who); m.safeTransferFrom(who,other,id,q,"");
            units[id][who]-=q; units[id][other]+=q; delete asks[id][who];
        } else if(op==7 && q!=0) {
            vm.prank(who); m.execute{value:2*q}(id,q,who,0);
            targetUnits+=q;
            if(id==ids[0]) {
                delete asks[id][who];
                units[id][who]-=q; supply[id]-=q; credits[who]+=q; targetValue+=3*q;
            } else targetValue+=2*q;
        } else if(op==8 && q!=0) {
            vm.prank(who); m.surrender(id,q);
            units[id][who]-=q; supply[id]-=q; delete asks[id][who];
            if(id==ids[0]) credits[who]+=2*q;
            else credits[actors[0]]+=q;
        } else if(op==9 && credits[who]!=0) {
            uint256 amount=1+(r%credits[who]);
            vm.prank(who); p.withdraw(who,amount); credits[who]-=amount;
        } else if(op==10) {
            address account=address(m.actionOf(id));
            vm.prank(who); (bool ok,)=account.call{value:price}(""); require(ok);
            surplus[id]+=price;
        } else if(op==11) {
            m.sweepSurplus(id);
            credits[actors[0]]+=surplus[id]; surplus[id]=0;
        }
    }

    function check() external view {
        uint256 escrow; uint256 creditSum;
        for(uint256 i;i<3;++i) {
            address who=actors[i];
            require(p.creditOf(who)==credits[who],"credit mismatch");
            creditSum+=credits[who];
        }
        for(uint256 j;j<2;++j) {
            uint256 id=ids[j]; uint256 unitSum;
            address bestBidder; Ref memory bestBid;
            address bestSeller; Ref memory bestAsk;
            for(uint256 i;i<3;++i) {
                address who=actors[i];
                uint256 n=units[id][who]; unitSum+=n;
                require(m.balanceOf(who,id)==n,"holder units");
                Ref memory a=asks[id][who]; Ref memory b=bids[id][who];
                Order memory aa=m.askOf(id,who); Order memory bb=m.bidOf(id,who);
                require(aa.quantity==a.q && bb.quantity==b.q && a.q<=n,"order quantity");
                if(a.q!=0) {
                    require(aa.price==a.price && aa.orderId==a.priority,"ask terms");
                    if(bestSeller==address(0) || a.price<bestAsk.price || (a.price==bestAsk.price && a.priority<bestAsk.priority)) {
                        bestSeller=who; bestAsk=a;
                    }
                }
                if(b.q!=0) {
                    require(bb.price==b.price && bb.orderId==b.priority,"bid terms");
                    escrow+=b.q*b.price;
                    if(bestBidder==address(0) || b.price>bestBid.price || (b.price==bestBid.price && b.priority<bestBid.priority)) {
                        bestBidder=who; bestBid=b;
                    }
                }
            }
            (address actualBuyer,Order memory rootBid)=m.bestBid(id);
            (address actualSeller,Order memory rootAsk)=m.bestAsk(id);
            require(actualBuyer==bestBidder && rootBid.quantity==bestBid.q,"best bid");
            require(actualSeller==bestSeller && rootAsk.quantity==bestAsk.q,"best ask");
            require(m.totalSupply(id)==unitSum && unitSum==supply[id],"supply");
            require(address(m.actionOf(id)).balance==unitSum*(j==0?2:1)+surplus[id],"action custody");
            require(!m.busy(id),"idle");
        }
        require(m.totalBidEscrow()==escrow && address(m).balance==escrow,"bid custody");
        require(p.totalCredits()==creditSum && address(p).balance==creditSum,"credit custody");
        require(address(t).balance==targetValue && t.units()==targetUnits,"target execution");
    }
}

contract ScopedInvariantTest is StdInvariant,Test {
    ScopedSequence private handler;
    function setUp() public {
        ScopedMarket m=new ScopedMarket(address(0));
        AccountingTarget t=new AccountingTarget();
        address[3] memory actors=[makeAddr("one"),makeAddr("two"),makeAddr("three")];
        for(uint256 i;i<3;++i) vm.deal(actors[i],100 ether);
        Spec memory s;
        s.target=address(t); s.targetHash=s.target.codehash; s.selector=t.run.selector;
        s.words=new Word[](2); s.words[0]=Word(Source.Units,0); s.words[1]=Word(Source.Beneficiary,0);
        s.supply=20; s.maxUnits=20; s.consumable=true; s.cancelable=true;
        s.backingPerUnit=2; s.backingSpentPerUnit=1; s.valuePerUnit=3;
        s.surplusTo=actors[0]; 
        uint256[2] memory ids;
        vm.prank(actors[0]); ids[0]=m.create{value:40}(s,actors[0]);
        s.supply=10; s.maxUnits=10; s.consumable=false; s.backingPerUnit=1; s.backingSpentPerUnit=0; s.valuePerUnit=2;
        s.refundTo=actors[0];
        vm.prank(actors[0]); ids[1]=m.create{value:10}(s,actors[0]);
        handler=new ScopedSequence(m,t,ids,actors);
        bytes4[] memory selectors=new bytes4[](1); selectors[0]=handler.step.selector;
        targetContract(address(handler)); targetSelector(FuzzSelector({addr:address(handler),selectors:selectors}));
    }
    /// forge-config: default.invariant.fail-on-revert = true
    function invariantSupplyOrdersAndCustodyMatchIndependentModel() public view { handler.check(); }
}
