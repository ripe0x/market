"""Independent signed-local receipt and immutable-binding readback. No public RPC or signing."""
import hashlib, json, subprocess, sys
from pathlib import Path
from verify_receipts import checked_transactions, number
rpc, path, artifact_dir = sys.argv[1:]
assert rpc == "http://127.0.0.1:18545"
def cast(*args):
    return subprocess.check_output(["cast", *args, "--rpc-url", rpc], text=True).strip()
assert cast("chain-id") == "31337"
record = json.load(open(path))
txs = record["transactions"]
receipts = record["receipts"]
assert len(receipts) == len(txs) == 7, (len(receipts), len(txs))
actual_txs=checked_transactions(cast, record)
# Use ordered actual CREATE receipts, not optional Foundry contract-name annotations.
names = {0:"RepriseRenderer",1:"Metadata",2:"Market",3:"FeePolicy",5:"NFTPolicy",6:"NFTListings"}
created = {}
for i, name in names.items():
    assert txs[i]["transactionType"] == "CREATE"
    address = receipts[i].get("contractAddress") or txs[i].get("contractAddress")
    assert address and int(address,16)!=0
    created[name] = address
assert txs[4]["transactionType"] == "CALL"
def raw(addr, sig, *args):
    return cast("call", addr, sig, *args)
def u(addr,sig,*args):
    return int(raw(addr,sig,*args),16)
def addr(addr_,sig,*args):
    return "0x"+raw(addr_,sig,*args)[-40:].lower()
def eq(a,b):
    assert a.lower()==b.lower(), (a,b)
m=created["Market"]
f=created["FeePolicy"]
n=created["NFTPolicy"]
listings=created["NFTListings"]
md=created["Metadata"]
art=created["RepriseRenderer"]
# CREATE address for a newly created contract's first and second child.
# EIP161 initializes its nonce to one; these constructors make exactly two children.
def created_address(creator,nonce):
    assert 0<=nonce<128
    encoded=bytes.fromhex("d694"+creator[2:])+(b"\x80" if nonce==0 else bytes([nonce]))
    digest=subprocess.check_output(["cast","keccak","0x"+encoded.hex()],text=True).strip()
    return "0x"+digest[-40:].lower()
for i,label in names.items():
    eq(created[label],created_address(actual_txs[i]["from"],number(actual_txs[i]["nonce"])))
payments=created_address(m,1)
implementation=created_address(m,2)
eq(addr(m,"payments()"),payments)
eq(addr(m,"implementation()"),implementation)
eq(addr(m,"metadata()"),md)
eq(addr(md,"artwork()"),art)
assert raw(m,"metadataHash()").lower() == subprocess.check_output(["cast","keccak",cast("code",md)],text=True).strip().lower()
assert raw(md,"artworkHash()").lower() == subprocess.check_output(["cast","keccak",cast("code",art)],text=True).strip().lower()
eq(addr(f,"market()"),m)
eq(addr(n,"market()"),m)
eq(addr(n,"feePolicy()"),f)
eq(addr(listings,"market()"),m)
eq(addr(listings,"policy()"),n)
eq(addr(payments,"market()"),m)
eq(addr(implementation,"market()"),m)
eq(addr(implementation,"payments()"),payments)
assert u(f,"initialized()")==1 and u(f,"rate()")==100
signer=actual_txs[0]["from"].lower()
rate_owner="0x70997970c51812dc3a010c7d01b50e0d17dc79c8"  # disposable Anvil account 1
assert all(t["from"].lower()==signer for t in actual_txs)
assert [number(t["nonce"]) for t in actual_txs]==list(range(7))
assert all(number(t["value"])==0 for t in actual_txs)
assert actual_txs[4]["to"].lower()==f.lower()
assert actual_txs[4]["input"].lower()==subprocess.check_output(["cast","sig","initialize()"],text=True).strip().lower()
eq(addr(f,"incomeOwner()"),signer)
eq(addr(f,"rateOwner()"),rate_owner)
assert signer.lower()!=rate_owner.lower()
ids=[u(f,"incomeId()"),u(f,"rateId()")]
assert ids[0]!=ids[1]
eq(addr(n,"income()"),f"0x{ids[0]:040x}")
# Verify complete role configuration from independently constructed ABI encoding.
# The tuple is dynamic (words and policyConfig), so the outer encoding starts with
# issuer, creation chain ID and offset. No decoder output is used as expected data.
def w(x):
    return int(x,0).to_bytes(32,"big") if isinstance(x,str) else int(x).to_bytes(32,"big")
def h(data):
    return subprocess.check_output(["cast","keccak","0x"+data.hex()],text=True).strip().lower()
def role_spec(target, signature, sources, maximum, owner):
    target_hash=h(bytes.fromhex(cast("code",target).removeprefix("0x")))
    sel=bytes.fromhex(subprocess.check_output(["cast","sig",signature],text=True).strip()[2:]).ljust(32,b"\0")
    words=w(len(sources))+b"".join(w(source)+w(0) for source in sources)
    head=b"".join([w(target),w(target_hash),sel,w(19*32),
        w(0),w(maximum),w(1),w(1),w(0),w(0),w(0),
        w(0),w(0),w(0),w(0),w(owner),w(0),w(0),w(19*32+len(words))])
    return head+words+w(0)
role_specs={
    "Income":role_spec(payments,"withdraw(address,uint256)",[3,5],2**256-1,signer),
    "Rate":role_spec(f,"setRate(uint16)",[5],100,rate_owner),
}
def code_hash(address):
    return h(bytes.fromhex(cast("code",address).removeprefix("0x")))
proxy_prefix=bytes.fromhex("363d3d373d3d3d363d73"+implementation[2:]+"5af43d82803e903d91602b57fd5bf3")
# Bind predicted role addresses to the exact immutable payload and issuer nonce.
def expected_role(label,owner,nonce):
    spec=role_specs[label]
    payload=w(f)+w(31337)+w(96)+spec
    runtime=proxy_prefix+payload
    init=bytes.fromhex("61")+len(runtime).to_bytes(2,"big")+bytes.fromhex("3d81600a3d39f3")+runtime
    salt=h(w(f)+w(owner)+w(nonce)+w(h(w(32)+spec)))
    digest=h(b"\xff"+bytes.fromhex(m[2:])+bytes.fromhex(salt[2:])+bytes.fromhex(h(init)[2:]))
    return int(digest[-40:],16)
assert ids==[expected_role("Income",signer,0),expected_role("Rate",rate_owner,1)],"role address mismatch"
# Exact ABI constructor arguments, independent of deployed getters.
constructor_args={
    "RepriseRenderer":b"",
    "Metadata":w(art),
    "Market":w(md),
    "FeePolicy":w(m)+w(signer)+w(rate_owner)+w(100),
    "NFTPolicy":w(m)+w(f),
    "NFTListings":w(n),
}
immutable_values={
    "RepriseRenderer":{},
    "Metadata":{"artwork":art,"artworkHash":code_hash(art)},
    "Market":{"payments":payments,"metadata":md,"metadataHash":code_hash(md),"implementation":implementation},
    "FeePolicy":{"market":m,"incomeOwner":signer,"rateOwner":rate_owner},
    "NFTPolicy":{"market":m,"feePolicy":f,"income":f"0x{ids[0]:040x}"},
    "NFTListings":{"market":m,"policy":n},
    "Payments":{"market":m},
    "Action":{"market":m,"payments":payments,"implementationSelf":implementation},
}
def immutable_ast_names(artifact):
    result={}
    def walk(x):
        if isinstance(x,dict):
            if x.get("nodeType")=="VariableDeclaration" and x.get("mutability")=="immutable":
                result[str(x["id"])]=x["name"]
            for v in x.values(): walk(v)
        elif isinstance(x,list):
            for v in x: walk(v)
    walk(artifact.get("ast",{}))
    return result
accounts=[]
for id_,owner in zip(ids,[signer,rate_owner]):
    action=f"0x{id_:040x}"
    accounts.append(action)
    assert u(m,"isAction(uint256)",str(id_))==1
    assert u(m,"totalSupply(uint256)",str(id_))==1
    assert u(m,"balanceOf(address,uint256)",owner,str(id_))==1
    eq(addr(action,"market()"),m)
    eq(addr(action,"payments()"),payments)
    eq(addr(action,"issuer()"),f)
    assert u(action,"commitment()")!=0
manifest={"chainId":31337,"contracts":{},"incomeOwner":signer,"rateOwner":rate_owner,"incomeId":str(ids[0]),"rateId":str(ids[1]),"revision":subprocess.check_output(["git","rev-parse","HEAD"],text=True).strip()}
for label, address in {**created,"Payments":payments,"Action":implementation,"Income":accounts[0],"Rate":accounts[1]}.items():
    code=cast("code",address)
    actual=bytes.fromhex(code.removeprefix("0x"))
    size=len(actual)
    assert 0<size<=24_576
    if label in ("Income","Rate"):
        expected=bytes.fromhex("363d3d373d3d3d363d73"+implementation[2:]+"5af43d82803e903d91602b57fd5bf3")
        spec=role_specs[label]
        payload=w(f)+w(31337)+w(96)+spec
        assert actual==expected+payload, ("immutable role runtime mismatch",label)
        assert raw(address,"spec()").lower()=="0x"+(w(32)+spec).hex()
        commitment=h(w(31337)+w(m)+w(address)+w(f)+w(160)+spec)
        assert raw(address,"commitment()").lower()==commitment
    else:
        artifact=json.loads((Path(artifact_dir)/(label+".sol")/(label+".json")).read_text())
        compiled=artifact["deployedBytecode"]
        if label in created:
            idx=next(i for i,name in names.items() if name==label)
            tx=actual_txs[idx]
            init=bytes.fromhex((tx.get("input") or tx.get("data")).removeprefix("0x"))
            creation=bytes.fromhex(artifact["bytecode"]["object"].removeprefix("0x"))
            assert init==creation+constructor_args[label], ("creation bytecode or constructor mismatch",label)
        expected=bytearray.fromhex(compiled["object"].removeprefix("0x"))
        assert len(expected)==size, (label,len(expected),size)
        # Fill every compiler-reported immutable slot with the independently
        # calculated expected value, never with bytes copied from live runtime.
        ast_names=immutable_ast_names(artifact)
        seen=set()
        for node,refs in compiled.get("immutableReferences",{}).items():
            name=ast_names.get(node)
            assert name in immutable_values[label],("unknown immutable",label,node,name)
            seen.add(name)
            value=w(immutable_values[label][name])
            for ref in refs:
                start=ref["start"]; end=start+ref["length"]
                assert ref["length"]==32 and 0<=start<end<=len(expected)
                expected[start:end]=value
        assert seen==set(immutable_values[label]),("missing immutable",label,seen)
        assert bytes(expected)==actual, ("exact runtime mismatch",label)
    entry={"address":address,"runtimeBytes":size,"runtimeKeccak":subprocess.check_output(["cast","keccak",code],text=True).strip()}
    if label not in ("Income","Rate"):
        entry["abiSha256"]=hashlib.sha256(json.dumps(artifact["abi"],sort_keys=True,separators=(",",":")).encode()).hexdigest()
        entry["creationSha256"]=hashlib.sha256(bytes.fromhex(artifact["bytecode"]["object"].removeprefix("0x"))).hexdigest()
    manifest["contracts"][label]=entry
    if label in ("Action","Payments","Market","NFTListings"):
        # Exclude Solidity CBOR trailer and skip PUSH immediate bytes, not arbitrary byte matches.
        metadata_length=int.from_bytes(actual[-2:],"big")
        assert metadata_length+2 < len(actual)
        executable=actual[:len(actual)-metadata_length-2]
        pos=0
        while pos<len(executable):
            opcode=executable[pos]
            assert opcode not in (0xf2,0xf4,0xff), ("unexpected privileged opcode",label,pos,hex(opcode))
            pos+=1+(opcode-0x5f if 0x60<=opcode<=0x7f else 0)
    print("PASS runtime",label,address,size,"bytes")
manifest["transactions"]=[{"nonce":number(tx["nonce"]),"from":tx["from"],"to":tx.get("to"),"valueWei":str(number(tx["value"])),"dataSha256":hashlib.sha256(bytes.fromhex((tx.get("input") or tx.get("data") or "0x").removeprefix("0x"))).hexdigest(),"gasLimit":number(tx["gas"])} for tx in actual_txs]
Path("scoped-evidence/deployment-manifest.json").write_text(json.dumps(manifest,indent=2)+"\n")
print("PASS seven signed local transactions; exact constructor, runtime and role configuration readback")
