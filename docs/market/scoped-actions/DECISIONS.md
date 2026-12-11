# Owner decision: scoped action architecture

Approved December 10, 2026 in the architecture discussion following the pinned 7975940bc56bb6c048991c9a6962cb9b7ab681e8 review. This commit records the approved direction, not security certification or deployment approval. The original candidate remains intact.

- One native action type, fixed initial supply, ERC1155, consumable or reusable; no series or ordinary offer kernel in the replacement.
- Only native action IDs trade. Independent fully funded fixed-price bids; lower orders survive higher order placement and cancellation. No external NFT bids, collection bids, scheduled prices or automatic matching. Best gross order is not necessarily fillable; named alternatives remain possible.
- No open execution endpoint, including activation and recovery. The kernel constructs exact bounded static calldata from immutable terms and authenticated context. No privileged modules, runtime target selection, delegatecall, shared executor or wallet profile. Optional bounded read-only policy; external target controls its own authority.
- Exact per-unit ETH backing and execution budgets. Claim/refund independently of external target or policy. No general rescue. Historical receipts are separately claimed, never required for settlement.
- Payments: minimal isolated settled-credit vault, subject to security qualification; bid escrow and action reserves stay separate. Income and Rate use ordinary scoped actions, no special privileged execution module. Fee-policy details and reference integrations remain release gates.
- Simplify names and interfaces. Preserve old source and verification as historical, not proof of the replacement.
- Implement and qualify iteratively on this review branch. Never merge or deploy without separate authorization. No claim of airtight security based on source review or abstract models. Exact EVM validation and independent qualified review are mandatory.

See SPEC.md for the design and unresolved qualification requirements. This decision supersedes conflicting prior architecture choices for the replacement only. Any newly proposed tradeoff not explicitly approved is recorded as such; no silent change to economic guarantees.
