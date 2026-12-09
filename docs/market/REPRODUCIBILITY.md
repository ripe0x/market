# Reproducing the Market release evidence

[`script/market/release_evidence.py`](../../script/market/release_evidence.py) generates and verifies the compiler input, artifact fingerprints and local deployment comparison for Market `1.0.0`. It uses Python's standard library and the selected local `solc`, `forge` and `cast` binaries. It reads files and Git objects, queries binary versions and uses `cast keccak` locally. It has no RPC, signing or broadcast path.

The script accepts an explicit frozen source commit and a complete Forge build information file. Production source content must agree with both the checkout and that commit, including dependency content at the committed submodule pins. `foundry.toml` must also match. The build must include every tracked Solidity file under the configured `contracts`, `test` and `script` roots.

Foundry can preprocess large test contracts and generate deployment helpers. Every compiler source is inventoried. A changed checkout source is allowed only under `test/`, with a corresponding recorded `sourceEdits` entry. Generated `foundry-pp` inputs are recorded separately. Their complete contents are preserved in the compiler input archive. Such test preprocessing is never accepted for production or script sources.

## Files and hash definitions

The generated bundle contains:

| File | Contents |
| --- | --- |
| `compiler-input.json.gz` | Complete compiler standard JSON input, including every source body and every compiler setting |
| `forge-input.json.gz` | Exact Forge input object, including its compiler version and local path context |
| `release-build.json` | Frozen source identity, dependency pins, source inventory and edits, portable input fingerprint, exact invocation identifiers, artifact fingerprints and size/opcode checks |
| `runtime-comparison.json` | Eight independently derived addresses and eight runtime hashes after binding the compiled immutable references, compared with the local deployment manifest |

`local-deployment.json` is a separate input produced from the documented local simulation. The comparison includes a hash of its complete `manifest` object. It does not convert that local record into public deployment evidence.

### Canonical JSON encoding

All JSON hashes in this bundle use exactly this Python encoding:

```python
json.dumps(
    value,
    sort_keys=True,
    separators=(",", ":"),
    ensure_ascii=True,
    allow_nan=False,
).encode("utf-8")
```

There is no trailing newline in hashed JSON. Non-ASCII characters use JSON escape sequences. Arrays retain their original order. Object keys are sorted recursively. SHA-256 output is lowercase hexadecimal without a prefix.

The compiler archive contains those canonical bytes for the standard JSON object with `language`, `sources` and `settings`. It retains every source body and compiler setting; it does not retain the original JSON whitespace or key order. `exactRun.compilerInputSha256` hashes the decompressed canonical bytes, not the gzip container.

Forge's full `input` object additionally includes `version`, `allowPaths`, `basePath` and `includePaths`. These describe the local invocation and are not valid top-level fields for a direct Solidity standard JSON replay. The complete Forge object is preserved in `forge-input.json.gz`, whose decompressed canonical bytes are hashed by `exactRun.forgeInputSha256`. That archive intentionally retains the original build directory. Verification checks that both archives contain identical language, sources and settings.

The gzip writer uses an empty filename, compression level 9 and `mtime=0`. Container metadata therefore adds no source path or wall clock timestamp; verification relies on the decompressed content.

ABI fingerprints use `market-abi-entries-1`, recorded as `abiHashFormat`. First sort the top level ABI declarations by each complete entry's canonical JSON bytes, then hash the canonical JSON of that sorted list. This retains every field and duplicate declaration. Inputs, outputs, tuple components and every other nested array retain their original order. Foundry and native Solidity serialize the outer declaration list in different orders, so hashing that original order would give different fingerprints for the same interface.

```python
sha256(canonical(sorted(artifact["abi"], key=canonical)))
```

Creation and runtime template fingerprints hash decoded bytecode bytes, not hexadecimal text. Byte sizes also count decoded bytes. Runtime code hashes and address derivation use Ethereum Keccak-256 through `cast keccak`; Python's SHA3-256 is not a substitute.

### Portable compiler input fingerprint

`portableCompilerInputSha256` hashes this envelope using the canonical encoding above:

```json
{
  "format": "market-compiler-input-1",
  "compilerVersion": "0.8.30+commit.73712a01",
  "language": "Solidity",
  "settings": "the complete compiler settings object",
  "sources": {
    "relative/source/path.sol": "SHA-256 of the UTF-8 compiler source content"
  }
}
```

The `settings` value is the actual object, not the descriptive string shown above. The source map contains every compiler input, including the generated and preprocessed test inputs. Paths must be canonical relative POSIX paths. The collector adds no host paths, timestamps or local build identifiers to this envelope. The compiler identity includes its release and commit, excluding the platform suffix of the executable's version string.

`exactRun` separately records the local Forge build ID, the canonical standard JSON and complete Forge input hashes, compiler binary version and SHA-256, and Forge version output. Those identify the particular build invocation and local executable. Forge's path fields make its full input hash dependent on the checkout location. Matching deployed bytecode does not by itself establish that an independently generated build ID or full Forge input hash matches.

## Generate a bundle

Use the pinned toolchain from [STATUS.md](STATUS.md) and initialize the pinned submodules. Finish source changes and commit them before generating the final evidence. Select absolute paths to the three local binaries. The following variable names are examples; replace each binary path and `BUILD_ID` with the actual values for the candidate.

```bash
MARKET_SOLC=/absolute/path/to/solc-0.8.30
MARKET_FORGE=/absolute/path/to/forge
MARKET_CAST=/absolute/path/to/cast
MARKET_SOURCE_REVISION=$(git rev-parse HEAD)

"$MARKET_FORGE" build --force --build-info --sizes --use "$MARKET_SOLC"
```

Complete the local simulation in [DEPLOYMENT.md](DEPLOYMENT.md), record its manifest in `docs/market/verification/local-deployment.json`, and pass the exact full build information file. Incremental build fragments fail the source coverage check.

```bash
python script/market/release_evidence.py generate \
  --build-info "out/build-info/BUILD_ID.json" \
  --source-revision "$MARKET_SOURCE_REVISION" \
  --manifest docs/market/verification/local-deployment.json \
  --solc "$MARKET_SOLC" --forge "$MARKET_FORGE" --cast "$MARKET_CAST"
```

By default, the script writes the four generated files under `docs/market/verification`. `--evidence-dir` can select another directory. Generation fails before writing the bundle if any source, artifact, size, opcode, address or runtime comparison fails.

The ten artifact selectors are source qualified in `COMPONENTS` in the script. They cover the eight deployed contracts, the compatible `ScoreRenderer` and the `ReservedSwitchboard` example. The latter two are not part of the default deployment graph.

## Verify a fresh build

Use a fresh checkout of the frozen audit snapshot, which contains the evidence files, and initialize its dependencies. The audit snapshot may include documentation and evidence commits after the implementation source commit. Read the source identity from the evidence instead of assuming it equals the checkout's HEAD:

```bash
MARKET_SOURCE_REVISION=$(python -c 'import json; print(json.load(open("docs/market/verification/release-build.json"))["sourceRevision"])')
```

Reproduce the full build with the pinned toolchain, then run the following command. The verifier checks the compiled checkout inputs against that frozen source commit even when the evidence is published in a later documentation commit.

```bash
python script/market/release_evidence.py verify \
  --build-info "out/build-info/BUILD_ID.json" \
  --source-revision "$MARKET_SOURCE_REVISION" \
  --manifest docs/market/verification/local-deployment.json \
  --solc "$MARKET_SOLC" --forge "$MARKET_FORGE" --cast "$MARKET_CAST"
```

Verification recomputes evidence from the supplied build output and current pinned source. It checks both archived inputs against their recorded exact hashes, verifies their agreement, independently reconstructs the portable fingerprint, and compares the complete newly computed release and runtime evidence with the recorded files. Only `exactRun` is excluded from the default cross-platform comparison. Adding `--exact-run` requires that section to match as well. A mismatch exits with status 1; the verifier does not rewrite evidence to make the comparison pass.

## Replay the archived compiler input

The archive can also be compiled directly, without repeating Foundry's preprocessing:

```bash
gzip -dc docs/market/verification/compiler-input.json.gz \
  | "$MARKET_SOLC" --standard-json > /tmp/market-solc-replay.json

python script/market/release_evidence.py verify \
  --compiler-output /tmp/market-solc-replay.json \
  --source-revision "$MARKET_SOURCE_REVISION" \
  --manifest docs/market/verification/local-deployment.json \
  --solc "$MARKET_SOLC" --forge "$MARKET_FORGE" --cast "$MARKET_CAST"
```

This verifies a fresh Solidity compilation against the recorded artifact and deployment fingerprints. It reuses the archived preprocessed inputs and edit inventory, so it does not independently reproduce Foundry's source transformation. Use the fresh Forge build path to verify that additional step. Both paths verify original checkout files against the frozen Git tree and preserve the distinction between repository content and actual compiler content.

## Address and runtime reconstruction

The script reconstructs the deployment graph from the compiler's complete creation bytecode, ABI encoded constructor arguments, the standard CREATE2 factory and the canonical release salt. It derives the payout relay and account implementation from Market's constructor CREATE nonces 1 and 2.

For each runtime template, Solidity's `immutableReferences` identify the byte ranges to bind. The verifier resolves each variable ID through the compiler AST and checks its source path, declaring contract and variable name before choosing a value. Unknown identities, overlapping ranges or unexpected lengths fail. The resulting eight Ethereum code hashes and addresses must match the manifest.

All ten runtime templates must satisfy the EIP-170 size limit, and complete initcode sizes including their constructor arguments must satisfy EIP-3860. The account implementation is checked for `DELEGATECALL` and `SELFDESTRUCT` after removing compiler CBOR metadata and skipping PUSH instruction data. These checks cover the compiled implementation, not arbitrary external modules or targets.
