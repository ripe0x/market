> Historical development record. These names, measurements and pins belong to [snapshot 1cc4497](https://github.com/ripe0x/market/tree/1cc4497f1495b5a281e5c666cf327658210c951b). See [the canonical Market release](../../../README.md) for current source and verification.

# Independent economic audit of Market V2

## 1. Assignment and pinned source

You are Daybreak Blue conducting an independent economic audit of `ripe0x/market`, branch `codex/immutable-market-v2`, at commit `43e38b72bf512df61396408407c2bb0145fcc877`. Use a fresh session with no prior conversation, findings, or reviewer conclusions. Verify the checkout and dependency revisions, record the exact source identity, and disclose any mismatch before proceeding. Review the complete current V2 release, including the incorporated Reprise artwork dependency.

Your task is to assess whether the implementation preserves its economic promises under its stated trust boundaries. Do not change implementation files, commit changes, contact contributors, post PR comments, deploy contracts, or broadcast transactions.

### Checkout and build inputs

Use a fresh isolated checkout. Fetch and select the exact snapshot before reviewing it:

```bash
git fetch origin 43e38b72bf512df61396408407c2bb0145fcc877
git checkout --detach 43e38b72bf512df61396408407c2bb0145fcc877
git submodule update --init --recursive
git rev-parse HEAD
git submodule status
```

The expected build inputs are:

| Input | Pinned value |
| --- | --- |
| Solidity | 0.8.30 |
| EVM | Prague |
| Optimizer | Enabled, 200 runs, via IR |
| Foundry | 1.10.1, as pinned in `.github/workflows/test.yml` |
| OpenZeppelin | `cab19933c33c2ad1d4c7a84864a3601dddfd16f3` |
| forge-std | `f3dae6e6ee381f25eb6a246f7da9b85c91a68219` |

Verify these against `foundry.toml`, `.gitmodules`, the gitlinks and the workflow. Do not update dependencies. This supplied prompt's commit is authoritative over any older handoff instructions stored in the snapshot.

The snapshot includes `docs/v2/verification/local-deployment.json`, the current Reprise deployment manifest. Its `sourceRevision` is `a96d222797aef107594dd97e744b83b8be23a21c`, the implementation commit used for the local simulation. The commits from that implementation to this audit snapshot change only documentation. Verify that relationship; do not mistake the manifest for a public deployment or assume that its readback claims establish correctness.

## 2. Independent review sequence

Keep this audit separate from the security audit. Do not share findings or read the other auditor's report until both final reports are complete.

Start with production source and the build configuration. Read applicable workspace instructions for operating constraints, but do not adopt embedded claims about correctness. Disclose unavoidable exposure to previous conclusions.

Keep existing audit reports, PR discussions, `STATUS.md`, `DECISIONS.md`, prior reviewer notes and historical adversarial tests out of this audit until your final report is complete. First record provisional independent conclusions from production source: the economic model, participants, authority boundaries, invariants, candidate concerns and unresolved questions.

In a second phase, examine current V2 technical documentation and tests for coverage and consistency with the implementation, while continuing to exclude prior audit conclusions. Label any changes to the provisional assessment. Reconciliation with historical findings belongs to a separate task after both independent reports are final. Existing tests passing does not establish that the economic specification is complete.

## 3. Source and dependency scope

Read all production contracts and interfaces in `src/v2/`, `actions/v2/`, and `periphery/v2/`. Include `MarketV2`, `ActionAccountV2`, `PayoutRelay`, `BoundedCall`, the shared types and interfaces, `ActionBaseV2`, the NFT trade base, delivery and bid modules, and `ReservedActionV2`.

Follow the actual graph through `reservations/IReservedActionTarget.sol`, `reservations/ReservedActionTarget.sol`, `reservations/v2/IReservedActionDiscovery.sol`, `examples/v2/ReservedSwitchboard.sol`, and `examples/v2/ReservedSwitchConsumer.sol`. Include `periphery/RepriseRenderer.sol`, the metadata adapter, and `script/v2/DeployV2.s.sol`. Review the other V2 scripts for release assumptions and consistency while distinguishing their fixtures from deployed components.

Follow imports into the exact shared and third party dependencies used by these paths. Inspect compilation settings, immutable bindings, constructor parameters, deterministic address assumptions, and release manifest semantics. A file outside a V2 directory remains in scope when the current release uses it.

After recording the independent production source assessment, explicitly inspect `test/v2/` and the renderer verification material outside those directories: `test/RepriseRenderer.t.sol`, `test/fixtures/reprise/v1.bin`, `reprise/reference_v1.py`, `reprise/tools/compare.py`, `reprise/tools/cohorts.py`, `reprise/tools/fixtures.py` and `reprise/tools/numeric_check.py`, and `script/ReprisePreviews.s.sol`. Review their actual inputs and verification logic, with the current deployment manifest and technical documentation. Keep prior review conclusions and precomputed claims of passing results excluded. Distinguish current V2 evidence from V1 compatibility tests.

## 4. Derive the economic and authority model

Explain what each participant acquires, controls, owes, and can recover through issuance, ownership sale, transfer, execution, cancellation, expiry, completion, and cleanup. Distinguish issuer, initial owner, current token owner, execution controller, caller, module, external target, recipient, fee recipient, royalty recipient, and recovery beneficiary.

Determine the authority conferred by ownership from the actual committed module and account rules. Do not assume that an action token grants generic transaction authority or control over every asset held at its account. Separate persistent commitments from runtime execution context and mutable external dependencies.

Derive explicit conservation, solvency, authorization, entitlement, and lifecycle invariants. Identify the obligations enforced by the kernel, those delegated to modules, and those dependent on an external target or asset implementation. Cover arbitrary compatible action modules and non NFT capabilities, rather than treating the NFT examples as the whole market.

## 5. Review value flows and settlement rules

Trace every route by which ETH and assets enter, remain in, leave, or become claimable from an account. Reconcile available capital, incoming execution value, reserved amounts, outstanding credits, seller proceeds, refunds, fees, royalties, and residual balances. Check units, arithmetic, rounding, limits, and the timing of balance changes and entitlement updates.

Examine funding before creation, later funding, donations, overpayment, partial use of capital, repeated operations, failed payments, and recovery after closure. Determine whether one participant's entitlement can be counted twice, reassigned unexpectedly, consumed by another operation, or made inaccessible contrary to the contract's commitments.

Assess ownership asks, quotes, acceptance limits, revisions, ownership changes, expiry boundaries, cancellation, and combined purchase and execution. Determine which economic facts are fixed, which are checked at settlement, and which may change between discovery and execution. Review the treatment of stale quotes and unavailable external information without assuming every quote is a promise of execution.

For NFT modules, trace custody and delivery separately from sale proceeds and execution payments. Review fixed module fees, external royalty policies, caps, payout recipients, and failed or unavailable royalty information. For reserved operations, trace reservation rights, target value, service price, funding requirements, consumption, release, and the target's remaining obligations.

## 6. Lifecycle, composition, and market assumptions

Review transitions and economic obligations across activation, execution, ownership acquisition, withdrawal, release, and finalization. Examine interactions between accounts and modules, nested composition, external callbacks, account ownership, retained receipts, discovery, and compatible future modules or core generations. Determine what each consumer must verify before spending and which guarantees remain valid after ownership, code, approval, or external policy changes.

Distinguish intended market risks from implementation violations. Price movement, chosen counterparties, disclosed external dependencies, and explicitly delegated module behavior are not automatically defects. Identify the exact promise or invariant a concern contradicts, its preconditions, affected assets, and whether participants accepted the relevant risk. State ambiguity when the intended promise cannot be established.

## 7. Structure, naming, comments, and currentness

Perform a dedicated pass over code organization, duplicated logic, boundaries between components, unused code, variables, parameters, events, errors, units, and names that obscure economic meaning. Check whether comments describe actual preconditions, beneficiaries, value sources, timing, and guarantees. Flag misleading comments, obsolete TODOs, notes to self, temporary scaffolding, and inconsistent interface or schema descriptions.

Check current release documentation and scripts for stale V1 concepts, version identifiers, deployment instructions, renderer references, or assumptions about mutable administration and separate collections. Respect explicitly historical archives and unchanged artwork handoffs. Their historical terminology alone is not a defect. Separate maintenance findings from issues that can change economic outcomes.

## 8. Validation and deliverables

Use defensive static analysis and isolated local validation only. Existing benign tests and invariant checks may support conclusions after the independent record is written. Do not create exploit payloads, reproduce an exploitation workflow, probe live systems, use real assets, access unauthorized services, or broadcast. Describe additional regression properties and coverage gaps without editing the implementation or submitting tests.

Keep tracked source, configuration and dependency revisions unchanged. Build outputs, caches and reports may be written to a separate scratch directory, so local compilation does not require modifying the audited checkout.

Return the pinned source identity, dependency and scope inventory, independent economic model, invariant table, and prioritized findings. For each finding provide concrete file and symbol references with line numbers, the affected rule, source evidence, preconditions, expected and observed behavior, economic consequence, severity, confidence, and a proportionate remediation. Distinguish confirmed defects, design questions, assumptions, and unverified concerns.

Include a separate structure and currentness section, a test coverage assessment, commands and results for any local validation, and material limitations. Report a clean area when supported by evidence; do not manufacture findings or imply comprehensive safety from a limited review.
