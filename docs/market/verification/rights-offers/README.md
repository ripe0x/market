# Rights and ordinary offers verification

This bundle records local validation of published source [`fb6783ecb1b0fc568d6c98f6e493284a2fa8876b`](https://github.com/ripe0x/market/commit/fb6783ecb1b0fc568d6c98f6e493284a2fa8876b), tree `e529fc6c59d014e79c68d6bfb5d72f93c4d53477`, on 2026 December 9. Documentation and evidence may be committed later without changing the compiled source.

## Results

| Validation | Observed result |
| --- | --- |
| Complete native linking build | 200 source files, Solidity 0.8.30, successful with warnings in historical tests and scripts |
| Complete local suite, excluding fork tests | 619 passed, zero failed or skipped, 73 suites |
| Canonical subset | 158 passed across 11 suites |
| New offer coverage | 14 journeys, six generic non NFT call tests and one stateful invariant |
| Canonical rights and offer invariants | Each passed 128 runs and 8,192 calls with zero handler reverts |
| Local lifecycle, measurements and deployment simulation | All commands exited zero |
| Release artifact verification | 12 artifacts, nine addresses and nine immutable bound runtime hashes matched |
| Kernel opcode inspection | Both implementations contain zero executable `DELEGATECALL` or `SELFDESTRUCT` instructions, excluding metadata and PUSH data |
| Changed Solidity formatting | Check passed for 25 files |
| Fresh metadata response bound | 39,264 ABI encoded bytes, below the configured 196,608 byte limit |

[validation.json](validation.json) records counts, scope and log hashes. [command-results.json](command-results.json) records the actual commands, overrides, elapsed time and exit codes for the final suite and scripts. The complete build used native test linking and required no source edits or generated test helper inputs.

## Build and deployment evidence

[release-build.json](release-build.json) records compiler settings, source hashes, pinned dependencies, ABI fingerprints, bytecode sizes, immutable references and both kernel opcode inspections. The portable compiler input hash is `6608936044a7ece9dca1cf8b2b0f951b0dfeb3d3b1214c1708b57288ebfd5510`.

[compiler-input.json.gz](compiler-input.json.gz) contains the exact archived compiler request. [forge-input.json.gz](forge-input.json.gz) contains the corresponding Forge input. These archives support later independent replay. A separate native standard JSON compiler replay was not rerun for this snapshot.

[local-deployment.json](local-deployment.json) is an offline chain 31337 simulation manifest using fixture fee recipient `0x0000000000000000000000000000000000000fee`. Its addresses are local predictions. They are not public deployments. [runtime-comparison.json](runtime-comparison.json) reconstructs the deployment addresses from complete initcode and the runtime hashes from compiled code with its immutable bindings.

The simulation used 24,513,246 gas across its complete deployment graph. This is a local script total, not one public transaction or a production cost estimate. The production recipient, signer and public transaction outcomes remain to be verified in the deployment workflow.

[metadata-bound.json](metadata-bound.json) recomputes the conservative response bound using the unchanged Reprise SVG bound and the new metadata literals. The measured metadata samples and operation gas are documented in [MEASUREMENTS.md](../../MEASUREMENTS.md). Sampled gas maxima are not universal worst case bounds.

## Preserved final logs

* [Complete build](release-build.log.gz)
* [Complete tests](release-tests.log.gz)
* [Local lifecycle](local-lifecycle.log.gz)
* [Measurements](measurements.log.gz)
* [Deployment simulation](deployment-simulation.log.gz)
* [Evidence generation](evidence-generate.log.gz)
* [Strict exact run verification](evidence-verify.log.gz)
* [Formatting check](format-check.log.gz)

The deterministic gzip archives preserve the original final output. The formatting command has no output on success; its exit code is recorded in `validation.json`. The build warnings and local script trace parser warnings are preserved rather than omitted.

## Reviews and limits

The [independent review record](../../reviews/2026-12-09-rights-offers/README.md) links the separately captured source inventories to this published snapshot. The new generic offer call tests address the specific missing call path coverage observed in the economics review. They do not add coverage for the separately noted rejecting withdrawal recipient behavior.

No fork test, live RPC, signing, broadcast, explorer verification or public deployment was performed for this validation. The test and review results are bounded evidence about this source and the inspected cases. They do not establish correctness of arbitrary permissionless modules, external targets or all possible contract compositions.

The older files in the parent verification directory belong to their recorded historical source. Use [REPRODUCIBILITY.md](../../REPRODUCIBILITY.md) with this subdirectory explicitly selected to verify the current bundle.
