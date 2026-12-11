"""Read and check signed receipts from the disposable local chain only."""
import json, subprocess

TX_GAS_CAP = 16_777_216
INITCODE_CAP = 49_152
CHAIN_ID = 31337

def number(x):
    return int(x, 0) if isinstance(x, str) else int(x)

def same_address(a,b):
    return a is not None and b is not None and a.lower()==b.lower()

def checked_transactions(cast, record):
    assert number(record["chain"])==CHAIN_ID
    assert len(record["transactions"])==len(record["receipts"])
    actual=[]
    for t,r in zip(record["transactions"],record["receipts"]):
        txhash=r["transactionHash"]
        assert t["hash"].lower()==txhash.lower()
        tx=json.loads(cast("rpc","eth_getTransactionByHash",txhash))
        live=json.loads(cast("rpc","eth_getTransactionReceipt",txhash))
        assert tx["hash"].lower()==txhash.lower()==live["transactionHash"].lower()
        assert number(tx["chainId"])==CHAIN_ID
        assert number(live["status"])==number(r["status"])==1
        assert same_address(tx["from"],r["from"])
        assert live["blockHash"].lower()==r["blockHash"].lower()
        gas=number(tx["gas"]); used=number(live["gasUsed"])
        assert used==number(r["gasUsed"])
        assert 0<used<=gas<=TX_GAS_CAP,(txhash,used,gas)
        # Cross-check the signed transaction against its recorded unsigned inputs.
        planned=t["transaction"]
        for key in ("gas","value","nonce","chainId"):
            assert number(tx[key])==number(planned[key]),(txhash,key)
        assert same_address(tx["from"],planned["from"])
        assert (tx.get("to") or "").lower()==(planned.get("to") or "").lower()
        calldata=tx.get("input") or tx.get("data") or "0x"
        assert calldata.lower()==(planned.get("input") or planned.get("data") or "0x").lower()
        if tx.get("to") is None:
            assert len(bytes.fromhex(calldata[2:]))<=INITCODE_CAP
            assert same_address(live["contractAddress"],r["contractAddress"])
        print("PASS actual signed transaction",txhash,"gas used",used,"limit",gas)
        actual.append(tx)
    return actual
