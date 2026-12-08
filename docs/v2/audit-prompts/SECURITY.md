# Independent Daybreak Blue security review

## 1. Assignment and source identity

Conduct an independent security review of `ripe0x/market`, branch `codex/immutable-market-v2`, at commit `a96d222797aef107594dd97e744b83b8be23a21c`. Start in a fresh Daybreak Blue session with no prior conversation, reviewer conclusions, or findings. Obtain an isolated checkout of the exact commit and record its full SHA, dependency revisions, compiler configuration, and working tree state. The commit is authoritative if the branch moves. Explain any missing source or unavailable dependency before drawing conclusions about that area. This assignment requests analysis and a report. It does not authorize implementation changes or a deployment.

## 2. Preserve an independent first assessment

Keep this audit separate from the economic audit. Do not share findings or read the other auditor's report until both final reports are complete. Disclose any unavoidable exposure to earlier conclusions.

Begin with production source and the build configuration. Follow necessary repository operating instructions without importing previous audit conclusions. Until your final report is complete, do not read prior audit reports, pull request conversations, `STATUS` or `DECISIONS` documents, or old adversarial tests. Do not search for earlier findings. Derive the trust model, invariants, and concerns yourself. Record a provisional assessment, including unresolved questions, before reading current V2 technical tests and documentation. Label later evidence and any resulting changes of opinion so the final report preserves what you concluded independently.

## 3. Establish the complete production scope

Trace the complete V2 production graph through `src/v2`, `actions/v2`, `periphery/v2`, and `script/v2`, following every reachable shared dependency and relevant interface. Include `MarketV2`, `ActionAccountV2`, `PayoutRelay`, `BoundedCall`, all first party modules and their bases, the metadata adapter, `IAddressArtworkV2`, and `periphery/RepriseRenderer.sol`. Review deployment configuration and the dependencies actually used by this graph. Distinguish reachable release code from retained historical implementations. Do not assume the system's scope ends at NFT trading: assess reserved operations, general execution interfaces, and the guarantees available when a third party supplies a module.

Include the reservation interfaces and helper in `reservations/`, `reservations/v2/IReservedActionDiscovery.sol`, and both shipped examples in `examples/v2/`. Review the examples as integrations with their own trust boundaries, and distinguish them from contracts in the default deployment graph.

## 4. Derive authority and lifecycle guarantees

Build a concise map of actors, assets, permissions, state transitions, and external trust boundaries. Determine what is immutable, who can select dependencies, and which commitments users can verify. Examine issuance, initialization, ownership transfer, approvals, controller changes, execution, cancellation, expiry, terminal states, receipt ownership, and recovery. Check authorization at each transition and explain distinctions among issuer, holder, controller, beneficiary, module, and external target. Assess account isolation, implementation identity, module binding, and whether one account's callbacks or state can affect another. State explicitly which protections the kernel enforces and which depend on module behavior or user consent.

## 5. Examine composition and asset accounting

Review every external interaction for the trust it introduces, including token transfers, receiver callbacks, module hooks, royalties, payout recipients, renderer calls, and generic target execution. Assess state consistency across callbacks, partial progress, failures, repeated operations, and role overlap. Derive accounting invariants for available capital, collateral, reserved funds, credits, liabilities, and recoverable balances. Follow asset ownership through the entire lifecycle, including unsuccessful operations and cleanup. Check whether accounting assumptions remain valid when callers or recipients share roles, tokens behave unusually, or a module provides inaccurate information. Describe the supported assumptions and the consequences when they do not hold.

## 6. Assess availability and bounded reads

Inspect loops, memory allocation, return data handling, decoding, pagination, and caller supplied sizes. Determine whether external reads and callbacks have appropriate resource limits and whether failure can obstruct unrelated accounts or economic operations. Review metadata and artwork boundaries, output validity, deterministic address inputs, immutable renderer binding, and fallback behavior when rendering fails or resources are insufficient. Separate a demonstrated bound from a sampled measurement. Examine the treatment of stale queries, expired offers, unsupported interfaces, and incomplete discovery results. Explain material limitations for callers without assuming that every external dependency is cooperative.

## 7. Review deployment and release provenance

Inspect deployment scripts as source. Check constructor arguments, deterministic address derivation, dependency binding, interface checks, configuration validation, source revision records, bytecode identity, and release manifests. Determine whether the documented release can be associated with the reviewed source and pinned build inputs. Assess what happens when an expected deployment address already contains code. Distinguish script assumptions from checks performed onchain. Identify any mutable authority or upgrade mechanism that conflicts with the actual V2 architecture. Do not execute broadcasts, sign transactions, access credentials, probe live deployments, or perform any operation against an external target.

## 8. Perform a thorough code clarity and currentness pass

Review the release surface for organization, separation of responsibilities, duplicated logic, unnecessary indirection, dead code, ambiguous names, and inconsistent conventions. Examine variables, parameters, return values, units, limits, enum meanings, and role terminology. Check comments and NatSpec against actual control flow, especially authority, asset accounting, lifecycle guarantees, and failure behavior. Identify stale version concepts, obsolete deployment instructions, broken references, unfinished notes to self, TODOs, and misleading claims. Explain the concrete maintenance or integration consequence of each issue. Respect intentional historical archives and immutable artwork handoffs; flag misleading links or current claims rather than proposing deletion or rewriting of preserved references.

## 9. Use later evidence carefully

After recording the provisional assessment, read current V2 tests and relevant architecture, module, deployment, and renderer documentation. Compare claimed guarantees with implementation and coverage. Record contradictions, omitted assumptions, untested boundaries, and missing benign invariant checks. Prior audit conclusions remain excluded through completion of the final report. Reconciliation belongs to a separate task after both independent reports are final. Use only local defensive analysis and ordinary checks of expected behavior. Do not construct exploit payloads, reproduce live vulnerabilities, conduct live probing, or perform unauthorized operations. Do not modify implementation or repository files, publish comments, open issues, or claim that this review certifies the system.

## 10. Deliver an evidence based report

Lead with the reviewed commit, scope, method, limitations, and substantive conclusions. For each finding, provide severity, confidence, affected files and functions, precise source evidence, relevant assumptions, violated invariant or misleading claim, consequence, and a practical remediation direction. Distinguish confirmed flaws, plausible concerns needing evidence, intentional design tradeoffs, and clarity or maintenance issues. Include a coverage matrix for the production graph, an inventory of external trust assumptions, and prioritized gaps for benign invariant tests. Report meaningful strengths when supported by the source. State what you could not establish and avoid equating passing tests, a clean review, or historical audit claims with a guarantee of security.
