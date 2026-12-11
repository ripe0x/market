# Owner decision: scoped action architecture

Approved December 10, 2026 in the architecture discussion following the pinned 7975940bc56bb6c048991c9a6962cb9b7ab681e8 review. This commit records the approved direction, not security certification or deployment approval. The original candidate remains intact.

- One native action type, fixed initial supply, ERC1155, consumable or reusable; no series or ordinary offer kernel in the replacement.
- Only native action IDs trade. Independent fully funded fixed-price bids; lower orders survive higher order placement and cancellation. No external NFT bids, collection bids, scheduled prices or automatic matching. Best gross order is not necessarily fillable; named alternatives remain possible.
- No open execution endpoint, including activation and recovery. The kernel constructs exact bounded static calldata from immutable terms and authenticated context. No privileged modules, runtime target selection, delegatecall, shared executor or wallet profile. Optional bounded read-only policy; external target controls its own authority.
- Exact per-unit ETH backing and execution budgets. Claim/refund independently of external target or policy. No general rescue. Historical receipts are separately claimed, never required for settlement.
- Payments: minimal isolated settled-credit vault, subject to security qualification; bid escrow and action reserves stay separate. Income and Rate use ordinary scoped actions, no special privileged execution module. Fee-policy details and reference integrations remain release gates.
- Simplify names and interfaces. Preserve old source and verification as historical, not proof of the replacement.
- Implement and qualify iteratively on this review branch. Never merge or deploy without separate authorization. No claim of airtight security based on source review or abstract models. Exact EVM validation and independent qualified review are mandatory.

See scoped-actions/SPEC.md for the original design and unresolved qualification requirements. This decision supersedes conflicting prior architecture choices for the replacement only. Any newly proposed tradeoff not explicitly approved is recorded as such; no silent change to economic guarantees.

## Approved simplification adoption, December 11, 2026

The owner approved implementation of both measured alternatives and asked that the other agreed reductions be incorporated. The experimental evidence is at commit bcc3c1600aa6ae9bb5cb9f793042ecfdbd7e1034 on codex/market-simplification-experiments; the earlier qualified graph remains available at cfde659 and e2edf07.

- Action configuration is ABI-encoded into fixed OpenZeppelin immutable-argument clone bytecode, including original creation chain ID and issuer. No writable configuration or mutating initializer. Validation before mint, factory provenance and existing CREATE2 issuer nonce and listed/unlisted address separation remain. No user salt.
- Target calls use ordinary EVM forwarding, with strict bounded returndata. Required policy and metadata gas bounds, code identity, native funding, and per-ID locks remain. The NFT listing helper retains its own bounded transfer.
- Payments supports deposit and beneficiary-controlled withdrawal only. Income invokes withdraw with an exact selected amount. Direct withdrawal may fail when its chosen recipient refuses ETH; native trading settlement and reserve refunds still allocate credits without callbacks.
- Order IDs are assigned on creation/replacement, stable across partial fills and the equal-price priority key. The buyer commits exact msg.value; remove redundant maxGross from core buy paths. Retain minimum seller net and transaction deadline. Reusable exercise leaves asks intact.
- Optional policy payout reads take action, quantity and gross only. Canonical NFT policy binds fixed Income address at deployment and snapshots rate only. Keep required royalty and outcome checks.
- Unify native cancellation/expiry claims as surrender, derive one-time receipt claim state from receipt supply, retain source/holder/beneficiary/quantity/result hash. Constant fallback URI in core; artwork unchanged.
- Shared quote checks, single lifecycle authority, narrow lifecycle reads and no custom encoding or new wallet-specific infrastructure.

No merge, real funds or public deployment authorized. The complete implementation must pass new source-bound qualification and independent review. Any incomplete release tooling or compatibility work is tracked explicitly rather than silently dropped.

## Canonical release preparation

The owner requested completion of the reconciled checklist. Move the accepted implementation, examples and tests into their canonical paths. Preserve the exact pre-cutover tree at 378901aa3ffa42ea50960521c2558f42e30a92a7 on archive/market-before-canonical-cutover. The new source needs fresh qualification. No change to the agreed native protocol semantics is intended by the relocation. The former scoped design and qualification documents remain historical under scoped-actions/. Public deployment, signer configuration and independent audit approval remain separate.
