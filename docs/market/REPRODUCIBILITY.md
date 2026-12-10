# Reproducing the Market release evidence

[`script/market/release_evidence.py`](../../script/market/release_evidence.py) generates and verifies the compiler input, artifact fingerprints and local deployment comparison for Market `1.0.0`. It uses Python's standard library and the selected local `solc`, `forge` and `cast` binaries. It reads files and Git objects, queries binary versions and uses `cast keccak` locally. It has no RPC, signing or broadcast path.

The current ERC1155 bundle is under `docs/market/verification/erc1155/`. [STATUS.md](STATUS.md) records the exact published implementation, complete build and executed checks. The earlier `native-fee-rights` and `rights-offers` directories, and the original files directly under `verification`, remain tied to their historical sources. Use the matching source and evidence script when reproducing one of those records.

The source checkpoint is published before the final build. Evidence and documentation may be published in a subsequent commit without changing the compiled inputs. The archived source revision, rather than the final documentation HEAD, identifies those inputs.

The script accepts an explicit frozen source commit and a complete Forge build information file. Production source content must agree with both the checkout and that commit, including dependency content at the committed submodule pins. `foundry.toml` must also match. The build must include every tracked Solidity file under the configured `contracts`, `test` and `script` roots.

Foundry can preprocess large test contracts and generate deployment helpers. Every compiler source is inventoried. A changed checkout source is allowed only under `test/`, with a corresponding recorded `sourceEdits` entry. Generated `foundry-pp` inputs are recorded separately. Their complete contents are preserved in the compiler input archive. Such test preprocessing is never accepted for production or script sources.

## Files and hash definitions

The generated files in `docs/market/verification/erc1155/` are:

| File | Contents |
| --- | --- |
| `compiler-input.json.gz` | Complete compiler standard JSON input, including every source body and every compiler setting |
| `forge-input.json.gz` | Exact Forge input object, including its compiler version and local path context |
| `release-build.json` | Frozen source identity, dependency pins, source inventory and edits, portable input fingerprint, exact invocation identifiers, artifact fingerprints and size/opcode checks |
| `runtime-comparison.json` | Independently derived component addresses and immutable bound runtime hashes, including both permission clones, compared with the fresh local deployment manifest |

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

`exactRun` separately records the local Forge build ID, the canonical standard JSON and complete Forge input hashes, compiler binary version and SHA-256, and Forge version output. Those identify the particular build invocation and local executable. The recorded build inventory states the exact compiler source count, `sourceEdits` and generated helper inputs. The canonical release build disables dynamic test linking. Forge's path fields make its full input hash dependent on the checkout location. Matching deployed bytecode does not by itself establish that an independently generated build ID or full Forge input hash matches.

## Generate a bundle

Use the pinned toolchain from [STATUS.md](STATUS.md) and initialize the pinned submodules. Finish source changes and commit them before generating the final evidence. Select absolute paths to the three local binaries. The following variable names are examples; replace each binary path and `BUILD_ID` with the actual values for the candidate.

```bash
MARKET_SOLC=/absolute/path/to/solc-0.8.30
MARKET_FORGE=/absolute/path/to/forge
MARKET_CAST=/absolute/path/to/cast
MARKET_SOURCE_REVISION=FROZEN_IMPLEMENTATION_COMMIT_FROM_STATUS

python3 script/market/kernel_hashes.py --check --forge "$MARKET_FORGE" --cast "$MARKET_CAST" --use "$MARKET_SOLC" --offline

"$MARKET_FORGE" build --force --build-info --sizes --no-dynamic-test-linking \
  --use "$MARKET_SOLC" --offline
```

Complete the local simulation in [DEPLOYMENT.md](DEPLOYMENT.md), record its manifest in `docs/market/verification/erc1155/local-deployment.json`, and pass the exact full build information file. Incremental build fragments fail the source coverage check.

```bash
python script/market/release_evidence.py generate \
  --build-info "out/build-info/BUILD_ID.json" \
  --source-revision "$MARKET_SOURCE_REVISION" \
  --manifest docs/market/verification/erc1155/local-deployment.json \
  --evidence-dir docs/market/verification/erc1155 \
  --solc "$MARKET_SOLC" --forge "$MARKET_FORGE" --cast "$MARKET_CAST"
```

The current commands explicitly select `docs/market/verification/erc1155` with `--evidence-dir`, preserving the older `native-fee-rights`, `rights-offers` and original bundles. The script still defaults to that parent directory when no override is supplied; do not omit the override for this candidate. Generation fails before writing the bundle if any source, artifact, size, opcode, address or runtime comparison fails.

The artifact selectors are source qualified in `COMPONENTS` in the script. They include the complete default graph, optional compatible modules and renderers, and the supplied resource and wallet examples. The Income and Rate accounts are ordinary clones, so their runtimes are reconstructed separately rather than counted as compiler artifacts. The inventory distinguishes compiled examples from components actually deployed by the default script.

## Verify a fresh build

Use a fresh checkout of the frozen audit snapshot, which contains the evidence files, and initialize its dependencies. The audit snapshot may include documentation and evidence commits after the implementation source commit. Read the source identity from the evidence instead of assuming it equals the checkout's HEAD:

```bash
MARKET_SOURCE_REVISION=$(python -c 'import json; print(json.load(open("docs/market/verification/erc1155/release-build.json"))["sourceRevision"])')
```

Reproduce the full build with the pinned toolchain, then run the following command. The verifier checks the compiled checkout inputs against that frozen source commit even when the evidence is published in a later documentation commit.

```bash
python script/market/release_evidence.py verify \
  --build-info "out/build-info/BUILD_ID.json" \
  --source-revision "$MARKET_SOURCE_REVISION" \
  --manifest docs/market/verification/erc1155/local-deployment.json \
  --evidence-dir docs/market/verification/erc1155 \
  --solc "$MARKET_SOLC" --forge "$MARKET_FORGE" --cast "$MARKET_CAST"
```

Verification recomputes evidence from the supplied build output and current pinned source. It checks both archived inputs against their recorded exact hashes, verifies their agreement, independently reconstructs the portable fingerprint, and compares the complete newly computed release and runtime evidence with the recorded files. Only `exactRun` is excluded from the default cross-platform comparison. Adding `--exact-run` requires that section to match as well. A mismatch exits with status 1; the verifier does not rewrite evidence to make the comparison pass.

## Replay the archived compiler input

The archive can also be compiled directly, without repeating Foundry's preprocessing. This is a reproduction procedure; the current record does not claim that this separate replay was executed:

```bash
gzip -dc docs/market/verification/erc1155/compiler-input.json.gz \
  | "$MARKET_SOLC" --standard-json > /tmp/market-solc-replay.json

python script/market/release_evidence.py verify \
  --compiler-output /tmp/market-solc-replay.json \
  --source-revision "$MARKET_SOURCE_REVISION" \
  --manifest docs/market/verification/erc1155/local-deployment.json \
  --evidence-dir docs/market/verification/erc1155 \
  --solc "$MARKET_SOLC" --forge "$MARKET_FORGE" --cast "$MARKET_CAST"
```

This verifies a fresh Solidity compilation against the recorded artifact and deployment fingerprints. It reuses the archived preprocessed inputs and edit inventory, so it does not independently reproduce Foundry's source transformation. Use the fresh Forge build path to verify that additional step. Both paths verify original checkout files against the frozen Git tree and preserve the distinction between repository content and actual compiler content.

## Address and runtime reconstruction

The script reconstructs the deployment graph from complete creation bytecode, ABI encoded constructor arguments, the standard CREATE2 factory and the canonical release salt. StructuralMetadata and three stateless kernel deployers are separate CREATE2 components. Market binds their exact source derived code hashes and takes `(renderer, structuralMetadata, actionDeployer, offerDeployer, seriesDeployer)`. Its payout relay is created at Market nonce 1.

The ActionAccount, OfferAccount and SeriesAccount implementations are CREATE2 deployments from their corresponding fixed deployers. Their salt is `keccak256(abi.encode(Market, payoutRelay))`, and complete constructor arguments bind that Market and relay. The graph does not depend on unrelated callers using the public deployers earlier. ProfiledAction creates its fixed SharedActionExecutor at nonce 1.

The fee policy constructor binds its initial rate and fixed initial Income and Rate owners. Trading module constructors bind that policy, and their runtime reconstruction binds its permanent Income account recipient. Fresh initialization records Market's actual creation nonce before issuing the two permission accounts. With no intervening creation, those use nonces 2 and 3. Each clone runtime is reconstructed from its fixed implementation and immutable issuer, module, code hash, lifecycle policies and role config.

If a deployment run reuses an already initialized policy, its manifest sets `feeRightsInitializedThisRun` to false and does not claim to have observed the original creation nonce. That comparison verifies both permission runtimes at the recorded addresses but cannot independently derive those two addresses from an unrecorded nonce. Identical CREATE2 inputs alone do not guarantee identical permission account addresses across chains; matching Market creation history and actual binding readbacks are also needed.

For each runtime template, Solidity's `immutableReferences` identify the byte ranges to bind. The verifier resolves each variable ID through the compiler AST and checks its source path, declaring contract and variable name before choosing a value. Unknown identities, overlapping ranges or unexpected lengths fail. The resulting bound Ethereum code hashes must match the manifest. Each address with an independently recorded derivation must also match.

All selected compiled runtime templates must satisfy the EIP-170 size limit, and complete initcode sizes including their constructor arguments must satisfy EIP-3860. All three account implementations are checked for `DELEGATECALL` and `SELFDESTRUCT` after removing compiler CBOR metadata and skipping PUSH instruction data. `kernelOpcodeCheck` records the right implementation; `offerKernelOpcodeCheck` records the offer implementation; `seriesKernelOpcodeCheck` records the quantity implementation. These checks cover those compiled implementations, not arbitrary external modules or targets.

## Transaction gas boundary

Artifact byte sizes alone do not establish that a deployment transaction can fit the chain's gas rules. The release record separately executes the default graph on a local Osaka node with the EIP7825 transaction limit explicitly enabled, recording each declared gas limit, estimate and receipt usage. This is local transaction evidence, not a public chain deployment. A public script must also keep its estimation multiplier or explicit gas limit within the protocol cap. See [DEPLOYMENT.md](DEPLOYMENT.md).
