#!/usr/bin/env python3
"""Read-only independent comparison of this review's fresh compiler evidence.

This script imports no code from the repository evidence generator. It never
executes Solidity scripts, contracts, network calls, signing, or broadcasts.
"""
import argparse
import copy
import gzip
import hashlib
import json
import subprocess
from pathlib import Path


def canonical(obj):
    return json.dumps(obj, sort_keys=True, separators=(",", ":"), ensure_ascii=True,
                      allow_nan=False).encode()


def sha(data):
    return hashlib.sha256(data).hexdigest()


def load(path):
    return json.loads(Path(path).read_bytes())


def run(args, cwd):
    return subprocess.check_output(args, cwd=cwd).strip()


def abi_hash(abi):
    return sha(canonical(sorted(abi, key=canonical)))


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--root", type=Path, required=True)
    p.add_argument("--build-info", type=Path, required=True)
    p.add_argument("--prior-native-output", type=Path, required=True)
    p.add_argument("--cast", required=True)
    p.add_argument("--output", type=Path, required=True)
    a = p.parse_args()
    root = a.root
    evidence = root / "docs/market/verification"
    record = load(evidence / "release-build.json")
    fresh = load(a.build_info)
    out = fresh["output"]
    manifest = load(evidence / "local-deployment.json")["manifest"]
    runtime_record = load(evidence / "runtime-comparison.json")
    revision = "58a03e808a9b6e256af3f72f6f89f3083e8f51d1"
    assert record["sourceRevision"] == manifest["sourceRevision"] == revision
    assert run(["git", "rev-parse", revision + "^{tree}"], root).decode() == record["sourceTree"]
    assert not [e for e in out.get("errors", []) if e.get("severity") == "error"]
    archives = {}
    decoded = {}
    for name, key in [("compiler-input.json.gz", "compilerInputSha256"),
                      ("forge-input.json.gz", "forgeInputSha256")]:
        compressed = (evidence / name).read_bytes()
        raw = gzip.decompress(compressed)
        obj = json.loads(raw)
        assert raw == canonical(obj)
        assert sha(raw) == record["exactRun"][key]
        archives[name] = {"gzipSha256": sha(compressed), "uncompressedSha256": sha(raw),
                          "canonicalEncoding": True, "uncompressedBytes": len(raw)}
        decoded[name] = obj
    standard = {k: fresh["input"][k] for k in ("language", "sources", "settings")}
    assert standard == decoded["compiler-input.json.gz"]
    assert standard == {k: decoded["forge-input.json.gz"][k] for k in standard}
    assert standard["settings"] == record["compilerSettings"]
    assert fresh["source_edits"] == record["sourceEdits"]
    sources = standard["sources"]
    assert set(sources) == set(record["sources"])
    generated = []
    preprocessed = []
    for name, contents in sources.items():
        entry = record["sources"][name]
        assert sha(contents["content"].encode()) == entry["compilerInputSha256"]
        if name.startswith("foundry-pp/"):
            assert entry["generatedByFoundry"] is True and not (root / name).exists()
            generated.append(name)
            continue
        local = (root / name).read_bytes()
        dep = next((d for d in record["dependencyPins"] if name.startswith(d + "/")), None)
        if dep:
            pin = record["dependencyPins"][dep]
            assert run(["git", "rev-parse", "HEAD"], root / dep).decode() == pin
            frozen = subprocess.check_output(["git", "show", pin + ":" + name[len(dep) + 1:]], cwd=root / dep)
        else:
            frozen = subprocess.check_output(["git", "show", revision + ":" + name], cwd=root)
        assert local == frozen
        assert sha(frozen) == entry["repositorySha256"]
        changed = frozen != contents["content"].encode()
        assert changed == entry["preprocessed"]
        if changed:
            source_id = str(out["sources"][name]["id"])
            assert name.startswith("test/") and entry["sourceEdits"] == fresh["source_edits"][source_id]
            preprocessed.append({"path": name, "sourceId": source_id,
                                 "edits": len(entry["sourceEdits"])})
    assert len(sources) == 189 and len(generated) == 5
    envelope = {"format": "market-compiler-input-1", "compilerVersion": "0.8.30+commit.73712a01",
                "language": standard["language"], "settings": standard["settings"],
                "sources": {name: sha(v["content"].encode()) for name, v in sources.items()}}
    assert sha(canonical(envelope)) == record["portableCompilerInputSha256"]
    # Explicit fully qualified components and constructor lengths from source.
    components = {
        "Market": ("contracts/Market.sol", 32),
        "ActionAccount": ("contracts/ActionAccount.sol", 64),
        "PayoutRelay": ("contracts/PayoutRelay.sol", 0),
        "NFTDeliveryAction": ("contracts/actions/NFTDeliveryAction.sol", 96),
        "NFTBidAction": ("contracts/actions/NFTBidAction.sol", 96),
        "ReservedAction": ("contracts/actions/ReservedAction.sol", 32),
        "ActionsRenderer": ("contracts/metadata/ActionsRenderer.sol", 32),
        "RepriseRenderer": ("periphery/RepriseRenderer.sol", 0),
        "ScoreRenderer": ("scores/ScoreRenderer.sol", 0),
        "ReservedSwitchboard": ("examples/market/ReservedSwitchboard.sol", 0),
    }
    selected = {}
    artifact_results = {}
    for name, (path, arg_len) in components.items():
        artifact = out["contracts"][path][name]
        selected[name] = artifact
        metadata = json.loads(artifact["metadata"])
        assert metadata["settings"]["compilationTarget"] == {path: name}
        creation = bytes.fromhex(artifact["evm"]["bytecode"]["object"].removeprefix("0x"))
        runtime = bytes.fromhex(artifact["evm"]["deployedBytecode"]["object"].removeprefix("0x"))
        expected = {"source": path, "creationBytes": len(creation), "runtimeTemplateBytes": len(runtime),
                    "initcodeBytesIncludingArguments": len(creation) + arg_len,
                    "creationBytecodeSha256": sha(creation), "runtimeTemplateSha256": sha(runtime),
                    "abiSha256": abi_hash(artifact["abi"])}
        assert expected == record["contracts"][name]
        assert len(runtime) <= 24576 and len(creation) + arg_len <= 49152
        artifact_results[name] = expected
    def keccak(data):
        return bytes.fromhex(run([a.cast, "keccak", "0x" + data.hex()], root).decode().removeprefix("0x"))
    def word(value):
        return (int(value, 16) if isinstance(value, str) else value).to_bytes(32, "big")
    factory = bytes.fromhex("4e59b44847b379578588920ca78fbf26c0b4956c")
    salt = keccak(b"market.actions.1.0.0")
    def derive(name, *args):
        init = bytes.fromhex(selected[name]["evm"]["bytecode"]["object"].removeprefix("0x"))
        init += b"".join(map(word, args))
        return "0x" + keccak(b"\xff" + factory + salt + keccak(init))[-20:].hex()
    addresses = {}
    addresses["RepriseRenderer"] = derive("RepriseRenderer")
    addresses["ActionsRenderer"] = derive("ActionsRenderer", addresses["RepriseRenderer"])
    addresses["Market"] = derive("Market", addresses["ActionsRenderer"])
    for name, nonce in [("PayoutRelay", 1), ("ActionAccount", 2)]:
        addresses[name] = "0x" + keccak(bytes.fromhex("d694" + addresses["Market"][2:]) + bytes([nonce]))[-20:].hex()
    for name in ("NFTDeliveryAction", "NFTBidAction"):
        addresses[name] = derive(name, addresses["Market"], 100, manifest["feeRecipient"])
    addresses["ReservedAction"] = derive("ReservedAction", addresses["Market"])
    ids = {}
    definitions = {}
    for path, source in out["sources"].items():
        for definition in source["ast"].get("nodes", []):
            if definition.get("nodeType") != "ContractDefinition":
                continue
            definitions[path, definition["name"]] = definition
            for node in definition.get("nodes", []):
                if node.get("nodeType") == "VariableDeclaration" and node.get("mutability") == "immutable":
                    ids[str(node["id"])] = (path, definition["name"], node["name"])
    values = {
        ("contracts/Market.sol", "Market", "implementation"): addresses["ActionAccount"],
        ("contracts/Market.sol", "Market", "payoutRelay"): addresses["PayoutRelay"],
        ("contracts/Market.sol", "Market", "renderer"): addresses["ActionsRenderer"],
        ("contracts/ActionAccount.sol", "ActionAccount", "market"): addresses["Market"],
        ("contracts/ActionAccount.sol", "ActionAccount", "payoutRelay"): addresses["PayoutRelay"],
        ("contracts/ActionAccount.sol", "ActionAccount", "implementation"): addresses["ActionAccount"],
        ("contracts/actions/ActionBase.sol", "ActionBase", "market"): addresses["Market"],
        ("contracts/actions/NFTTradeBase.sol", "NFTTradeBase", "feeBps"): 100,
        ("contracts/actions/NFTTradeBase.sol", "NFTTradeBase", "feeRecipient"): manifest["feeRecipient"],
        ("contracts/actions/NFTTradeBase.sol", "NFTTradeBase", "_payoutRelay"): addresses["PayoutRelay"],
        ("contracts/metadata/ActionsRenderer.sol", "ActionsRenderer", "artwork"): addresses["RepriseRenderer"],
    }
    manifest_keys = {"Market": ("market", "marketCodehash"), "ActionAccount": ("implementation", "implementationCodehash"),
                     "PayoutRelay": ("payoutRelay", "relayCodehash"), "NFTDeliveryAction": ("delivery", "deliveryCodehash"),
                     "NFTBidAction": ("bid", "bidCodehash"), "ReservedAction": ("reserved", "reservedCodehash"),
                     "ActionsRenderer": ("renderer", "rendererCodehash"), "RepriseRenderer": ("artworkRenderer", "artworkCodehash")}
    runtime_results = {}
    for name, address in addresses.items():
        deployed = selected[name]["evm"]["deployedBytecode"]
        code = bytearray.fromhex(deployed["object"].removeprefix("0x"))
        occupied = set()
        bindings = {}
        for variable_id, refs in deployed.get("immutableReferences", {}).items():
            identity = ids[variable_id]
            value = values[identity]
            bindings["/".join(identity)] = value
            for ref in refs:
                begin, length = ref["start"], ref["length"]
                assert length == 32 and 0 <= begin <= len(code) - length
                span = set(range(begin, begin + length))
                assert not occupied.intersection(span)
                occupied.update(span)
                code[begin:begin + length] = word(value)
        codehash = "0x" + keccak(code).hex()
        address_key, hash_key = manifest_keys[name]
        assert address == manifest[address_key] == runtime_record["contracts"][name]["expectedAddress"]
        assert codehash == manifest[hash_key] == runtime_record["contracts"][name]["expectedRuntimeCodehash"]
        assert bindings == runtime_record["contracts"][name]["immutableBindings"]
        runtime_results[name] = {"address": address, "runtimeCodehash": codehash,
                                 "runtimeBytes": len(code), "immutableBindings": bindings}
    assert manifest["collection"] == addresses["Market"]
    assert sha(canonical(manifest)) == runtime_record["manifestSha256"]
    # Derive interface IDs from directly declared function selectors, excluding inherited functions.
    interface_results = {}
    for path, name, field in [("contracts/IMarket.sol", "IMarket", "coreInterfaceId"),
                              ("contracts/IActionModule.sol", "IActionModule", "moduleInterfaceId"),
                              ("contracts/IActionModule.sol", "IActionRoyalty", "royaltyInterfaceId")]:
        selectors = [n["functionSelector"] for n in definitions[path, name]["nodes"]
                     if n.get("nodeType") == "FunctionDefinition"]
        combined = 0
        for selector in selectors:
            combined ^= int(selector, 16)
        value = "0x" + combined.to_bytes(4, "big").hex()
        assert value == manifest[field]
        interface_results[name] = {"selectors": selectors, "interfaceId": value}
    schemas = {}
    for field, preimage in [("deliverySchema", "market.nft-delivery.config.1"),
                            ("bidSchema", "market.nft-bid.config.1"),
                            ("reservedSchema", "market.reserved-operation.config.1")]:
        result = "0x" + keccak(preimage.encode()).hex()
        assert result == manifest[field]
        schemas[field] = {"preimage": preimage, "keccak256": result}
    # Inspect the already retained native compiler output; do not run a new native compile.
    prior = load(a.prior_native_output)
    assert not [e for e in prior.get("errors", []) if e.get("severity") == "error"]
    native_results = {}
    for name, (path, _) in components.items():
        old, new = prior["contracts"][path][name], selected[name]
        for key in ("bytecode", "deployedBytecode"):
            assert old["evm"][key]["object"].removeprefix("0x") == new["evm"][key]["object"].removeprefix("0x")
        assert sorted(old["abi"], key=canonical) == sorted(new["abi"], key=canonical)
        assert old["evm"]["methodIdentifiers"] == new["evm"]["methodIdentifiers"]
        native_results[name] = {"rawOuterAbiOrderEqual": old["abi"] == new["abi"],
                                "completeSortedAbiEqual": True, "creationAndRuntimeBytesEqual": True,
                                "methodIdentifiersEqual": True}
    # Ordinary recipe integrity checks. Nested array order and duplicates remain material.
    sample = [{"type": "function", "name": "sample", "inputs": [
        {"name": "first", "type": "uint256"}, {"name": "second", "type": "address"}], "outputs": []},
        {"type": "event", "name": "Sample", "inputs": []}]
    assert abi_hash(sample) == abi_hash(list(reversed(sample)))
    nested = copy.deepcopy(sample)
    nested[0]["inputs"].reverse()
    assert abi_hash(sample) != abi_hash(nested)
    assert abi_hash(sample) != abi_hash(sample + [sample[0]])
    field_change = copy.deepcopy(sample)
    field_change[0]["inputs"][0]["name"] = "renamed"
    assert abi_hash(sample) != abi_hash(field_change)
    result = {"kind": "independent read-only evidence comparison", "repositoryGeneratorImported": False,
              "sourceRevision": revision, "freshBuildInfo": str(a.build_info), "freshBuildId": fresh["id"],
              "freshBuildInfoSha256": sha(a.build_info.read_bytes()), "archives": archives,
              "freshStandardInputSha256": sha(canonical(standard)),
              "freshForgeInputSha256": sha(canonical(fresh["input"])),
              "recordedBuildId": record["exactRun"]["buildId"],
              "forgeInputDifferingTopLevelKeys": [k for k in fresh["input"] if fresh["input"][k] != decoded["forge-input.json.gz"].get(k)],
              "portableCompilerInputSha256": sha(canonical(envelope)),
              "repositorySourceCount": 184, "compilerSourceCount": len(sources),
              "generatedSources": sorted(generated), "preprocessedSources": preprocessed,
              "artifacts": artifact_results, "runtimeComparisons": runtime_results,
              "interfaces": interface_results, "schemas": schemas,
              "priorNativeOutput": {"path": str(a.prior_native_output),
                                    "sha256": sha(a.prior_native_output.read_bytes()),
                                    "newCompilerExecutionByThisReviewer": False,
                                    "warnings": sum(e.get("severity") == "warning" for e in prior.get("errors", [])),
                                    "components": native_results},
              "abiRecipeChecks": {"outerReorderingIgnored": True, "nestedOrderPreserved": True,
                                  "duplicateEntriesPreserved": True, "completeFieldContentPreserved": True},
              "result": "passed"}
    a.output.write_text(json.dumps(result, indent=2) + "\n")
    print("Independent comparison passed: 189 compiler sources, 10 artifacts, 8 addresses, 8 bound runtimes.")
    print("Exact archives and current portable input matched. Prior native output matches all 10 artifacts.")


if __name__ == "__main__":
    main()
