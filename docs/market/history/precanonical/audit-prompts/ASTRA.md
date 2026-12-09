> Historical development record. These names, measurements and pins belong to [snapshot 1cc4497](https://github.com/ripe0x/market/tree/1cc4497f1495b5a281e5c666cf327658210c951b). See [the canonical Market release](../../../README.md) for current source and verification.

# Independent economic and architectural review of Market

I maintain this repository and am requesting a defensive review of my application. Review its economic correctness, architecture, composability and code clarity. Your deliverable is an evidence based assessment and recommended improvements.

Use static source analysis and ordinary local correctness checks. Keep tracked source and dependencies unchanged. Write any build outputs, caches, notes or reports to a separate scratch directory. Do not interact with live chains, wallets or deployed contracts, sign transactions, broadcast, publish comments or make implementation changes. Report defects through their violated properties, source evidence, user impact and remediation; do not produce executable attack code or transaction sequences for misusing deployed contracts.

## 1. Exact snapshot

Repository: https://github.com/ripe0x/market

Branch: `codex/immutable-market-v2`

Review this exact commit:

```text
43e38b72bf512df61396408407c2bb0145fcc877
```

Use a fresh isolated checkout:

```bash
git fetch origin 43e38b72bf512df61396408407c2bb0145fcc877
git checkout --detach 43e38b72bf512df61396408407c2bb0145fcc877
git submodule update --init --recursive
git rev-parse HEAD
git submodule status
```

Verify Solidity 0.8.30, Prague EVM, optimizer enabled with 200 runs, via IR, and Foundry 1.10.1 against `foundry.toml` and `.github/workflows/test.yml`. The pinned dependencies are OpenZeppelin `cab19933c33c2ad1d4c7a84864a3601dddfd16f3` and forge-std `f3dae6e6ee381f25eb6a246f7da9b85c91a68219`. Verify the gitlinks and do not update them.

Use this commit even if the branch or stored handoff instructions name another revision. The snapshot contains `docs/v2/verification/local-deployment.json`. Its source revision, `a96d222797aef107594dd97e744b83b8be23a21c`, is the implementation used for that local simulation. Only documentation changed between that implementation and the review snapshot. Verify the relationship when reviewing the manifest. It is local simulation evidence, not a public deployment record.

## 2. Keep the review independent

Start without the implementation conversation, previous findings or another reviewer's report. Follow applicable workspace operating instructions, but keep audit reports, PR discussions, `STATUS.md`, `DECISIONS.md`, historical adversarial tests and other reviewer conclusions excluded until your final report is complete. Disclose any unavoidable exposure.

Begin with production source and build configuration. Derive the system yourself and record a provisional model, invariants, concerns and open questions before reading current tests or explanatory documentation.

Then examine current technical documentation and tests for consistency and coverage. Preserve the distinction between your initial conclusions and what later evidence changes. Keep your findings separate from the other review until both reports are final.

## 3. Review the complete current system

Read all contracts and interfaces under `src/v2/`, `actions/v2/` and `periphery/v2/`, including their complete import graph. Include these shared dependencies and integrations:

* `reservations/IReservedActionTarget.sol`
* `reservations/ReservedActionTarget.sol`
* `reservations/v2/IReservedActionDiscovery.sol`
* Both contracts in `examples/v2/`
* `periphery/RepriseRenderer.sol`
* All scripts in `script/v2/`, distinguishing deployment components from demonstration and measurement fixtures
* The exact imported OpenZeppelin and forge-std dependencies

After recording your source assessment, inspect `test/v2/`, relevant current technical documents under `docs/v2/`, and the current deployment manifest. Include renderer verification outside the V2 directories: `test/RepriseRenderer.t.sol`, `test/fixtures/reprise/v1.bin`, `reprise/reference_v1.py`, the verification tools under `reprise/tools/`, and `script/ReprisePreviews.s.sol`. Read the verification logic and inputs. Do not adopt historical claims of passing checks as evidence. Distinguish V1 compatibility tests from V2 coverage.

The system supports contract actions beyond NFTs. Evaluate its general account and module model, with NFT operations and reserved operations as concrete applications.

## 4. Derive the economic model from first principles

Explain what is being sold, what ownership grants, what an execution requires, and what remains after completion, cancellation or expiry. Distinguish issuer, initial owner, current holder, controller, caller, module, target, recipient and recovery beneficiary from their actual roles in the code.

Trace ETH and assets through creation, funding, ownership sale, transfer, execution, partial use, payment, credit withdrawal, closure and cleanup. Account for capital, execution value, reserved amounts, liabilities, seller proceeds, refunds, fees, royalties and residual balances. Check units, rounding, limits and when entitlements become fixed.

Write explicit conservation, solvency, ownership, entitlement and lifecycle invariants. Identify which contract enforces each property and which external assumptions it requires. Evaluate the full lifecycle as well as individual functions.

Distinguish intended economic choices from implementation defects. Identify the exact promised outcome a concern contradicts. Where intent is unclear, state the ambiguity and the decision needed to resolve it. Do not assume that existing tests or comments define the correct economic model.

## 5. Assess architecture and composability

Determine whether responsibilities are placed sensibly among the core, isolated accounts, modules, external targets and optional presentation contracts. Identify unnecessary coupling, duplicated state, unclear boundaries, avoidable complexity and missing capabilities that materially affect the intended use.

Examine whether another contract can discover a relevant action, read its terms and current status, assess its prerequisites, and complete a supported interaction using onchain information. Distinguish a quote or discovery result from a guarantee that execution will still succeed.

Assess interactions between accounts, modules, receiving contracts and external targets across ownership changes, callbacks, partial execution and terminal states. Explain which assumptions must hold for composition to work.

Review how immutability, versioning, new modules and future releases affect existing commitments. Determine what pinned addresses and code hashes actually guarantee, including dependencies with mutable state or administration.

Recommend architectural changes only where you can explain the benefit, cost and effect on compatibility, gas, state growth and integration complexity. Do not invent additional abstraction layers merely to make the design appear more general.

## 6. Review code clarity and currentness

Perform a dedicated pass over file organization, component boundaries, unused code, unnecessary indirection and duplicated logic. Examine variable and parameter names, return values, units, events, errors, enum meanings and role terminology.

Check comments and NatSpec against actual behavior. Pay particular attention to whose authority is checked, whose assets are held, who receives proceeds or recovery, when a condition applies, and what happens on failure.

Flag misleading comments, obsolete version assumptions, inconsistent schema descriptions, broken references, temporary scaffolding, unfinished TODOs and notes to self. Current release documentation must describe the implemented system clearly.

Respect clearly identified historical archives and original artwork handoffs. Historical terminology in those preserved records is expected. Explain when a current source file or document incorrectly presents a historical rule as current behavior.

## 7. Validate conclusions proportionately

After your independent source assessment, use appropriate existing local tests and benign correctness checks. Keep normal build artifacts outside the tracked source. Record what you actually ran, the result and any tool or dependency limitation.

Identify important properties the tests do not establish. Describe additional invariant and regression checks in terms of expected behavior. Separate a demonstrated bound from a sampled measurement, and a verified fact from an assumption.

If you identify a defect, explain its source and corrective direction without constructing an attack implementation. Do not modify the candidate during this review.

## 8. Deliver the report

Provide:

1. The exact reviewed commit, dependency revisions, method, scope and limitations.
2. Your independently derived economic and authority model.
3. An invariant table with the relevant enforcing code and external assumptions.
4. Prioritized findings, each with file and function references, precise source evidence, expected and actual behavior, affected participants, impact, severity, confidence and a proportionate correction.
5. An architecture and composability assessment, including justified simplifications or missing capabilities.
6. A separate code structure, naming, comments and documentation section.
7. A coverage inventory, validation results and remaining gaps.
8. A concise recommended change plan, without implementing it.

Separate confirmed defects, design questions, integration limitations and maintenance issues. Do not manufacture findings, treat deliberate tradeoffs as automatic bugs, or claim complete correctness from passing tests or a clean review.
