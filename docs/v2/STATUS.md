# V2 verification status

Date: 2026-12-08. Branch: `codex/immutable-market-v2`. Baseline: `c10daa7db68b8c4a9fa30fb02b052ed11141e0c6`.

This is the implementation candidate for the approved V2 design. No V2 public deployment, funded signing or real asset operation has occurred. The previous generation's contract source, deployed addresses and artwork source remain intact. The verified implementation is commit `a7d3c26e0f94d727c90d208f1346bc7e3817d4d8`. This documentation update records its local deployment simulation; no Solidity or test source changed afterward.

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

## Final candidate tests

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

## Simulations and measurements

| Check | Command or target | Result |
| --- | --- | --- |
| Local lifecycle | `forge script script/v2/LocalLifecycleV2.s.sol` | Passed: custody discovery, native acquisition plus delivery, seller/fee credits, relay payouts, transferable completion receipt and frozen entitlements |
| Local measurements | `forge script script/v2/MeasureV2.s.sol:MeasureV2` | Passed, including maximum eight payouts, full 64-entry candidate page and 4 KiB config |
| Production sizes | `forge build --sizes` and constructor argument accounting | Passed; all required production contracts fit runtime and initcode limits. Full table in MEASUREMENTS.md |
| Deployment script | `forge script script/v2/DeployV2.s.sol:DeployV2` with explicit `run(address,string)` inputs | Passed locally from the clean committed source; all core, module, fee, renderer, interface and schema binding readbacks passed |
| Formatting | `forge fmt --check src/v2 actions/v2 periphery/v2 reservations/v2 examples/v2 script/v2 test/v2` | Passed |
| Patch whitespace | `git diff --check` | Passed |

The [emitted local manifest](verification/local-deployment.json) records source revision `a7d3c26e0f94d727c90d208f1346bc7e3817d4d8`, chain ID 31337, runtime hashes and binding readbacks. The simulation used the test fee recipient `0x0000000000000000000000000000000000000fee`, no RPC, no signer account and no broadcast flag. Its addresses are local simulation results and are not a public release configuration. The deployment script used 19101195 total simulated gas. Explorer source verification remains explicitly not submitted.

See [MEASUREMENTS.md](MEASUREMENTS.md) for exact contract sizes, operation gas and measurement limits. The existing approved ScoreRenderer and its handoff were not edited. Existing ScoreRenderer tests passed in the full local suite.

## Review findings resolved during implementation

Separate static source reviews examined the kernel/factory and the modules/independent consumer. They did not find a remaining concrete authority or credit-accounting defect in the reviewed paths. This is agent-assisted source review and test evidence, not an independent human audit.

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
