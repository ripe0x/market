"""Produce a source-bound unsigned release package. No network, keys, signing or broadcast.

Run only on a clean, explicitly selected release candidate with an isolated
Foundry build. A package is qualification input; it is not deployment approval.
"""
import argparse, hashlib, json, re, subprocess
from pathlib import Path

CONTRACTS=("RepriseRenderer","Metadata","Market","Payments","Action","FeePolicy","NFTPolicy","NFTListings")
SOURCES={n:("periphery/RepriseRenderer.sol" if n=="RepriseRenderer" else f"contracts/{n}.sol") for n in CONTRACTS}
TX_CAP=16_777_216
RUNTIME_CAP=24_576
INITCODE_CAP=49_152

def cmd(*args):
    return subprocess.check_output(args,text=True).strip()
def sha(b):
    return hashlib.sha256(b).hexdigest()
def keccak(b):
    return bytes.fromhex(cmd("cast","keccak","0x"+b.hex())[2:])
def valid_address(x):
    if not isinstance(x,str) or not re.fullmatch(r"0x[0-9a-fA-F]{40}",x) or int(x,16)==0:
        raise ValueError("Explicit nonzero address required")
    return x.lower()
def word(x):
    return (int(x,16) if isinstance(x,str) else x).to_bytes(32,"big")
def create_address(deployer,nonce):
    assert type(nonce)==int and 0<=nonce<2**64
    raw=nonce.to_bytes(max(1,(nonce.bit_length()+7)//8),"big")
    encoded=b"\x80" if nonce==0 else raw if nonce<128 else bytes([128+len(raw)])+raw
    payload=b"\x94"+bytes.fromhex(deployer[2:])+encoded
    return "0x"+keccak(bytes([192+len(payload)])+payload)[-20:].hex()

def ast_immutable_names(artifact):
    names={}
    def walk(x):
        if isinstance(x,dict):
            if x.get("nodeType")=="VariableDeclaration" and x.get("mutability")=="immutable":
                names[str(x["id"])]=x["name"]
            for v in x.values():walk(v)
        elif isinstance(x,list):
            for v in x:walk(v)
    walk(artifact.get("ast",{}))
    return names

def runtime_for(artifact,values):
    result=bytearray.fromhex(artifact["runtimeTemplateHex"][2:])
    seen=set()
    for node,refs in artifact["immutableReferences"].items():
        name=artifact["immutableVariables"].get(node)
        if name not in values:raise ValueError("Unexpected immutable "+str(name))
        seen.add(name)
        for ref in refs:
            start=ref["start"]; end=start+ref["length"]
            assert ref["length"]==32 and 0<=start<end<=len(result)
            result[start:end]=word(values[name])
    assert seen==set(values)
    return bytes(result)

def role_identity(market,issuer,implementation,target,target_hash,signature,sources,maximum,owner,chain,nonce):
    selector=keccak(signature.encode())[:4].ljust(32,b"\0")
    words=word(len(sources))+b"".join(word(s)+word(0) for s in sources)
    spec=b"".join([word(target),target_hash,selector,word(19*32),
        word(0),word(maximum),word(1),word(1),word(0),word(0),word(0),
        word(0),word(0),word(0),word(0),word(owner),word(0),word(0),word(19*32+len(words))])+words+word(0)
    payload=word(issuer)+word(chain)+word(96)+spec
    prefix=bytes.fromhex("363d3d373d3d3d363d73"+implementation[2:]+"5af43d82803e903d91602b57fd5bf3")
    runtime=prefix+payload
    init=b"\x61"+len(runtime).to_bytes(2,"big")+bytes.fromhex("3d81600a3d39f3")+runtime
    salt=keccak(word(issuer)+word(owner)+word(nonce)+keccak(word(32)+spec))
    address="0x"+keccak(b"\xff"+bytes.fromhex(market[2:])+salt+keccak(init))[-20:].hex()
    return address,runtime

def plan(config,artifacts):
    required={"chainId","deployer","startingNonce","incomeOwner","rateOwner","initialFeeBps"}
    if set(config)!=required: raise ValueError("Exact config fields required; never provide signing secrets")
    chain=config["chainId"]; nonce=config["startingNonce"]; rate=config["initialFeeBps"]
    if type(chain)!=int or chain not in (1,11155111,31337): raise ValueError("Unsupported explicit chain ID")
    if type(nonce)!=int or not 0<=nonce<2**64-7: raise ValueError("Explicit nonce required")
    if type(rate)!=int or not 0<=rate<=100: raise ValueError("Fee must be 0..100 bps")
    deployer=valid_address(config["deployer"])
    income=valid_address(config["incomeOwner"])
    rate_owner=valid_address(config["rateOwner"])
    addrs={n:create_address(deployer,nonce+i) for i,n in [(0,"RepriseRenderer"),(1,"Metadata"),(2,"Market"),(3,"FeePolicy"),(5,"NFTPolicy"),(6,"NFTListings")]}
    addrs["Payments"]=create_address(addrs["Market"],1)
    addrs["Action"]=create_address(addrs["Market"],2)
    rt={}
    def materialize(name,values):
        rt[name]=runtime_for(artifacts[name],values)
    art=addrs["RepriseRenderer"]; md=addrs["Metadata"]; m=addrs["Market"]
    p=addrs["Payments"]; impl=addrs["Action"]; f=addrs["FeePolicy"]; policy=addrs["NFTPolicy"]
    materialize("RepriseRenderer",{})
    materialize("Metadata",{"artwork":art,"artworkHash":int.from_bytes(keccak(rt["RepriseRenderer"]),"big")})
    materialize("Market",{"payments":p,"metadata":md,"metadataHash":int.from_bytes(keccak(rt["Metadata"]),"big"),"implementation":impl})
    materialize("Payments",{"market":m})
    materialize("Action",{"market":m,"payments":p,"implementationSelf":impl})
    materialize("FeePolicy",{"market":m,"incomeOwner":income,"rateOwner":rate_owner})
    addrs["Income"],rt["Income"]=role_identity(m,f,impl,p,keccak(rt["Payments"]),"withdraw(address,uint256)",[3,5],2**256-1,income,chain,0)
    addrs["Rate"],rt["Rate"]=role_identity(m,f,impl,f,keccak(rt["FeePolicy"]),"setRate(uint16)",[5],100,rate_owner,chain,1)
    materialize("NFTPolicy",{"market":m,"feePolicy":f,"income":addrs["Income"]})
    materialize("NFTListings",{"market":m,"policy":policy})
    assert len(set(addrs.values()))==len(addrs)
    if any(a in set(addrs.values()) for a in (income,rate_owner,deployer)):
        raise ValueError("Role/deployer overlaps planned contract")
    args={"RepriseRenderer":b"","Metadata":word(addrs["RepriseRenderer"]),"Market":word(addrs["Metadata"]),
          "FeePolicy":word(addrs["Market"])+word(income)+word(rate_owner)+word(rate),
          "NFTPolicy":word(addrs["Market"])+word(addrs["FeePolicy"]),
          "NFTListings":word(addrs["NFTPolicy"])}
    steps=[]
    for i,label in enumerate(("RepriseRenderer","Metadata","Market","FeePolicy","initialize","NFTPolicy","NFTListings")):
        if label=="initialize":
            data=keccak(b"initialize()")[:4]
            steps.append({"nonce":nonce+i,"kind":"call","to":addrs["FeePolicy"],"valueWei":"0","data":"0x"+data.hex(),"label":label})
        else:
            creation=bytes.fromhex(artifacts[label]["creationHex"][2:])+args[label]
            if len(creation)>INITCODE_CAP: raise ValueError("Initcode including constructor exceeds limit")
            steps.append({"nonce":nonce+i,"kind":"create","expectedAddress":addrs[label],"valueWei":"0",
                          "initcodeBytes":len(creation),"data":"0x"+creation.hex(),"label":label})
    return {"status":"UNSIGNED PLAN ONLY","chainId":chain,"deployer":deployer,"startingNonce":nonce,
            "incomeOwner":income,"rateOwner":rate_owner,"initialFeeBps":rate,"expectedAddresses":addrs,
            "steps":steps,"transactionGasCap":TX_CAP,"expectedRuntimeKeccak":{name:"0x"+keccak(code).hex() for name,code in rt.items()},
            "requires":["owner-confirmed configuration","fresh read-only nonce and address preflight",
                        "independent review approval","exact artifact freeze","separate signing/deployment approval"]}

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("artifact_dir",type=Path)
    parser.add_argument("output_dir",type=Path)
    parser.add_argument("--config",type=Path,help="explicit nonsecret configuration for unsigned plan")
    parser.add_argument("--verify-local-manifest",type=Path,help="compare planned addresses against completed local rehearsal")
    args=parser.parse_args()
    assert cmd("git","status","--porcelain","--untracked-files=no")=="","tracked checkout must be clean"
    assert Path("VERSION").read_text().strip()=="1.0.0"
    artifacts={}
    sources={}
    for name in CONTRACTS:
        path=args.artifact_dir/(name+".sol")/(name+".json")
        artifact=json.loads(path.read_text())
        init=artifact["bytecode"]["object"]; runtime=artifact["deployedBytecode"]["object"]
        raw_init=bytes.fromhex(init.removeprefix("0x")); raw_runtime=bytes.fromhex(runtime.removeprefix("0x"))
        assert 0<len(raw_init)<=INITCODE_CAP and 0<len(raw_runtime)<=RUNTIME_CAP,name
        abi=artifact["abi"]
        refs=artifact["deployedBytecode"].get("immutableReferences",{})
        artifacts[name]={"source":SOURCES[name],"sourceSha256":sha(Path(SOURCES[name]).read_bytes()),
                         "abi":abi,"abiSha256":sha(json.dumps(abi,sort_keys=True,separators=(",",":")).encode()),
                         "creationHex":"0x"+raw_init.hex(),"creationSha256":sha(raw_init),"creationBytes":len(raw_init),
                         "runtimeTemplateHex":"0x"+raw_runtime.hex(),"runtimeTemplateSha256":sha(raw_runtime),
                         "runtimeBytes":len(raw_runtime),"immutableReferences":refs,"immutableVariables":ast_immutable_names(artifact)}
    for path in cmd("git","ls-files","contracts","periphery/RepriseRenderer.sol","script/market","test/market","test/fork","examples/market","foundry.toml",".gitmodules","VERSION",".github/workflows/test.yml","docs/market/validate_model.py").splitlines():
        if Path(path).is_file(): sources[path]=sha(Path(path).read_bytes())
    package={"status":"candidate; not authorized for deployment","version":"1.0.0",
             "revision":cmd("git","rev-parse","HEAD"),"tree":cmd("git","rev-parse","HEAD^{tree}"),
             "toolchain":cmd("forge","--version"),"submodules":cmd("git","submodule","status","--recursive").splitlines(),
             "sourceSha256":sources,"contracts":artifacts}
    args.output_dir.mkdir(parents=True,exist_ok=True)
    (args.output_dir/"candidate.json").write_text(json.dumps(package,sort_keys=True,indent=2)+"\n")
    abi_dir=args.output_dir/"abi"
    abi_dir.mkdir(exist_ok=True)
    for name,artifact in artifacts.items():
        (abi_dir/(name+".json")).write_text(json.dumps(artifact["abi"],indent=2)+"\n")
    if args.config:
        unsigned=plan(json.loads(args.config.read_text()),artifacts)
        (args.output_dir/"unsigned-plan.json").write_text(json.dumps(unsigned,indent=2)+"\n")
        if args.verify_local_manifest:
            assert unsigned["chainId"]==31337
            local=json.loads(args.verify_local_manifest.read_text())
            assert local["revision"]==package["revision"]
            for label,address in unsigned["expectedAddresses"].items():
                assert local["contracts"][label]["address"].lower()==address.lower(),label
                assert local["contracts"][label]["runtimeKeccak"].lower()==unsigned["expectedRuntimeKeccak"][label].lower(),label
            assert local["incomeOwner"].lower()==unsigned["incomeOwner"]
            assert local["rateOwner"].lower()==unsigned["rateOwner"]
            for label in CONTRACTS:
                assert local["contracts"][label]["abiSha256"]==artifacts[label]["abiSha256"],label
                assert local["contracts"][label]["creationSha256"]==artifacts[label]["creationSha256"],label
            assert len(local["transactions"])==len(unsigned["steps"])
            for actual,step in zip(local["transactions"],unsigned["steps"]):
                assert actual["nonce"]==step["nonce"]
                assert actual["from"].lower()==unsigned["deployer"]
                assert actual["valueWei"]==step["valueWei"]
                assert (actual.get("to") or "").lower()==(step.get("to") or "").lower()
                assert actual["dataSha256"]==sha(bytes.fromhex(step["data"][2:]))
            print("PASS all unsigned plan transactions, expected addresses and exact artifact identities match private-chain readback")
    elif args.verify_local_manifest:
        raise ValueError("A config is required for plan verification")
    print("PASS source-bound release package; no signing or network operations")

if __name__=="__main__":
    main()
