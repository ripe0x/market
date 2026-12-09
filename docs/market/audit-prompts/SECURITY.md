# Independent security review of Market

Conduct an independent defensive security and code quality assessment of Market's first canonical release, `1.0.0`. Start in a fresh session without the implementation conversation, prior findings or another reviewer's report. Assess supplied source and its stated deployment graph. This assignment requests analysis and reporting, not implementation changes.

## Exact source

Repository: [ripe0x/market](https://github.com/ripe0x/market)

Audit snapshot: `0a33221f986c96d1e70847baf6399226d17fecc5`

Audit root tree: `d3d72324501779c24397284e60a0421d9c682c87`

Implementation source commit: `58a03e808a9b6e256af3f72f6f89f3083e8f51d1`

Implementation root tree: `b8764717da16c512148ad2c7a73b45b131d181b7`

Verify these commit and root tree identities in an isolated checkout. Record working tree state, compiler settings and dependency revisions. Confirm that compiled source and build inputs in the audit snapshot match the implementation source commit. Resolve or disclose differences before relying on published artifacts. Branch names are informational.

## Independent source assessment

Read production source and build configuration before tests or technical documentation. Record your own component model, trust boundaries, protected assets, authority rules, state transitions, invariants and external assumptions.

After that record exists, inspect relevant tests and current architecture, module, specification and deployment documents for coverage and consistency. Do not read `AUDIT-REMEDIATION.md`, `AUDIT-CLOSURE.md`, `verification/closure-review.md`, `verification/validation.json`, `verification/validation-logs.json.gz`, `STATUS.md`, `DECISIONS.md`, `HISTORY.md`, archived material or prior reports until the final independent report is complete and frozen. Any subsequent comparison is a separate addendum that preserves that report. Disclose unavoidable earlier exposure.

## Complete scope

Review `contracts/` in full: factory and ownership ledger, fixed account implementation, payout relay, bounded calls, common interfaces and types, action modules, reservation execution and consent interfaces, discovery and target helpers, and metadata adapters. Follow all production imports and actual deployment dependencies, including `periphery/RepriseRenderer.sol` and the pinned library implementations.

Include both `examples/market/` integrations and statically inspect all `script/market/` sources. Review `test/market/` only after recording the source model. The copied canonical reservation execution interface must be assessed at its actual path. Shared Reprise and Score artwork sources and original handoffs must remain unchanged; default Reprise deployment and optional Score compatibility are distinct scopes.

Historical source remains under root directories and shares names including `Market`, `ReservedAction`, `ActionBase` and `ActionsRenderer`. Select artifacts by full source and contract, such as `contracts/Market.sol:Market`, or verified compiler `compilationTarget`. Do not use a basename as release provenance.

## Security questions

1. Derive who can perform each privileged state transition and how that authority is authenticated. Examine canonical account membership, module binding, caller and actor identity, ownership changes, creation, activation, execution, release, closure and receipt handling.
2. Assess callback context, phase boundaries, per account isolation, composition and external calls. Determine whether the implemented state and authority rules remain coherent throughout permitted callbacks and ordinary integration flows.
3. Derive accounting and asset custody invariants. Check protected liabilities, acquisition reservations, module spending authority, payment destinations, terminal recovery and token transfer semantics. Treat an external success flag or event as evidence only of what the source actually verifies.
4. Review module and target assumptions, including permissions, approvals, reservation consent, operation commitments, code identity, proxy or storage mutability and current resource state. Distinguish properties enforced by Market from properties delegated to external contracts.
5. Assess availability and bounded reads: gas allowances, returned data, ABI decoding, fallback behavior, pagination, external royalty and ownership queries, and presentation independence from required economic operations. State what the local source can establish and what depends on a particular integration.
6. Check lifecycle integrity across creation, ownership change, partial execution, completion, cancellation, expiry, release and withdrawal. Evaluate whether immutable commitments, provenance and historical receipt semantics remain consistent.
7. Review deployment source, constructor configuration, immutable bindings, interface and schema checks, current manifest identity, and the distinction between local evidence and an actual public deployment.
8. Examine code structure, names, variable and parameter meaning, units, events, errors, NatSpec and comments. Identify misleading claims, outdated references, temporary scaffolding, notes to self, duplicate logic and unnecessary complexity that impairs defensive review.

## Compiler and release evidence

Use Foundry `1.10.1`, Solidity `0.8.30`, Prague, optimizer `200` and via IR. Verify OpenZeppelin `cab19933c33c2ad1d4c7a84864a3601dddfd16f3` and forge std `f3dae6e6ee381f25eb6a246f7da9b85c91a68219`.

After the initial source model, perform a complete clean build with `forge build --force --build-info --sizes`. Check `docs/market/verification/release-build.json` against actual compiler inputs, verifying counts and identities for repository sources, Foundry generated sources and preprocessed test inputs. Distinguish repository bytes from compiler input bytes. Use coherent artifacts for code sizes, hashes and supplied deterministic address comparisons. Unchanged artwork source alone is insufficient to establish artifact identity.

Verify canonical release and interface version `1.0.0`, current ABI and ERC165 IDs, schemas `market.nft-delivery.config.1`, `market.nft-bid.config.1` and `market.reserved-operation.config.1`, domains `MARKET_COMMITMENT`, `MARKET_OFFER` and `market.module.callback`, deployment salt `market.actions.1.0.0`, and environment variables `MARKET_FEE_RECIPIENT` and `MARKET_SOURCE_REVISION`. Keep artwork identity `reprise-neutral-solidity-v1` separate. Treat old addresses, build records and review results as historical.

## Validation boundaries and report

Use source assessment and ordinary local correctness checks. Inspect existing checks before choosing appropriate ones. Do not access live RPC or fork chains, test live contracts or services, sign, execute deployment scripts, broadcast or move assets. Do not write or execute exploit or vulnerability reproduction code, or provide operational misuse instructions. If permitted evidence cannot establish a concern, report the source evidence, assumptions and uncertainty. Do not modify repository source or history.

Deliver exact reviewed identities, scope, your independent security model and findings ordered by material risk. Each finding needs precise source references, the affected invariant or authority boundary, necessary assumptions, impact, severity rationale, confidence, remediation direction and an ordinary correctness property to verify. Distinguish demonstrated source contradictions from unresolved concerns, external assumptions and clarity observations. List actual local checks and limitations. Freeze the complete independent report before any separate comparison with prior material and disclose resulting changes in an addendum.

## Reproducibility recipe

After the initial source model, inspect `script/market/release_evidence.py` and `docs/market/REPRODUCIBILITY.md`. Independently verify the complete standard JSON archive, the exact Forge envelope, source inventory, portable digest and source-qualified artifacts. Distinguish host-specific invocation fields from compiler content. ABI fingerprints use `market-abi-entries-1`: only the outer declarations are ordered canonically; nested parameter and tuple order remains significant. The verifier supports ordinary local native compiler replay without running a deployment script. Do not infer correctness from the published verification result; inspect the recipe and your own evidence.
