# Market authority and accounting boundaries

This is an implementation candidate and a description of its intended boundaries. It is not a security audit or a deployment approval. See [STATUS.md](STATUS.md) for actual test evidence.

## Fixed trust boundaries

The factories, separate right and offer registries, and ownership ledger are one immutable contract. Each clone delegates only to its fixed account implementation. A module is called normally; it is never executed by account delegatecall. Account phases and exact pending ownership transitions protect the core's privileged endpoints.

A module is trusted for the operation selected by an issuer and accepted by a buyer. The protocol does not certify arbitrary modules. A legitimate account bound to an unsupported or malicious module is still an unsupported or malicious economic proposition. First party modules additionally authenticate complete callback context and prevent same-account callback reentry.

Acquisition policy calls are static, bounded and mandatory. Native ownership payment cannot become free capital before allocation. All existing credits remain liabilities through every ownership, execution and terminal path. Positive credit beneficiaries exclude zero, the paying account and its canonical payout relay. The relay cannot claim or redirect a liability, so it is also excluded from fixed recovery, positive accepted NFT fee terms and ownership destinations. The shared ledger update path covers initial issuance and transfers, preventing HolderAtClose recovery from resolving to that relay. Zero amount entries do not create liabilities. Other action accounts remain permitted beneficiaries and supported owners. Repeated legitimate beneficiaries accumulate.

Account module calls may spend only available capital. Cleanup calls have zero ETH value and cannot allocate credits. A payout relay removes the account identity from generic withdrawal recipient callbacks. It owns no liability ledger and cannot forward unrelated ETH.

Ordinary offers authenticate through `isOffer`; right modules authenticate through `isAccount`. These memberships are disjoint. The actual offer creation caller is the immutable maker, and the resolved delivery recipient is fixed. Only the maker may cancel before expiry or redirect terminal free ETH. Filling is authorized by the committed offer module and creates beneficiary-specific credits. The core has no implicit NFT or seller criteria.

An ordinary offer has no live ownership token. Only its fixed implementation can finalize a completed offer into one receipt, with phase, state, provenance and maker destination checked by the ledger. Cancellation and expiry mint none. A receipt transfer does not invoke an offer ownership hook and cannot change the maker, recipient, protected credits or recovery authority. Unique rights, series and ordinary offers retain distinct provenance after closure.

## Immutable terms and external state

A code hash fixes runtime code identity, not all behavior reachable through that code. NFT contracts may change royalties, use proxies, reject transfers or return misleading data. Reservation targets can have their own upgrade and authority models. The first party modules validate required authoritative observations, but a dishonest external contract can still lie consistently about its own state.

The NFT trading modules permanently bind a fee policy address and income recipient. Each activation requires exact `expectedFeeBps` consent, bounds the rate to 100 bps, and saves the accepted rate and recipient once before NFT custody calls. Existing quotes, partial fills and delivery ownership resales use saved activation terms. A later policy change or unavailable current policy read cannot reprice or veto these existing account paths. A creation attempted against a changed default reverts until the creator explicitly accepts the current rate.

The canonical `NFTFeeRights` policy gives its Rate NFT holder an intentionally bounded power: set the default for future accounts from zero through 100 bps. The Income NFT authorizes collection of credits assigned to its fixed account. These are separate ordinary rights; their holders can differ. The rate authority can set the default for future activations to zero; existing accounts retain their accepted rates. Neither holding establishes a guaranteed trading volume, minimum income or exclusive position over alternative modules on the permissionless core.

Initialization issues exactly the two canonical role accounts to owners fixed in the constructor. Activation authenticates the actual self issuer, issuance phase, canonical membership, expected role, owner and full lifecycle policy. Later execution checks the exact role account and its current controller. A similarly configured account or ERC1155 operator does not acquire these execution permissions. The module exposes no role replacement, arbitrary call, approval, recipient reassignment or administrator path.

An income claim names at most 32 canonical action, offer or series accounts from the bound Market and can request only credits owed to the income account, paid to that same account. Its own account is excluded as a source. It then allocates available capital as a protected credit to the selected beneficiary. Previously allocated claims, native sale proceeds and acquisition refunds are excluded from that capital. A failed source withdrawal, invalid beneficiary or unmet minimum reverts the whole claim. Already allocated beneficiary credits do not move when the Income NFT transfers; pending credits still assigned to its account and future income do. The source list is explicit and bounded; the system has no universal income index. See [FEE_RIGHTS.md](FEE_RIGHTS.md).

Native sale deductions are computed when a purchase executes. Sellers protect base proceeds and, for delivery, a royalty ceiling. Buyers bind the offer, gross price and freshness. An offer hash does not commit unrelated target state. Consumers should require the concrete operation outcome they need and revert if it is absent.

NFT delivery ownership quotes and sales require current custody. Standalone ownership purchase cannot freeze a collection's future behavior; atomic acquisition and execution additionally requires actual delivery. Both funded NFT bid modules exclude their bound Market's ownership collection, including completed receipts. Native asks remain available for live actions, while a future capability bid must specify the economic state it accepts.

Reservation ownership quotes and sales require the committed target code and a readable matching Reserved grant. They establish the target's currently reported backing; consistently dishonest target state, later changes and application-specific outcomes remain external dependencies. The module verifies exact grant consumption on exercise, and a consumer checks any additional outcome it requires in the same transaction. A bid position's ownership quote does not certify available capital or remaining capacity; its purchaser checks the typed bid state for the conditions it needs.

The canonical reservation target requires consent from the exact executor to the owner, authorized operator, operation hash, deadline and value. Resource authorization alone cannot allocate another executor's one-time slot. The module submits that consent through the authenticated account during activation, then requests the grant as the resource owner's authorized operator. Consuming or clearing pending consent does not replace or revoke a live reservation. The switchboard's granted entitlement survives resource ownership and operator approval changes; a resource transfer integration must account for outstanding grants.

An action account can receive standard tokens in any phase. That is passive compatibility, not authorization to spend an asset or a promise of universal recovery. Users and contracts must choose recipients whose logic can manage the asset. External ERC721 delivery and bids use `transferFrom`, followed by `ownerOf` verification, without a recipient acceptance callback. Delivery of completed native Market receipts instead uses ERC1155 safe transfer and therefore requires recipient acceptance.

## Recovery and availability

Closing an action records frozen entitlements before optional cleanup. A broken or changed module cannot block permitted core cancellation, expiry finalization or existing ETH withdrawals. It can prevent module execution and non-ETH cleanup. A broken target can prevent recovery of an asset it controls.

NFT custody and delivery postconditions remain required during cleanup. A collection whose bounded ownership query becomes unavailable can prevent NFT recovery even if some other transfer path would succeed. Supported integrations must meet the module's ownership query requirements; cleanup does not bypass them.

Receipt ownership does not transfer old credits, closing holder identity or ETH recovery. A fixed beneficiary policy prevents a holder from obtaining collateral merely by canceling. There is no admin rescue, pause switch, forced migration or owner arbitrary call path. A new version cannot repair old bytecode.

The fee rights deliberately have no deadline, cancellation or completing execution. Their NFTs remain live permissions after use. Losing the ability to control an owner address can therefore make that permission unusable, and there is no administrative reassignment. The Rate account has no general ETH or token recovery operation. The Income account's collection operation can allocate its unallocated ETH, but offers no universal token recovery. Integrators must choose owners and recipients able to manage these rights and their resulting credits.

A payment refusal reverts only that withdrawal. A beneficiary with a callable authority can redirect its own credit or recovery to another recipient. Permissionless release always preserves the recorded destination. A permanently inaccessible beneficiary can make its own funds inaccessible; another party receives no redirection power.

## Resource bounds

Native policy: 500,000 gas, eight total payout entries and exact bounded ABI validation. NFT reads allow 30,000 gas per ERC165 check, 50,000 for `ownerOf` and 200,000 for a collection royalty result. Current fee policy reads allow 50,000 gas and require an exact 64 byte tuple. Income claims accept at most 32 canonical sources and exact input encoding; each source must be idle for withdrawal. Market allows 500,000 gas to query a module's royalty advertisement. Reservation and scope reads allow 100,000 gas. Rendering allows up to 8,000,000 gas in the child call, reserves 1,000,000 inside the fixed helper for response processing or fallback plus 600,000 in Market for the outer return, and accepts at most 196,608 total return bytes. The maximum-length successful response is covered separately from renderer failure. Bid discovery limits examined candidates and reports cursor invalidation explicitly. These limits are part of this core or module version and can reject unusual integrations that exceed them.

The account bounds module authority by phase, authenticated module identity and available capital; its operation call does not impose a universal gas or returndata cap. Modules can still perform expensive operations selected by the account's committed configuration, including copying the selected target's returndata. A failed operation reverts atomically. Configuration length is bounded by the clone format and chain code-size limit, while deployment cost grows with configuration bytes.

## Evidence to require before public deployment

The candidate needs its exact source revision, test results, bytecode and gas measurements, intended addresses and runtime hashes, verified dependency bindings, and independent review of permanent authority and accounting. Fee rights additionally require verification of both issued accounts, fixed owners and roles, zero activation funding, current rate, bound module policy and recipient, exact activation consent and the continued use of saved fees. Local tests and simulations do not establish compatibility with every token or reservation target. Historical test and review results remain tied to their source snapshots and do not establish coverage of changed fee rights or module bytecode.

The standard deployment binds the pure, address-derived `RepriseRenderer` through an immutable metadata adapter. Rendering failure is outside the economic authority path. The separately named Solidity mapping, both original artwork handoffs and the existing Score renderer must remain distinguishable; neither original handoff is edited by this integration.


## Native quantities and execution profiles

Series reserve coverage is `balance >= totalCredits + outstandingSupply * refundPerUnit + reservedBudget`. Burns release only the consumed or claimed units' share. Partial fills retain a fresh remaining ask; unrelated holders' orders and credits remain independent. Unit claims can proceed after module failure. Expired units remain transferable claims. Terminal residual withdrawal can take only free capital, so inactive holders neither lose their reserve nor lock unrelated surplus forever. Permanent claimedUnitsOf allocation does not certify external asset payment.

ERC1155 standard receiver hooks run after ledger and account bookkeeping, including initial issuance, native acquisition and receipt minting. Phase checks prevent a hook from moving or consuming the same live position during a guarded operation. A rejecting recipient rolls the transaction back. In particular, an ordinary offer maker must accept its completed receipt and a consuming series holder must accept its use receipt. Zero transfers grant no authority and do not invalidate asks.

ERC1155 operator approvals cover all IDs held in this collection. They grant no direct execution authority, but transferring a right to an operator can make it the holder. Native buys and asks require no operator approval. Unique Income and Rate units remain permanently supply one and have no new issuer, mint or administration path.

Shared execution identity never establishes resource entitlement by itself. The typed target grants capacity to the exact account, operation and executor and independently authenticates the live context. Wallet execution additionally needs local consent and a one invocation authorization; token ownership does not install code or inherit another wallet's permissions. Scoped wallet recovery methods preserve credits and frozen residual rights after receipt transfer. Arbitrary wallet custody is outside that example's scope.

The three deployment helpers are stateless and checked against generated exact runtime hashes during Market construction. Each uses a salt bound to the actual caller and relay, so unrelated callers cannot consume the future core's deployment identity. They retain no upgrade or administrative power. The hash generation check is a required build gate whenever kernel sources or their compiler metadata change.
