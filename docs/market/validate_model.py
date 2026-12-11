"""Abstract reference checks, NOT EVM tests or formal proof of Solidity.
Run with Python 3. No external dependencies. Fixed random seeds.
"""
from dataclasses import dataclass
from collections import defaultdict, deque
import random

# Independent finite-state exhaustive search: two bidders, one action,
# bid prices 1..2, quantities 1..2, escrow cancellation and partial fills.
# State: remaining orders (price, quantity), escrow, beneficiary credits,
# total deposits, total withdrawn. Compare liabilities to cash flow.
def exhaustive():
    initial=((0,0),(0,0),0,(0,0,0),0,0)
    visited={initial}; frontier={initial}; transitions=0
    for depth in range(7):
        new=set()
        for s in frontier:
            a,b,esc,c,dep,wd=s; orders=[a,b]
            assert esc==sum(p*q for p,q in orders)
            assert dep-wd==esc+sum(c)
            out=[]
            for i,(p,q) in enumerate(orders):
                if q==0:
                    for price in (1,2):
                        for qty in (1,2):
                            o=orders[:];o[i]=(price,qty)
                            out.append((o[0],o[1],esc+price*qty,c,dep+price*qty,wd))
                else:
                    o=orders[:];o[i]=(0,0); cc=list(c);cc[i]+=p*q
                    out.append((o[0],o[1],esc-p*q,tuple(cc),dep,wd))
                    for k in range(1,q+1):
                        o=orders[:];o[i]=(p,q-k) if q>k else (0,0);cc=list(c);cc[2]+=p*k
                        out.append((o[0],o[1],esc-p*k,tuple(cc),dep,wd))
            for i,amt in enumerate(c):
                if amt:
                    cc=list(c);cc[i]=0;out.append((a,b,esc,tuple(cc),dep,wd+amt))
            for t in out:
                transitions+=1
                assert t[2]==sum(p*q for p,q in t[:2]);assert t[4]-t[5]==t[2]+sum(t[3]);assert min(t[2],*t[3])>=0
                if t not in visited:new.add(t)
        visited|=new;frontier=new
    return len(visited),transitions

# Indexed heap, checked against an independently sorted dictionary.
class Book:
    def __init__(self):self.a=[];self.pos={};self.orders={};self.seq=0;self.esc=0;self.credits=defaultdict(int);self.inflow=0;self.outflow=0
    def key(self,i):p,q,s=self.orders[i];return (-p,s,i)
    def swap(self,i,j):self.a[i],self.a[j]=self.a[j],self.a[i];self.pos[self.a[i]]=i;self.pos[self.a[j]]=j
    def up(self,i):
        while i and self.key(self.a[i])<self.key(self.a[(i-1)//2]):j=(i-1)//2;self.swap(i,j);i=j
    def down(self,i):
        while True:
            j=min([i]+[k for k in (2*i+1,2*i+2) if k<len(self.a)],key=lambda k:self.key(self.a[k]))
            if j==i:return
            self.swap(i,j);i=j
    def post(self,i,p,q):
        assert i not in self.orders and p>0 and q>0
        self.seq+=1;self.orders[i]=(p,q,self.seq);self.pos[i]=len(self.a);self.a.append(i);self.up(len(self.a)-1);self.esc+=p*q;self.inflow+=p*q
    def remove(self,i):
        j=self.pos[i];self.swap(j,len(self.a)-1);self.a.pop();del self.pos[i];del self.orders[i]
        if j<len(self.a):
            if j and self.key(self.a[j])<self.key(self.a[(j-1)//2]):self.up(j)
            else:self.down(j)
    def cancel(self,i):p,q,s=self.orders[i];self.credits[i]+=p*q;self.esc-=p*q;self.remove(i)
    def fill(self,i,k,seller):
        p,q,s=self.orders[i];assert 0<k<=q;self.esc-=p*k;self.credits[seller]+=p*k
        if k==q:self.remove(i)
        else:self.orders[i]=(p,q-k,s)
    def withdraw(self,i):self.outflow+=self.credits.pop(i,0)
    def check(self):
        assert len(self.a)==len(self.pos)==len(self.orders)
        assert set(self.a)==set(self.orders)
        assert all(self.pos[x]==i for i,x in enumerate(self.a))
        assert all(self.key(self.a[(i-1)//2])<=self.key(x) for i,x in enumerate(self.a) if i)
        if self.a:assert self.a[0]==min(self.orders,key=self.key)
        assert self.esc==sum(p*q for p,q,s in self.orders.values())
        assert self.inflow-self.outflow==self.esc+sum(self.credits.values())

def heap_test():
    rng=random.Random(7975940);b=Book();b.post(0,100,2);b.post(1,101,1);b.cancel(1);assert b.a[0]==0 and b.orders[0][1]==2;b.check()
    n=100000
    for j in range(n):
        i=rng.randrange(128);op=rng.randrange(4);before={k:v for k,v in b.orders.items() if k!=i}
        if op==0 and i not in b.orders:b.post(i,rng.randrange(1,100),rng.randrange(1,21))
        elif op==1 and i in b.orders:b.cancel(i)
        elif op==2 and i in b.orders:
            order_id=b.orders[i][2]
            b.fill(i,rng.randrange(1,b.orders[i][1]+1),128)
            if i in b.orders:assert b.orders[i][2]==order_id
        elif op==3:b.withdraw(i)
        assert before=={k:v for k,v in b.orders.items() if k!=i},'unrelated order mutated'
        b.check()
    return n

# Rights budget model: exact reserve, exact payer value, no access to free ETH.
# All surplus is distinct from declared backing. For successful use, reserve
# contribution + caller value is forwarded, leftover backing credited to refund
# beneficiary. A failed target is represented as an atomic no-op (EVM rollback
# itself must be tested in Solidity). Both holder and fixed refund recipients.
@dataclass
class Right:
    supply:int; backing:int; contribution:int; cost:int; reusable:bool; fixed:bool
    def __post_init__(self):
        assert 0<=self.contribution<=min(self.backing,self.cost)
        assert not self.reusable or self.contribution==0
        self.bal=[self.supply,0,0];self.reserve=self.supply*self.backing;self.surplus=0;self.credits=[0]*4;self.target=0;self.paid=self.reserve;self.withdrawn=0;self.burned=0;self.expired=False
    def snap(self):return (tuple(self.bal),self.reserve,self.surplus,tuple(self.credits),self.target,self.paid,self.withdrawn,self.burned,self.expired)
    def refund(self,h,k):self.credits[3 if self.fixed else h]+=k
    def use(self,h,k,actual,fails):
        if self.expired or k<=0 or k>self.bal[h] or actual!=(self.cost-self.contribution)*k or fails:return False
        self.paid+=actual;self.target+=self.cost*k
        if not self.reusable:
            self.bal[h]-=k;self.burned+=k;self.reserve-=self.backing*k;self.refund(h,(self.backing-self.contribution)*k)
        return True
    def surrender(self,h,k):
        if 0<k<=self.bal[h]:self.bal[h]-=k;self.burned+=k;self.reserve-=self.backing*k;self.refund(h,self.backing*k)
    def move(self,h,j,k):
        if 0<k<=self.bal[h]:self.bal[h]-=k;self.bal[j]+=k
    def check(self):
        assert sum(self.bal)+self.burned==self.supply
        assert self.reserve==sum(self.bal)*self.backing
        assert self.paid==self.reserve+self.surplus+sum(self.credits)+self.target+self.withdrawn
        assert min(*self.bal,*self.credits,self.reserve,self.surplus)>=0

def rights_test():
    rng=random.Random(42);n=0;rejected=0
    for run in range(400):
        supply=rng.choice([1,2,100]);back=rng.randrange(0,11);cost=rng.randrange(0,11);reuse=bool(rng.randrange(2));c=0 if reuse else rng.randrange(min(back,cost)+1);r=Right(supply,back,c,cost,reuse,bool(rng.randrange(2)))
        for j in range(500):
            n+=1;h=rng.randrange(3);i=rng.randrange(3);k=rng.randrange(1,11);op=rng.randrange(7)
            if op==0:r.move(h,i,k)
            elif op==1:
                before=r.snap();actual=(cost-c)*k+rng.choice([0,0,0,1]);fails=rng.randrange(4)==0
                if not r.use(h,k,actual,fails):assert before==r.snap();rejected+=1
            elif op==2:r.surrender(h,k)
            elif op==3:
                x=rng.randrange(10);r.surplus+=x;r.paid+=x
            elif op==4:r.credits[3]+=r.surplus;r.surplus=0
            elif op==5:r.withdrawn+=r.credits[i];r.credits[i]=0
            elif j>450:r.expired=True
            r.check()
    return n,rejected

# Constrained ABI encoder model. This checks exact bytes/word provenance, not
# whether the target actually interprets those bytes as a static ABI.
def encode(selector,words,account,beneficiary,qty,choice):
    assert len(selector)==4 and 1<=qty and 0<=account<2**160 and 0<beneficiary<2**160
    assert len(words)<=8
    out=bytearray(selector);num=0
    for kind,x,y in words:
        if kind=='fixed':v=x
        elif kind=='self':v=account
        elif kind=='beneficiary':v=beneficiary
        elif kind=='quantity':v=qty
        elif kind=='number':assert x<=choice<=y;v=choice;num+=1
        else:raise AssertionError('unrecognized word')
        assert 0<=v<2**256;out.extend(v.to_bytes(32,'big'))
    assert num<=1 and (num or choice==0)
    return bytes(out)

def template_test():
    rng=random.Random(55);s=bytes.fromhex('23b872dd');a=1;spec=[('self',0,0),('beneficiary',0,0),('fixed',1234,0)];n=10000
    for _ in range(n):
        to=rng.randrange(1,2**160);b=encode(s,spec,a,to,1,0)
        assert len(b)==100 and b[:4]==s and int.from_bytes(b[4:36],'big')==a and int.from_bytes(b[36:68],'big')==to and int.from_bytes(b[68:100],'big')==1234
    for c in (-1,101,2**256):
        try:encode(b'RATE',[('number',0,100)],1,2,1,c)
        except AssertionError:pass
        else:raise AssertionError('bad number accepted')
    return n,3

# Cross-account vault: allocated payments move to a separate liability ledger.
# Income is an ordinary exact withdrawal. Controller changes do not move credit.
# Only the current holder can cause the Income account to authorize its debit.
# Rejected withdrawals are atomic no-ops in this abstraction.
def vault_test():
    rng=random.Random(20261210);credits=defaultdict(int);bid_escrow=[0]*16;backing=[0]*16
    deposits=withdrawn=spent=0;income=100;controller=0;n=100000
    for _ in range(n):
        op=rng.randrange(9);i=rng.randrange(16);j=rng.randrange(16);amt=rng.randrange(1,100)
        if op==0:backing[i]+=amt;deposits+=amt
        elif op==1:bid_escrow[i]+=amt;deposits+=amt
        elif op==2 and bid_escrow[i]>=amt:bid_escrow[i]-=amt;credits[i]+=amt
        elif op==3 and backing[i]>=amt:backing[i]-=amt;spent+=amt
        elif op==4 and bid_escrow[i]>=amt:
            bid_escrow[i]-=amt;fee=amt//100;credits[j]+=amt-fee;credits[income]+=fee
        elif op==5 and backing[i]>=amt:backing[i]-=amt;credits[j]+=amt
        elif op==6 and credits[i]>=amt:credits[i]-=amt;withdrawn+=amt
        elif op==7:controller=i
        elif op==8:
            prior=dict(credits)
            if i==controller and prior.get(income,0)>=amt:
                credits[income]-=amt;withdrawn+=amt
                assert all(credits.get(k,0)==v for k,v in prior.items() if k!=income)
            else:assert prior==dict(credits)
        assert deposits==sum(bid_escrow)+sum(backing)+sum(credits.values())+withdrawn+spent
        assert min(*bid_escrow,*backing,*credits.values(),0)>=0
    return n

# Small exhaustive model of the two-operation vault. A successful withdrawal
# debits before the recipient callback; a failed callback restores the enclosing
# operation, including nested operations. Account identity is an explicit input,
# never a caller-selected debit account. This is an arithmetic model, not EVM proof.
def vault_callbacks():
    cases=0
    def check(state):
        cash,total,credits=state
        assert total==sum(credits)
        assert cash>=total and min(cash,total,*credits)>=0
    def deposit(state,recipient,amount):
        cash,total,credits=state
        cc=list(credits);cc[recipient]+=amount
        out=(cash+amount,total+amount,tuple(cc));check(out);return out
    def debit(state,caller,amount):
        cash,total,credits=state
        if amount>credits[caller]:return None
        cc=list(credits);cc[caller]-=amount
        out=(cash-amount,total-amount,tuple(cc));check(out)
        assert all(out[2][i]==credits[i] for i in range(2) if i!=caller)
        return out
    for a in range(4):
        for b in range(4):
            for forced in range(3):
                start=(a+b+forced,a+b,(a,b));check(start)
                for caller in range(2):
                    for amt in range(5):
                        out=debit(start,caller,amt)
                        for receiver in range(2):
                            for nested_amt in range(5):
                                for donate in range(3):
                                    for accepts in (False,True):
                                        cases+=1
                                        if out is None:
                                            final=start
                                        else:
                                            # Receiver is the actual caller of nested vault operations.
                                            changed=deposit(out,receiver,donate)
                                            nested=debit(changed,receiver,nested_amt)
                                            callback=changed if nested is None else nested
                                            final=callback if accepts else start
                                        check(final)
                                        assert final[0]-final[1]==forced
                                        if out is None or not accepts:assert final==start
    return cases

if __name__=='__main__':
    states,edges=exhaustive();print(f'PASS bounded bid/credit state exploration: {states:,} states, {edges:,} transitions (depth 7)')
    print(f'PASS indexed bid heap vs independent sorted reference: {heap_test():,} attempted operations; unrelated orders unchanged')
    n,r=rights_test();print(f'PASS reserve/accounting model: {n:,} attempted operations, {r:,} rejected uses unchanged')
    n,r=template_test();print(f'PASS byte construction model: {n:,} generated NFT invocations, {r} invalid scalar cases rejected')
    print(f'PASS cross-account payment segregation: {vault_test():,} attempted operations, including exact Income withdrawals and control transfers')
    print(f'PASS bounded vault debit/deposit/receiver rollback model: {vault_callbacks():,} cases')
    print('Scope: abstract arithmetic, order bookkeeping, byte construction; no EVM, deployment, receiver, gas, or external target behavior tested.')