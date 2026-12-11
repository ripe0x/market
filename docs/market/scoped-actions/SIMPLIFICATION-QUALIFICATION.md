# Simplification adoption and full qualification

**Qualified code and reference-model revision:** `60b7dc2117c0c92ab49c509a25bbe39a9567d816`  
**All three jobs passed:** [workflow run 48805244838](https://github.com/ripe0x/market/actions/runs/48805244838), December 11, 2026.

This is the current pre-audit candidate. Earlier release preparation at cfde659 and the previous scoped implementation at e2edf07 remain historical, as do the separate controlled experiments on codex/market-simplification-experiments. No merge or public chain deployment occurred.

## Adopted decisions

All agreed functional reductions from the simplification investigation are implemented:

- Standard immutable-argument clones, with no writable configuration or mutating initializer. Original creation chain ID and issuer in immutable payload; exact creation validation. Automatic issuer nonce and listed/unlisted commitment remain; no caller salt.
- No committed target gas limit. Normal forwarding for the exact single target invocation, bounded returndata and required policy calls. Preserve separate policy/renderer/helper gas bounds and atomic failure.
- Payments deposit and withdrawal only, 850 runtime bytes. Income uses ordinary exact withdrawals; no reassign-credit path. Native settlement and reserve exits still allocate credits without recipient callbacks.
- Stable order ID on partial fill and equal-price priority; new ID on replacement. No maxGross parameter in the native buy paths; exact ETH payment, expected order identity, seller proceeds floor and transaction deadline remain. Reusable use preserves asks.
- Shared quote validation, canonical Market live status and narrow lifecycle reads. Optional policies receive action, quantity and gross for payouts; separate external royalty read. Canonical NFT policy has immutable Income address and snapshots rate only.
- Unified surrender for cancellation or expiry, independent of target/policy. Receipts keep result hashes and derive one-time claim state from supply; no receipt burn path. Constant fallback metadata; unchanged Reprise art source.
- Canonical implementation contract name Market, source-qualified path contracts/scoped/Market.sol:Market. Historical root graph remains intact. Local deployment verifier selects exact creation artifact rather than ambiguous name. No wallet-specific core dependencies, new verification registry, conditional-bid predicates, public simulation endpoint, or unrestricted execution.
- Ordinary target authorization demonstrated without any Market-specific target interface or policy.

See DECISIONS.md and API.md for semantics. Native exact funding, segregated backing and bid escrow, optional read-only policy checks, per-action locks and immutable target identity are retained. Issuers and buyers remain responsible for understanding external authority and mutable target state; frontend can simulate actual calls through RPC. No frontend implementation was modified in this contract pass.

## Qualification

Four complete qualification runs passed during integration, including the final source-name and model updates: [18](https://github.com/ripe0x/market/actions/runs/48803825701), [19](https://github.com/ripe0x/market/actions/runs/48804059131), [20](https://github.com/ripe0x/market/actions/runs/48805027459), [21](https://github.com/ripe0x/market/actions/runs/48805244838). Run 19 corrected the withdrawal test fixture's prank ordering. Run 20 renamed the core and added the Safe fork integration. Run 21 updated the abstract model for exact Income withdrawals and permanent order identity.

| Final check | Result |
| --- | --- |
| Scoped Foundry suite | 56 passed, 0 failed, 0 skipped |
| Standard stateful invariant | 128 runs, 8,192 calls, 0 unexpected reverts |
| Deep stateful invariant | 1,000 runs, 128,000 calls, 0 unexpected reverts |
| Heap comparison | 1,000 fuzz runs; existing 1,024-bid stress |
| Historical Ethereum fork | 3 passed: Opepen, Azuki, and Safe v1.4.1 |
| Golden artwork | 1,202 exact fixtures; 12 renderer tests passed |
| Signed private Anvil deployment | 7 successful transactions |
| Signed private trading lifecycle | 14 successful transactions, verified fee and direct withdrawal events, ownership and liabilities |
| Runtime readback | 10 contracts/instances; exact immutable Income and Rate ABI payload, commitment, proxy binding and core opcode checks |
| Abstract reference models | 410,000 attempted/generated cases plus 4,848 states/17,179 transitions |
| Bounded two-operation vault callback arithmetic | 28,800 cases |

The Safe test creates a new disposable one-owner wallet on the pinned historical fork (block 26,559,660), verifies deployed singleton/factory/handler code hashes, uses signed ordinary wallet transactions for create, ask, buy, transfer, bid, execution, receipt claim and transfer, surrender and withdrawal. The actual deployed Safe v1.4.1 implementation and standard compatibility fallback handler are used; no wallet adapter added. Public deployment records: https://github.com/safe-global/safe-deployments/tree/main/src/assets/v1.4.1. This establishes representative Safe compatibility, not every wallet or ERC4337 implementation.

The immutable configuration regression checks zero per-action storage writes at issuance and execution, unchanged code and commitment across chain ID changes, canonical provenance, invalid-creation rollback, noncanonical-clone rejection, high-workload invocation, insufficient-gas rollback, exact direct Income withdrawal/rejection, and permanent receipt issuance. Stateful independent ledger models now check stable order IDs, preserved reusable asks and exact credit balances.

## Measured final runtime

| Artifact | Prior qualified bytes (cfde659) | Final bytes |
| --- | ---: | ---: |
| Market | 22423 | 20587 |
| Action implementation | 9668 | 8551 |
| Payments | 1038 | 850 |
| NFTPolicy | 5354 | 5142 |
| NFTListings | 2745 | 2621 |
| FeePolicy | 2488 | 2445 |
| ScopedMetadata | 5250 | 5330 |
| RepriseRenderer (signed script build) | 18292 | 18292 |

Market runtime headroom 3,989 bytes; initcode 31,029 bytes before constructor argument. Immutable Income/Rate clones 941/877 bytes. Market creation transaction 6,637,374 gas. Signed private-chain amounts, not forecasts.

| Signed local operation | Prior run 15 gas | Final run 21 gas |
| --- | ---: | ---: |
| Atomic first NFT listing | 948389 | 722329 |
| Native purchase and exercise | 536544 | 489581 |
| Receipt claim | 109400 | 89726 |
| Rate exercise | 131841 | 82891 |
| Second listing | 894217 | 668157 |
| Bid | 232516 | 212930 |
| Accept bid | 318811 | 276202 |
| Standalone NFT exercise | 327447 | 271966 |
| Income exercise | 132018 | 88686 |
| Credit withdrawal | 36397 | 36363 |

The Income operation now transfers actual ETH, so its prior credit reassignment comparison is not identical behavior. Both lifecycle scripts preserve final sale, royalty and vault economic outcomes. Benchmark scenarios also show lower creation and repeated execution costs, though simple quote cost increases; no claim that every call improves.

## Exact evidence

Workflow artifact digests from GitHub Actions metadata (not independently downloaded in this final pass):

- Core qualification artifact [16532417721](https://github.com/ripe0x/market/actions/runs/48805244838/artifacts/16532417721), sha256:325cd6932a235dae7559b8e26f7253e3f37f50c6dc90229971fc244589d08aca. Includes exact revision, build/test/invariant/model logs, signed receipts, independently constructed immutable configuration readback, ABI and bytecode digest manifest, and lifecycle summary.
- Fork artifact [16534401620](https://github.com/ripe0x/market/actions/runs/48805244838/artifacts/16534401620), sha256:3864946b23084e1bf5013b904080d33dd3e81bb6650b80cb3d5d17052c3fb481.
- Artwork artifact [16533242013](https://github.com/ripe0x/market/actions/runs/48805244838/artifacts/16533242013), sha256:21680500b08126ba87a699605f4bc56290adcb3a0309c0444e71b995673d941b.

## Remaining release gates and limits

Independent qualified security and economic review, final production signer/role configuration and public deployment tooling, source-bound final artifact freeze and separately authorized public testnet qualification remain open. The old root graph/scripts are intentionally preserved, not the new deployment path; use the fully qualified scoped Market artifact. Local scripts remain chain-31337-only. Frontend RPC simulation and display are recommended integration behavior, not newly implemented frontend work. No formal proof of Solidity, comprehensive wallet certification, public deployment or audit clearance is claimed. External target semantics, current-state standing bids and voluntarily honored external royalties remain documented product boundaries. The shared vault only holds settled credits; the bounded model and EVM evidence are not a proof of absence of bugs. Any subsequent material source change needs fresh qualification.
