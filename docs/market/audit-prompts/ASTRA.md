# Independent economic and architectural review of Market

Conduct an independent economic, architectural and code quality assessment of Market's first canonical release, `1.0.0`. Begin in a fresh session without the implementation conversation, prior findings or another reviewer's report. This is a defensive assessment of supplied source, not an implementation task.

## Exact source

Repository: [ripe0x/market](https://github.com/ripe0x/market)

Audit snapshot: `0a33221f986c96d1e70847baf6399226d17fecc5`

Audit root tree: `d3d72324501779c24397284e60a0421d9c682c87`

Implementation source commit: `58a03e808a9b6e256af3f72f6f89f3083e8f51d1`

Implementation root tree: `b8764717da16c512148ad2c7a73b45b131d181b7`

Use an isolated checkout. Verify both commit and root tree identities, working tree state and dependency revisions. Confirm that compiled source and build inputs at the audit snapshot match the implementation source commit. Identify differences before relying on the release evidence. The exact commits are authoritative if a branch later moves.

## Independent reading order

1. Read production source and build configuration first. Write your own provisional component model, participant rights, value flows, invariants, assumptions and concerns before reading tests or technical documentation.
2. Then examine relevant tests and current architecture, module, specification and deployment documentation. Compare their claims with your source model. Record coverage gaps and any conclusions you revise.
3. Defer `AUDIT-REMEDIATION.md`, `AUDIT-CLOSURE.md`, `verification/closure-review.md`, `verification/validation.json`, `verification/validation-logs.json.gz`, `STATUS.md`, `DECISIONS.md`, `HISTORY.md`, archived material and prior reports until the final independent report is complete and frozen. Any later comparison is a separate addendum that preserves that report. Disclose any unavoidable earlier exposure.

Do not use historical review outcomes, test totals or implementation commentary as evidence that a property holds.

## Scope

Review all production source under `contracts/`, including the core, shared interfaces and types, `actions/`, `reservations/` and `metadata/`. Include the canonical reservation execution interface and its consent, discovery and bookkeeping implementations. Follow every production import and actual deployment dependency, including `periphery/RepriseRenderer.sol` and pinned libraries.

Review both `examples/market/` integrations and the source of every `script/market/` script. Use `test/market/` and relevant artwork correctness checks only after recording the initial source model. The default release binds Reprise; `scores/ScoreRenderer.sol` is optional compatibility material. Artwork mappings and original handoffs are intended to remain unchanged. Assess their integration without redesigning or modifying them.

Older contracts remain under root paths such as `src/`, `actions/` and `periphery/`. Include an older component only when it is an actual dependency or a later comparison requires it. Historical contracts can share canonical names; select artifacts by full source and contract, for example `contracts/Market.sol:Market`.

## Questions to resolve

1. Are factory, account, ownership ledger, modules, targets, settlement and presentation responsibilities coherent? Identify unnecessary coupling, duplicated authority, ambiguous policy ownership or abstractions that make integration harder to reason about.
2. Derive who controls each operation, who owns each asset, who is owed each payment and which rights survive transfer, execution, cancellation or expiry. Distinguish issuer, actor, controller, closing holder, credit beneficiary and recovery beneficiary from the implemented behavior.
3. Derive conservation and liability identities for creation funding, native purchase, combined purchase and execution, operation value, refunds, donations, credits and terminal recovery. Check that participant limits and advertised economic outcomes match those identities.
4. Assess each module's complete operation and its external assumptions. Evaluate fees, royalties, capacity, custody, target consent, resource availability, returned results and the scope of any postcondition checks. Separate implementation defects from unavoidable external assumptions and product boundaries.
5. Assess whether the independent consumer can discover, authenticate, price, acquire, exercise and verify its intended resource from current contract state. Distinguish candidate enumeration from a valid economic opportunity and distinguish token ownership from remaining capability.
6. Examine immutable bindings, later module adoption, future core releases, recovery and receipt ownership. Check that replacing a deployment cannot silently change old rights or make historical evidence appear current.
7. Review code structure, identifiers, variable and parameter names, units, return values, events, errors, comments and NatSpec. Identify misleading descriptions, obsolete scaffolding, notes to self, redundant layers and current documentation that names the wrong behavior or source.

## Build and release identity

Use Foundry `1.10.1`, Solidity `0.8.30`, Prague, optimizer `200` and via IR. Verify OpenZeppelin revision `cab19933c33c2ad1d4c7a84864a3601dddfd16f3` and forge std revision `f3dae6e6ee381f25eb6a246f7da9b85c91a68219`.

After the initial source assessment, make a complete clean build with `forge build --force --build-info --sizes`. Compare the detailed compiler inventory in `docs/market/verification/release-build.json`, including its repository sources, Foundry generated sources and preprocessed test inputs. Verify their counts and identities, and distinguish repository bytes from compiler input bytes. Do not combine unrelated incremental artifacts or infer identical bytecode from unchanged artwork source alone.

Check `1.0.0` release and interface labels, full source artifact selection, current schema identifiers, ABI and ERC165 IDs, identity domains, constructor bindings and manifest provenance. Canonical schema names are `market.nft-delivery.config.1`, `market.nft-bid.config.1` and `market.reserved-operation.config.1`. Review `MARKET_COMMITMENT`, `MARKET_OFFER`, `market.module.callback`, deployment salt `market.actions.1.0.0` and environment names `MARKET_FEE_RECIPIENT` and `MARKET_SOURCE_REVISION`. Distinguish protocol identity from the separate artwork mapping `reprise-neutral-solidity-v1`.

## Validation and report

Keep validation local and proportionate to ordinary correctness questions. Inspect existing checks before selecting them. Do not access live RPC or fork chains, test live contracts or services, sign, run deployment scripts, broadcast or move assets. Do not write or execute exploit or vulnerability reproduction code. If a concern cannot be established within this scope, describe the source evidence, uncertainty and missing defensive evidence without operational misuse steps. Do not modify repository source or history.

Report the exact reviewed identities, component scope, your independent system model and findings ordered by material impact. Each finding needs a precise source reference, violated property, affected rights or value, necessary assumptions, severity rationale, confidence, recommended correction and a suitable ordinary correctness property to validate. Separate confirmed defects, unresolved concerns, accepted external assumptions and code clarity observations. State commands actually run, results and limitations. Freeze the complete independent report before any separate comparison with prior material.

## Reproducibility recipe

After the initial source model, inspect `script/market/release_evidence.py` and `docs/market/REPRODUCIBILITY.md`. Independently verify the complete standard JSON archive, the exact Forge envelope, source inventory, portable digest and source-qualified artifacts. Distinguish host-specific invocation fields from compiler content. ABI fingerprints use `market-abi-entries-1`: only the outer declarations are ordered canonically; nested parameter and tuple order remains significant. The verifier supports ordinary local native compiler replay without running a deployment script. Do not infer correctness from the published verification result; inspect the recipe and your own evidence.
