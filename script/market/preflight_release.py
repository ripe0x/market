"""Read-only check of an explicit unsigned deployment plan. No keys or broadcast.

Default RPC is disposable loopback Anvil. Public checks require an explicit
--public-read-only flag and MARKET_RPC_URL, plus separately confirmed config.
"""
import argparse,json,os,subprocess
from pathlib import Path
from prepare_release import plan,TX_CAP

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("package",type=Path)
    parser.add_argument("unsigned_plan",type=Path)
    parser.add_argument("--gas-budget",type=int,required=True,help="sum of reviewed deployment gas allowances")
    parser.add_argument("--max-fee-wei",type=int,required=True)
    parser.add_argument("--public-read-only",action="store_true")
    args=parser.parse_args()
    package=json.loads(args.package.read_text())
    proposed=json.loads(args.unsigned_plan.read_text())
    cfg={k:proposed[k] for k in ("chainId","deployer","startingNonce","incomeOwner","rateOwner","initialFeeBps")}
    assert proposed==plan(cfg,package["contracts"]),"plan differs from package"
    assert 0<args.gas_budget<=len(proposed["steps"])*TX_CAP
    assert 0<args.max_fee_wei<2**256
    if args.public_read_only:
        assert cfg["chainId"] in (1,11155111)
        rpc=os.environ["MARKET_RPC_URL"]
    else:
        assert cfg["chainId"]==31337
        rpc="http://127.0.0.1:18545"
    def query(method,*params):
        return json.loads(subprocess.check_output(["cast","rpc",method,*params,"--rpc-url",rpc],text=True))
    assert int(query("eth_chainId"),16)==cfg["chainId"]
    block=query("eth_getBlockByNumber","latest","false")
    tag=block["number"]
    expected=cfg["startingNonce"]
    assert int(query("eth_getTransactionCount",cfg["deployer"],tag),16)==expected,"deployer nonce changed"
    assert int(query("eth_getTransactionCount",cfg["deployer"],"pending"),16)==expected,"pending nonce changed"
    balance=int(query("eth_getBalance",cfg["deployer"],tag),16)
    required=args.gas_budget*args.max_fee_wei
    assert balance>=required,"insufficient balance for supplied aggregate gas budget"
    for label,address in proposed["expectedAddresses"].items():
        assert query("eth_getCode",address,tag)=="0x",("address has code",label)
        assert int(query("eth_getTransactionCount",address,tag),16)==0,("address nonce nonzero",label)
        assert int(query("eth_getBalance",address,tag),16)==0,("address unexpectedly funded",label)
        print("PASS vacant planned address",label,address)
    assert query("eth_getBlockByNumber",tag,"false")["hash"]==block["hash"],"observed block changed"
    print("PASS read-only preflight",cfg["chainId"],"block",tag,"balance sufficient for supplied budget")
    print("This is a state observation only. Recheck nonce, addresses, gas and authorization before signing.")

if __name__=="__main__":
    main()
