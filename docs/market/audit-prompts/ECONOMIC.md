# Independent economic review of Market

Conduct an independent economic assessment of Market's first canonical release, `1.0.0`. Use a fresh session without the implementation conversation, previous findings or another reviewer's conclusions. Derive the economic model from production source and assess whether the implemented rights, value flows and participant protections are internally consistent.

## Exact source

Repository: [ripe0x/market](https://github.com/ripe0x/market)

Audit snapshot: `0a33221f986c96d1e70847baf6399226d17fecc5`

Audit root tree: `d3d72324501779c24397284e60a0421d9c682c87`

Implementation source commit: `58a03e808a9b6e256af3f72f6f89f3083e8f51d1`

Implementation root tree: `b8764717da16c512148ad2c7a73b45b131d181b7`

Use an isolated checkout. Verify commit and root tree identities, working tree state and dependency revisions. Compare compiled source and build inputs between the audit snapshot and implementation source commit. Treat differences as provenance questions to resolve before relying on reported results. The exact pins take precedence over branch names.

## Independent reading order

First read production source and build configuration. Record an independent map of assets, liabilities, participant rights, lifecycle transitions, economic invariants and external assumptions before inspecting tests or technical documentation.

Next read relevant tests and the current architecture, module, specification and deployment documents. Use them to check coverage and consistency with the model you derived. Defer `AUDIT-REMEDIATION.md`, `AUDIT-CLOSURE.md`, `verification/closure-review.md`, `verification/validation.json`, `verification/validation-logs.json.gz`, `STATUS.md`, `DECISIONS.md`, `HISTORY.md`, archived material and prior reports until the final independent report is complete and frozen. Any later comparison belongs in a separate addendum that preserves that report. Disclose earlier exposure rather than claiming a blind review.

## Source scope

Cover all of `contracts/`, including core ownership and accounting, interfaces and types, action modules, reservation interfaces and helpers, and metadata adapters. Follow every actual production dependency, including `periphery/RepriseRenderer.sol` and pinned library source. Include both `examples/market/` integrations and statically inspect `script/market/` for issuance, configuration, measurements and release assumptions. Read `test/market/` only after deriving the initial model.

The canonical reservation execution interface is under `contracts/reservations/`; do not substitute the similarly named historical source. Reprise is the default artwork dependency. Optional `scores/ScoreRenderer.sol` compatibility does not make the historical Scores collection part of the release. Preserve all artwork source and original handoffs.

Historical root contracts share several names with the canonical contracts. Use complete artifact selectors such as `contracts/Market.sol:Market`. Do not infer current semantics from a similarly named historical contract or manifest.

## Economic assessment

1. Derive an inventory of value and claims at each lifecycle stage. Distinguish deposited capital, funds temporarily reserved during acquisition, protected credits, execution value, refunds, fees, royalties and terminal recovery. Establish balance and liability equations from actual transitions.
2. Follow participant identity through creation, activation, ownership purchase, execution, release and withdrawal. Determine when rights follow token ownership and when they remain fixed. Evaluate contract ownership, receipts and integration assumptions without treating an address label as proof of usable authority.
3. Examine native asks and their identity, invalidation, expiry, buyer expenditure limits and seller proceeds limits. Assess the economic difference between standalone acquisition and atomic acquisition plus execution. Determine exactly what each successful operation promises about current backing and the resulting state.
4. For NFT delivery and funded bids, derive fee and royalty calculations, rounding, payment caps, timing, capacity, funding and custody transitions. Assess whether quotes describe enforceable settlement and whether required external information is handled consistently. Keep external collection behavior and changes to external state explicit.
5. For reserved operations, derive resource authorization, executor consent, exact committed operation, payment obligations, target value, remainder entitlement and terminal cleanup. Distinguish a target's reported status from the economic outcome the consumer can independently verify.
6. Assess donation, partial use, failed operation, cancellation, expiry and recovery behavior as ordinary lifecycle cases. Determine whose claims remain enforceable and what dependencies can prevent a participant from completing the intended operation or recovery.
7. Evaluate discovery and composition. Check the meaning of scope keys, candidates, cursors and liveness reads. Assess whether consumers can select economically acceptable opportunities and verify outcomes without treating enumeration, emitted events or a successful external call as sufficient proof.
8. Review code organization, names, variables, parameters, units, comments, NatSpec, errors and events for economic accuracy. Flag stale design prose, unclear payment terminology, misleading promises, obsolete code and unnecessary structural complexity separately from defects.

## Build and naming provenance

Verify Foundry `1.10.1`, Solidity `0.8.30`, Prague, optimizer `200` and via IR. Dependency pins are OpenZeppelin `cab19933c33c2ad1d4c7a84864a3601dddfd16f3` and forge std `f3dae6e6ee381f25eb6a246f7da9b85c91a68219`.

After the initial model, use `forge build --force --build-info --sizes` for a complete clean build. Compare detailed compiler inputs with `docs/market/verification/release-build.json`, distinguishing repository sources, Foundry generated sources and preprocessed test inputs. Verify the counts and actual source identities. Use one coherent build when assessing bytecode sizes, hashes or supplied address calculations.

Review canonical release and interface version `1.0.0`; schemas `market.nft-delivery.config.1`, `market.nft-bid.config.1` and `market.reserved-operation.config.1`; domains `MARKET_COMMITMENT`, `MARKET_OFFER` and `market.module.callback`; deployment salt `market.actions.1.0.0`; and environment names `MARKET_FEE_RECIPIENT` and `MARKET_SOURCE_REVISION`. Assess how these identities affect integrations and scope keys. The artwork mapping `reprise-neutral-solidity-v1` retains its independent version identity. Historical addresses and evidence cannot establish the current release configuration.

## Validation and deliverable

Use defensive source analysis and ordinary local correctness validation only. Inspect tests before selecting suitable checks. Do not use live RPC, fork chains, live contract or service testing, signing, deployment scripts, broadcasts or real assets. Do not create or execute exploit or vulnerability reproduction code. Preserve repository source and history. Report limits when the available permitted evidence does not establish a conclusion.

Deliver the reviewed identities and scope, your independently derived economic model and an ordered findings list. For each finding, cite precise source evidence, explain the affected property and economic consequence, identify required assumptions, give severity and confidence, and recommend a correction and an ordinary correctness property to verify. Avoid operational misuse steps. Distinguish defects from external dependencies, valuation or product limitations, and clarity issues. Record actual checks and outcomes. Freeze the complete independent report before any separate comparison with previous reports.

## Reproducibility recipe

After the initial source model, inspect `script/market/release_evidence.py` and `docs/market/REPRODUCIBILITY.md`. Independently verify the complete standard JSON archive, the exact Forge envelope, source inventory, portable digest and source-qualified artifacts. Distinguish host-specific invocation fields from compiler content. ABI fingerprints use `market-abi-entries-1`: only the outer declarations are ordered canonically; nested parameter and tuple order remains significant. The verifier supports ordinary local native compiler replay without running a deployment script. Do not infer correctness from the published verification result; inspect the recipe and your own evidence.
