"""Independent signed-local receipt and immutable-binding readback. No public RPC or signing."""
import json, subprocess, sys
rpc, path = sys.argv[1:]
assert rpc == "http://127.0.0.1:18545"
def cast(*args):
    return subprocess.check_output(["cast", *args, "--rpc-url", rpc], text=True).strip()
assert cast("chain-id") == "31337"
record = json.load(open(path))
def number(x):
    return int(x, 0) if isinstance(x, str) else int(x)
txs = record["transactions"]
receipts = record["receipts"]
assert len(receipts) == len(txs) == 6, (len(receipts), len(txs))
for receipt in receipts:
    assert number(receipt["status"]) == 1
    assert number(receipt["gasUsed"]) <= 16_777_216
    print("PASS signed receipt", receipt["transactionHash"], "gas", number(receipt["gasUsed"]))
created = {x["contractName"]: x["contractAddress"] for x in txs if x["transactionType"] == "CREATE"}
def raw(addr, sig, *args):
    return cast("call", addr, sig, *args)
def u(addr,sig,*args):
    return int(raw(addr,sig,*args),16)
def addr(addr_,sig,*args):
    return "0x"+raw(addr_,sig,*args)[-40:].lower()
def eq(a,b):
    assert a.lower()==b.lower(), (a,b)
m=created["ScopedMarket"]
f=created["FeePolicy"]
n=created["NFTPolicy"]
md=created["ScopedMetadata"]
art=created["RepriseRenderer"]
payments=addr(m,"payments()")
implementation=addr(m,"implementation()")
eq(addr(m,"metadata()"),md)
eq(addr(md,"artwork()"),art)
eq(addr(f,"market()"),m)
eq(addr(n,"market()"),m)
eq(addr(n,"feePolicy()"),f)
eq(addr(payments,"market()"),m)
eq(addr(implementation,"market()"),m)
eq(addr(implementation,"payments()"),payments)
assert u(f,"initialized()")==1 and u(f,"rate()")==100
signer=addr(f,"incomeOwner()")
eq(addr(f,"rateOwner()"),signer)
ids=[u(f,"incomeId()"),u(f,"rateId()")]
assert ids[0]!=ids[1]
accounts=[]
for id_ in ids:
    action=f"0x{id_:040x}"
    accounts.append(action)
    assert u(m,"isAction(uint256)",str(id_))==1
    assert u(m,"totalSupply(uint256)",str(id_))==1
    assert u(m,"balanceOf(address,uint256)",signer,str(id_))==1
    eq(addr(action,"market()"),m)
    eq(addr(action,"payments()"),payments)
    eq(addr(action,"issuer()"),f)
    assert u(action,"commitment()")!=0
for label, address in {**created,"Payments":payments,"Action":implementation,"Income":accounts[0],"Rate":accounts[1]}.items():
    code=cast("code",address)
    size=(len(code)-2)//2
    assert 0<size<=24_576
    print("PASS runtime",label,address,size,"bytes")
print("PASS six signed local transactions; fixed bindings and initial role ownership")
