#!/usr/bin/env python3
"""Bind source-qualified Forge deployment inputs to one archived native build.

This checker does not compile, update artifacts, execute a script, or contact RPC.
The deployment manifest must still pass the release evidence graph verification.
"""

import argparse
import hashlib
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys


COMPONENTS = {
    "StructuralMetadata": "contracts/metadata/StructuralMetadata.sol",
    "RepriseRenderer": "periphery/RepriseRenderer.sol",
    "ActionsRenderer": "contracts/metadata/ActionsRenderer.sol",
    "ActionKernelDeployer": "contracts/deployment/ActionKernelDeployer.sol",
    "OfferKernelDeployer": "contracts/deployment/OfferKernelDeployer.sol",
    "SeriesKernelDeployer": "contracts/deployment/SeriesKernelDeployer.sol",
    "Market": "contracts/Market.sol",
    "NFTFeeRights": "contracts/actions/NFTFeeRights.sol",
    "NFTDeliveryAction": "contracts/actions/NFTDeliveryAction.sol",
    "NFTBidOffer": "contracts/offers/NFTBidOffer.sol",
    "ReservedAction": "contracts/actions/ReservedAction.sol",
    "ReservedMintSeries": "contracts/series/ReservedMintSeries.sol",
    "ReusableLicenseSeries": "contracts/series/ReusableLicenseSeries.sol",
    "ProfiledAction": "contracts/execution/ProfiledAction.sol",
    "ActionAccount": "contracts/ActionAccount.sol",
    "OfferAccount": "contracts/OfferAccount.sol",
    "SeriesAccount": "contracts/SeriesAccount.sol",
}


def sha256(data):
    return hashlib.sha256(data).hexdigest()


def canonical(value):
    return json.dumps(value, sort_keys=True, separators=(",", ":")).encode()


def require(condition, message):
    if not condition:
        raise ValueError(message)


def command(root, *arguments):
    return subprocess.check_output(arguments, cwd=root)


def read_json(path):
    return json.loads(path.read_bytes())


def bytecode(value):
    require(isinstance(value, str), "bytecode must be a string")
    value = value.removeprefix("0x")
    require(bool(value) and len(value) % 2 == 0 and re.fullmatch(r"[0-9a-fA-F]+", value),
            "missing, unlinked or invalid bytecode")
    return bytes.fromhex(value)


def normalized_metadata(value):
    metadata = json.loads(value) if isinstance(value, str) else value
    require(isinstance(metadata, dict), "artifact metadata missing")
    metadata = json.loads(json.dumps(metadata))
    remappings = metadata["settings"].get("remappings", [])
    # Native Solc writes the explicit empty remapping context. Forge's parsed
    # metadata omits that leading colon; no other normalization is permitted.
    metadata["settings"]["remappings"] = [
        item[1:] if item.startswith(":") else item for item in remappings
    ]
    return metadata


def source_binding(root, revision, compiler_input):
    require(re.fullmatch(r"[0-9a-f]{40}", revision), "full frozen revision required")
    require(command(root, "git", "rev-parse", revision + "^{commit}").decode().strip() == revision,
            "source revision is not a commit")
    files = {}
    pins = {}
    for entry in command(root, "git", "ls-tree", "-rz", revision).split(b"\0"):
        if not entry:
            continue
        properties, path = entry.split(b"\t", 1)
        _, kind, identity = properties.decode().split()
        if kind == "commit":
            pins[path.decode()] = identity
        elif kind == "blob":
            files[path.decode()] = identity
    for directory, pin in pins.items():
        require(command(root / directory, "git", "rev-parse", "HEAD").decode().strip() == pin,
                "dependency pin mismatch: " + directory)

    def frozen(path):
        require(not Path(path).is_absolute() and ".." not in Path(path).parts,
                "unsafe compiler source path")
        if path in files:
            return command(root, "git", "cat-file", "blob", files[path])
        for directory, pin in pins.items():
            if path.startswith(directory + "/"):
                return command(root / directory, "git", "show", pin + ":" + path[len(directory) + 1:])
        raise ValueError("source not present in frozen tree: " + path)

    config = frozen("foundry.toml")
    require(config == (root / "foundry.toml").read_bytes(), "compiler config differs from frozen source")
    sources = {}
    for path, entry in compiler_input["sources"].items():
        content = entry["content"].encode()
        require(content == frozen(path), "native input differs from frozen source: " + path)
        require(content == (root / path).read_bytes(), "checkout differs from native input: " + path)
        sources[path] = sha256(content)
    return {"sourceRevision": revision, "sourceTree": command(root, "git", "rev-parse", revision + "^{tree}").decode().strip(),
            "sourceCount": len(sources), "sourceSha256": sources, "dependencyPins": pins,
            "foundryConfigSha256": sha256(config)}


def check(args, record):
    native_input = read_json(args.native_input)
    native_output = read_json(args.native_output)
    require(native_input["language"] == "Solidity", "unexpected compiler language")
    require(not [e for e in native_output.get("errors", []) if e.get("severity") == "error"],
            "native output contains compiler errors")
    require(set(native_input["sources"]) == set(native_output["sources"]),
            "native input/output source scopes differ")
    record["sourceBinding"] = source_binding(args.root, args.source_revision, native_input)
    record["nativeInputSha256"] = sha256(args.native_input.read_bytes())
    record["nativeOutputSha256"] = sha256(args.native_output.read_bytes())
    record["nativeSettingsSha256"] = sha256(canonical(native_input["settings"]))
    record["castBinary"] = str(args.cast)
    record["castBinarySha256"] = sha256(args.cast.read_bytes())
    record["castVersion"] = command(args.root, str(args.cast), "--version").decode().strip()
    record["components"] = {}
    for name, source in COMPONENTS.items():
        # Foundry adds source prefixes when two imported source paths share a
        # basename. Resolve by the exact compiler target, never the basename.
        candidates = []
        for candidate in args.artifact_dir.rglob(name + ".json"):
            data = read_json(candidate)
            raw = data.get("rawMetadata")
            if isinstance(raw, str) and json.loads(raw)["settings"].get("compilationTarget") == {source: name}:
                candidates.append((candidate, data))
        require(len(candidates) == 1, "expected one exact source-qualified artifact for " + source + ":" + name)
        artifact_path, artifact = candidates[0]
        selected = native_output["contracts"][source][name]
        # Forge's parsed metadata omits some userdoc/devdoc properties. Its raw
        # compiler metadata preserves the exact source/settings/document binding.
        require(isinstance(artifact.get("rawMetadata"), str), "raw artifact metadata missing: " + name)
        actual_metadata = normalized_metadata(artifact["rawMetadata"])
        native_metadata = normalized_metadata(selected["metadata"])
        require(actual_metadata["settings"]["compilationTarget"] == {source: name},
                "artifact source identity mismatch: " + name)
        require(actual_metadata == native_metadata, "artifact metadata differs from native output: " + name)
        row = {"sourceQualifiedArtifact": source + ":" + name,
               "role": "kernel prediction" if name in {"ActionAccount", "OfferAccount", "SeriesAccount"} else "top-level deployment",
               "artifactPath": str(artifact_path), "artifactFileSha256": sha256(artifact_path.read_bytes()),
               "rawMetadataSha256": sha256(artifact["rawMetadata"].encode()),
               "normalizedMetadataSha256": sha256(canonical(actual_metadata))}
        for artifact_key, native_key, label in (("bytecode", "bytecode", "creation"),
                                                 ("deployedBytecode", "deployedBytecode", "runtime")):
            actual = bytecode(artifact[artifact_key]["object"])
            expected = bytecode(selected["evm"][native_key]["object"])
            require(actual == expected, name + " " + label + " bytecode differs from native output")
            row[label + "Bytes"] = len(actual)
            row[label + "Sha256"] = sha256(actual)
            row[label + "Keccak256"] = command(args.root, str(args.cast), "keccak", "0x" + actual.hex()).decode().strip()
        record["components"][name] = row
    record["topLevelArtifactCount"] = 14
    record["kernelPredictionArtifactCount"] = 3
    record["artifactCount"] = len(record["components"])
    if args.before:
        before = read_json(args.before)
        require(before["status"] == "passed" and before["phase"] == "before", "before record did not pass")
        for field in ("sourceRevision", "nativeInputSha256", "nativeOutputSha256", "nativeSettingsSha256", "sourceBinding",
                      "castBinarySha256", "castVersion"):
            require(before[field] == record[field], "preflight binding changed across script: " + field)
        for name, row in record["components"].items():
            for field in ("sourceQualifiedArtifact", "normalizedMetadataSha256", "creationBytes", "creationSha256",
                          "runtimeBytes", "runtimeSha256", "creationKeccak256", "runtimeKeccak256"):
                require(before["components"][name][field] == row[field],
                        "artifact input changed across script: " + name + " " + field)
        record["beforeRecord"] = str(args.before)
        record["beforeRecordSha256"] = sha256(args.before.read_bytes())
    record["status"] = "passed"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=Path.cwd(), help="repository checkout, defaults to the current directory")
    parser.add_argument("--source-revision", required=True)
    parser.add_argument("--native-input", type=Path, required=True)
    parser.add_argument("--native-output", type=Path, required=True)
    parser.add_argument("--artifact-root", "--artifact-dir", dest="artifact_dir", type=Path, required=True,
                        help="Forge artifact directory used by the deployment script")
    parser.add_argument("--cast", default="cast", help="exact Cast executable, defaults to Cast on PATH")
    parser.add_argument("--phase", choices=("before", "after"),
                        help="defaults to after when --compare is supplied, otherwise before")
    parser.add_argument("--compare", "--before", dest="before", type=Path,
                        help="successful preflight record to compare after local script execution")
    parser.add_argument("--record", type=Path, required=True)
    args = parser.parse_args()
    args.phase = args.phase or ("after" if args.before else "before")
    if args.phase == "after" and not args.before:
        parser.error("--phase after requires --compare")
    if args.phase == "before" and args.before:
        parser.error("--compare requires the after phase")
    resolved_cast = shutil.which(args.cast)
    if not resolved_cast:
        parser.error("Cast executable not found")
    args.cast = Path(resolved_cast).resolve()
    for name in ("root", "native_input", "native_output", "artifact_dir", "record"):
        setattr(args, name, getattr(args, name).resolve())
    if args.before:
        args.before = args.before.resolve()
        if args.before == args.record:
            parser.error("the comparison record must not overwrite the before record")
    record = {"kind": "Exact deployment artifact input preflight", "phase": args.phase,
              "status": "started", "sourceRevision": args.source_revision,
              "nativeInput": str(args.native_input), "nativeOutput": str(args.native_output),
              "artifactDirectory": str(args.artifact_dir), "command": [sys.executable, *sys.argv]}
    try:
        check(args, record)
    except Exception as exc:
        record["status"] = "failed"
        record["error"] = str(exc)
    args.record.write_text(json.dumps(record, indent=2) + "\n")
    print(json.dumps({key: record[key] for key in ("phase", "status", "artifactCount", "error") if key in record}))
    return 0 if record["status"] == "passed" else 1


if __name__ == "__main__":
    raise SystemExit(main())
