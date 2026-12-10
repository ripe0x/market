#!/usr/bin/env python3
"""Send the exact canonical Deploy plan on a fresh, private Osaka Anvil node."""

import argparse
from http.client import HTTPConnection
import json
import os
from pathlib import Path
import socket
import subprocess
import sys
import time

from release_evidence import COMPONENTS, FACTORY, SALT_TEXT, require, word

ROOT = Path(__file__).resolve().parents[2]
RPC = "http://127.0.0.1:18546"
CHAIN_ID = 31337
SIGNER = "0xf39fd6e51aad88f6f4ce6ab8827279cfffb92266"
INCOME_OWNER = "0x70997970c51812dc3a010c7d01b50e0d17dc79c8"
RATE_OWNER = "0x3c44cdddb6a900fa2b585dd299e03d12fa4293bc"
FACTORY_RUNTIME = (
    "0x7fffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffe0"
    "3601600081602082378035828234f58015156039578182fd5b8082525050506014600cf3"
)
GAS_CAP = 2**24
GAS_PRICE = 2 * 10**9
BUDGET = 10**18
DEPLOYMENTS = (
    "StructuralMetadata", "RepriseRenderer", "ActionsRenderer", "ActionKernelDeployer",
    "OfferKernelDeployer", "SeriesKernelDeployer", "Market", "NFTFeeRights",
    "initialize()", "NFTDeliveryAction", "NFTBidOffer", "ReservedAction",
    "ReservedMintSeries", "ReusableLicenseSeries", "ProfiledAction",
)
STOP = DEPLOYMENTS.index("initialize()") + 1


def rpc(method, *params):
    message = json.dumps({"jsonrpc": "2.0", "id": 1, "method": method, "params": params}).encode()
    connection = HTTPConnection("127.0.0.1", 18546, timeout=15)
    try:
        connection.request("POST", "/", message, {"Content-Type": "application/json"})
        response = connection.getresponse()
        require(response.status == 200, f"{method} failed with HTTP status {response.status}")
        reply = json.load(response)
    finally:
        connection.close()
    require("error" not in reply, f"{method} failed: {reply.get('error', {}).get('message')}")
    return reply["result"]


def command(*args, **kwargs):
    return subprocess.check_output(args, cwd=ROOT, text=True, timeout=180, **kwargs).strip()


def write_json(path, value):
    path.write_text(json.dumps(value, indent=2) + "\n")


def script_plan(args, stage):
    run_dir = args.record_dir / stage
    run_dir.mkdir()
    env = {
        key: value for key, value in os.environ.items()
        if not key.startswith(("FOUNDRY_", "DAPP_"))
    }
    env.update(
        FOUNDRY_CONFIG=str(args.record_dir / "foundry.toml"),
        FOUNDRY_PROFILE="local_rehearsal",
        FOUNDRY_BROADCAST=str(run_dir),
        FOUNDRY_OUT=str(args.record_dir / "out"),
        FOUNDRY_CACHE_PATH=str(args.record_dir / "cache"),
        MARKET_NATIVE_ARTIFACT_DIR=str(args.release_dir / "artifacts"),
    )
    cmd = (
        args.forge, "script", "--root", str(ROOT), "script/market/Deploy.s.sol:Deploy",
        "--sig", "run(address,address,string)", INCOME_OWNER, RATE_OWNER, args.source_revision,
        "--use", str(args.solc), "--offline", "--skip", "test", "--no-dynamic-test-linking",
        "--gas-estimate-multiplier", "105", "--rpc-url", RPC, "--sender", SIGNER,
    )
    with (run_dir / "forge.log").open("w") as log:
        subprocess.run(cmd, cwd=ROOT, env=env, stdout=log, stderr=subprocess.STDOUT, timeout=180, check=True)
    write_json(run_dir / "command.json", [str(part) for part in cmd])
    manifests = []
    for line in (run_dir / "forge.log").read_text().splitlines():
        start = line.find('{"version":"1.0.0"')
        if start >= 0:
            manifest, _ = json.JSONDecoder().raw_decode(line[start:])
            if manifest.get("bindingReadback") == "passed":
                manifests.append(manifest)
    require(len(manifests) == 1 and manifests[0]["chainId"] == CHAIN_ID, "missing local manifest")
    write_json(run_dir / "manifest.json", manifests[0])
    path = run_dir / "Deploy.s.sol" / str(CHAIN_ID) / "dry-run" / "run-latest.json"
    record = json.loads(path.read_text())
    require(record["chain"] == CHAIN_ID and not record["receipts"], "expected unsigned local plan")
    return record["transactions"], manifests[0]


def checked_plan(args, plan, first_nonce, comparison, native):
    require(len(plan) == len(DEPLOYMENTS) - first_nonce, "unexpected deployment transaction count")
    salt = command(args.cast, "keccak", "0x" + SALT_TEXT.encode().hex())
    checked = []
    for nonce, item in enumerate(plan, first_nonce):
        action = DEPLOYMENTS[nonce]
        transaction = item["transaction"]
        gas = int(transaction["gas"], 16)
        require(
            transaction["from"].lower() == SIGNER and int(transaction["chainId"], 16) == CHAIN_ID
            and int(transaction["nonce"], 16) == nonce and int(transaction["value"], 16) == 0
            and 0 < gas <= GAS_CAP,
            f"out-of-bounds transaction {nonce}",
        )
        if action == "initialize()":
            require(
                item["contractName"] == "NFTFeeRights" and item["function"] == action
                and item["transactionType"] == "CALL" and not item["arguments"]
                and transaction["to"].lower() == comparison["NFTFeeRights"]["address"]
                and transaction["input"] == command(args.cast, "sig", action),
                "unexpected policy initialization",
            )
        else:
            source, args_size = COMPONENTS[action]
            artifact = native["contracts"][source][action]
            creation = artifact["evm"]["bytecode"]["object"]
            arguments = item.get("arguments") or []
            encoded = "".join(word(int(arg, 10) if str(arg).isdigit() else arg).hex() for arg in arguments)
            data = salt + creation + encoded
            derived = command(args.cast, "keccak", "0xff" + FACTORY[2:] + salt[2:]
                              + command(args.cast, "keccak", "0x" + data[66:])[2:])
            require(
                item["contractName"] == action and item["transactionType"] == "CREATE2"
                and transaction["to"].lower() == FACTORY and len(encoded) == args_size * 2
                and transaction["input"].lower() == data.lower()
                and item["contractAddress"].lower() == comparison[action]["address"]
                and "0x" + derived[-40:] == comparison[action]["address"],
                f"unexpected creation calldata for {action}",
            )
        checked.append({
            "action": action, "to": transaction["to"].lower(), "from": SIGNER,
            "nonce": transaction["nonce"], "gas": transaction["gas"], "data": transaction["input"],
            "arguments": item.get("arguments") or [],
        })
    return checked


def verify_runtime(args, entry):
    code = rpc("eth_getCode", entry["address"], "latest")
    require(code != "0x" and command(args.cast, "keccak", code) == entry["expectedRuntimeCodehash"],
            f"live runtime mismatch at {entry['address']}")


def observe(tx_hash, transaction, spent, available_budget, raw_record=None):
    for _ in range(50):
        receipt = rpc("eth_getTransactionReceipt", tx_hash)
        if receipt:
            break
        time.sleep(0.1)
    require(receipt is not None, f"receipt unavailable for {transaction['action']}: {tx_hash}")
    actual = rpc("eth_getTransactionByHash", tx_hash)
    if raw_record:
        write_json(raw_record, {"receipt": receipt, "transaction": actual})
    require(receipt["status"] == "0x1", f"deployment reverted for {transaction['action']}: {tx_hash}")
    require(actual is not None, f"transaction unavailable: {tx_hash}")
    expected = {
        "from": SIGNER, "to": transaction["to"], "nonce": transaction["nonce"],
        "input": transaction["data"], "value": "0x0", "gas": transaction["gas"],
        "chainId": hex(CHAIN_ID), "blockHash": receipt["blockHash"], "hash": tx_hash,
    }
    different = [key for key, value in expected.items() if str(actual.get(key)).lower() != value.lower()]
    require(not different and receipt["transactionHash"] == tx_hash,
            f"transaction fields differ for {transaction['action']}: {different}")
    gas_used = int(receipt["gasUsed"], 16)
    price = int(receipt["effectiveGasPrice"], 16)
    block = rpc("eth_getBlockByHash", receipt["blockHash"], False)
    require(0 < gas_used <= int(transaction["gas"], 16) and 0 < price <= GAS_PRICE
            and 0 < int(block["baseFeePerGas"], 16) <= price and spent + gas_used * price <= available_budget,
            "observed gas is outside the local authorization")
    return {
        "action": transaction["action"], "transactionHash": tx_hash,
        "nonce": int(transaction["nonce"], 16), "block": int(receipt["blockNumber"], 16),
        "gasLimit": int(transaction["gas"], 16), "gasUsed": gas_used,
        "effectiveGasPriceWei": price, "baseFeeWei": int(block["baseFeePerGas"], 16),
        "valueWei": 0, "target": transaction["to"], "arguments": transaction["arguments"],
    }


def live_roles(args, comparison):
    market = comparison["Market"]["address"]
    policy = comparison["NFTFeeRights"]["address"]

    def read(target, signature, *parameters):
        data = command(args.cast, "calldata", signature, *parameters)
        return rpc("eth_call", {"to": target, "data": data}, "latest")

    require(int(read(policy, "initialized()"), 16) == 1, "policy not initialized")
    fee = read(policy, "currentFee()")
    require(int(fee[2:66], 16) == 100 and "0x" + fee[-40:] == comparison["IncomeAccount"]["address"],
            "unexpected fee binding")
    for role, owner in (("IncomeAccount", INCOME_OWNER), ("RateAccount", RATE_OWNER)):
        account = comparison[role]["address"]
        require("0x" + read(market, "ownerOf(uint256)", str(int(account, 16)))[-40:] == owner,
                f"unexpected live owner for {role}")
        verify_runtime(args, comparison[role])


def run(args, node, genesis_time):
    record_dir = args.record_dir
    available_budget = BUDGET - args.prior_max_cost_wei
    release_dir = args.release_dir
    native_input = release_dir / "native-input.json"
    native_output = release_dir / "native-output.json"
    native = json.loads(native_output.read_text())
    artifact_path = json.dumps(str(release_dir / "artifacts"))
    config = (ROOT / "foundry.toml").read_text() + (
        "\n[profile.local_rehearsal]\n"
        f'fs_permissions = [{{ access = "read", path = {artifact_path} }}]\n'
    )
    (record_dir / "foundry.toml").write_text(config)
    preflight = (
        sys.executable, ROOT / "script/market/artifact_preflight.py",
        "--source-revision", args.source_revision, "--native-input", native_input,
        "--native-output", native_output, "--artifact-dir", release_dir / "artifacts", "--cast", args.cast,
    )
    before = record_dir / "before.json"
    command(*preflight, "--record", before)
    require(rpc("eth_chainId") == hex(CHAIN_ID) and rpc("eth_blockNumber") == "0x0"
            and "anvil" in rpc("web3_clientVersion").lower()
            and rpc("eth_getBlockByNumber", "0x0", False)["timestamp"] == hex(genesis_time)
            and [address.lower() for address in rpc("eth_accounts")] == [SIGNER, INCOME_OWNER, RATE_OWNER]
            and rpc("eth_getCode", FACTORY, "latest") == FACTORY_RUNTIME,
            "unexpected local genesis, signer, or factory runtime")

    plan, manifest = script_plan(args, "fresh")
    command(
        sys.executable, ROOT / "script/market/release_evidence.py", "generate",
        "--native-input", native_input, "--native-output", native_output,
        "--compilation-scope", "release-graph", "--source-revision", args.source_revision,
        "--manifest", record_dir / "fresh/manifest.json", "--evidence-dir", record_dir / "bindings",
        "--solc", args.solc, "--forge", args.forge, "--cast", args.cast,
    )
    comparison = json.loads((record_dir / "bindings/runtime-comparison.json").read_text())["contracts"]
    transactions = checked_plan(args, plan, 0, comparison, native)
    require(sum(int(tx["gas"], 16) for tx in transactions) * GAS_PRICE <= available_budget,
            "initial plan exceeds local gas budget")
    require(all(rpc("eth_getCode", item["address"], "latest") == "0x" for item in comparison.values()),
            "deployment starts with existing release code")

    records = []
    spent = 0
    for nonce in range(len(DEPLOYMENTS)):
        if nonce == STOP:
            require(json.loads((record_dir / "receipts.json").read_text()) == records, "prior receipt journal changed")
            for prior, tx in zip(records, transactions[:STOP], strict=True):
                require(observe(prior["transactionHash"], tx, 0, available_budget) == prior, "prior receipt changed before resume")
            live_roles(args, comparison)
            require(rpc("eth_getCode", comparison["NFTDeliveryAction"]["address"], "latest") == "0x",
                    "interruption did not precede NFT module deployment")
            remaining, resumed_manifest = script_plan(args, "resume")
            require(resumed_manifest["feeRightsInitializedThisRun"] is False, "resume plans reinitialization")
            ignored = {"feeRightsInitializedThisRun", "feeRightsInitializationNonce"}
            require(
                {key: value for key, value in manifest.items() if key not in ignored}
                == {key: value for key, value in resumed_manifest.items() if key not in ignored},
                "resume changes release addresses, owners, or bindings",
            )
            suffix = checked_plan(args, remaining, STOP, comparison, native)
            for prior, resumed in zip(transactions[STOP:], suffix, strict=True):
                require({key: value for key, value in prior.items() if key != "gas"}
                        == {key: value for key, value in resumed.items() if key != "gas"},
                        "resume changes a pending transaction")
            require(spent + sum(int(tx["gas"], 16) for tx in suffix) * GAS_PRICE <= available_budget,
                    "resumed plan exceeds local gas budget")
            transactions[STOP:] = suffix

        transaction = transactions[nonce]
        action = transaction["action"]
        require(node.poll() is None and rpc("eth_getTransactionCount", SIGNER, "pending") == hex(nonce)
                and rpc("eth_blockNumber") == hex(nonce)
                and rpc("eth_getCode", FACTORY, "latest") == FACTORY_RUNTIME,
                "unexpected signer nonce, block height, or factory")
        target = "NFTFeeRights" if action == "initialize()" else action
        if action == "initialize()":
            verify_runtime(args, comparison[target])
            require(rpc("eth_getTransactionCount", comparison["Market"]["address"], "latest")
                    == hex(manifest["feeRightsInitializationNonce"]), "unexpected Market creation nonce")
        else:
            require(rpc("eth_getCode", comparison[target]["address"], "latest") == "0x",
                    f"unexpected existing code for {target}")
        tx_hash = rpc("eth_sendTransaction", {
            **{key: transaction[key] for key in ("from", "to", "gas", "nonce", "data")},
            "value": "0x0", "type": "0x2", "chainId": hex(CHAIN_ID),
            "maxFeePerGas": hex(GAS_PRICE), "maxPriorityFeePerGas": hex(10**9),
        })
        write_json(record_dir / f"submitted-{nonce:02}.json", {"transactionHash": tx_hash, "plan": transaction})
        result = observe(tx_hash, transaction, spent, available_budget, record_dir / f"receipt-{nonce:02}.json")
        require(result["block"] == nonce + 1, "unexpected confirmation block")
        records.append(result)
        spent += result["gasUsed"] * result["effectiveGasPriceWei"]
        write_json(record_dir / "receipts.json", records)
        if action == "initialize()":
            live_roles(args, comparison)
        else:
            verify_runtime(args, comparison[target])

    for entry in comparison.values():
        verify_runtime(args, entry)
    live_roles(args, comparison)
    require(BUDGET - int(rpc("eth_getBalance", SIGNER, "latest"), 16) == spent,
            "signer balance delta does not match receipts")
    command(*preflight, "--phase", "after", "--compare", before, "--record", record_dir / "after.json")
    write_json(record_dir / "rehearsal.json", {
        "sourceRevision": args.source_revision, "verificationRevision": command("git", "rev-parse", "HEAD"),
        "forgeVersion": command(args.forge, "--version").splitlines()[0],
        "chainId": CHAIN_ID, "hardfork": "osaka", "signer": SIGNER,
        "incomeOwner": INCOME_OWNER, "rateOwner": RATE_OWNER, "market": manifest["market"],
        "gasBudgetWei": BUDGET, "priorMaxCostWei": args.prior_max_cost_wei, "gasPaidWei": spent,
        "runtimeMatches": len(comparison),
        "confirmedBeforeResume": STOP, "confirmedAfterResume": len(records) - STOP,
        "transactions": records,
    })
    print(f"{len(records)} signed local receipts, {len(comparison)} runtime matches, gas paid {spent} wei")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source-revision", required=True)
    parser.add_argument("--release-dir", required=True, type=Path)
    parser.add_argument("--record-dir", required=True, type=Path)
    parser.add_argument("--solc", required=True, type=Path)
    parser.add_argument("--forge", required=True, type=Path)
    parser.add_argument("--cast", required=True, type=Path)
    parser.add_argument("--anvil", required=True, type=Path)
    parser.add_argument("--prior-max-cost-wei", type=int, default=0,
                        help="reserve the upper bound spent on an approved prior attempt")
    args = parser.parse_args()
    require(0 <= args.prior_max_cost_wei < BUDGET, "prior cost exceeds rehearsal budget")
    for name, value in vars(args).items():
        if isinstance(value, Path):
            setattr(args, name, value.resolve())
    args.record_dir.mkdir(parents=True, exist_ok=False)
    # Refuse reuse of an existing service, including another loopback node or proxy.
    with socket.socket() as probe:
        probe.bind(("127.0.0.1", 18546))
    genesis_time = int(time.time())
    with subprocess.Popen(
        [args.anvil, "--host", "127.0.0.1", "--port", "18546", "--hardfork", "osaka",
         "--chain-id", str(CHAIN_ID), "--accounts", "3", "--balance", "1",
         "--base-fee", str(10**9), "--timestamp", str(genesis_time)],
        cwd=ROOT, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
    ) as node:
        try:
            for _ in range(40):
                require(node.poll() is None, "private Anvil failed to start")
                try:
                    rpc("web3_clientVersion")
                except OSError:
                    time.sleep(0.1)
                else:
                    break
            require(node.poll() is None, "private Anvil exited")
            run(args, node, genesis_time)
        finally:
            if node.poll() is None:
                node.terminate()


if __name__ == "__main__":
    main()
