"""Independent signed-local receipt and immutable-binding readback. No public RPC or signing."""
import hashlib, json, subprocess, sys
from pathlib import Path
rpc, path, artifact_dir = sys.argv[1:]
assert rpc == "http://127.0.0.1:18545"
def cast(*args):
    return subprocess.check_output(["cast", *args, "--rpc-url", rpc], text=True).strip()
assert cast("chain-id") == "31337"
record = json.load(open(path))
def number(x):
    return int(x, 0) if isinstance(x, str) else int(x)
txs = record["transactions"]
receipts = record["receipts"]
assert len(receipts) == len(txs) == 7, (len(receipts), len(txs))
for receipt in receipts:
    assert number(receipt["status"]) == 1
    assert number(receipt["gasUsed"]) <= 16_777_216
    print("PASS signed receipt", receipt["transactionHash"], "gas", number(receipt["gasUsed"]))
# Use ordered actual CREATE receipts, not optional Foundry contract-name annotations.
names = {0:"RepriseRenderer",1:"ScopedMetadata",2:"Market",3:"FeePolicy",5:"NFTPolicy",6:"NFTListings"}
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
md=created["ScopedMetadata"]
art=created["RepriseRenderer"]
payments=addr(m,"payments()")
implementation=addr(m,"implementation()")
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
signer=addr(f,"incomeOwner()")
rate_owner=addr(f,"rateOwner()")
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
        if label=="Market":
            # Historical Market remains in this repository. Select the artifact
            # by exact signed creation code, not an ambiguous short name.
            tx=txs[2]["transaction"]
            init=bytes.fromhex((tx.get("input") or tx.get("data")).removeprefix("0x"))
            matches=[]
            for candidate in Path(artifact_dir).rglob("Market*.json"):
                obj=json.loads(candidate.read_text())
                creation=obj.get("bytecode",{}).get("object","")
                if creation and init.startswith(bytes.fromhex(creation.removeprefix("0x"))):
                    if obj.get("deployedBytecode",{}).get("object"):
                        matches.append((candidate,obj))
            assert len(matches)==1, ("ambiguous Market artifact", [str(x[0]) for x in matches])
            artifact=matches[0][1]
            print("Qualified Market artifact",matches[0][0].relative_to(artifact_dir))
        else:
            artifact=json.loads((Path(artifact_dir)/(label+".sol")/(label+".json")).read_text())
        compiled=artifact["deployedBytecode"]
        if label in created:
            idx=next(i for i,name in names.items() if name==label)
            tx=txs[idx]["transaction"]
            init=bytes.fromhex((tx.get("input") or tx.get("data")).removeprefix("0x"))
            creation=bytes.fromhex(artifact["bytecode"]["object"].removeprefix("0x"))
            assert init.startswith(creation), ("creation bytecode mismatch",label,len(creation),len(init))
        expected=bytearray.fromhex(compiled["object"].removeprefix("0x"))
        assert len(expected)==size, (label,len(expected),size)
        # Bindings were read from live getters above. Compare every other byte exactly.
        for refs in compiled.get("immutableReferences",{}).values():
            for ref in refs:
                start=ref["start"]; end=start+ref["length"]
                expected[start:end]=actual[start:end]
        assert bytes(expected)==actual, ("runtime mismatch",label)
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
Path("scoped-evidence/deployment-manifest.json").write_text(json.dumps(manifest,indent=2)+"\n")
print("PASS seven signed local transactions; fixed bindings and distinct initial role ownership")
