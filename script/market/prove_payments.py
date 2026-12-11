"""Symbolic proofs for the mathematical transitions of Payments.

This is an SMT proof of a specified abstract model, not verification of Solidity,
compiler output, EVM callbacks or all integrations. The matching implementation
must be reviewed and tested separately. No external state, RPC or signing.
"""
from z3 import Array, IntSort, Ints, Select, Store, Solver, And, Or, Not, Implies, unsat

MAX=(1<<256)-1
balance, total, amount, owner, recipient, index = Ints("balance total amount owner recipient index")
credits=Array("credits",IntSort(),IntSort())
c=Select(credits,owner)
r=Select(credits,recipient)
base=And(0<=total,total<=balance,balance<=MAX,
         0<=c,c<=total,0<=r,r<=total,
         0<=Select(credits,index),Select(credits,index)<=total,
         amount>=0,amount<=MAX)
def prove(name, assumptions, property_):
    s=Solver()
    s.add(assumptions,Not(property_))
    result=s.check()
    assert result==unsat,(name,result)
    print("UNSAT counterexample:",name)

# Global accounting assumes total is the sum of credits initially. The proofs
# show the sum changes by exactly the one modified mapping entry's delta.
dep=Store(credits,recipient,r+amount)
dtotal=total+amount
dbal=balance+amount
deposit_pre=And(base,dbal<=MAX)
prove("deposit preserves solvency and uint256 bounds",deposit_pre,
      And(dtotal<=dbal,0<=dtotal,dtotal<=MAX,0<=r+amount,r+amount<=MAX))
prove("deposit changes only intended beneficiary",deposit_pre,
      And(Select(dep,recipient)==r+amount,Implies(index!=recipient,Select(dep,index)==Select(credits,index))))
prove("deposit liability delta equals credit and cash delta",deposit_pre,
      And(dtotal-total==Select(dep,recipient)-r,dbal-balance==dtotal-total))

withdraw_pre=And(base,amount<=c)
wd=Store(credits,owner,c-amount)
wtotal=total-amount
wbal=balance-amount
prove("withdrawal preserves solvency and nonnegative credit",withdraw_pre,
      And(0<=wtotal,wtotal<=wbal,wbal<=MAX,0<=Select(wd,owner)))
prove("withdrawal only debits authenticated owner",withdraw_pre,
      And(Select(wd,owner)==c-amount,Implies(index!=owner,Select(wd,index)==Select(credits,index))))
prove("withdrawal debit equals ETH delivered",withdraw_pre,
      And(total-wtotal==c-Select(wd,owner),balance-wbal==total-wtotal))
prove("insufficient credit is outside admissible withdrawal",And(base,amount>c),Not(withdraw_pre))
# The solvency margin is unchanged by deposits and successful withdrawals;
# unallocated ETH increases the margin but cannot create beneficiary credit.
prove("deposit preserves unsolicited surplus",deposit_pre,dbal-dtotal==balance-total)
prove("withdrawal preserves unsolicited surplus",withdraw_pre,wbal-wtotal==balance-total)
prove("forced ETH cannot create a liability",And(base,balance+amount<=MAX),
      And(total<=balance+amount,balance+amount-total>=balance-total))
# Induction: valid operations preserve the invariant for arbitrary nesting
# after effects are reflected in the ledger. Failure restores the entry state
# under the assumed EVM transaction semantics.
prove("debit happens within the original owner's credit",withdraw_pre,
      And(amount<=c,c-amount>=0,wtotal>=0))
print("PASS 11 symbolic transition obligations. Scope: abstract integer arithmetic and mapping updates.")
print("Not a Solidity/EVM proof: initial sum, actual caller identity, control flow, and rollback are assumptions linked to source and EVM tests.")
