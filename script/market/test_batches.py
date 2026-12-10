#!/usr/bin/env python3
"""Run every tracked nonfork Solidity test in bounded, sequential compiler batches."""

import argparse
import datetime
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys


def require(condition, message):
    if not condition:
        raise ValueError(message)


def now():
    return datetime.datetime.now(datetime.timezone.utc).isoformat()


def digest(content):
    return hashlib.sha256(content).hexdigest()


def write_json(path, value):
    path.write_text(json.dumps(value, indent=2, sort_keys=True) + "\n")


def command(root, *args):
    return subprocess.check_output(args, cwd=root)


def file_digest(path):
    hasher = hashlib.sha256()
    with path.open("rb") as source:
        for chunk in iter(lambda: source.read(1024 * 1024), b""):
            hasher.update(chunk)
    return hasher.hexdigest()


def executable_identity(root, path):
    require(path.is_file() and os.access(path, os.X_OK), "not an executable file: " + str(path))
    version = command(root, str(path), "--version")
    return {"path": str(path), "sha256": file_digest(path),
            "version": version.decode().strip(), "versionOutputSha256": digest(version)}


def recorded_command(root, environment, records, label, invocation, revision, scope_hash, paths, resume):
    record_file = records / (label + "-command.json")
    output_file = records / (label + ".json")
    error_file = records / (label + ".stderr.log")
    reused = False
    if resume and record_file.exists():
        record = json.loads(record_file.read_text())
        reused = record.get("exitCode") == 0
        if reused:
            require(record["command"] == invocation and record["sourceRevision"] == revision
                    and record["scopeSha256"] == scope_hash and record["sources"] == paths,
                    "resume command or scope differs: " + label)
            require(record["stdoutSha256"] == digest(output_file.read_bytes())
                    and record["stderrSha256"] == digest(error_file.read_bytes()),
                    "resume output hash differs: " + label)
    if not reused:
        record = {"sourceRevision": revision, "scopeSha256": scope_hash, "command": invocation,
                  "startedUtc": now(), "sources": paths}
        write_json(record_file, record)
        with output_file.open("wb") as output, error_file.open("wb") as error:
            process = subprocess.run(invocation, cwd=root, env=environment, stdout=output, stderr=error)
        record.update({"exitCode": process.returncode, "completedUtc": now(),
                       "stdoutSha256": digest(output_file.read_bytes()),
                       "stderrSha256": digest(error_file.read_bytes())})
        write_json(record_file, record)
    try:
        result = json.loads(output_file.read_bytes())
    except json.JSONDecodeError as error:
        raise ValueError(f"{label} did not produce JSON; see {error_file}: {error}") from error
    require(isinstance(result, dict), "unexpected JSON output: " + label)
    return record, result, record_file


def listed_tests(listing, paths):
    identities = set()
    sources = set()
    # Forge 1.10.1 lists function names, while test results use ABI signatures.
    # Require unique names within each fully qualified suite so normalization cannot
    # collapse two overloaded cases into one apparently complete result.
    for source, contracts in listing.items():
        require(source in paths, "listed suite escaped its selected batch: " + source)
        require(isinstance(contracts, dict), "unexpected listed contracts: " + source)
        for contract, names in contracts.items():
            require(isinstance(contract, str) and contract and isinstance(names, list),
                    "unexpected listed tests: " + source)
            if names:
                sources.add(source)
            for name in names:
                require(isinstance(name, str) and re.fullmatch(r"[A-Za-z_$][A-Za-z0-9_$]*", name),
                        "unexpected listed test name: " + source)
                identity = source + ":" + contract + "::" + name
                require(identity not in identities, "duplicate listed test: " + identity)
                identities.add(identity)
    return identities, sources


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=Path(__file__).resolve().parents[2])
    parser.add_argument("--source-revision", help="frozen commit; defaults to HEAD")
    parser.add_argument("--forge", default="forge")
    parser.add_argument("--use", type=Path, required=True, help="path to the exact solc executable")
    parser.add_argument("--offline", action="store_true")
    parser.add_argument("--batch-size", type=int, default=4)
    parser.add_argument("--record-dir", type=Path, required=True)
    parser.add_argument("--artifact-dir", type=Path,
                        help="reusable output/cache parent; defaults to the record directory")
    parser.add_argument("--resume", action="store_true", help="reuse passed batches only when their scope and commands match")
    args = parser.parse_args()
    require(1 <= args.batch_size <= 16, "batch size must be between 1 and 16")
    root = args.root.resolve()
    records = args.record_dir.resolve()
    records.mkdir(parents=True, exist_ok=True)
    # A failed or interrupted resume must not leave a previous success summary current.
    summary_file = records / "summary.json"
    summary_file.unlink(missing_ok=True)
    forge_location = shutil.which(args.forge)
    require(forge_location is not None, "forge executable not found: " + args.forge)
    forge = Path(forge_location).resolve()
    solc = args.use.expanduser().resolve()
    toolchain = {"forge": executable_identity(root, forge), "solc": executable_identity(root, solc)}
    revision = command(root, "git", "rev-parse", args.source_revision or "HEAD").decode().strip()
    tree = command(root, "git", "rev-parse", revision + "^{tree}").decode().strip()
    tracked = command(root, "git", "ls-tree", "-rz", revision).split(b"\0")
    files = {}
    dependencies = {}
    for entry in tracked:
        if not entry:
            continue
        metadata, name = entry.split(b"\t", 1)
        _mode, kind, identity = metadata.decode().split()
        path = name.decode()
        if kind == "commit":
            require(command(root / path, "git", "rev-parse", "HEAD").decode().strip() == identity,
                    "dependency revision differs: " + path)
            require(not command(root / path, "git", "diff", "HEAD", "--").strip(),
                    "dependency has tracked changes: " + path)
            dependencies[path] = identity
        elif kind == "blob" and (path.endswith(".sol") or path == "foundry.toml"
                                 or path.startswith("test/fixtures/")
                                 or path.startswith("docs/actions-scores-handoff/")):
            frozen = command(root, "git", "cat-file", "blob", identity)
            require((root / path).read_bytes() == frozen, "checkout differs from frozen source: " + path)
            files[path] = digest(frozen)

    runner_hash = file_digest(Path(__file__).resolve())

    def verify_frozen():
        for name, identity in toolchain.items():
            require(executable_identity(root, Path(identity["path"])) == identity,
                    "executable differs from recorded toolchain: " + name)
        require(file_digest(Path(__file__).resolve()) == runner_hash, "batch runner changed during recording")
        for path, expected in files.items():
            require(file_digest(root / path) == expected, "checkout differs from frozen source: " + path)
        for path, identity in dependencies.items():
            require(command(root / path, "git", "rev-parse", "HEAD").decode().strip() == identity,
                    "dependency revision differs: " + path)
            require(not command(root / path, "git", "diff", "HEAD", "--").strip(),
                    "dependency has tracked changes: " + path)

    selected = sorted(path for path in files if path.startswith("test/")
                      and path.endswith(".sol") and not path.startswith("test/fork/"))
    excluded = sorted(path for path in files if path.startswith("test/fork/") and path.endswith(".sol"))
    require(selected, "no tracked nonfork Solidity test sources")
    # Check the new release first while retaining the entire historical regression suite.
    selected.sort(key=lambda path: (not path.startswith("test/market/"), path))
    batches = [selected[start:start + args.batch_size] for start in range(0, len(selected), args.batch_size)]
    scope = {
        "kind": "complete tracked nonfork test coverage across sequential exact-path batches",
        "sourceRevision": revision,
        "sourceTree": tree,
        "toolchain": toolchain,
        "runnerSha256": runner_hash,
        "dependencyPins": dependencies,
        "sourceSha256": files,
        "selectedSources": selected,
        "excludedForkSources": excluded,
        "batches": batches,
        "settings": "Unchanged foundry.toml and in-source per-test configuration; no assertion or run-count overrides.",
    }
    scope_file = records / "scope.json"
    if args.resume and scope_file.exists():
        require(json.loads(scope_file.read_text()) == scope, "resume scope differs from recorded scope")
    else:
        require(not scope_file.exists(), "record directory already has a scope; use a new directory or --resume")
        write_json(scope_file, scope)
    scope_hash = digest(scope_file.read_bytes())
    artifact_root = args.artifact_dir.resolve() if args.artifact_dir else records
    out = artifact_root / "out"
    cache = artifact_root / "cache"
    environment = os.environ.copy()
    environment["CANDIDATE_RUN"] = "1"
    # Ambient Foundry settings could silently change coverage or the compiler. Use only
    # repository settings, explicit arguments, and the documented candidate-run marker.
    require(not any(key.startswith(("FOUNDRY_", "DAPP_")) for key in environment),
            "unset ambient FOUNDRY_* and DAPP_* overrides before recording release tests")
    aggregate = {}
    expected_aggregate = set()
    actual_inventory_aggregate = set()
    suite_sources = set()
    batch_records = []
    inventory_records = []
    for index, paths in enumerate(batches, start=1):
        verify_frozen()
        label = f"batch-{index:02d}"
        pattern = paths[0] if len(paths) == 1 else "{" + ",".join(paths) + "}"
        invocation = [str(forge), "test", "--match-path", pattern, "--no-match-path", "test/fork/*",
                      "--skip", "script", "--no-dynamic-test-linking", "--build-info", "--json",
                      "--use", str(solc), "--out", str(out), "--cache-path", str(cache)]
        if args.offline:
            invocation.append("--offline")
        print(f"{label}/{len(batches)}: {len(paths)} exact source paths", flush=True)
        inventory_record, listing, inventory_file = recorded_command(
            root, environment, records, label + "-list", invocation + ["--list"], revision,
            scope_hash, paths, args.resume)
        require(inventory_record["exitCode"] == 0, f"{label} test inventory failed; results preserved in {records}")
        expected, listed_sources = listed_tests(listing, paths)
        require(not (expected & expected_aggregate), "test inventory repeats cases across batches: " + label)
        expected_aggregate.update(expected)
        inventory_record.update({"listedTestCount": len(expected), "testIdentities": sorted(expected),
                                 "sourcesWithoutTestCases": sorted(set(paths) - listed_sources)})
        write_json(inventory_file, inventory_record)
        inventory_records.append(inventory_record)
        verify_frozen()
        record, results, record_file = recorded_command(
            root, environment, records, label, invocation, revision, scope_hash, paths, args.resume)
        verify_frozen()
        statuses = {"Success": 0, "Failure": 0, "Skipped": 0}
        actual = set()
        for suite, result in results.items():
            source = suite.split(":", 1)[0]
            require(source in paths, "test suite escaped its selected batch: " + suite)
            require(isinstance(result, dict) and isinstance(result.get("test_results"), dict),
                    "unexpected test suite result: " + suite)
            tests = result["test_results"]
            if tests:
                suite_sources.add(source)
            for name, test in tests.items():
                require(isinstance(name, str) and isinstance(test, dict), "unexpected test result: " + suite)
                identity = suite + "::" + name
                require(identity not in aggregate, "duplicate test result: " + identity)
                require(re.fullmatch(r"[A-Za-z_$][A-Za-z0-9_$]*\(.*\)", name),
                        "unexpected executed test signature: " + identity)
                inventory_identity = suite + "::" + name.split("(", 1)[0]
                require(inventory_identity not in actual, "overloaded test name requires explicit inventory support: "
                        + inventory_identity)
                actual.add(inventory_identity)
                require(inventory_identity not in actual_inventory_aggregate,
                        "duplicate inventory identity across batches: " + inventory_identity)
                actual_inventory_aggregate.add(inventory_identity)
                status = test["status"]
                require(status in statuses, "unknown test status: " + str(status))
                statuses[status] += 1
                aggregate[identity] = {"status": status, "batch": label, "kind": test.get("kind"),
                                       "reason": test.get("reason")}
        record["testCounts"] = statuses
        record["inventoryCommandSha256"] = digest(inventory_file.read_bytes())
        record["inventoryComparison"] = {"matched": actual == expected,
                                          "identityFormat": "source:contract::functionName; overloaded names rejected",
                                          "missing": sorted(expected - actual),
                                          "unexpected": sorted(actual - expected)}
        write_json(record_file, record)
        batch_records.append(record)
        print(f"{label}: {statuses['Success']} passed, {statuses['Failure']} failed, {statuses['Skipped']} skipped", flush=True)
        require(record["exitCode"] == 0 and not statuses["Failure"] and not statuses["Skipped"],
                f"{label} failed; results preserved in {records}")
        require(actual == expected, f"{label} listed and executed tests differ; results preserved in {records}")
    missing = sorted(path for path in selected if path.endswith(".t.sol") and path not in suite_sources)
    require(not missing, "test files produced no test cases: " + ", ".join(missing))
    require(aggregate, "no executed test cases")
    require(actual_inventory_aggregate == expected_aggregate and len(aggregate) == len(expected_aggregate),
            "complete listed and executed test inventories differ")
    verify_frozen()
    require(digest(scope_file.read_bytes()) == scope_hash, "recorded scope changed during execution")
    summary = {
        "kind": scope["kind"],
        "sourceRevision": revision,
        "sourceTree": tree,
        "scopeSha256": scope_hash,
        "batchCount": len(batches),
        "selectedSourceCount": len(selected),
        "testSourceCount": len(suite_sources),
        "sourcesWithoutTestCases": sorted(set(selected) - suite_sources),
        "excludedForkSources": excluded,
        "passed": len(aggregate),
        "failed": 0,
        "skipped": 0,
        "listed": len(expected_aggregate),
        "inventoryMatchesResults": True,
        "canonicalMarketPassed": sum(identity.startswith("test/market/") for identity in aggregate),
        "tests": aggregate,
        "commands": batch_records,
        "inventoryCommands": inventory_records,
        "completedUtc": now(),
    }
    write_json(summary_file, summary)
    print(f"Complete: {len(aggregate)} passed across {len(batches)} batches; no failures or skipped cases", flush=True)


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, KeyError, subprocess.CalledProcessError) as error:
        print("test batch validation failed: " + str(error), file=sys.stderr)
        sys.exit(1)
