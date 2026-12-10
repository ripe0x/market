#!/usr/bin/env python3
"""Generate or verify the canonical Market compiler and local deployment evidence."""

import argparse
import gzip
import hashlib
import io
import json
import re
import subprocess
import sys
from pathlib import Path, PurePosixPath


COMPONENTS = {
    "Market": ("contracts/Market.sol", 160),
    "ActionAccount": ("contracts/ActionAccount.sol", 64),
    "OfferAccount": ("contracts/OfferAccount.sol", 64),
    "SeriesAccount": ("contracts/SeriesAccount.sol", 64),
    "StructuralMetadata": ("contracts/metadata/StructuralMetadata.sol", 0),
    "ActionKernelDeployer": ("contracts/deployment/ActionKernelDeployer.sol", 0),
    "OfferKernelDeployer": ("contracts/deployment/OfferKernelDeployer.sol", 0),
    "SeriesKernelDeployer": ("contracts/deployment/SeriesKernelDeployer.sol", 0),
    "ReservedMintSeries": ("contracts/series/ReservedMintSeries.sol", 32),
    "ReusableLicenseSeries": ("contracts/series/ReusableLicenseSeries.sol", 32),
    "ProfiledAction": ("contracts/execution/ProfiledAction.sol", 32),
    "SharedActionExecutor": ("contracts/execution/SharedActionExecutor.sol", 64),
    "ReservedMintTarget": ("examples/market/ReservedMintTarget.sol", 128),
    "LicensedArtworkTarget": ("examples/market/LicensedArtworkTarget.sol", 64),
    "ProfiledOperationTarget": ("examples/market/ProfiledOperationTarget.sol", 64),
    "ScopedActionWallet": ("examples/market/ScopedActionWallet.sol", 64),
    "PayoutRelay": ("contracts/PayoutRelay.sol", 0),
    "NFTFeeRights": ("contracts/actions/NFTFeeRights.sol", 128),
    "NFTDeliveryAction": ("contracts/actions/NFTDeliveryAction.sol", 64),
    "NFTBidAction": ("contracts/actions/NFTBidAction.sol", 64),
    "NFTBidOffer": ("contracts/offers/NFTBidOffer.sol", 64),
    "ReservedAction": ("contracts/actions/ReservedAction.sol", 32),
    "ActionsRenderer": ("contracts/metadata/ActionsRenderer.sol", 32),
    "RepriseRenderer": ("periphery/RepriseRenderer.sol", 0),
    "ScoreRenderer": ("scores/ScoreRenderer.sol", 0),
    "ReservedSwitchboard": ("examples/market/ReservedSwitchboard.sol", 0),
}
SCRIPT_COMPONENTS = {
    "Deploy": "script/market/Deploy.s.sol",
    "LocalLifecycle": "script/market/LocalLifecycle.s.sol",
    "Measure": "script/market/Measure.s.sol",
}
FACTORY = "0x4e59b44847b379578588920ca78fbf26c0b4956c"
SALT_TEXT = "market.actions.1.0.0"
ARCHIVE_NAME = "compiler-input.json.gz"
INVOCATION_ARCHIVE_NAME = "invocation-input.json.gz"
BUILD_NAME = "release-build.json"
RUNTIME_NAME = "runtime-comparison.json"


def require(condition, message):
    if not condition:
        raise ValueError(message)


def canonical(value):
    """The hash encoding: sorted keys, compact JSON, ASCII escapes, UTF-8, no LF."""
    return json.dumps(value, sort_keys=True, separators=(",", ":"), ensure_ascii=True, allow_nan=False).encode("utf-8")


def sha256(value):
    return hashlib.sha256(value).hexdigest()


def command(args, root):
    return subprocess.check_output([str(arg) for arg in args], cwd=root)


def git(root, *args):
    return command(["git", *args], root).decode().strip()


def read_json(path):
    return json.loads(Path(path).read_bytes())


def relative_source(path):
    parsed = PurePosixPath(path)
    require(not parsed.is_absolute() and ".." not in parsed.parts and "\\" not in path, f"nonportable source path: {path}")
    require(str(parsed) == path, f"noncanonical source path: {path}")
    return parsed


def compiler_version(text):
    match = re.search(r"\d+\.\d+\.\d+\+commit\.[0-9a-f]{8}", text)
    require(match is not None, "missing Solidity release and commit identity")
    return match.group(0)


def tracked_revision(root, revision):
    require(re.fullmatch(r"[0-9a-f]{40}", revision) is not None, "source revision must be a full lowercase commit SHA")
    require(git(root, "rev-parse", f"{revision}^{{commit}}") == revision, "source revision is not a commit")
    tree = git(root, "rev-parse", f"{revision}^{{tree}}")
    files = {}
    submodules = {}
    for entry in command(["git", "ls-tree", "-rz", revision], root).split(b"\0"):
        if not entry:
            continue
        metadata, name = entry.split(b"\t", 1)
        _mode, kind, identity = metadata.decode().split()
        path = name.decode()
        if kind == "commit":
            submodules[path] = identity
            require(git(root / path, "rev-parse", "HEAD") == identity, f"submodule pin mismatch: {path}")
        elif kind == "blob":
            files[path] = identity
    config = command(["git", "show", f"{revision}:foundry.toml"], root)
    require((root / "foundry.toml").read_bytes() == config, "foundry.toml differs from frozen source")
    return tree, files, submodules


def frozen_content(root, path, files, submodules):
    if path in files:
        return command(["git", "cat-file", "blob", files[path]], root)
    for directory, pin in submodules.items():
        if path.startswith(directory + "/"):
            local = path[len(directory) + 1:]
            return command(["git", "show", f"{pin}:{local}"], root / directory)
    raise ValueError(f"compiler source is not tracked by the frozen tree: {path}")


def source_inventory(root, compiler_input, compiler_output, source_edits, files, submodules, scope):
    sources = compiler_input["sources"]
    if scope == "complete-project":
        required = {p for p in files if p.endswith(".sol") and p.split("/", 1)[0] in {"contracts", "test", "script"}}
    else:
        required = {p for p in files if p.endswith(".sol")
                    and (p.startswith("contracts/") or p.startswith("examples/market/"))}
        required.update({"periphery/RepriseRenderer.sol", "scores/ScoreRenderer.sol"})
    require(required <= set(sources), "incomplete " + scope + " compilation; missing: "
            + ", ".join(sorted(required - set(sources))))
    inventory = {}
    for path, entry in sorted(sources.items()):
        relative_source(path)
        require("content" in entry and isinstance(entry["content"], str), f"source content missing: {path}")
        content = entry["content"].encode("utf-8")
        item = {"compilerInputSha256": sha256(content)}
        if path.startswith("foundry-pp/"):
            require(not (root / path).exists(), f"generated source shadows a checkout path: {path}")
            item["generatedByFoundry"] = True
        else:
            frozen = frozen_content(root, path, files, submodules)
            require((root / path).read_bytes() == frozen, f"checkout differs from frozen source: {path}")
            item["repositorySha256"] = sha256(frozen)
            item["preprocessed"] = content != frozen
            if item["preprocessed"]:
                source_id = str(compiler_output["sources"][path]["id"])
                require(path.startswith("test/") and source_id in source_edits, f"unrecorded or production source preprocessing: {path}")
                item["sourceEdits"] = source_edits[source_id]
        inventory[path] = item
    return inventory


def portable_envelope(version, compiler_input):
    settings = compiler_input["settings"]
    for remapping in settings.get("remappings", []):
        require("=" in remapping, "invalid compiler remapping")
        target = remapping.split("=", 1)[1].rstrip("/")
        relative_source(target)
    for path in settings.get("libraries", {}):
        relative_source(path)
    return {
        "format": "market-compiler-input-1",
        "compilerVersion": version,
        "language": compiler_input["language"],
        "settings": settings,
        "sources": {path: sha256(entry["content"].encode("utf-8")) for path, entry in sorted(compiler_input["sources"].items())},
    }


def bytecode(value):
    require(isinstance(value, str), "missing bytecode object")
    value = value.removeprefix("0x")
    require(len(value) % 2 == 0 and re.fullmatch(r"[0-9a-fA-F]*", value) is not None, "unlinked or invalid bytecode")
    return bytes.fromhex(value)


def artifacts(compiler_output):
    fingerprints = {}
    selected = {}
    for name, (source, arguments) in COMPONENTS.items():
        artifact = compiler_output["contracts"][source][name]
        creation = bytecode(artifact["evm"]["bytecode"]["object"])
        runtime = bytecode(artifact["evm"]["deployedBytecode"]["object"])
        require(creation and runtime, f"missing deployable bytecode: {source}:{name}")
        require(len(runtime) <= 24_576, f"EIP-170 limit exceeded: {source}:{name}")
        require(len(creation) + arguments <= 49_152, f"EIP-3860 limit exceeded: {source}:{name}")
        fingerprints[name] = {
            "source": source,
            "creationBytes": len(creation),
            "runtimeTemplateBytes": len(runtime),
            "initcodeBytesIncludingArguments": len(creation) + arguments,
            "creationBytecodeSha256": sha256(creation),
            "runtimeTemplateSha256": sha256(runtime),
            "abiSha256": sha256(canonical(sorted(artifact["abi"], key=canonical))),
        }
        selected[name] = artifact
    return fingerprints, selected


def metadata_binding(root, cast, compiler_input, compiler_output, version, scope):
    """Bind every release/script artifact's metadata to the exact compiler input."""
    settings = compiler_input["settings"]
    source_hashes = {}
    bindings = {}

    def source_keccak(path):
        require(path in compiler_input["sources"], f"metadata references an absent input source: {path}")
        if path not in source_hashes:
            content = compiler_input["sources"][path]["content"].encode("utf-8")
            # Hexadecimal input avoids newline trimming and keeps arbitrarily large source
            # bytes out of argv. The cached result is shared by all artifact dependencies.
            result = subprocess.check_output(
                [str(cast), "keccak"], input=b"0x" + content.hex().encode("ascii"), cwd=root
            ).decode().strip().lower()
            require(re.fullmatch(r"0x[0-9a-f]{64}", result) is not None,
                    f"cast did not return Ethereum Keccak-256 for source: {path}")
            source_hashes[path] = result
        return source_hashes[path]

    targets = {name: source for name, (source, _) in COMPONENTS.items()}
    if scope == "complete-project":
        targets.update(SCRIPT_COMPONENTS)
    for name, source in sorted(targets.items()):
        label = f"{source}:{name}"
        artifact = compiler_output["contracts"][source][name]
        metadata = artifact.get("metadata")
        if isinstance(metadata, str):
            metadata = json.loads(metadata)
        require(isinstance(metadata, dict), f"missing compiler metadata: {label}")
        require(metadata.get("language") == compiler_input["language"], f"metadata language mismatch: {label}")
        compiler = metadata.get("compiler")
        require(isinstance(compiler, dict) and compiler.get("version") == version,
                f"metadata compiler version mismatch: {label}")
        compiled_settings = metadata.get("settings")
        require(isinstance(compiled_settings, dict), f"missing metadata settings: {label}")
        require(compiled_settings.get("compilationTarget") == {source: name},
                f"metadata compilation target mismatch: {label}")
        require(compiled_settings.get("optimizer") == settings.get("optimizer"),
                f"metadata optimizer mismatch: {label}")
        require(compiled_settings.get("viaIR", False) == settings.get("viaIR", False),
                f"metadata via IR mismatch: {label}")
        require(compiled_settings.get("evmVersion") == settings.get("evmVersion"),
                f"metadata EVM version mismatch: {label}")
        remappings = compiled_settings.get("remappings", [])
        input_remappings = settings.get("remappings", [])
        require(isinstance(remappings, list) and isinstance(input_remappings, list)
                and all(isinstance(item, str) for item in remappings + input_remappings),
                f"invalid metadata remappings: {label}")
        # Native Solidity renders an empty source context explicitly as ':prefix=target'.
        # Forge's standard JSON accepts the equivalent 'prefix=target' spelling.
        normalize = lambda entries: sorted(item.removeprefix(":") for item in entries)
        require(normalize(remappings) == normalize(input_remappings), f"metadata remappings mismatch: {label}")
        dependencies = metadata.get("sources")
        require(isinstance(dependencies, dict) and source in dependencies,
                f"metadata source inventory omits its compilation target: {label}")
        for path, entry in sorted(dependencies.items()):
            require(isinstance(entry, dict), f"invalid metadata source entry: {label}/{path}")
            require(entry.get("keccak256") == source_keccak(path),
                    f"metadata source hash mismatch: {label}/{path}")
            if "content" in entry:
                require(entry["content"] == compiler_input["sources"][path]["content"],
                        f"metadata literal source content mismatch: {label}/{path}")
        bindings[name] = {
            "source": source,
            "metadataCanonicalSha256": sha256(canonical(metadata)),
            "dependencySourceCount": len(dependencies),
            "matched": True,
        }
    return {
        "method": "Bind compiler identity, exact compilation target, optimizer, via IR, EVM, remappings and dependency source Keccak-256 hashes to the archived standard JSON input.",
        "compilerVersion": version,
        "artifactCount": len(bindings),
        "dependencySourceCount": len(source_hashes),
        "matched": True,
        "artifacts": bindings,
        "sourceKeccak256": dict(sorted(source_hashes.items())),
    }


def kernel_opcode_check(artifact, settings):
    code = bytecode(artifact["evm"]["deployedBytecode"]["object"])
    excluded = settings.get("metadata", {}).get("appendCBOR", True)
    if excluded:
        length = int.from_bytes(code[-2:], "big")
        require(0 < length < len(code) - 2, "invalid compiler metadata length")
        require(code[-length - 2] >> 5 == 5, "compiler metadata is not a CBOR map")
        code = code[:-length - 2]
    counts = {"delegatecall": 0, "selfdestruct": 0}
    cursor = 0
    while cursor < len(code):
        opcode = code[cursor]
        if opcode == 0xF4:
            counts["delegatecall"] += 1
        if opcode == 0xFF:
            counts["selfdestruct"] += 1
        cursor += 1 + (opcode - 0x5F if 0x60 <= opcode <= 0x7F else 0)
    require(not any(counts.values()), "kernel contains a prohibited executable opcode")
    return {"metadataExcluded": excluded, "pushDataSkipped": True, **counts}


def ast_immutables(compiler_output):
    identities = {}

    def visit(node, source, owner=None):
        if isinstance(node, dict):
            if node.get("nodeType") == "ContractDefinition":
                owner = node["name"]
            if node.get("nodeType") == "VariableDeclaration" and node.get("mutability") == "immutable":
                identities[str(node["id"])] = (source, owner, node["name"])
            for value in node.values():
                visit(value, source, owner)
        elif isinstance(node, list):
            for value in node:
                visit(value, source, owner)

    for source, entry in compiler_output["sources"].items():
        require("ast" in entry, f"missing AST for immutable identity verification: {source}")
        visit(entry["ast"], source)
    return identities


def word(value):
    number = int(value, 16) if isinstance(value, str) else value
    require(isinstance(number, int) and 0 <= number < 2**256, "invalid ABI word")
    return number.to_bytes(32, "big")


def address_bytes(value):
    require(isinstance(value, str) and re.fullmatch(r"0x[0-9a-fA-F]{40}", value) is not None, "invalid address")
    return bytes.fromhex(value[2:])


def runtime_comparison(root, cast, manifest, selected, compiler_output, revision, portable_digest):
    def keccak(data):
        result = command([cast, "keccak", "0x" + data.hex()], root).decode().strip().lower()
        require(re.fullmatch(r"0x[0-9a-f]{64}", result) is not None, "cast did not return Ethereum Keccak-256")
        return bytes.fromhex(result[2:])

    require(manifest["version"] == "1.0.0" and manifest["sourceRevision"] == revision, "manifest release or source revision mismatch")
    require(manifest["sourceReference"] == f"https://github.com/ripe0x/market/tree/{revision}", "manifest source reference mismatch")
    require(manifest["compiler"] == "0.8.30" and manifest["evmVersion"] == "prague", "manifest compiler mismatch")
    require(manifest["optimizerRuns"] == 200 and manifest["viaIR"] is True, "manifest optimizer mismatch")
    require(manifest["initialNFTFeeBps"] == 100 and manifest["maxNFTFeeBps"] == 100, "manifest differs from the canonical fee bounds")
    require(type(manifest["nftFeeBps"]) is int and 0 <= manifest["nftFeeBps"] <= 100, "invalid current default fee")
    fee_recipient = manifest["feeRecipient"].lower()
    require(any(address_bytes(fee_recipient)), "zero deployment fee recipient")
    require(fee_recipient == manifest["incomeAccount"].lower(), "fee recipient is not the income account")
    income_owner = manifest["initialIncomeOwner"].lower()
    rate_owner = manifest["initialRateOwner"].lower()
    require(any(address_bytes(income_owner)) and any(address_bytes(rate_owner)), "zero initial permission owner")
    initialized = manifest["feeRightsInitializedThisRun"]
    require(type(initialized) is bool, "invalid initialization flag")
    initialization_nonce = manifest["feeRightsInitializationNonce"]
    require(type(initialization_nonce) is int and 0 <= initialization_nonce < 2**64 - 1, "invalid permission creation nonce")
    require(initialization_nonce >= 2 if initialized else initialization_nonce == 0, "inconsistent permission creation evidence")
    if initialized:
        require(manifest["nftFeeBps"] == 100, "fresh initialization default differs from constructor")
        require(manifest["incomeOwner"].lower() == income_owner and manifest["rateOwner"].lower() == rate_owner,
                "fresh permission owners differ from constructor")
    salt = keccak(SALT_TEXT.encode())

    def create2(name, *arguments):
        initcode = bytecode(selected[name]["evm"]["bytecode"]["object"]) + b"".join(word(arg) for arg in arguments)
        return "0x" + keccak(b"\xff" + address_bytes(FACTORY) + salt + keccak(initcode))[-20:].hex()

    def create(parent, nonce):
        require(type(nonce) is int and 0 < nonce < 2**64, "invalid CREATE nonce")
        encoded = nonce.to_bytes((nonce.bit_length() + 7) // 8, "big")
        if nonce >= 128:
            encoded = bytes([0x80 + len(encoded)]) + encoded
        payload = b"\x94" + address_bytes(parent) + encoded
        return "0x" + keccak(bytes([0xC0 + len(payload)]) + payload)[-20:].hex()

    addresses = {}
    addresses["RepriseRenderer"] = create2("RepriseRenderer")
    addresses["ActionsRenderer"] = create2("ActionsRenderer", addresses["RepriseRenderer"])
    addresses["StructuralMetadata"] = create2("StructuralMetadata")
    for name in ("ActionKernelDeployer", "OfferKernelDeployer", "SeriesKernelDeployer"):
        addresses[name] = create2(name)
    addresses["Market"] = create2("Market", addresses["ActionsRenderer"], addresses["StructuralMetadata"],
                                  addresses["ActionKernelDeployer"], addresses["OfferKernelDeployer"],
                                  addresses["SeriesKernelDeployer"])
    addresses["PayoutRelay"] = create(addresses["Market"], 1)
    kernel_salt = keccak(word(addresses["Market"]) + word(addresses["PayoutRelay"]))
    require(manifest["collectionStandard"] == "ERC1155", "wrong ownership standard")
    require(manifest["kernelDeploymentScheme"] == "CREATE2", "wrong kernel deployment scheme")
    require(manifest["kernelDeploymentSalt"].lower() == "0x" + kernel_salt.hex(), "wrong caller-bound kernel salt")
    kernel_factories = {"ActionAccount": "ActionKernelDeployer", "OfferAccount": "OfferKernelDeployer",
                        "SeriesAccount": "SeriesKernelDeployer"}
    for name, factory_name in kernel_factories.items():
        initcode = bytecode(selected[name]["evm"]["bytecode"]["object"]) + word(addresses["Market"]) + word(addresses["PayoutRelay"])
        addresses[name] = "0x" + keccak(b"\xff" + address_bytes(addresses[factory_name]) + kernel_salt + keccak(initcode))[-20:].hex()
    addresses["NFTFeeRights"] = create2("NFTFeeRights", addresses["Market"], 100, income_owner, rate_owner)
    addresses["NFTDeliveryAction"] = create2("NFTDeliveryAction", addresses["Market"], addresses["NFTFeeRights"])
    addresses["NFTBidOffer"] = create2("NFTBidOffer", addresses["Market"], addresses["NFTFeeRights"])
    addresses["ReservedAction"] = create2("ReservedAction", addresses["Market"])
    for name in ("ReservedMintSeries", "ReusableLicenseSeries", "ProfiledAction"):
        addresses[name] = create2(name, addresses["Market"])
    addresses["SharedActionExecutor"] = create(addresses["ProfiledAction"], 1)
    values = {
        ("contracts/Market.sol", "Market", "implementation"): addresses["ActionAccount"],
        ("contracts/Market.sol", "Market", "offerImplementation"): addresses["OfferAccount"],
        ("contracts/Market.sol", "Market", "seriesImplementation"): addresses["SeriesAccount"],
        ("contracts/Market.sol", "Market", "structuralMetadata"): addresses["StructuralMetadata"],
        ("contracts/Market.sol", "Market", "payoutRelay"): addresses["PayoutRelay"],
        ("contracts/Market.sol", "Market", "renderer"): addresses["ActionsRenderer"],
        ("contracts/ActionAccount.sol", "ActionAccount", "market"): addresses["Market"],
        ("contracts/ActionAccount.sol", "ActionAccount", "payoutRelay"): addresses["PayoutRelay"],
        ("contracts/ActionAccount.sol", "ActionAccount", "implementation"): addresses["ActionAccount"],
        ("contracts/OfferAccount.sol", "OfferAccount", "market"): addresses["Market"],
        ("contracts/OfferAccount.sol", "OfferAccount", "payoutRelay"): addresses["PayoutRelay"],
        ("contracts/OfferAccount.sol", "OfferAccount", "implementation"): addresses["OfferAccount"],
        ("contracts/SeriesAccount.sol", "SeriesAccount", "market"): addresses["Market"],
        ("contracts/SeriesAccount.sol", "SeriesAccount", "payoutRelay"): addresses["PayoutRelay"],
        ("contracts/SeriesAccount.sol", "SeriesAccount", "implementation"): addresses["SeriesAccount"],
        ("contracts/actions/SeriesBase.sol", "SeriesBase", "market"): addresses["Market"],
        ("contracts/execution/ProfiledAction.sol", "ProfiledAction", "sharedExecutor"): addresses["SharedActionExecutor"],
        ("contracts/execution/SharedActionExecutor.sol", "SharedActionExecutor", "market"): addresses["Market"],
        ("contracts/execution/SharedActionExecutor.sol", "SharedActionExecutor", "module"): addresses["ProfiledAction"],
        ("contracts/actions/ActionBase.sol", "ActionBase", "market"): addresses["Market"],
        ("contracts/actions/NFTFeeRights.sol", "NFTFeeRights", "initialIncomeOwner"): income_owner,
        ("contracts/actions/NFTFeeRights.sol", "NFTFeeRights", "initialRateOwner"): rate_owner,
        ("contracts/actions/NFTTradeBase.sol", "NFTTradeBase", "feePolicy"): addresses["NFTFeeRights"],
        ("contracts/actions/NFTTradeBase.sol", "NFTTradeBase", "feeRecipient"): fee_recipient,
        ("contracts/actions/NFTTradeBase.sol", "NFTTradeBase", "_payoutRelay"): addresses["PayoutRelay"],
        ("contracts/offers/OfferBase.sol", "OfferBase", "market"): addresses["Market"],
        ("contracts/offers/NFTBidOffer.sol", "NFTBidOffer", "feePolicy"): addresses["NFTFeeRights"],
        ("contracts/offers/NFTBidOffer.sol", "NFTBidOffer", "feeRecipient"): fee_recipient,
        ("contracts/offers/NFTBidOffer.sol", "NFTBidOffer", "_payoutRelay"): addresses["PayoutRelay"],
        ("contracts/metadata/ActionsRenderer.sol", "ActionsRenderer", "artwork"): addresses["RepriseRenderer"],
    }
    manifest_fields = {
        "Market": ("market", "marketCodehash"),
        "ActionAccount": ("implementation", "implementationCodehash"),
        "OfferAccount": ("offerImplementation", "offerImplementationCodehash"),
        "SeriesAccount": ("seriesImplementation", "seriesImplementationCodehash"),
        "StructuralMetadata": ("structuralMetadata", "structuralMetadataCodehash"),
        "ActionKernelDeployer": ("actionKernelDeployer", "actionKernelDeployerCodehash"),
        "OfferKernelDeployer": ("offerKernelDeployer", "offerKernelDeployerCodehash"),
        "SeriesKernelDeployer": ("seriesKernelDeployer", "seriesKernelDeployerCodehash"),
        "ReservedMintSeries": ("mintSeriesModule", "mintSeriesModuleCodehash"),
        "ReusableLicenseSeries": ("licenseSeriesModule", "licenseSeriesModuleCodehash"),
        "ProfiledAction": ("profiledAction", "profiledActionCodehash"),
        "SharedActionExecutor": ("sharedExecutor", "sharedExecutorCodehash"),
        "PayoutRelay": ("payoutRelay", "relayCodehash"),
        "NFTFeeRights": ("feeRights", "feeRightsCodehash"),
        "NFTDeliveryAction": ("delivery", "deliveryCodehash"),
        "NFTBidOffer": ("bid", "bidCodehash"),
        "ReservedAction": ("reserved", "reservedCodehash"),
        "ActionsRenderer": ("renderer", "rendererCodehash"),
        "RepriseRenderer": ("artworkRenderer", "artworkCodehash"),
    }
    identities = ast_immutables(compiler_output)
    contracts = {}
    require(manifest["collection"].lower() == addresses["Market"], "manifest collection mismatch")
    for name, (address_field, hash_field) in manifest_fields.items():
        require(manifest[address_field].lower() == addresses[name], f"derived address mismatch: {name}")
        deployed = selected[name]["evm"]["deployedBytecode"]
        runtime = bytearray(bytecode(deployed["object"]))
        bindings = {}
        occupied = set()
        for variable_id, references in deployed.get("immutableReferences", {}).items():
            require(variable_id in identities and identities[variable_id] in values, f"unrecognized immutable: {name}/{variable_id}")
            identity = identities[variable_id]
            value = values[identity]
            bindings["/".join(identity)] = value
            for reference in references:
                start, length = reference["start"], reference["length"]
                require(length == 32 and 0 <= start <= len(runtime) - length, f"invalid immutable offset: {name}")
                positions = set(range(start, start + length))
                require(not (occupied & positions), f"overlapping immutable references: {name}")
                occupied |= positions
                runtime[start:start + length] = word(value)
        codehash = "0x" + keccak(bytes(runtime)).hex()
        require(codehash == manifest[hash_field].lower(), f"immutable-bound runtime mismatch: {name}")
        contracts[name] = {
            "address": addresses[name],
            "runtimeBytes": len(runtime),
            "expectedRuntimeCodehash": codehash,
            "manifestRuntimeCodehash": manifest[hash_field].lower(),
            "immutableBindings": bindings,
            "matched": True,
            "addressMatched": True,
            "addressDerivation": (
                "CREATE from Market constructor at nonce 1"
                if name == "PayoutRelay"
                else "CREATE2 from " + kernel_factories[name] + " with caller and relay bound salt and complete initcode"
                if name in kernel_factories
                else "CREATE from ProfiledAction constructor at nonce 1"
                if name == "SharedActionExecutor"
                else "CREATE2 with the pinned factory, salt and complete initcode"
            ),
            "expectedAddress": addresses[name],
        }
    # Each permission is an ordinary OpenZeppelin clone with Market's fixed packed
    # arguments. Its address depends on Market's CREATE nonce at initialization.
    # Reused deployments carry no fresh nonce evidence, so only their runtime is
    # compared here; their addresses must not be called independently derived.
    clone_prefix = bytes.fromhex("363d3d373d3d3d363d73") + address_bytes(addresses["ActionAccount"])
    clone_suffix = bytes.fromhex("5af43d82803e903d91602b57fd5bf3")
    policy_hash = bytes.fromhex(contracts["NFTFeeRights"]["expectedRuntimeCodehash"][2:])
    for role, (name, field) in enumerate((("IncomeAccount", "incomeAccount"), ("RateAccount", "rateAccount"))):
        account = manifest[field].lower()
        require(any(address_bytes(account)), f"zero permission account: {name}")
        expected_address = create(addresses["Market"], initialization_nonce + role) if initialized else None
        if expected_address:
            require(account == expected_address, f"permission CREATE address mismatch: {name}")
        arguments = (
            address_bytes(addresses["NFTFeeRights"]) * 2
            + policy_hash
            + b"\x00" * 8       # deadline
            + b"\x00" * 3       # OwnerOnly, no cancellation, HolderAtClose
            + b"\x00" * 20      # no fixed recovery beneficiary
            + word(role)
        )
        runtime = clone_prefix + clone_suffix + arguments
        codehash = "0x" + keccak(runtime).hex()
        require(codehash == manifest[field + "Codehash"].lower(), f"permission runtime mismatch: {name}")
        contracts[name] = {
            "address": account,
            "runtimeBytes": len(runtime),
            "expectedRuntimeCodehash": codehash,
            "manifestRuntimeCodehash": manifest[field + "Codehash"].lower(),
            "immutableBindings": {
                "implementation": addresses["ActionAccount"],
                "issuer": addresses["NFTFeeRights"],
                "module": addresses["NFTFeeRights"],
                "moduleCodehash": "0x" + policy_hash.hex(),
                "deadline": 0,
                "executionAccess": "OwnerOnly",
                "holderMayCancel": False,
                "ethRecoveryMode": "HolderAtClose",
                "fixedEthRecoveryBeneficiary": "0x" + "00" * 20,
                "configRole": role,
            },
            "matched": True,
            "addressMatched": initialized,
            "addressDerivation": f"CREATE from Market at recorded initialization nonce {initialization_nonce + role}"
                if initialized else "Address read from an already initialized fee policy; creation nonce not recorded",
            "expectedAddress": expected_address,
        }
    return {
        "kind": "local artifact and simulation comparison",
        "releaseVersion": "1.0.0",
        "sourceRevision": revision,
        "portableCompilerInputSha256": portable_digest,
        "manifestSha256": sha256(canonical(manifest)),
        "method": "Derive CREATE2 addresses from complete initcode and CREATE addresses from recorded nonces; patch compiled runtime immutableReferences by source, contract and AST variable identity; reconstruct the two permission clone runtimes and compare Ethereum Keccak-256 with the local manifest.",
        "create2Factory": FACTORY,
        "create2SaltPreimage": SALT_TEXT,
        "runtimeMatches": len(contracts),
        "addressMatches": sum(item["addressMatched"] for item in contracts.values()),
        "permissionInitializationNonce": initialization_nonce if initialized else None,
        "contracts": contracts,
    }


def build_bundle(args, compiler_build):
    root = args.root.resolve()
    invocation_input = compiler_build["input"]
    compiler_input = {key: invocation_input[key] for key in ("language", "sources", "settings")}
    compiler_output = compiler_build["output"]
    require(compiler_input["language"] == "Solidity", "unexpected compiler language")
    errors = [item for item in compiler_output.get("errors", []) if item.get("severity") == "error"]
    require(not errors, "compiler output contains errors")
    require(set(compiler_output["sources"]) == set(compiler_input["sources"]),
            "compiler input and output source paths differ")
    require(all("ast" in entry for entry in compiler_output["sources"].values()),
            "compiler output must contain the AST for every input source")
    binary_version = command([args.solc, "--version"], root).decode().strip()
    version = compiler_version(binary_version)
    recorded_version = compiler_build.get("solcLongVersion", compiler_build.get("solcVersion", version))
    require(recorded_version.startswith(version) or recorded_version == "0.8.30", "build compiler identity mismatch")
    require(version == "0.8.30+commit.73712a01", "unexpected release compiler")
    tree, files, submodules = tracked_revision(root, args.source_revision)
    source_edits = compiler_build.get("source_edits", {})
    inventory = source_inventory(root, compiler_input, compiler_output, source_edits, files, submodules,
                                 args.compilation_scope)
    fingerprints, selected = artifacts(compiler_output)
    script_fingerprints = {}
    script_targets = SCRIPT_COMPONENTS if args.compilation_scope == "complete-project" else {}
    for name, source in script_targets.items():
        artifact = compiler_output["contracts"][source][name]
        creation = bytecode(artifact["evm"]["bytecode"]["object"])
        runtime = bytecode(artifact["evm"]["deployedBytecode"]["object"])
        require(creation and runtime, f"missing local script bytecode: {source}:{name}")
        script_fingerprints[name] = {
            "source": source,
            "creationBytes": len(creation),
            "runtimeTemplateBytes": len(runtime),
            "creationBytecodeSha256": sha256(creation),
            "runtimeTemplateSha256": sha256(runtime),
            "abiSha256": sha256(canonical(sorted(artifact["abi"], key=canonical))),
            "deploymentTarget": False,
        }
    metadata_check = metadata_binding(root, args.cast, compiler_input, compiler_output, version,
                                     args.compilation_scope)
    envelope = portable_envelope(version, compiler_input)
    input_bytes = canonical(compiler_input)
    portable_digest = sha256(canonical(envelope))
    forge_version = command([args.forge, "--version"], root).decode().strip()
    manifest_file = read_json(args.manifest)
    manifest = manifest_file.get("manifest", manifest_file)
    settings = compiler_input["settings"]
    require(settings["evmVersion"] == "prague" and settings.get("viaIR") is True, "unexpected compiler execution settings")
    require(settings["optimizer"] == {"enabled": True, "runs": 200}, "unexpected compiler optimizer settings")
    build = {
        "schemaVersion": 2,
        "kind": (("native release graph compilation" if args.compilation_scope == "release-graph"
                  else "native release artifact compilation with complete source inventory")
                 if compiler_build.get("producer") == "native-solc" else "local " + args.compilation_scope + " build"),
        "compilationScope": args.compilation_scope,
        "compilationProducer": compiler_build.get("producer", "forge"),
        "codeGenerationScope": settings["outputSelection"],
        "releaseVersion": "1.0.0",
        "sourceRevision": args.source_revision,
        "sourceTree": tree,
        "compiler": "0.8.30",
        "compilerVersion": version,
        "language": compiler_input["language"],
        "compilerSettings": settings,
        "dependencyPins": submodules,
        "inputArchive": ARCHIVE_NAME,
        "invocationInputArchive": INVOCATION_ARCHIVE_NAME,
        "portableCompilerInputSha256": portable_digest,
        "portableHashFormat": "market-compiler-input-1",
        "repositorySourceCount": sum(not item.get("generatedByFoundry", False) for item in inventory.values()),
        "compilerSourceCount": len(inventory),
        "sources": inventory,
        "sourceEdits": source_edits,
        "abiHashFormat": "market-abi-entries-1",
        "contracts": fingerprints,
        "localScriptArtifacts": script_fingerprints,
        "artifactMetadataBinding": metadata_check,
        "kernelOpcodeCheck": kernel_opcode_check(selected["ActionAccount"], settings),
        "offerKernelOpcodeCheck": kernel_opcode_check(selected["OfferAccount"], settings),
        "seriesKernelOpcodeCheck": kernel_opcode_check(selected["SeriesAccount"], settings),
        "exactRun": {
            "buildId": compiler_build.get("id"),
            "compilerInputSha256": sha256(input_bytes),
            "invocationInputSha256": sha256(canonical(invocation_input)),
            "compilerBinaryVersion": binary_version,
            "compilerBinarySha256": sha256(Path(args.solc).read_bytes()),
            "foundryVersionOutput": forge_version,
        },
    }
    runtime = runtime_comparison(root, args.cast, manifest, selected, compiler_output, args.source_revision, portable_digest)
    return build, runtime, input_bytes, canonical(invocation_input)


def compressed_input(input_bytes):
    buffer = io.BytesIO()
    with gzip.GzipFile(filename="", mode="wb", fileobj=buffer, compresslevel=9, mtime=0) as output:
        output.write(input_bytes)
    return buffer.getvalue()


def same(expected, actual, label):
    require(expected == actual, f"{label} mismatch")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=["generate", "verify"])
    parser.add_argument("--root", type=Path, default=Path(__file__).resolve().parents[2])
    inputs = parser.add_mutually_exclusive_group(required=True)
    inputs.add_argument("--build-info", type=Path, help="full Forge build-info with standard JSON input and output")
    inputs.add_argument("--compiler-output", type=Path, help="verify a solc replay of the archived compiler input")
    inputs.add_argument("--native-input", type=Path, help="exact standard JSON input for a native release artifact compilation")
    parser.add_argument("--native-output", type=Path, help="actual solc standard JSON output paired with --native-input")
    parser.add_argument("--compilation-scope", choices=["complete-project", "release-graph"],
                        default="complete-project", help="required source roots; release-graph does not require test or script compilation")
    parser.add_argument("--source-revision", required=True)
    parser.add_argument("--manifest", type=Path, required=True, help="local-deployment.json or its manifest object")
    parser.add_argument("--evidence-dir", type=Path, default=Path("docs/market/verification"))
    parser.add_argument("--solc", type=Path, required=True)
    parser.add_argument("--forge", type=Path, required=True)
    parser.add_argument("--cast", type=Path, required=True)
    parser.add_argument("--exact-run", action="store_true", help="also require identical local build ID, input hash and binary identity")
    args = parser.parse_args()
    require(args.native_input is not None or args.native_output is None,
            "--native-output is only valid with --native-input")
    evidence = args.evidence_dir
    if not evidence.is_absolute():
        evidence = args.root / evidence
    if args.native_input:
        require(args.native_output is not None, "--native-input requires --native-output")
        native_input = read_json(args.native_input)
        compiler_build = {
            "input": native_input,
            "output": read_json(args.native_output),
            "source_edits": {},
            "producer": "native-solc",
            "id": "native-" + sha256(canonical(native_input)),
        }
    elif args.compiler_output:
        require(args.mode == "verify" and not args.exact_run, "compiler replay supports portable verification only")
        recorded = read_json(evidence / BUILD_NAME)
        args.compilation_scope = recorded["compilationScope"]
        compiler_build = {
            "input": json.loads(gzip.decompress((evidence / ARCHIVE_NAME).read_bytes())),
            "output": read_json(args.compiler_output),
            "source_edits": recorded["sourceEdits"],
            "producer": recorded["compilationProducer"],
        }
    else:
        compiler_build = read_json(args.build_info)
    require(args.compilation_scope in {"complete-project", "release-graph"}, "invalid recorded compilation scope")
    build, runtime, input_bytes, invocation_input_bytes = build_bundle(args, compiler_build)
    if args.mode == "generate":
        evidence.mkdir(parents=True, exist_ok=True)
        (evidence / ARCHIVE_NAME).write_bytes(compressed_input(input_bytes))
        (evidence / INVOCATION_ARCHIVE_NAME).write_bytes(compressed_input(invocation_input_bytes))
        for filename, value in [(BUILD_NAME, build), (RUNTIME_NAME, runtime)]:
            (evidence / filename).write_text(json.dumps(value, indent=2, ensure_ascii=True, allow_nan=False) + "\n")
    else:
        expected = read_json(evidence / BUILD_NAME)
        archived = gzip.decompress((evidence / ARCHIVE_NAME).read_bytes())
        archived_input = json.loads(archived)
        same(canonical(archived_input), archived, "archived canonical compiler input")
        same(sha256(archived), expected["exactRun"]["compilerInputSha256"], "archived compiler input hash")
        archived_invocation = gzip.decompress((evidence / INVOCATION_ARCHIVE_NAME).read_bytes())
        archived_invocation_input = json.loads(archived_invocation)
        same(canonical(archived_invocation_input), archived_invocation, "archived canonical invocation input")
        same(sha256(archived_invocation), expected["exactRun"]["invocationInputSha256"], "archived invocation input hash")
        same({key: archived_invocation_input[key] for key in ("language", "sources", "settings")}, archived_input, "invocation and standard JSON input agreement")
        same(sha256(canonical(portable_envelope(expected["compilerVersion"], archived_input))), expected["portableCompilerInputSha256"], "archived portable compiler input hash")
        if not args.exact_run:
            expected = {key: value for key, value in expected.items() if key != "exactRun"}
            build = {key: value for key, value in build.items() if key != "exactRun"}
        same(expected, build, "release build evidence")
        same(read_json(evidence / RUNTIME_NAME), runtime, "runtime and address evidence")
    print(f"{args.mode}: {len(build['contracts'])} artifacts, {runtime['addressMatches']} addresses "
          f"and {runtime['runtimeMatches']} immutable-bound runtimes matched")
    print(f"source: {args.source_revision}")
    print(f"portable compiler input SHA-256: {build['portableCompilerInputSha256']}")


if __name__ == "__main__":
    try:
        main()
    except (ValueError, KeyError, OSError, subprocess.CalledProcessError, json.JSONDecodeError) as error:
        print(f"release evidence failed: {error}", file=sys.stderr)
        sys.exit(1)
