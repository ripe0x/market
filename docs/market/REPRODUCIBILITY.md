# Reproducing the Market release evidence

[`script/market/release_evidence.py`](../../script/market/release_evidence.py) generates and verifies the compiler input, artifact fingerprints and local deployment comparison for Market `1.0.0`. It uses Python's standard library and the selected local `solc`, `forge` and `cast` binaries. It reads files and Git objects, queries binary versions and uses `cast keccak` locally. It has no RPC, signing or broadcast path.

The current ERC1155 evidence location is `docs/market/verification/erc1155/`. [STATUS.md](STATUS.md) records the exact frozen implementation and completed checks. Evidence generation and successful verification must finish before the release graph is described as verified. The earlier `native-fee-rights` and `rights-offers` directories, and the original files directly under `verification`, remain tied to their historical sources and evidence schemas. Use the matching source and evidence script when reproducing one of those records.

The source checkpoint is published before the final build. Evidence and documentation may be published in a subsequent commit without changing the compiled inputs. The archived source revision, rather than the final documentation HEAD, identifies those inputs.

## Verification scopes

The frozen Solidity source for this verification is `767e573896cd13cc3c125768126e58ff5791c345`. Final validation uses Foundry 1.10.1 and exact native Solidity `0.8.30+commit.73712a01`, with Prague, via IR, optimizer enabled at 200 runs, the fixed remappings and unchanged `foundry.toml`. The work is split into four recorded scopes so large test and script creation bytecode need not be generated in the same compiler invocation:

| Scope | What it establishes |
| --- | --- |
| Complete 239-source semantic validation | The independent native compiler pass completed with AST output and no compiler errors. This covers the full source inventory, including tests and scripts. It does not generate or validate their bytecode. |
| Strict 92-source release graph | A separate native compilation selects the 26 source-qualified release artifacts in `COMPONENTS`, with AST output for every input source. This includes the core, kernels, deployment helpers, compatible modules, renderers and supplied examples. Its result is complete only when the artifact and deployment evidence gates pass and are recorded in STATUS. |
| Complete nonfork test coverage | Sequential exact-path batches compile and execute every tracked nonfork test source, preserving the repository's compiler, fuzz and invariant settings. Listed cases must match executed cases, with no failures or skips. |
| Canonical local scripts | `Deploy`, `LocalLifecycle` and `Measure` are compiled and executed separately against the same frozen source and toolchain. Their results are recorded independently of the release artifact compilation. |

The release graph uses `--compilation-scope release-graph`. It includes every tracked Solidity source under `contracts/` and `examples/market/`, both supported artwork renderers and their complete dependency closure. Bytecode selection is limited to the 26 release artifacts. The source bodies and code generation settings remain unchanged; the source and output selections explicitly describe this smaller compilation scope. This is not a complete-project bytecode build, and it contains no script artifact fingerprints.

The evidence tool accepts the actual native standard JSON input and output through `--native-input` and `--native-output`. Every input source must agree with the checkout and frozen commit, including dependency content at the committed submodule pins. `foundry.toml` must also match. Every input source must have an AST in the compiler output. All 26 artifacts retain metadata, source, settings, ABI, size, opcode, address and bound-runtime checks where applicable.

The tool also retains a `complete-project` mode for complete Forge build information. That mode requires every tracked Solidity file under the configured `contracts`, `test` and `script` roots, plus the three script artifacts. Foundry source preprocessing is recorded through `sourceEdits` and generated `foundry-pp` inputs; a changed compiler source is allowed only under `test/` with a corresponding edit record. It is never accepted for production or script sources. The current native release graph has no such test preprocessing. Historical complete-project evidence must not be relabeled as the new release graph, or vice versa.

## Files and hash definitions

The generated files in `docs/market/verification/erc1155/` are:

| File | Contents |
| --- | --- |
| `compiler-input.json.gz` | Complete standard JSON input for the recorded compilation scope, including every source body and compiler setting |
| `invocation-input.json.gz` | Exact input object supplied by the native compiler invocation or Forge build record |
| `release-build.json` | Schema 2 scope and producer, frozen source identity, dependency pins, source inventory and edits, output selection, portable input fingerprint, exact invocation identifiers, artifact fingerprints and size/opcode checks |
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

The schema 2 invocation archive uses the generic name `invocation-input.json.gz`, hashed by `exactRun.invocationInputSha256`. For a native compilation it contains the actual standard JSON input, so its contents agree with `compiler-input.json.gz`. For a Forge build, the full `input` object can additionally include `version`, `allowPaths`, `basePath` and `includePaths`. Those fields describe the local invocation and are not valid top-level fields for direct Solidity standard JSON replay; the invocation archive retains them while the compiler archive contains only `language`, `sources` and `settings`. Verification checks that those three fields agree between both archives. Older bundles retain their original `forge-input.json.gz` filenames and schema-specific hash fields.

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

The `settings` value is the actual object, not the descriptive string shown above. The source map contains every input in the recorded scope. For the current release graph that is the 92-source inventory; a complete-project build also includes its test, script and any generated inputs. Paths must be canonical relative POSIX paths. The collector adds no host paths, timestamps or local build identifiers to this envelope. The compiler identity includes its release and commit, excluding the platform suffix of the executable's version string. Changing the source scope or output selection changes this fingerprint even if selected artifacts happen to match.

`exactRun` separately records the build ID, canonical standard JSON and invocation input hashes, compiler binary version and SHA-256, and Forge version output. Native build IDs derive from the canonical native input hash. Forge build IDs and invocation path fields describe their own build context. `compilationScope`, `compilationProducer` and `codeGenerationScope` record what produced the artifacts and which outputs were requested. The inventory states the exact compiler source count, `sourceEdits` and any generated helper inputs. In release-graph mode `localScriptArtifacts` is empty because the scripts are validated separately. Matching deployed bytecode alone does not establish identical compiler inputs or a matching build ID.

## Generate a bundle

Use the pinned toolchain from [STATUS.md](STATUS.md) and initialize the pinned submodules. Finish source changes and commit them before generating final evidence. Select absolute paths to the three local binaries and to the actual release graph input and output. These paths are examples to replace with the recorded candidate paths:

```bash
MARKET_SOLC=/absolute/path/to/solc-0.8.30
MARKET_FORGE=/absolute/path/to/foundry-1.10.1/forge
MARKET_CAST=/absolute/path/to/cast
MARKET_SOURCE_REVISION=767e573896cd13cc3c125768126e58ff5791c345
MARKET_NATIVE_INPUT=/absolute/path/to/market-release-input.json
MARKET_NATIVE_OUTPUT=/absolute/path/to/market-release-output.json

python3 script/market/kernel_hashes.py --check --forge "$MARKET_FORGE" --cast "$MARKET_CAST" --use "$MARKET_SOLC" --offline

"$MARKET_SOLC" --standard-json \
  < "$MARKET_NATIVE_INPUT" > "$MARKET_NATIVE_OUTPUT"
```

Use the exact 92-source input prepared for the frozen release graph, with literal source content, the unchanged compiler settings, AST output for every input and the 26 source-qualified artifact selections. Once published, `compiler-input.json.gz` provides this complete input for reproduction. The 239-source AST-only result cannot substitute for artifact output, and an unrelated incremental Forge fragment cannot substitute for the strict graph input. Solidity standard JSON diagnostics must contain no errors; process exit status alone is insufficient.

Complete the local simulation in [DEPLOYMENT.md](DEPLOYMENT.md), record its manifest in `docs/market/verification/erc1155/local-deployment.json`, then supply the actual native input and output:

```bash
python3 script/market/release_evidence.py generate \
  --native-input "$MARKET_NATIVE_INPUT" --native-output "$MARKET_NATIVE_OUTPUT" \
  --compilation-scope release-graph \
  --source-revision "$MARKET_SOURCE_REVISION" \
  --manifest docs/market/verification/erc1155/local-deployment.json \
  --evidence-dir docs/market/verification/erc1155 \
  --solc "$MARKET_SOLC" --forge "$MARKET_FORGE" --cast "$MARKET_CAST"
```

The current commands explicitly select `docs/market/verification/erc1155` with `--evidence-dir`, preserving the older `native-fee-rights`, `rights-offers` and original bundles. The script still defaults to that parent directory when no override is supplied; do not omit the override for this candidate. Generation fails before writing the bundle if any source, artifact, size, opcode, address or runtime comparison fails.

The artifact selectors are source qualified in `COMPONENTS` in the script. They include the complete default graph, optional compatible modules and renderers, and the supplied resource and wallet examples. The Income and Rate accounts are ordinary clones, so their runtimes are reconstructed separately rather than counted as compiler artifacts. The inventory distinguishes compiled examples from components actually deployed by the default script. Tests and local scripts have their own execution records and are not inferred from these 26 artifact fingerprints.

## Record complete nonfork tests

[`script/market/test_batches.py`](../../script/market/test_batches.py) enumerates the frozen tree's complete tracked nonfork Solidity test inventory and runs bounded exact-path batches sequentially. Use the same exact compiler binary and Foundry 1.10.1. Unset ambient `FOUNDRY_*` and `DAPP_*` overrides before running; the runner rejects them and supplies the documented `CANDIDATE_RUN=1` marker itself.

```bash
python3 script/market/test_batches.py \
  --source-revision "$MARKET_SOURCE_REVISION" \
  --forge "$MARKET_FORGE" --use "$MARKET_SOLC" --offline \
  --record-dir /absolute/path/to/market-test-records \
  --artifact-dir /absolute/path/to/market-test-artifacts
```

`--artifact-dir` is optional; by default output and cache directories live under `--record-dir`. The default batch size is four source paths. The runner disables dynamic test linking, skips script compilation and explicitly excludes `test/fork/`; it preserves the repository's assertions, compiler settings and in-source test configurations. It records toolchain identities, source hashes, dependency pins, exact commands, listed test identities, execution results and hashes of stdout/stderr. Every selected test file must produce test cases, and every listed case must execute successfully without skips. Helper sources without test cases are recorded explicitly.

The aggregate `summary.json` is written only after every batch and inventory comparison succeeds. Interrupted or partial runs do not establish complete coverage. To resume, use the same arguments plus `--resume`; passed batches are reused only when their scope, commands and output hashes match. Keep the test records with the release evidence. Compile and execute all three canonical scripts separately using [DEPLOYMENT.md](DEPLOYMENT.md); script completion is an additional check, not part of the batch runner's test claim.

## Verify a fresh build

Use a fresh checkout of the frozen audit snapshot, which contains the evidence files, and initialize its dependencies. The audit snapshot may include documentation and evidence commits after the implementation source commit. Read the source identity from the evidence instead of assuming it equals the checkout's HEAD:

```bash
MARKET_SOURCE_REVISION=$(python3 -c 'import json; print(json.load(open("docs/market/verification/erc1155/release-build.json"))["sourceRevision"])')
```

Reproduce the native release graph compilation with the pinned toolchain and exact recorded input, then run the following command. The verifier checks the compiled checkout inputs against that frozen source commit even when the evidence is published in a later documentation commit.

```bash
python3 script/market/release_evidence.py verify \
  --native-input "$MARKET_NATIVE_INPUT" --native-output "$MARKET_NATIVE_OUTPUT" \
  --compilation-scope release-graph \
  --source-revision "$MARKET_SOURCE_REVISION" \
  --manifest docs/market/verification/erc1155/local-deployment.json \
  --evidence-dir docs/market/verification/erc1155 \
  --solc "$MARKET_SOLC" --forge "$MARKET_FORGE" --cast "$MARKET_CAST"
```

Verification recomputes evidence from the supplied build output and current pinned source. It checks both archived inputs against their recorded exact hashes, verifies their agreement, independently reconstructs the portable fingerprint, and compares the complete newly computed release and runtime evidence with the recorded files. Only `exactRun` is excluded from the default cross-platform comparison. Adding `--exact-run` requires that section to match as well. A mismatch exits with status 1; the verifier does not rewrite evidence to make the comparison pass.

## Replay the archived compiler input

The native archive can be compiled directly. Completion of this separate replay is recorded in STATUS only when actually executed:

```bash
gzip -dc docs/market/verification/erc1155/compiler-input.json.gz \
  | "$MARKET_SOLC" --standard-json > /tmp/market-solc-replay.json

python3 script/market/release_evidence.py verify \
  --compiler-output /tmp/market-solc-replay.json \
  --source-revision "$MARKET_SOURCE_REVISION" \
  --manifest docs/market/verification/erc1155/local-deployment.json \
  --evidence-dir docs/market/verification/erc1155 \
  --solc "$MARKET_SOLC" --forge "$MARKET_FORGE" --cast "$MARKET_CAST"
```

`--compiler-output` automatically uses the recorded `compilationScope` and `compilationProducer`; it does not reinterpret a release graph as a complete-project compilation. This path verifies the fresh Solidity output against the archived compiler input, all selected artifact and deployment fingerprints, and original checkout files in the frozen Git tree. The current native input has no Foundry source transformation to reproduce. A historical preprocessed complete-project bundle additionally requires its matching original Forge process to independently reproduce that transformation.

## Address and runtime reconstruction

The script reconstructs the deployment graph from complete creation bytecode, ABI encoded constructor arguments, the standard CREATE2 factory and the canonical release salt. StructuralMetadata and three stateless kernel deployers are separate CREATE2 components. Market binds their exact source derived code hashes and takes `(renderer, structuralMetadata, actionDeployer, offerDeployer, seriesDeployer)`. Its payout relay is created at Market nonce 1.

The ActionAccount, OfferAccount and SeriesAccount implementations are CREATE2 deployments from their corresponding fixed deployers. Their salt is `keccak256(abi.encode(Market, payoutRelay))`, and complete constructor arguments bind that Market and relay. The graph does not depend on unrelated callers using the public deployers earlier. ProfiledAction creates its fixed SharedActionExecutor at nonce 1.

The fee policy constructor binds its initial rate and fixed initial Income and Rate owners. Trading module constructors bind that policy, and their runtime reconstruction binds its permanent Income account recipient. Fresh initialization records Market's actual creation nonce before issuing the two permission accounts. With no intervening creation, those use nonces 2 and 3. Each clone runtime is reconstructed from its fixed implementation and immutable issuer, module, code hash, lifecycle policies and role config.

If a deployment run reuses an already initialized policy, its manifest sets `feeRightsInitializedThisRun` to false and does not claim to have observed the original creation nonce. That comparison verifies both permission runtimes at the recorded addresses but cannot independently derive those two addresses from an unrecorded nonce. Identical CREATE2 inputs alone do not guarantee identical permission account addresses across chains; matching Market creation history and actual binding readbacks are also needed.

For each runtime template, Solidity's `immutableReferences` identify the byte ranges to bind. The verifier resolves each variable ID through the compiler AST and checks its source path, declaring contract and variable name before choosing a value. Unknown identities, overlapping ranges or unexpected lengths fail. The resulting bound Ethereum code hashes must match the manifest. Each address with an independently recorded derivation must also match.

All selected compiled runtime templates must satisfy the EIP-170 size limit, and complete initcode sizes including their constructor arguments must satisfy EIP-3860. All three account implementations are checked for `DELEGATECALL` and `SELFDESTRUCT` after removing compiler CBOR metadata and skipping PUSH instruction data. `kernelOpcodeCheck` records the right implementation; `offerKernelOpcodeCheck` records the offer implementation; `seriesKernelOpcodeCheck` records the quantity implementation. These checks cover those compiled implementations, not arbitrary external modules or targets.

## Transaction gas boundary

Artifact byte sizes alone do not establish that a deployment transaction can fit the chain's gas rules. The release record separately executes the default graph on a local Osaka node with the EIP7825 transaction limit explicitly enabled, recording each declared gas limit, estimate and receipt usage. This is local transaction evidence, not a public chain deployment. A public script must also keep its estimation multiplier or explicit gas limit within the protocol cap. See [DEPLOYMENT.md](DEPLOYMENT.md).
