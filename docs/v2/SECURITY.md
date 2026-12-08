# V2 authority and accounting boundaries

This is an implementation candidate and a description of its intended boundaries. It is not a security audit or a deployment approval. See [STATUS.md](STATUS.md) for actual test evidence.

## Fixed trust boundaries

The factory, registry and ownership ledger are one immutable contract. Each clone delegates only to its fixed kernel implementation. A module is called normally; it is never executed by account delegatecall. Kernel phases and exact pending ownership transitions protect the core's privileged endpoints.

A module is trusted for the operation selected by an issuer and accepted by a buyer. The protocol does not certify arbitrary modules. A legitimate account bound to an unsupported or malicious module is still an unsupported or malicious economic proposition. First party modules additionally authenticate complete callback context and prevent same-account callback reentry.

Acquisition policy calls are static, bounded and mandatory. Native ownership payment cannot become free capital before allocation. All existing credits remain liabilities through every ownership, execution and terminal path. A paying account cannot owe a nonzero credit to itself. Repeated legitimate beneficiaries accumulate.

Account module calls may spend only available capital. Cleanup calls have zero ETH value and cannot allocate credits. A payout relay removes the account identity from generic withdrawal recipient callbacks. It owns no liability ledger and cannot forward unrelated ETH.

## Immutable terms and external state

A code hash fixes runtime code identity, not all behavior reachable through that code. NFT contracts may change royalties, use proxies, reject transfers or return misleading data. Reservation targets can have their own upgrade and authority models. The first party modules validate required authoritative observations, but a dishonest external contract can still lie consistently about its own state.

Native sale deductions are computed when a purchase executes. Sellers protect base proceeds and, for delivery, a royalty ceiling. Buyers bind the offer, gross price and freshness. An offer hash does not commit unrelated target state. Consumers should require the concrete operation outcome they need and revert if it is absent.

An action account can receive standard tokens in any phase. That is passive compatibility, not authorization to spend an asset or a promise of universal recovery. Users and contracts must choose recipients whose logic can manage the asset. First party NFT delivery and bids use `transferFrom`, followed by `ownerOf` verification, without a recipient acceptance callback.

## Recovery and availability

Closing an action records frozen entitlements before optional cleanup. A broken or changed module cannot block permitted core cancellation, expiry finalization or existing ETH withdrawals. It can prevent module execution and non-ETH cleanup. A broken target can prevent recovery of an asset it controls.

Receipt ownership does not transfer old credits, closing holder identity or ETH recovery. A fixed beneficiary policy prevents a holder from obtaining collateral merely by canceling. There is no admin rescue, pause switch, forced migration or owner arbitrary call path. A new version cannot repair old bytecode.

A payment refusal reverts only that withdrawal. A beneficiary with a callable authority can redirect its own credit or recovery to another recipient. Permissionless release always preserves the recorded destination. A permanently inaccessible beneficiary can make its own funds inaccessible; another party receives no redirection power.

## Resource bounds

Native policy: 500,000 gas, eight total payout entries and exact bounded ABI validation. Royalty support and result reads have explicit bounded calls: 200,000 for an underlying collection, 500,000 for Market to query a module, and 750,000 for an NFT module to query its pinned Market. Rendering allows up to 8,000,000 gas in the child call, reserves 1,000,000 for response processing or fallback, and accepts at most 196,608 total return bytes. The maximum-length successful response is covered separately from renderer failure. Bid discovery limits examined candidates and reports cursor invalidation explicitly. These limits are part of this core or module version and can reject unusual integrations that exceed them.

Modules can still perform expensive operations selected by the account's committed configuration. A failed operation reverts atomically. Configuration length is bounded by the clone format and chain code-size limit, while deployment cost grows with configuration bytes.

## Evidence to require before public deployment

The candidate needs its exact source revision, test results, bytecode and gas measurements, intended addresses and runtime hashes, verified dependency bindings, and independent review of permanent authority and accounting. Local tests and simulations do not establish compatibility with every token or reservation target. Historical V1 test results do not become V2 fork coverage.

The standard deployment binds the pure, address-derived `RepriseRenderer` through an immutable metadata adapter. Rendering failure is outside the economic authority path. The separately named Solidity mapping, both original artwork handoffs and the existing Score renderer must remain distinguishable; neither original handoff is edited by this integration.
