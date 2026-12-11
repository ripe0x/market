# Market v1 — decision reconciliation and completion record

**Review date:** December 11, 2026  
**Repository:** `ripe0x/market` · `codex/market-scoped-actions`  
**Qualified source:** `60b7dc2117c0c92ab49c509a25bbe39a9567d816`  
**Branch head reviewed:** `4f0c43b48e1c08e6d28c11fe7da6213800ae95a9`  
**Qualification:** [Run 21, all three jobs successful](https://github.com/ripe0x/market/actions/runs/48805244838)

## 1. Conclusion

The agreed functional architecture and simplification decisions are represented in the replacement contracts. I found no omitted major functional reduction from the final approved list. The implementation is a tested pre-audit candidate, not a completed Market 1.0.0 production release.

The remaining work is more substantial than the last completion summary implied: canonical repository cutover, production deployment tooling, frontend integration, focused assurance work, independent review, final release freeze and public rehearsal. The previous recommendation to formally verify Payments has not been satisfied by the abstract and EVM tests alone. Representative Safe compatibility is demonstrated; ERC4337 compatibility is not separately qualified.

This is a reconciliation of the discussion, the owner requirements, the actual source, tests, deployment verifier and CI logs. It is not a new independent security audit or a new test run. The qualified source and reviewed head differ only by documentation and the saved validation log. Historical results are not attributed to the replacement.

**Status key:** Implemented = present in the inspected code, with relevant existing evidence; Retained = considered and deliberately kept; Excluded = deliberately outside the chosen scope; Partial = some work done, but the stated objective remains incomplete; Open = outstanding. An implemented decision is not automatically an audited guarantee.

## 2. The architecture we agreed on

Market is a permissionless, immutable protocol for trading the right to perform a committed onchain operation. It guarantees native ownership, authorization, exact committed invocation and native financial accounting. External applications define their own semantics, permissions and backing. Issuers must establish and accurately describe those permissions; buyers must evaluate them. Market does not certify arbitrary external code or promise that a permission will remain economically valuable.

| Component | Final responsibility |
| --- | --- |
| Market | Factory, ERC1155 ownership and supply, lifecycle authorization, independent native asks/bids, settlement. |
| Action | Isolated address containing immutable operation terms and its declared ETH backing; only Market invokes its narrow execution and refund methods. |
| Payments | Already settled ETH credits; deposits and beneficiary-controlled withdrawals only. |
| Optional policy | Read-only validation, backing, outcome checks and sale economics. No execution privilege. |
| Application / periphery | Target authority, NFT issuance helper, fee roles, artwork, wallets, frontend simulation and resource discovery where application-specific. |

The replacement removes separate unique/series/offer execution kernels and privileged execution modules. A fixed proxy delegates to one immutable Action implementation. That fixed delegation is not a caller-selectable delegatecall facility. New rule versions require new deployments; existing accounts never switch automatically.

## 3. Decision ledger — ownership, issuance and execution

| ID | Decision and rationale | Status and actual behavior |
| --- | --- | --- |
| A01 | One native action primitive, ERC1155 rather than parallel ERC721 and quantity kernels. Supply one and many should use the same model. | Implemented. Positive fixed initial supply, address-derived ID, consumable or reusable, bounded units per invocation. Reserved-mint and artwork integrations use the same executor. |
| A02 | Ownership is distinct from the execution address. Acquiring, listing or transferring a permission alone must not invoke its target. | Implemented. The canonical ledger determines the holder; separate execute and buyAndExecute paths. |
| A03 | Actual holder controls exercise, listings and surrender. ERC1155 operator approval is transfer authority only. | Implemented. Standard transfer authorization; explicit holder checks for native lifecycle. Wallets call as themselves. |
| A04 | No open calls, arbitrary runtime target/calldata, privileged module, shared executor, generic activation/recovery call or protocol wallet profile. | Implemented. One committed target, selector and exact bounded word template; narrow Market-only methods. The fixed minimal proxy uses only its committed implementation. |
| A05 | Permit useful authenticated inputs without a general interpreter. | Implemented. Up to eight 32-byte words: Fixed, Self, Holder, Beneficiary, Units, Number. At most one bounded numeric input. No stored hasNumber flag; zero bounds when absent. This constrains bytes, not arbitrary ABI semantics. |
| A06 | Bind operation and policy code identity without creating a universal security certification system. | Retained. Runtime hashes, nonempty code and rejection of EIP7702 designations; these do not freeze proxy dependencies or mutable external state. |
| A07 | Make Action configuration genuinely immutable using the existing OpenZeppelin library, not custom encoding. | Implemented. ABI-encoded issuer, creation chain ID and Spec appended to clone runtime. Creation validation precedes mint; no mutable initializer or writable configuration. Commitment derived from payload. |
| A08 | Keep simple create(spec, owner); no issuer-selected salt. | Implemented. Internal per-issuer nonce with CREATE2. Prediction binds issuer, initial owner, full terms and chain; listed prediction additionally binds initial price and minimum net. |
| A09 | Keep atomic initial issuance/listing and safe predictable identity. | Implemented. createAndAsk; separate listed/unlisted address domains; NFTListings helper transfers exact NFT to predicted account and rolls back if issuance/listing fails. Initial issuer sets terms only for freshly minted units. Generic third-party initial issuance does not require a recipient signature; helper authenticates caller/owner. |
| A10 | Remove issuer-selected target gas ceiling; rely on the transaction and EVM. | Implemented after comparative experiments. Ordinary forwarding, maximum 4,096 bytes returned for committed invocation, required postconditions and atomic rollback retained. Read-only policy, metadata and optional helper calls remain bounded. |
| A11 | No global execution lock; preserve independent composition. | Implemented. Per-ID locks cover native changes and receiver hooks. Private native ERC1155 balance updates replace temporary transition/bypass state. Independent cross-ID calls remain possible. |
| A12 | Lifecycle authority should be canonical and unnecessary reads/state eliminated. | Implemented. Market.live is canonical; narrow Action lifecycle methods expose expiry, consumability and surrender eligibility. Quote checks shared. Some getters still decode the full immutable payload; no claim of optimal gas on every read. |

**Source evidence:** [Action](https://github.com/ripe0x/market/blob/60b7dc2117c0c92ab49c509a25bbe39a9567d816/contracts/scoped/Action.sol), [Market](https://github.com/ripe0x/market/blob/60b7dc2117c0c92ab49c509a25bbe39a9567d816/contracts/scoped/Market.sol), [Types](https://github.com/ripe0x/market/blob/60b7dc2117c0c92ab49c509a25bbe39a9567d816/contracts/scoped/Types.sol), [Bounded](https://github.com/ripe0x/market/blob/60b7dc2117c0c92ab49c509a25bbe39a9567d816/contracts/scoped/Bounded.sol). Tests: Simplification, Ledger, Isolation, Adversarial, Release and ScopedMarket.

## 4. Decision ledger — capital and recovery

| ID | Decision | Status and actual behavior |
| --- | --- | --- |
| C01 | Preserve native ETH backing; do not push custody accounting into every target. | Retained. Three independent terms: backingPerUnit, backingSpentPerUnit, valuePerUnit. Exact issuance and execution funding. A reusable action cannot spend protected backing. |
| C02 | Separate liabilities: action reserve, bid escrow and settled credits. | Implemented. Separate accounts/ledgers; no permission to spend one class to cover another. Aggregate credit and bid-escrow counters retained. |
| C03 | Keep fixed or holder-at-burn refund recipient; no implicit free-capital spending. | Implemented. Released backing minus spent portion goes to committed refund rule. Fixed issuer collateral cannot be taken merely by buying and surrendering. |
| C04 | Unify cancellation and expired claims. Independent native exit, even if target or policy fails. | Implemented. surrender(id,q) burns actual holder's units if cancelable or expired. Positive backing needs an exit at creation. Expiry is exclusive for execution; expired claims remain transferable. |
| C05 | Recover only unallocated ETH to the fixed surplus recipient. No general-purpose rescue. | Implemented. sweepSurplus credits balance above live reserves. Unrelated ERC20/NFT/credit deposits may be stranded; fixed surplus rules do not change with ownership. |
| C06 | Keep the shared vault deliberately tiny; remove moveAllCredit. | Implemented. Payments has depositFor and withdraw as its two financial transitions, creditOf and totalCredits as reads. Debits use actual credited caller and precede payment callback. No admin, allowance, arbitrary credit reassignment or third-party release path. |
| C07 | Settlement should not depend on unrelated recipients accepting ETH. | Implemented. Sales, royalty allocations, bid cancellation and reserve refunds create credits without recipient callbacks. An explicitly requested withdrawal can revert if its chosen recipient refuses ETH. |
| C08 | Verify shared custody deeply, including the proposed formal accounting/authorization check. | Partial. Independent arithmetic models, stateful EVM invariants, withdrawal reentry and rejecting-recipient regressions passed. No formal proof or independent audit of the vault has been completed. |

Native accounting for q units: caller funding = q × (valuePerUnit − backingSpentPerUnit). A consumable use releases q × backingPerUnit, spends the committed contribution and credits the remainder. After use or surrender, the account must retain at least outstanding supply × backingPerUnit. Outstanding bids must remain fully funded and settled vault cash must cover total beneficiary credits. Forced ETH is outside liabilities. These are enforced design properties with tested evidence, not a mathematical proof of the entire Solidity implementation.

**Source evidence:** [Payments](https://github.com/ripe0x/market/blob/60b7dc2117c0c92ab49c509a25bbe39a9567d816/contracts/scoped/Payments.sol), Action.perform/refund/sweepSurplus, Market.surrender/cancelBid/_creditSale; tests ScopedMarket, Invariant, Adversarial, Simplification and Release. The actual reference model now uses exact Income withdrawals rather than credit reassignment.

## 5. Decision ledger — native exchange

| ID | Decision | Status and actual behavior |
| --- | --- | --- |
| T01 | Trade only existing native action IDs. Remove external NFT/collection bids and separate offer accounts. | Implemented. No schedule-based orders, automatic matching or external-asset settlement in replacement core. |
| T02 | Independent fully funded bids. A higher bid must not erase lower liquidity. | Implemented. One order per bidder per action, exact escrow; cancel only own remainder; named lower bids remain fillable if the top bidder rejects receipt. |
| T03 | Preserve onchain best gross ask/bid and bounded alternatives. | Implemented. Indexed min/max heaps, deterministic equal-price order ID priority, direct per-maker reads and pages up to 64. Root is raw best gross price, not guaranteed best fillable; pages are heap order, not sorted or stable across changes. |
| T04 | Permanent order identity, remove revision and separate priority. | Implemented. Fresh ID when posted/replaced, unchanged on partial fill, deleted on final fill/cancel. Fills still bind expected ID, available quantity and exact economics. |
| T05 | Remove redundant maxGross from core buy and buyAndExecute; retain seller protection. | Implemented. Exact msg.value binds buyer spend, order ID prevents substitution, minNetPerUnit/minNet and optional transaction deadline remain. An application helper may retain its own maximum price. |
| T06 | Reusable exercise leaves ask intact when ownership does not change. | Implemented. Outgoing transfer, consumable use, surrender and bid acceptance invalidate affected asks; native partial ask fills preserve the remaining order. Incoming units do not expand an ask automatically. |
| T07 | Preserve atomic acquire-and-exercise, including exact combined funding. | Implemented. Separate buy and execute also supported; combined failure reverts purchase, order, credits, ownership and target effects. useUnits cannot exceed newly purchased quantity. |
| T08 | Recheck required backing around receiver callbacks. | Implemented. Standalone buy/sell recheck after ERC1155 acceptance. Combined use rechecks before invocation and performs required outcome verification after. Native reserve solvency is enforced; policy/target must express any continuing external backing obligation after partial use. |
| T09 | Keep unconditional standing bids; no core state predicates or execution-revision system. | Retained. Orders buy a permission in its current external state. The seller can exercise reusable rights while holding them. No guarantee of accumulated Income balance at future fill. Conditional application-specific receiver behavior is possible, but no such product was added. |

**Source evidence:** [OrderBook](https://github.com/ripe0x/market/blob/60b7dc2117c0c92ab49c509a25bbe39a9567d816/contracts/scoped/OrderBook.sol), Market native order and quote paths; Isolation partial-fill/replacement and 1,024-bid stress; Adversarial heap reference; Invariant independent order/escrow model; Release callback backing tests.

## 6. Decision ledger — policies, fees, receipts and presentation

| ID | Decision | Status and actual behavior |
| --- | --- | --- |
| P01 | Ordinary actions need no Market-specific target interface or policy. | Implemented. Direct target authorization demonstrated by OrdinaryResource. Optional policies are issuer commitments, not approved modules or a centrally curated registry. |
| P02 | Keep distinct optional policy responsibilities, with minimal economics. | Implemented. validate, backed, verify, royaltyInfo, payouts(action,units,gross). Static bounded calls, strict required failure, no counterparty fee arguments. Maximum two payout recipients plus seller. |
| P03 | Core fee-free, optional canonical NFT application fee. | Implemented. FeePolicy uses ordinary Income and Rate actions, future rate 0–100 bps, local default 100. Initialized once to distinct role owners in rehearsal; no residual admin. Final production role wallets and initial rate remain to be confirmed. |
| P04 | Snapshot rate only; fix Income address in NFT policy. | Implemented. NFTPolicy constructor requires initialized fee roles, binds Income immutably; later rate changes cannot alter previous accepted rates. |
| P05 | Simplify Income to direct exact ETH withdrawal. | Implemented. Ordinary reusable Action invokes Payments.withdraw(recipient,amount). Amount can be read from creditOf; new accrual remains for later collection. Insufficient balance or refusal reverts. Atomic purchase and collection can require a chosen exact amount. |
| P06 | Preserve canonical NFT royalty handling and external ERC2981 compatibility. | Implemented. Native canonical NFT trade credits fee and underlying royalty, capped at gross minus fee, required malformed/unavailable lookup fails. External royalty read excludes native fee, caps by gross, and is voluntary. Generic actions without policy do not inherit NFT royalties. |
| P07 | Optional historical receipts, never required to complete exercise. | Implemented. Successful consumable execution records source action, exercising holder, beneficiary, quantity and result hash. Only recorded holder may claim once to chosen recipient. Supply 0/1 derives claim state; no receipt burn path. Transferable, no backing or authority, outside native action trading. Reusable use and surrender do not mint receipts. |
| P08 | Preserve Reprise art; move presentation outside financial code. | Implemented. Immutable bounded renderer, constant fallback JSON in Market; malformed rendering cannot block economics. 1,202 golden fixture comparisons passed. Unique receipt shares source action art seed; quantity receipt derived seed. New action addresses naturally produce new art, not old token identity preservation. |

**Source evidence:** [FeePolicy](https://github.com/ripe0x/market/blob/60b7dc2117c0c92ab49c509a25bbe39a9567d816/contracts/scoped/FeePolicy.sol), [NFTPolicy](https://github.com/ripe0x/market/blob/60b7dc2117c0c92ab49c509a25bbe39a9567d816/contracts/scoped/NFTPolicy.sol), [ScopedMetadata](https://github.com/ripe0x/market/blob/60b7dc2117c0c92ab49c509a25bbe39a9567d816/contracts/scoped/ScopedMetadata.sol), Market receipt/URI paths. Existing tests cover fee snapshots, rejected withdrawal, one-time claim, receiver rejection, artwork seed and fallback.

## 7. Integration and responsibility decisions

| ID | Decision | Status and actual behavior |
| --- | --- | --- |
| I01 | NFT custody/listing must be atomic without broad Market authority. | Implemented. [NFTListings](https://github.com/ripe0x/market/blob/60b7dc2117c0c92ab49c509a25bbe39a9567d816/contracts/scoped/NFTListings.sol) uses actual owner, exact token approval authority and exact transfer; NFTPolicy verifies custody and delivery. Opepen and Azuki historical fork tests passed. |
| I02 | Prove contract-first discover, inspect, quote, acquire and exercise without offchain order payload. | Implemented for reference targets. ReservedMint + MintBuyer and NFTPolicy.actionForToken demonstrate resource-specific discovery; no global subject registry. Supply-one and quantity minting, reusable artwork, direct authorization and prepaid ETH redemption use the same primitive. No independent unfamiliar developer trial is documented. |
| I03 | External state and authority are the issuer/target's responsibility. | Retained. Code identity and optional policies do not prove economic merit or future state. A successful raw CALL/result hash proves returned bytes, not promised external semantics. No universal verifier, proxy inspector or verification registry in core. |
| I04 | Use normal Ethereum RPC simulation rather than a new onchain simulator. | Decision implemented as a boundary; frontend work open. Existing spec, preview, funding, requireBacked, quote and actual execution endpoints support simulation. No new simulation contract or generic call endpoint. |
| I05 | Standard smart wallet interoperability, no wallet-specific infrastructure. | Representative test implemented. Actual Safe v1.4.1 singleton/factory/handler on pinned historical fork, signed create/list/buy/bid/accept/execute/transfer/claim/surrender/withdraw. No dedicated ERC4337 test or comprehensive wallet certification. |
| I06 | Complete canonical naming, layout and deployment cutover before independent release audit. | Partial. New contract is named Market and source-qualified as contracts/scoped/Market.sol:Market. Historical root graph and script/market tooling are still present. Full R35 layout, main CI, current production runbook, version 1.0.0 freeze and production signer configuration remain open. |

The safe default integration is: create the action, authorize its address through the target's existing mechanism, inspect/quote and simulate the exact transaction, then acquire or execute. Pre-granting a predicted address in separate transactions requires nonce coordination; a changed nonce can strand a predeposit. The atomic listing helper avoids that transaction-order problem. A recipient must be able to accept standard ERC1155 tokens and, when requesting withdrawal to itself, ETH. No extra wallet profile is warranted by these requirements.

## 8. Earlier requirements deliberately superseded

The owner requirements preserve older approved generations. Their numerical outcomes and deployed graphs are historical. The replacement decisions should be carried into an explicit current acceptance checklist, so a historical requirement is not accidentally resurrected or silently forgotten.

| Earlier requirement | Current disposition |
| --- | --- |
| R2: no shared custody, old order-only market holds no ETH | Superseded only to the extent of native funded bid escrow and the tiny shared settled-credit vault. Action backing remains segregated. No admin, global lock, protocol fee or upgradeability. |
| O1/R6: refund overpayment and buyer maximum price | Exact payment now mandatory; no refund convenience or redundant maxGross. Preserve order identity, exact value and seller floor. |
| O2/O5: inline royalty payment and separate royalty cap | Native canonical NFT royalties are strictly looked up and capped after fee, then allocated as credits; a refusing ETH recipient cannot veto settlement. Seller's aggregate minimum net protects proceeds rather than a separate royalty cap field. |
| O6/O13/R17/R21: broad recovery and earlier expiry behavior | Committed holder/fixed-recipient native exits; expired claims transferable; NFT delivery recovered by exercising to self. No universal external asset recovery, keeper or arbitrary release. |
| O7/O8/R42: scheduled/external NFT bids and ordinary-offer receipt | Separate ordinary offer/collection bid kernels and schedules removed. Native rights trade; successful consumable execution has a separate optional receipt. |
| R19/R24/O16: earlier premium vs exercise royalty separation | Generic action resale has no automatic underlying NFT royalty. Canonical NFT delivery action instead charges its explicit policy fee and royalty on native sale of the right, with zero-value NFT exercise. This differs from the former premium/strike model. |
| R22/O19: permissionless releaseCredit plus owner withdrawal | Replaced by beneficiary-controlled withdrawal; no unsolicited credit release or credit reassignment. |
| R27–R34/R37 | Onchain discovery/composition, asset-agnostic immutable core, distinct budgets, committed recovery, transferable receipts, capped fee policy, fixed generation and approved art retained under the new representation. |
| R39/R40: compatible privileged modules and wallet profiles | Permissionless integration and ERC1155 quantities retained; privileged module/profile mechanism itself deliberately replaced by scoped calls and ordinary targets/policies. No ERC7513 core conformance. |
| R35/R41 | Canonical first release named Market 1.0.0, full layout and fresh deployment remain requirements. December 7 deployment and old graph are historical; new public deployment has not happened. |
| R36 | Standing authorization to push review work remains. Merge, production cutover, funded signing and public deployment require separate authorization. |

Source: [OWNER-REQUIREMENTS.md at reviewed head](https://github.com/ripe0x/market/blob/4f0c43b48e1c08e6d28c11fe7da6213800ae95a9/OWNER-REQUIREMENTS.md), [current decisions](https://github.com/ripe0x/market/blob/4f0c43b48e1c08e6d28c11fe7da6213800ae95a9/docs/market/scoped-actions/DECISIONS.md), and the approved discussion. Confirm the changed economic outcomes as part of the final release scorecard. This is not a recommendation to restore obsolete mechanisms.

## 9. What has actually been validated

The comparison branch tested baseline, immutable arguments alone, uncapped invocation alone and both combined. [First comparison](https://github.com/ripe0x/market/actions/runs/48776150340) and [follow-up](https://github.com/ripe0x/market/actions/runs/48776702901) passed. The subsequent integrated implementation passed four full qualification runs ([18](https://github.com/ripe0x/market/actions/runs/48803825701), [19](https://github.com/ripe0x/market/actions/runs/48804059131), [20](https://github.com/ripe0x/market/actions/runs/48805027459), [21](https://github.com/ripe0x/market/actions/runs/48805244838)). I rechecked run 21's job conclusions and logs in this reconciliation.

| Evidence at exact qualified source | Result |
| --- | ---: |
| Scoped Solidity suite, including focused regressions and benchmarks | 56 passed, 0 failed/skipped |
| Standard stateful invariant | 128 runs, 8,192 calls, 0 unexpected reverts |
| Deep stateful invariant | 1,000 runs, 128,000 calls, 0 unexpected reverts |
| Independent heap fuzz | 1,000 runs; separate 1,024-bid stress |
| Abstract finite state exploration | 4,848 states, 17,179 transitions |
| Abstract reserve/order/encoding/vault campaigns | 410,000 attempted/generated cases |
| Additional abstract vault debit/deposit/callback rollback | 28,800 cases |
| Historical mainnet fork | Opepen, Azuki, Safe v1.4.1; 3 passed |
| Reprise | 12 renderer tests; 1,202 exact golden fixture comparisons |
| Signed private Anvil deployment and trading lifecycle | 7 + 14 successful transactions |
| Runtime readback | 10 contracts/instances; exact role clone prefix/payload and commitments, compiled runtime comparison with immutable references and binding checks |

Solidity 0.8.30, Foundry 1.10.1, pinned dependency gitlinks and optimizer settings. The local rehearsal is chain 31337 only; historical forks simulate locally at block 26,559,660. No real funds or public deployment occurred. The prior 711-test historical inventory is not a replacement qualification count. No independent human audit, formal Solidity proof or fresh independent compilation was performed in this reconciliation. Workflow artifacts contain the signed receipts and digests; the ZIPs were not independently re-downloaded and hashed in this pass.

### Measured reduction

| Measurement | Previous qualified scoped candidate | Current qualified source |
| --- | ---: | ---: |
| Market runtime | 22,423 B | 20,587 B |
| Action implementation runtime | 9,668 B | 8,551 B |
| Payments runtime | 1,038 B | 850 B |
| Market runtime headroom | 2,153 B | 3,989 B |
| Signed local Market creation | 7,339,558 gas | 6,637,374 gas |
| First NFT atomic listing | 948,389 gas | 722,329 gas |
| Purchase and execute | 536,544 gas | 489,581 gas |
| Accept bid | 318,811 gas | 276,202 gas |
| Receipt claim | 109,400 gas | 89,726 gas |
| Rate adjustment | 131,841 gas | 82,891 gas |
| Income collection | 132,018 gas | 88,686 gas |

Income now delivers ETH directly instead of reassigning credit; this comparison differs in behavior. Simple quote cost increased in the comparative measurements. Larger immutable clone runtimes replace writable storage. These are local measurements, not mainnet fee predictions.

## 10. What is outstanding — actionable release checklist

| Priority | Work | Completion evidence |
| --- | --- | --- |
| 1 | Finish narrow internal assurance: Payments accounting and caller authorization, nested callbacks and exact failure rollback; review code provenance and optional policy/target boundaries. | Document independent property analysis and any focused formal/symbolic attempt, or state the tooling limitation. Resolve real findings and add regression tests. Do not expand the protocol to certify external contracts. |
| 2 | Close qualification coverage gaps. | Verify every signed transaction's declared gas limit as well as gasUsed; independently reconstruct all immutable bindings and constructor args for final production artifact comparison. Check actual initcode, gas forwarding and worst-case transaction budgets. Verify exact conditional collateral example if retained in launch scorecard; distinguish existing component tests from exact example coverage. |
| 3 | Finish R35 canonical repository cutover and versioning. | One unambiguous active contract/interface tree under contracts/, active scripts under script/market/, current docs under docs/market/, version 1.0.0. Archive or label historical code, tests, deployments and docs. Update main/PR CI and source-qualified build/runbook. Preserve history; obtain separate production cutover authorization where required. Rebuild and requalify after moves, since paths affect compiler metadata and addresses. |
| 4 | Finish production deployment and release preflight. | Confirm owner/deployer, Income and Rate owners, initial fee, network/RPC and signer procedure. Fresh release manifests, exact dependency and source/artifact hashes, initial-role bindings, address occupancy/preflight, deployment and recovery procedures. Local disposable-key scripts must never be used as public deployment instructions. |
| 5 | Prepare user/integration surface. | Frontend or integration client displays exact terms, backing known/unknown, native order ID, amounts, fee/royalty/net, deadlines, and current-state bid semantics. Simulate actual calls with exact sender/calldata/value, distinguish reverts and unknown outcomes, estimate gas with policy headroom. Do not add a core simulator or wallet adapter. Check client ABI migration. |
| 6 | Final independent security and economic review. | Audit exact frozen replacement, including Payments, Action authority, CREATE2, ERC1155, order/receipt lifecycle, optional policies and release tooling. Independent qualified assessment and disposition of findings; no unresolved critical/high findings. Focus on native guarantees; record residual application trust and economic limits rather than adding speculative mechanisms. |
| 7 | Final release acceptance and requalification. | Confirm current economics/retired behaviors, repeat full regression, deep invariant, fork, art, signed private lifecycle and exact readback on frozen artifacts. Public testnet and mainnet only after separately authorized rehearsal and approval. |

### Specific gaps found in this reconciliation

- **Canonical paths and old CI:** the active Market lives in contracts/scoped/, while contracts/Market.sol is still the old graph. docs/market/STATUS.md and the root production runbook describe the old candidate; .github/workflows/test.yml still invokes old script/market checks. The scoped workflow is green, but the primary release layout and main/PR workflow have not been switched. This is an incomplete R35 objective, not missing economic functionality.
- **Transaction gas verification:** current script/scoped/check_local.py and check_lifecycle.py assert successful receipts and gasUsed below 16,777,216. They do not independently assert every signed transaction's declared gas limit. Private fixture calls still use conservative explicit allowances for policies. Close that evidence gap; do not restore the removed target cap.
- **Runtime provenance:** role clones are checked against independently constructed full payloads and commitments. The top-level runtime comparison masks compiler immutable-reference ranges and checks selected live bindings. The final production verifier should check all expected immutable values and constructor arguments independently, not overstate this as unconditional byte-for-byte identity for every field.
- **Scope of assurance:** the invariant handler exercises a bounded set of actors and actions; the arithmetic models assume atomic rollback in their abstraction. Representative tests do not prove arbitrary compositions or all external semantics. Formal verification was discussed but not done; independent review remains essential. The exact conditional-collateral flow with both partial backing expenditure and fixed refund recipient is not singled out as one end-to-end fixture in the reviewed suite, though the constituent properties are covered. A developer independent of the implementation has not yet demonstrated integration from the API alone.
- **Wallets and frontend:** one actual Safe implementation is tested. No separate ERC4337 test, broad wallet certification or new frontend implementation is evidenced in this branch. The later decision narrowed wallet scope to representative standard compatibility; further wallet tests are useful only where relevant to launch users, not a reason to alter core.

Source: [current README](https://github.com/ripe0x/market/blob/4f0c43b48e1c08e6d28c11fe7da6213800ae95a9/README.md), [old primary status](https://github.com/ripe0x/market/blob/4f0c43b48e1c08e6d28c11fe7da6213800ae95a9/docs/market/STATUS.md), [main CI](https://github.com/ripe0x/market/blob/4f0c43b48e1c08e6d28c11fe7da6213800ae95a9/.github/workflows/test.yml), [local verifier](https://github.com/ripe0x/market/blob/60b7dc2117c0c92ab49c509a25bbe39a9567d816/script/scoped/check_local.py), [lifecycle verifier](https://github.com/ripe0x/market/blob/60b7dc2117c0c92ab49c509a25bbe39a9567d816/script/scoped/check_lifecycle.py).

## 11. Boundaries we should not reopen without evidence

Do not introduce user salts, arbitrary execution, a privileged registry, generalized intent matching, external NFT bid machinery, mandatory validation frameworks, generic asset rescue, conditional bid predicates, onchain simulators, custom encoding or wallet-specific core logic merely to make the system appear more comprehensive. Keep native accounting, independent bids, exact authorization, optional policies and immutable operation definitions. Shared settled-credit custody, current-state standing bids, external target honesty, voluntary external royalties, receiver acceptance and stranded unrelated assets are explicit boundaries to evaluate and accept before release, not automatic new feature requests.

**Recommended next step:** finish the narrow assurance and canonical release preparation before the final independent audit. Treat actual new findings as reasons to revise; otherwise keep the functional architecture closed. Do not deploy or merge on the strength of green tests alone.

## 12. Primary records

- [Decision record](https://github.com/ripe0x/market/blob/4f0c43b48e1c08e6d28c11fe7da6213800ae95a9/docs/market/scoped-actions/DECISIONS.md)
- [Current API and integration reference](https://github.com/ripe0x/market/blob/4f0c43b48e1c08e6d28c11fe7da6213800ae95a9/docs/market/scoped-actions/API.md)
- [Full simplification qualification](https://github.com/ripe0x/market/blob/4f0c43b48e1c08e6d28c11fe7da6213800ae95a9/docs/market/scoped-actions/SIMPLIFICATION-QUALIFICATION.md)
- [Independent review instructions](https://github.com/ripe0x/market/blob/4f0c43b48e1c08e6d28c11fe7da6213800ae95a9/docs/market/scoped-actions/AUDIT.md)
- [Controlled simplification experiment results](https://github.com/ripe0x/market/blob/bcc3c1600aa6ae9bb5cb9f793042ecfdbd7e1034/experiments/scoped/RESULTS.md)
- [Exact final CI evidence](https://github.com/ripe0x/market/actions/runs/48805244838)
- [Qualified source tree](https://github.com/ripe0x/market/tree/60b7dc2117c0c92ab49c509a25bbe39a9567d816/contracts/scoped)

The reviewed code revision remains the evidence boundary. Any material source change invalidates affected qualification and requires new results.
