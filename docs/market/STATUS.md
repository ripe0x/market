# Market verification status

This is the first canonical Market release candidate, `1.0.0`. The canonical implementation is under `contracts/`. The release has not been publicly deployed.

The [closure record](AUDIT-CLOSURE.md) maps all sixteen main findings from the three supplied reviews, their duplicate observations and the earlier remediation. The correction pass strengthens reservation purchase backing and relay ownership admission, makes cleanup events accurate, fixes the switchboard example and aligns current documentation. A [separate agent closure review](verification/closure-review.md) found no remaining blocking correction in the inspected source and local evidence. It deliberately used the supplied reports; it was not a blind audit or deployment approval.

## Frozen source

Implementation and evidence tooling are frozen at [`58a03e808a9b6e256af3f72f6f89f3083e8f51d1`](https://github.com/ripe0x/market/tree/58a03e808a9b6e256af3f72f6f89f3083e8f51d1), tree `b8764717da16c512148ad2c7a73b45b131d181b7`. Later evidence and review handoff commits change documentation and verification files only. Every compiled production and script input agrees with the frozen source and pinned dependencies. The complete contract test run used these same Solidity inputs. The final two-file source correction changed only the Python ABI fingerprint recipe and its documentation.

## Toolchain and complete build

| Input | Verified value |
| --- | --- |
| Solidity | `0.8.30+commit.73712a01` |
| Compiler binary SHA256 | `f3e987dc6ecebd4bd350c48edcbc320b46cf9e3109bd3fc3d88f1acaf4c428f7` |
| Foundry | `1.10.1`, commit `7c15a1dd0ca75f2b4d6d7961ac55aacbe5cf6378` |
| EVM and optimizer | Prague, 200 runs, via IR |
| OpenZeppelin | `cab19933c33c2ad1d4c7a84864a3601dddfd16f3` |
| forge-std | `f3dae6e6ee381f25eb6a246f7da9b85c91a68219` |
| Local complete build ID | `6ef2c3350505e88d` |
| Standard JSON input SHA256 | `771c873267bcda9d479980af72d8c57a1f8597fe722f09e8d948f51e4ba06cdc` |
| Exact Forge input SHA256 | `b306c1b7833d461f00f814ba854497c517fce24fe7e1c0e6ec086566b4973bd4` |
| Portable compiler input SHA256 | `c4508c98e16f555ef064894b648d9d5ec835df20fcfce7afa2d6f7eb0157c65e` |
| ABI fingerprint format | `market-abi-entries-1` |

The complete build took 407.12 seconds and contains 184 source inputs from the checkout and its pinned dependencies, plus five Foundry generated helpers. Foundry preprocesses three test inputs: `test/market/Integration.t.sol`, `test/market/Modules.t.sol` and `test/market/RepriseMetadata.t.sol`. All production and script input bytes match their frozen files. Full contents, settings, source hashes and edit records are retained in the evidence bundle.

The build and native replay completed with compiler warnings. Local scripts also emitted Foundry source trace parser warnings while their assertions and execution completed successfully. Tests, measurements and the deployment simulation reused the complete build without another Solidity compilation.

## Local validation

### Independent review of the frozen candidate

The [December 9 independent AI review](reviews/2026-12-09/README.md) is complete. Two fresh reviewers recorded source models before reading tests or technical documentation; a third read the three supplied original reports and assessed their findings. They identified no additional contract defect or blocking regression within their stated scope. The reports and initial models remain frozen, with separate followups for documentation corrections.

The independent validation lane performed a new complete clean build and 24 selected ordinary correctness tests, all passing. Independent calculations matched the full 189 input source inventory, all ten artifact fingerprints, eight addresses and eight bound runtime hashes. The fresh standard JSON input matches the retained archive; the different Forge invocation paths are recorded separately. The original full suite below was not rerun or attributed to the new reviewers.

Current specification wording and exact bid rounding were corrected after the economics report was frozen and verified in separate addenda. The compiled source and test inputs remain unchanged. More semantic interface NatSpec and broader independent property coverage remain informational recommendations. The closure record preserves the historical missing aggregate input, the original launch scorecard evidence request and actual production recipient validation as distinct outstanding evidence limits. This is fresh context AI review, not a human audit firm's certification or deployment authorization.

### Complete implementation validation

| Check | Result |
| --- | --- |
| Complete nonfork suite | 598 passed, zero failures or skips, 70 suites |
| Canonical Market subset | 137 passed across eight suites |
| Canonical accounting and authority invariant | 128 runs, 8,192 calls, zero handler reverts |
| Fuzz configuration | 1,000 runs |
| Canonical metadata integration | Five tests passed; 24 real account renders measured |
| Local NFT lifecycle | Passed through the authenticated resource lookup, purchase, execution, payout and receipt transfer |
| Operation measurements | Passed with state and accounting assertions |
| Production runtime and initcode limits | All ten recorded components fit |
| Account implementation opcode scan | No DELEGATECALL or SELFDESTRUCT outside metadata and PUSH data |
| Strict complete-build evidence verification | Passed with `--exact-run` |
| Native Solidity standard JSON replay | Passed; ten artifacts, eight addresses and eight bound runtimes matched |
| Verifier rejection checks | Three mismatched records rejected with the expected diagnostics |
| Scoped Solidity formatting and patch whitespace | Passed |

Canonical suite counts are 41 core, 36 module, 17 integration, 20 ledger, five metadata, eleven reservation consent, six reservation sale and one invariant test. The remaining tests preserve historical and shared artwork coverage. Historical fork tests under `test/fork/` were excluded from the local run and are not canonical integration coverage. Remote CI results are available separately in the [PR checks](https://github.com/ripe0x/market/pull/29/checks).

The [machine-readable validation record](verification/validation.json) contains exact commands and results. Its [compressed log archive](verification/validation-logs.json.gz) retains the local output, including the initial ABI ordering diagnostic. [MEASUREMENTS.md](MEASUREMENTS.md) records current sizes, operation gas and metadata samples.

## Reproducibility and provenance

The checked-in [generator and verifier](../../script/market/release_evidence.py) and [recipe](REPRODUCIBILITY.md) define every retained hash. `compiler-input.json.gz` contains valid Solidity standard JSON with complete source bodies and settings. `forge-input.json.gz` additionally preserves Forge's exact version and local path context. Verification checks both archives, their agreement and the frozen source inventory.

A separate native Solidity compilation replayed the archived standard JSON in 411.65 seconds. It produced the same ten creation bytecodes and runtime templates. The first comparison correctly detected a representation difference: Foundry and native Solidity order top level ABI declarations differently. The explicit ABI recipe now sorts complete outer entries while preserving every field, duplicate and nested parameter/component order. Final strict and native replay verification both match all artifact, address and runtime evidence. No other output normalization was applied.

Three temporary evidence fixtures checked failure behavior: a noncanonical input archive, an altered creation bytecode digest, and an altered manifest runtime hash. Each was rejected with exit status 1. These fixture checks did not modify the retained bundle.

The original aggregate hash and build ID at `aee9aab` remain unresolved historical evidence because the original raw input was not retained. The current Forge input demonstrates that invocation paths affect the full Forge envelope, but that observation does not establish the precise cause of the old discrepancy. The new portable record does not rewrite the old result.

## Local deployment evidence

The deployment simulation ran from the clean frozen source checkout with no RPC, signing account or broadcast flag. It used local chain 31337 and explicitly marked test fee recipient `0x0000000000000000000000000000000000000fee`. All constructor, module, fee, metadata, interface and schema binding readbacks passed. Its total simulated gas was 21,879,710.

| Evidence | Result |
| --- | --- |
| [Local simulation and manifest](verification/local-deployment.json) | Version `1.0.0`; source pin and all binding readbacks recorded |
| [Build inventory and fingerprints](verification/release-build.json) | Complete inputs, settings, preprocessing, sizes and explicit ABI hash recipe |
| [Address and runtime comparison](verification/runtime-comparison.json) | Eight of eight addresses and eight of eight immutable bound runtime hashes matched |
| [Validation record and logs](verification/validation.json) | Successful final commands and explicit negative checks |

Address reconstruction uses complete initcode, the standard CREATE2 factory, `market.actions.1.0.0` salt, and Market's constructor CREATE nonces. Runtime reconstruction uses compiler AST identities and immutable reference offsets, followed by Ethereum Keccak256. Contracts are selected by full source and name. These checks reproduce local predictions; they are not public deployment or explorer verification.

## Remaining release boundaries

External collections, royalty policies, reservation targets, recipient usability and consumer outcome requirements retain the assumptions in [SECURITY.md](SECURITY.md). The marked test recipient does not verify the actual production fee recipient. Arbitrary external integrations and a second-platform Foundry preprocessing run were not tested.

The implementation, separate source reviews and passing checks provide evidence for this candidate. They do not certify universal correctness. The [review handoff](audit-prompts/README.md) supplies exact source and audit pins for an external closure review. Public deployment, production recipient validation, funded signing, source verification and live readbacks remain separate release work under [DEPLOYMENT.md](DEPLOYMENT.md).
