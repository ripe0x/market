# Scoped Market: implementation and qualification record

**Current qualification:** [SIMPLIFICATION-QUALIFICATION.md](SIMPLIFICATION-QUALIFICATION.md) records the adopted reductions and green run 21 at `60b7dc2117c0c92ab49c509a25bbe39a9567d816`. Earlier records below are historical; use the current [API](API.md) and [decisions](DECISIONS.md).

**Latest pre-audit qualification:** [RELEASE-PREP.md](RELEASE-PREP.md), exact tested revision `cfde65932ae619f14de24b7d9427c848df5fbe60`, successful run 15. See [API](API.md), [independent review instructions](AUDIT.md) and [artifact hashes](qualification-run15.json). The remainder of this file is the historical run-8 prototype record; later fixes, tests and limits are in the new qualification record.

## Verdict, December 10–11, 2026

**The replacement prototype is implemented, published, and passes its eighth qualification run. It is not yet a publicly deployable or independently audited release.**

Baseline preserved: `7975940bc56bb6c048991c9a6962cb9b7ab681e8` on `codex/market-native-fee-rights`.
Owner-approved direction recorded at `cc01a3d95582a8565b433924aadf27526ffe2283`.
Exact qualified revision: [`31a19469c0c2412b2ff755709ac67d9fbe958c8f`](https://github.com/ripe0x/market/commit/31a19469c0c2412b2ff755709ac67d9fbe958c8f).
[Successful run 48682804583, both jobs](https://github.com/ripe0x/market/actions/runs/48682804583).

The replacement resides in `contracts/scoped/`. The previous candidate, its sources and its deployment scripts are intentionally retained for comparison and must not be confused with this graph. No mainnet or public testnet broadcasts, real assets, merges or production credentials were used.

## Implementation

- One `ScopedMarket` ERC1155 ledger and one fixed EIP1167 `Action` implementation. Fixed positive supply, consumable or reusable; execution only by actual holders. Issuer-bound CREATE2 prediction commits initial owner, issuer, full spec hash and per-issuer nonce. No runtime open call, privileged module, wallet execution profile or separate series/offer account.
- At most eight committed 32-byte calldata words; only fixed constants, authenticated context or one range-bounded unsigned scalar. One internal CALL with exact quantity-scaled ETH; bounded target gas and returndata. Runtime target and policy code hashes checked. Optional policies execute through bounded STATICCALL.
- Native asks and independently funded fixed-price bids on existing live action IDs. Indexed min/max heaps, monotonic revisions, partial fills, deterministic ties, direct best gross unit price and bounded pages. Outbid orders retain escrow; cancel does not affect another bidder. Named fills can bypass a rejecting best bidder.
- Exact backing funding, unit-specific burn/refund, fixed surplus destination. Action backing, Market bid escrow and Payments settled credits are disjoint. No open rescue, no target callback needed for native claims, no implicit access to other holders or their funds.
- NFTPolicy is a read-only template/custody verifier and fee/royalty policy for the same executor, not a privileged execution module. FeePolicy issues Income and Rate as ordinary reusable actions. Existing NFT fee snapshots remain fixed; the maximum future fee rate is 100 basis points.
- Separate optional receipts record successful consumable use; receiver failure cannot block exercise. ScopedMetadata binds unchanged RepriseRenderer source and preserves the original unique action art seed, with bounded fallback independent of economic settlement.
- External examples demonstrate reserved mints and reusable artwork permissions through the same implementation, including target-side grant reconciliation. MintBuyer discovers and purchases a known resource without offchain order payloads.

## Review and attack passes

| Angle | Enforced boundary and exercised failure |
| --- | --- |
| Invocation authority | Exact target, selector, words, value, holder and quantity; forbidden arbitrary execution entry point absent; malformed or failed invocation reverts. External forwarder cannot use NFT approval granted to an Action. |
| Issuance | Different issuer cannot take a predicted canonical address; implementation initialization locked. |
| Ownership | Actual holder required for exercise, asks and cancellation; ERC1155 operator approval only transfers; duplicate batch IDs and zero transfers preserve order/supply consistency. |
| Reentry | Per-ID locks encompass mint, purchase, execution and receiver hooks; exact internal transition consumed before acceptance callback. Independent action composition remains possible. |
| Accounting | Two separate modeled ledgers compare supply, orders, backing, escrow and credits. Refund recipient fixed or authenticated holder. Unsolicited ETH does not enlarge execution budget. Withdraw debits before receiver callback. |
| Target and policy | Required false or failing checks roll back; policy cannot mutate via STATICCALL, allocate more than gross, or block independently authorized reserve recovery. Hostile returndata bounded. |
| Market liveness | Rejected highest-bid recipient cannot block named alternative; stale revisions reject partial fills; lower bids recover priority when top cancels; 1,024-order stress and independent heap reference. |
| Artwork | Immutable renderer/code-hash binding; malformed return fallback; economic operations independent of renderer; historical receipt identity checked. |
| Deployment | Actual private-chain receipts, fixed binding and role readback; top-level creation bytecode compared to isolated script compilation; runtime compared except immutable fields, whose expected bindings are checked through getters; exact clone bytecode compared. Scan core implementation/market/vault executable bytecode for CALLCODE, DELEGATECALL, SELFDESTRUCT (excluding PUSH data and metadata). Clones themselves use the fixed EIP1167 DELEGATECALL. |

## Reproducible evidence

Foundry v1.10.1; compiler and dependency configuration in the checked-out repository. Workflow `.github/workflows/scoped-market.yml` runs model, build, focused tests, independent deep invariant profile, private signed Anvil script and mainnet fork tests. Test and script compilation use separate output/cache directories for exact artifact checks. See the successful workflow's logs and uploaded evidence.

| Qualification | Result at exact revision |
| --- | --- |
| Scoped Foundry suite | 30 passed, 0 failed, 0 skipped |
| Heap fuzz test | 1,000 runs |
| Standard stateful invariant | 128 runs, 8,192 calls, 0 reverts |
| Deep stateful invariant | 1,000 runs, 128,000 calls, 0 reverts |
| Abstract finite state exploration | 4,848 states, 17,179 transitions, depth 7 |
| Other reference models | 410,000 attempted operations/generated cases across four campaigns |
| Real collection fork | 2 passed, Opepen ask/exercise and Azuki native action bid/exercise, historical block 26,559,660 |
| Private local deployment | 6 successful signed transactions, 9 runtime readbacks including two exact clones |
| 1,024-order book | 17,707 gas warm root read, 378,252 final insert, 357,710 root cancel; in-test measurements, not cold standalone mainnet costs |

Runtime sizes in signed local readback (bytes): ScopedMarket 22,838; Action 10,120; Payments 1,038; FeePolicy 2,488; NFTPolicy 5,209; ScopedMetadata 5,250; RepriseRenderer 18,445; each role clone 45. Market runtime margin 1,738 bytes under EIP170. Largest creation transaction 7,526,961 gas (Market, including factory-created implementations). Renderer transaction 4,039,258 gas. Other signed transaction gas 1,195,895; 617,459; 1,023,207; 1,186,540. Local measurements are not estimates of actual mainnet cost.

Run history: [1](https://github.com/ripe0x/market/actions/runs/48679957805) passed initial 11 tests; [2](https://github.com/ripe0x/market/actions/runs/48680577584) passed 19 tests; [3](https://github.com/ripe0x/market/actions/runs/48680857537) exposed an expiry fixture using a cached timestamp after warp; [4](https://github.com/ripe0x/market/actions/runs/48681305224) passed 23 tests and deep campaign after correction; [5](https://github.com/ripe0x/market/actions/runs/48681523683) exposed an invalid Yul numeric literal in metadata test; [6](https://github.com/ripe0x/market/actions/runs/48681989704) passed 25 tests and fork cases, signed receipts succeeded but contract-name annotations broke the readback; [7](https://github.com/ripe0x/market/actions/runs/48682500496) passed 30 tests, invariant and fork, signed receipts succeeded but artifact comparison rejected different compilation output; [8](https://github.com/ripe0x/market/actions/runs/48682804583) passed all stages with clean isolated script artifacts and actual receipt addresses. Earlier failed runs are retained, not counted as successful qualification.

## Explicit limitations and implementation decisions

1. Code hash pins runtime, not mutable dependencies, proxy storage, an external permission's future validity, or arbitrary target semantics. A selector is not an ABI proof. Optional policy may be wrong or lie. Market promises constrained direct invocation and ledger accounting, not arbitrary external outcomes.
2. A best order is a gross price record, not a fillability guarantee; pages are heap snapshots, not price-sorted or revision-stable. Unconditional bids buy the current permission, not a frozen snapshot of uncollected fees or target state. Expired/exhausted bids remain independently cancelable.
3. Canonical Action accounts are disallowed as direct native token recipients or traders; ordinary contracts and smart wallets are supported. This reduces accidental recursive authority/custody but is not a guarantee against pre-funding predicted addresses or unsolicited transfers. No universal asset rescue; avoid sending unrelated assets or credits to accounts lacking an appropriate exit. Forced ETH at Market/Payments is outside accounted liabilities. A failed or changed external NFT target can prevent NFT recovery even though native ETH claims remain independent.
4. Shared Payments custody is only settled ETH; this concentrates the settled-credit trust boundary and merits separate audit. Transfers of Income control convey its current collected/uncollected credit entitlement, not someone else's credits. Direct credit withdrawal is beneficiary controlled.
5. Exact payment required; no overpayment convenience. Expired unit claims are transferable. Receipts have a distinct ID, retain unique art seed and are transferable but are outside native action trading. Native NFT royalties remain strict and capped; ERC2981 advertisement on the replacement ERC1155 collection itself is not implemented. The canonical NFT policy requires a perpetual consumable NFT action with recovery by exercise, and no separate cancellation path; generic policies can omit fees. These are specific scope/economic differences to explicitly accept before cutover. The example MintBuyer is an integration demonstration, not a complete user-facing wallet or receipt recovery router.
6. Full historical suite and 1,202 golden artwork cases were not rerun for this new graph. The previous suite is evidence for the old implementation only. The new renderer path is covered by focused art binding and fallback tests, not an independent complete golden parity qualification.
7. The caps in Action/Bounded (word/config lengths, call/return limits, policy gas) are measured prototype defaults, not independently audited production constants. Runtime headroom is limited. No formal proof, independent qualified security audit, comprehensive smart wallet integration or public chain rehearsal is claimed.

## Release gates (still open)

- Explicitly review and accept the listed product/economic differences and residual limitations; qualify targeted custody/credit exits and ERC2981 compatibility.
- Independent qualified source and artifact security review, including malicious/nonstandard target semantics, CREATE2 pre-funding, shared settled-credit custody, cross-ID composition, heap griefing and lifecycle liveness. Add formal or symbolic checks where appropriate and rerun after every change.
- Freeze replacement ABI, names, dependency/source-qualified artifacts and production gas caps. Complete broader regression and golden art parity, public testnet deployment/readback with approved wallets, and final release documentation. Do not run the retained old deployment script as if it deployed this architecture.
- Merge, public testnet and mainnet deployment only with separately authorized procedure. A green CI run is necessary evidence, not a safety guarantee.

The original candidate is intact. Continue review from this exact tested revision and this record, not a claim of airtight security.
