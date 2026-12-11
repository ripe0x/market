"""Read actual signed local receipts and live state independently of the simulation."""
import json, subprocess, sys
from pathlib import Path
from verify_receipts import checked_transactions, number
rpc,path=sys.argv[1:]
assert rpc=="http://127.0.0.1:18545"
def cast(*args):
    return subprocess.check_output(["cast",*args,"--rpc-url",rpc],text=True).strip()
assert cast("chain-id")=="31337"
def u(addr,sig,*args):
    return int(cast("call",addr,sig,*map(str,args)),16)
def address(addr,sig,*args):
    return f"0x{u(addr,sig,*args):040x}"
def topic(sig):
    return subprocess.check_output(["cast","keccak",sig],text=True).strip().lower()
manifest=json.loads(Path("scoped-evidence/deployment-manifest.json").read_text())
record=json.loads(Path(path).read_text())
receipts=record["receipts"]
assert len(receipts)==len(record["transactions"])==14,(len(receipts),len(record["transactions"]))
actual_txs=checked_transactions(cast,record)
m=manifest["contracts"]["Market"]["address"].lower()
f=manifest["contracts"]["FeePolicy"]["address"]
p=manifest["contracts"]["Payments"]["address"]
seller=manifest["incomeOwner"].lower()
buyer=manifest["rateOwner"].lower()
nft=receipts[0]["contractAddress"]
royalty=f"0x{0xBEEF:040x}"
labels=["fixture deploy","mint","approve","atomic list","buy and execute","claim receipt","set fee","approve","second atomic list","bid","accept bid","execute","collect income","withdraw"]
created=[]; used={}; claimed=[]
created_topic=topic("Created(uint256,address,address,bytes32)")
executed_topic=topic("Executed(uint256,address,address,uint256,bytes32,uint256)")
claimed_topic=topic("ReceiptClaimed(uint256,address)")
withdrawn_topic=topic("Withdrawn(address,address,uint256)")
withdrawals=[]
gas={}
for label,r,tx in zip(labels,receipts,actual_txs):
    assert number(r["status"])==1
    used_gas=number(r["gasUsed"])
    assert 0<used_gas<=16_777_216
    gas[label if label not in gas else label+" 2"]={"used":used_gas,"limit":number(tx["gas"])}
    print("PASS lifecycle receipt",label,r["transactionHash"],"gas",used_gas)
    for log in r["logs"]:
        if not log["topics"]: continue
        if log["address"].lower()==p.lower() and log["topics"][0].lower()==withdrawn_topic:
            withdrawals.append((int(log["topics"][1],16),int(log["topics"][2],16),int(log["data"],16)))
        if log["address"].lower()!=m: continue
        t=log["topics"]
        k=t[0].lower()
        if k==created_topic: created.append(int(t[1],16))
        elif k==executed_topic: used[int(t[1],16)]=int(log["data"][-64:],16)
        elif k==claimed_topic: claimed.append(int(t[1],16))
assert len(created)==2 and len(claimed)==1
first,second=created
assert used[first]==claimed[0] and used[second]!=0 and used[second]!=used[first]
assert address(nft,"ownerOf(uint256)",1)==seller
for id_ in created:
    assert u(m,"totalSupply(uint256)",id_)==0
    assert u(m,"isAction(uint256)",id_)==1
assert u(m,"balanceOf(address,uint256)",buyer,claimed[0])==1
assert u(m,"totalSupply(uint256)",used[second])==0
assert u(f,"rate()")==25 and u(m,"totalBidEscrow()")==0
assert u(p,"creditOf(address)",seller)==0
assert u(p,"creditOf(address)",buyer)==1_895_000_000_000_000_000
assert u(p,"creditOf(address)",royalty)==150_000_000_000_000_000
assert u(p,"creditOf(address)",f"0x{int(manifest['incomeId']):040x}")==0
assert u(p,"totalCredits()")==2_045_000_000_000_000_000
assert withdrawals==[(int(manifest["incomeId"]),int(seller,16),15_000_000_000_000_000),
                     (int(seller,16),int(seller,16),940_000_000_000_000_000)], withdrawals
assert int(cast("balance",p))==u(p,"totalCredits()")
assert int(cast("balance",m))==0
Path("scoped-evidence/lifecycle-summary.json").write_text(json.dumps({"revision":manifest["revision"],"transactions":14,"gas":gas,"created":[str(i) for i in created],"claimedReceipt":str(claimed[0]),"vaultCredits":str(u(p,"totalCredits()"))},indent=2)+"\n")
print("PASS actual signed lifecycle ownership, fees, royalty, receipt, escrow and credit readback")
