> Historical development record. These names, measurements and pins belong to [snapshot 1cc4497](https://github.com/ripe0x/market/tree/1cc4497f1495b5a281e5c666cf327658210c951b). See [the canonical Market release](../../README.md) for current source and verification.

# V2 verification status

Date: 2026-12-08. Branch: `codex/immutable-market-v2`. Baseline: `c10daa7db68b8c4a9fa30fb02b052ed11141e0c6`.

This is the unpublished V2 implementation candidate after review of the independent model reports on snapshot `43e38b72bf512df61396408407c2bb0145fcc877`. The accepted corrections cover relay beneficiary admission, exact executor consent for reservations, lifecycle metadata, current NFT delivery custody and the initial funded bid scope. Source and integration documentation now describe those changes. The implemented source commit is `a69e8380792eb6922eaf85a3700f26b6b8267704`. The clean complete build, local suite, lifecycle, gas checks and deployment simulation pass. Independent fix closure remains separate from these implementation checks.

No V2 public deployment, funded signing or real asset operation has occurred. Historical V1 source and deployments, Reprise and Score artwork sources, mappings and original handoffs remain unchanged. The sections labeled historical below retain evidence for earlier snapshots and do not establish the result of the remediation candidate.

## Environment

| Setting | Value |
| --- | --- |
| Solidity | 0.8.30 |
| EVM | Prague |
| Optimizer | Enabled, 200 runs |
| via IR | Enabled |
| Foundry | 1.10.1, commit `7c15a1dd0ca75f2b4d6d7961ac55aacbe5cf6378` |
| OpenZeppelin submodule | `cab19933c33c2ad1d4c7a84864a3601dddfd16f3` |
| forge-std submodule | `f3dae6e6ee381f25eb6a246f7da9b85c91a68219` |

CI is pinned to the same Foundry release. The Solidity compiler and dependencies remain pinned in the existing project configuration. Local commands used the native compiler with `--use /workspace/scratch/246ae0077e80/toolchain/solc-0.8.30 --offline`; the `forge` executable was `/workspace/scratch/246ae0077e80/toolchain/bin/forge`.

## Current remediation candidate verification

| Check | Result |
| --- | --- |
| Clean complete build | Passed with the pinned compiler and `forge build --force --build-info`; 182 source files |
| Complete local nonfork suite | **584 passed, 0 failed, 0 skipped across 69 suites** |
| Current V2 tests | **123 passed** across seven suites |
| V2 accounting and authority invariant | **128 runs, 8,192 handler calls, zero reverts** |
| Focused review | Separate read-only source review found no blocking issue in the remediation diff |
| Local lifecycle simulation | Passed NFT creation, purchase, delivery, credit withdrawal and receipt transfer |
| Operation gas measurements | Passed all assertions in `MeasureV2` |
| Production size build | Every required runtime and constructor-inclusive initcode fits its deployment limit |
| Metadata budget | 24 real accounts return the exact renderer result through Market; maximum measured call 3,177,951 gas and 5,792 ABI response bytes |
| Formatting and whitespace | V2 `forge fmt --check` and `git diff --check` pass |
| Clean committed deployment simulation | Passed from `a69e8380792eb6922eaf85a3700f26b6b8267704`; all constructor, fee, interface, schema and artwork readbacks pass |
| Artifact comparison | All **8 runtime hashes and 8 addresses** independently match the compiled templates and constructor inputs |
| Kernel instruction check | No DELEGATECALL or SELFDESTRUCT after excluding compiler metadata and PUSH data |

The current V2 totals are Core 41, Modules 36, Integration 15, MarketLedger 16, RepriseMetadata 5, ReservationConsent 9 and Invariant 1. The price schedule fuzz check runs 1,000 cases. Existing Reprise reference parity and artwork checks also pass in the full local suite. No artwork source or original handoff was edited.

The complete local test command was:

```bash
CANDIDATE_RUN=1 forge test --use /path/to/solc-0.8.30 --offline --no-match-path 'test/fork/*' --summary
```

All final tests and measurements reused the same complete build without recompilation. Incremental sessions had produced differing artwork artifacts despite unchanged artwork source, so release measurements use the clean compilation only. The [complete build inventory](https://github.com/ripe0x/market/blob/1cc4497f1495b5a281e5c666cf327658210c951b/docs/v2/verification/release-build.json) records 182 repository sources and two Foundry generated helpers, compiler settings and input digest, preprocessing records and production artifact digests. Production source inputs match the repository files. Current measurements supersede earlier candidate sizes and gas figures.

The lifecycle command uses the explicit contract selector `script/v2/LocalLifecycleV2.s.sol:LocalLifecycleV2`; that source also contains a fixture contract. The earlier path-only invocation was ambiguous and did not run. The corrected command passed. Existing compiler warnings and Foundry trace-source parser warnings were reported; neither prevented the recorded checks from completing.

The [current local deployment manifest](https://github.com/ripe0x/market/blob/1cc4497f1495b5a281e5c666cf327658210c951b/docs/v2/verification/local-deployment.json) records source `a69e8380792eb6922eaf85a3700f26b6b8267704`, chain 31337, test fee recipient `0x0000000000000000000000000000000000000fee`, no RPC and no broadcast. The simulation used **21,788,325 gas**. The [runtime comparison](https://github.com/ripe0x/market/blob/1cc4497f1495b5a281e5c666cf327658210c951b/docs/v2/verification/runtime-comparison.json) patches compiled templates using the compiler's immutable reference locations, then compares Ethereum Keccak hashes with the simulation. It also independently derives six CREATE2 addresses and the two contracts created by the Market constructor. All eight hashes and addresses match. These are local results; explorer source verification remains not submitted.

The current core interface ID is `0x0a75cc48`; the bid schema is `market.v2.nft-bid.config.2`. The [historical Reprise manifest](https://github.com/ripe0x/market/blob/1cc4497f1495b5a281e5c666cf327658210c951b/docs/v2/verification/local-deployment-reprise.json) and [initial Score manifest](https://github.com/ripe0x/market/blob/1cc4497f1495b5a281e5c666cf327658210c951b/docs/v2/verification/local-deployment-score.json) remain available for their own snapshots. New addresses and hashes supersede earlier candidate predictions without changing any deployed contract.

[The remediation record](https://github.com/ripe0x/market/blob/1cc4497f1495b5a281e5c666cf327658210c951b/docs/v2/AUDIT-REMEDIATION.md) maps the independent report items to code and integration changes. The independent review prompts remain separate from completed review evidence. Historical fork suites were not run locally and do not establish V2 compatibility.

## Historical Reprise integration from PR #30

Incorporated source: `045d318ca3280d828008d2c676b0738c9619f150`. `RepriseRenderer.sol`, `reference_v1.py`, the binary contract fixtures, the original Reprise handoff and the original Score renderer/handoff remain byte for byte unchanged. The V2 adapter now accepts the narrow `svg(address)` interface and binds its artwork immutably. `DeployV2` deploys Reprise, verifies that binding and records `artworkRenderer`, `artworkCodehash` and `artworkVersion` in its manifest. Economic core and module source and the native rendering limits are unchanged.

| Check | Result |
| --- | --- |
| Complete local nonfork suite | **561 passed, 0 failed, 0 skipped across 68 suites** |
| V2 tests | **100 passed**, including five new Reprise integration tests |
| Contract/reference parity | All **1,202** supplied v1 fixture hashes and lengths match fresh Solidity execution |
| Fresh preview export | `ReprisePreviews` writes **202 cohort SVGs and 1,000 stress SVGs**; all tracked SVGs remain unchanged |
| Full offchain comparison | `python3 reprise/tools/compare.py`: **1,202/1,202** SVG byte matches, **202/202** raster matches, **200/200** original A/B fixtures and **2/2** original edge fixtures regenerate; all failure lists empty |
| Numeric geometry and development checks | **4,502,449** checked rounding, partition and development cases pass |
| Metadata lifecycle | Real `NFTDeliveryAction` creation, ownership transfer, execution, completion receipt transfer and expiry preserve the account-address image; all nonimage JSON bytes equal the Score adapter's output for the same account |
| Bounded V2 rendering | All **24 real accounts** return the exact adapter response through Market's bounded call, so structural fallback cannot pass the comparison |
| Maximum measured adapter call in that cohort | **3,146,526 gas** |
| Maximum measured Market token URI call in that cohort | **3,170,115 gas**, with **5,696** maximum ABI response bytes |
| Existing render limits | **8,000,000** child gas, **1,000,000** processing/fallback reserve, **196,608** ABI response bytes; unchanged |
| Production size build | All required runtime and initcode sizes fit; current Reprise runtime **18,292 bytes**, adapter runtime **2,967 bytes** |
| V2 formatting | `forge fmt --check` passes across all V2 source, script and test paths |
| Clean committed deployment simulation | Passed from `a96d222797aef107594dd97e744b83b8be23a21c`; all core, module, fee, artwork, interface and schema bindings passed readback |

The complete local command was:

```bash
CANDIDATE_RUN=1 forge test --use /path/to/solc-0.8.30 --offline --no-match-path 'test/fork/*' --summary
```

The Reprise fuzz test and existing schedule fuzz test each ran 1,000 cases. The V2 invariant again passed 128 runs and 8,192 handler calls with zero reverts. Gas maxima above are measurements of the stated cohort, not a proof for all addresses or all public RPC limits.

The strengthened comparison tool requires the complete expected labels and addresses and rejects truncated, duplicate, unexpected or incorrectly addressed stress cohorts. Byte, raster and original fixture regeneration checks must all pass. Four in memory validation methods exercised the accepted and rejected input paths and each comparison failure category. The regenerated report changes only verification fields and the Python version; all distribution figures and sample records are unchanged. Python 3.12.16 used the existing CairoSVG user installation; isolated `python3 -I` excluded that dependency, so the successful full comparison command omitted `-I` as documented in `reprise/MAPPING.md`.

Review found no blocking renderer defect. Its fixed 120 by 104 field permits at most 960 rectangles; the 21,504 byte SVG buffer includes the required serialization bound. With the current V2 JSON template, that SVG bound expands to at most 39,104 ABI response bytes, below the existing cap. The exact parity claim applies to `reprise-neutral-solidity-v1` and its matching reference. None of the original handoff's 200 A/B address images is reproduced, because the original Python uses a different random stream and sampling implementation. The Beta quantile table is an approximation; similar observed frequencies do not establish identical distributions. Mapping wording and comparison tooling are reviewed with those boundaries explicit.

The [historical Reprise local deployment manifest](https://github.com/ripe0x/market/blob/1cc4497f1495b5a281e5c666cf327658210c951b/docs/v2/verification/local-deployment-reprise.json) records source `a96d222797aef107594dd97e744b83b8be23a21c`, chain ID 31337, the Reprise mapping version, runtime hashes and binding readbacks. It used test fee recipient `0x0000000000000000000000000000000000000fee`, no RPC, no signer account and no broadcast flag. The simulation consumed **21,165,850 gas**. Its addresses are local simulation results, and explorer verification remains not submitted. The prior Score binding is preserved in the separate initial manifest below.

The earlier independent model reviews used complete snapshot `43e38b72bf512df61396408407c2bb0145fcc877`, containing the Reprise deployment manifest and identical implementation and build inputs to `a96d222797aef107594dd97e744b83b8be23a21c`. Their reports informed the remediation candidate. Current review handoffs are maintained separately in [audit-prompts/README.md](https://github.com/ripe0x/market/blob/1cc4497f1495b5a281e5c666cf327658210c951b/docs/v2/audit-prompts/README.md).

## Historical initial V2 candidate tests

```bash
CANDIDATE_RUN=1 forge test --use /path/to/solc-0.8.30 --offline --no-match-path 'test/fork/*' --summary
```

Result: **529 passed, 0 failed, 0 skipped across 65 suites.** The final candidate compiled successfully. Existing V1 compiler warnings remain; this result does not represent a new audit. Historical fork tests were excluded from this local run.

| V2 suite | Passed | Coverage |
| --- | ---: | --- |
| CoreV2 | 35 | Creation commitments, acquisition budgets, credits, original actor, offer invalidation, callback authority, collateral conditions, recovery, expiry, relay and passive receipt |
| ModulesV2 | 30 | Delivery, funded bids, immutable fees, strict royalties, custody, cleanup, live Action criteria, bounded candidate pages, reservation payees and nested royalty budget boundaries |
| IntegrationV2 | 14 | Independent non-NFT discovery to outcome, reservation replacement, consumer recovery, explicit module/core adoption and failed postcondition rollback |
| MarketLedgerV2 | 15 | Atomic minting, gift asks, provenance, ownership paths, code loss, strict advertised royalties, canonical metadata and maximum response/fallback bounds |
| InvariantV2 | 1 | Independent accounting and authority sequence model |
| **Total V2** | **95** | All passed |

The V2 invariant completed **128 runs and 8,192 handler calls with zero reverts**. Unexpected handler reverts fail the campaign. The model independently tracks capital, individual and total credits, holder, lifecycle, closing holder and fixed recovery, and checks that immutable commitments and idle transient context are preserved. It covers donations, credit allocation and withdrawal, purchases, transfers, partial execution, closure and recovery. Focused tests cover designated execution budgets, fixed beneficiary collateral, expiry, module-specific outcomes and rejected operations outside that sequence model.

Schedule fuzz coverage ran 1,000 cases. No larger V2 invariant campaign or formal proof is claimed.

## Initial V2 simulations and measurements

| Check | Command or target | Result |
| --- | --- | --- |
| Local lifecycle | `forge script script/v2/LocalLifecycleV2.s.sol:LocalLifecycleV2` | Passed: custody discovery, native acquisition plus delivery, seller/fee credits, relay payouts, transferable completion receipt and frozen entitlements |
| Local measurements | `forge script script/v2/MeasureV2.s.sol:MeasureV2` | Passed, including maximum eight payouts, full 64-entry candidate page and 4 KiB config |
| Production sizes | `forge build --sizes` and constructor argument accounting | Passed; all required production contracts fit runtime and initcode limits. Full table in MEASUREMENTS.md |
| Deployment script | `forge script script/v2/DeployV2.s.sol:DeployV2` with explicit `run(address,string)` inputs | Passed locally from the clean committed source; all core, module, fee, renderer, interface and schema binding readbacks passed |
| Formatting | `forge fmt --check src/v2 actions/v2 periphery/v2 reservations/v2 examples/v2 script/v2 test/v2` | Passed |
| Patch whitespace | `git diff --check` | Passed |

The [initial Score-based local manifest](https://github.com/ripe0x/market/blob/1cc4497f1495b5a281e5c666cf327658210c951b/docs/v2/verification/local-deployment-score.json) records source revision `a7d3c26e0f94d727c90d208f1346bc7e3817d4d8`, chain ID 31337, runtime hashes and binding readbacks. The simulation used the test fee recipient `0x0000000000000000000000000000000000000fee`, no RPC, no signer account and no broadcast flag. Its addresses are local simulation results and are not a public release configuration. The deployment script used 19101195 total simulated gas. Explorer source verification remains explicitly not submitted.

See [MEASUREMENTS.md](https://github.com/ripe0x/market/blob/1cc4497f1495b5a281e5c666cf327658210c951b/docs/v2/MEASUREMENTS.md) for exact contract sizes, operation gas and measurement limits. The existing approved ScoreRenderer and its handoff were not edited. Existing ScoreRenderer tests passed in the full local suite.

## Historical findings resolved during initial implementation

For the initial implementation, separate static source reviews examined the kernel/factory and the modules/independent consumer. They did not find a remaining concrete authority or credit-accounting defect in the reviewed paths. This is agent-assisted source review and test evidence, not an independent human audit.

The review produced these concrete changes and checks:

1. Cache the activation terms hash at activation so structural identity and fallback metadata do not reread arbitrarily large storage terms. A cold 8 KiB terms regression passes after renderer exhaustion.
2. Reserve 1,000,000 gas for renderer response processing and fallback. The previous 250,000 reserve failed the new maximum-length successful response test; the revised reserve passes while preserving the 8,000,000 child ceiling and 196,608 byte cap.
3. Use tiered bounded royalty budgets for the supported live Action bid path. A near-limit valid collection quote succeeds through the complete path, while an above-limit response fails explicitly without changing ownership, capital, credits, fill capacity or the offer.
4. Require issuer origin for configured NFT delivery backing. Unrelated prefunding remains harmless. Reject bid self delivery so an unchanged token owner cannot count as a new purchase.
5. Test target calls that return normally without consuming the reservation, and calls that consume without producing the consumer's requested resource state. Both cases restore ownership, offer identity, protected credit, capital, caller funds, target accounting and reservation state atomically.
6. Complete the example consumer's residual capital route to the initiating beneficiary and verify that new module or core deployments require explicit consumer adoption.

## Release limits

No independent human audit, V2 public chain deployment, explorer source verification or V2 real collection fork test is claimed. The existing `test/fork` suites exercise the previous generation; their historical or CI results do not establish V2 integration coverage.

The contract ABI, schemas, deployment scripts, module reference and core documentation are present. A separate website, SDK or indexer repository has not been ported by this change. Consumers must choose supported modules, core addresses and external targets explicitly. Runtime code hashes do not freeze a proxy's implementation storage, a collection's royalty policy or a target's external administration.

Public deployment and production cutover require a separate decision using the exact reviewed source, real deployment configuration, source verification and onchain readbacks. This candidate adds no upgrade, rescue, pause or forced migration authority.
