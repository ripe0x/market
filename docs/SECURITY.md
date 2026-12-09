> Historical reference: this document describes the earlier implementation. The canonical Market release and its current verification are documented in [docs/market](market/README.md). Addresses and verification records below retain their original scope.

# Security model

Experimental and unaudited. Automated tests and the author's adversarial review are not an independent audit and do not establish that the contracts are safe.

## Trust boundaries

| Party | Trusted for | Not trusted for |
| --- | --- | --- |
| Market, Order, Actions | Their fixed code. No admin, upgrade or allowlist. | Anything about an action's meaning. |
| Action implementation | Everything an order's executions and releases do with its assets, within the core's limits. Pinned by runtime code hash. | Nothing outside its own orders. Its code hash does not pin proxies, storage or dependencies. |
| Issuer | Choosing the commitments and supplying backing. | Acting as the order. Ending an order it no longer owns. |
| Owner (Actions token) | Canceling a live order; receiving what the action pays or delivers to the owner; executing where the action allows only the owner. | Transferring after the deadline or during an operation. |
| Residual (owner when the order ended) | Triggering release and taking surplus. What a release returns, and to whom, is the action's rule. | Spending credits. Acting as the order. |
| ERC721 operator of an Actions token | Moving the token (and then acting as its owner). | Canceling or executing as owner directly. |
| Metadata admin (`ActionsMetadata`) | Replacing the token renderer until it freezes it. | Anything but presentation: no assets, orders, fees or execution. Removing the built-in fallback. |
| Fee admin | Setting the fee rate (at most 1%, applies to later activations) and recipient (applies to every later execution). | Changing a live order's snapshotted rate. |
| Reservation target | Enforcing its own reservations. | Market knowledge; the core never queries it. |
| Collections, royalty receivers, payees | Nothing. They may revert, reenter or lie in `ownerOf`. | |

## Core properties

1. Every order's code commits to issuer, action and its runtime code hash, deadline and full config; all are readable after termination. `Market.isOrder` authenticates the order (addresses no longer encode the commitments).
2. Provenance (`Market.isOrder`) is recorded before any callback; only Market activates, inside `create`, once, for the order it just deployed; a failed activation reverts the creation.
3. Only the bound action acts as the order, only during execute or release; releases carry no ETH. No issuer, owner or residual call path exists. During an execution the bound action may also move the order's Actions token (`Order.transferOwnership`, D516); nothing else moves it without its owner's approval.
4. Phase guard: one operation per order at a time; reentry reverts `Busy`; independent orders compose.
5. `balance >= totalCredits`; execution payments, release and surplus withdrawal spend only `freeBalance`. Credits are created only during execution and survive every terminal state.
6. Ownership: every live order has exactly one Actions token; only its owner cancels; terminal transitions record the ending owner as residual; cancel and expiry burn, execution keeps the token as a record (D517) whose holder gains no authority over the order; tokens move only while live and idle or once executed, never to their own order, and into another Market order only as its escrow at activation, moved by its own action (D523); no order is minted to an order. Owner-only execution is enforced by the action (`_requireOwner`), not the core.
7. Exclusive deadline takes effect immediately without a keeper; anyone records expiry.
8. A failed action, payment, delivery or burn reverts the whole execution.

## Threats considered

- **Factory impersonation.** Actions check `Market.isOrder`; Actions mint/burn require the canonical order in the right phase and state; foreign clones of the implementation are never trusted.
- **Forged callback context.** `ActionBase` compares actor, supplied value, release recipient, config and activation terms with the calling order's readable values in the matching phase.
- **Bid approval abuse (finding U1).** An NFT approved to a bid's Order could be taken by any code running with the order's identity, for example a collection whose `receive` acts for its caller when the issuer withdraws surplus to it, or a proceeds receiver reached during execution. Fix: approvals go to `ExchangeAction`, which moves only the executing actor's named token during a validated execution and has no general call ability. Regressions: `test/BidApproval.t.sol`.
- **Activation pull (D513, D514).** `ExchangeAction` uses an issuer's approval in one more place: inside the genuine activation of that issuer's own order, to move the order's named token from the issuer into the order. `ReservedAction` likewise asks a target to reserve for its order on behalf of the issuer, naming the issuer so the target checks the issuer controls the resource. `ActionBase._activating` admits only a Market order bound to the action, calling about itself, in phase Activating (such an order passes only its own config); only Market activates, inside the issuer's `create`; every order entry point is Busy during activation; the result is checked by state and a failure reverts the creation. A token held by anyone other than the issuer is never pulled. Regressions: `test/ActivationEscrow.t.sol`, including a collection that re-enters every reachable entry point during the pull and one that diverts the token.
- **Royalty and fee manipulation.** The fee rate is fixed at activation within the issuer's bound and applies to every sale of the order's Actions token; royalties are capped at `price - fee` and bounded by the config's limit. `Actions.royaltyInfo` gives an action 100,000 gas, ignores reverts and caps answers at the price, so a hostile action cannot block a sale of its own order's Actions token elsewhere. `ExchangeAction` itself reads a nested sale's royalty from the underlying NFT without that limit, and refuses a royalty paid to a Market order (D521).
- **Selling an order's Actions token (D516).** The sale action reads the owner, checks that the asking price was set by that owner, pays, then moves the order's Actions token, all inside one execution while the order is Busy: the owner cannot transfer it, re-price it, claim or re-enter in between (`test/ActionsTokenSales.t.sol`, a seller contract that tries all three when paid). An asking price is bound to the account that set it, so a gift or an outside-marketplace transfer never carries a stale price to the recipient. While a sale order's Actions token is held by another order (a nested sale), its own asking price is inactive, so it cannot be sold twice, and the nested sale must deliver it to the buyer (`ClaimRequired`): left inside the outer order it could expire, leaving its NFT releasable only by the outer order (review finding, 2026-12-01).
- **Insolvency.** Bids check free balance on every execution; credits cannot be spent by later payments.
- **Duplicate execution.** Phase guard, terminal states, bid counters updated before external effects, target-side consumption.
- **Stranded backing.** Termination never depends on cleanup; release is retryable; the residual chooses recipients where the action allows; there is no Pending state and nothing is sent to an address before its order exists.
- **Ownership redirection.** Proceeds and deliveries follow the owner read during execution; transfers are refused unless the order is idle, so the owner cannot change between that read and payment. A refusing owner blocks only its own order.
- **Griefing reservations.** Reservations are made inside activation for an order that already exists, so no address can be reserved ahead of its order; executors are single-use.

## Residual risks

- Unknown assets sent to an order, or orders bound to a broken custom action, can be unrecoverable. There is no generic rescue.
- Ending an order does not revoke roles or approvals other contracts granted to its address.
- An ETH transfer with empty calldata calls the receiver as the order.
- `ownerOf`-based delivery checks trust the collection.
- Reservation targets must enforce their own authority, expiry and consumption; a perpetual reservation to an unusable executor occupies its scope forever; target code hash checks do not freeze proxies or mutable dependencies.
- ERC721 operators of Actions tokens can take the token and then act as owner.
- An Actions token now carries the value of its order, including a listing's NFT or a bid's ETH. A user tricked into transferring or approving it loses that order. Wallet metadata and clients must say what the token is.
- Each owner-only action must call `_requireOwner`; a custom action that forgets lets anyone execute. Review custom actions for it as for payouts.
- A compromised metadata admin can make Actions tokens display misleading names and images until the renderer is replaced or frozen. Tokens, orders and assets are unaffected; `defaultURI` stays readable.
- A marketplace that ignores ERC-2981 can resell a sale order's Actions token without paying the NFT's royalty, as it can for any NFT.
- An asking price applies again if the order's Actions token returns to the account that set it. That account can `cancelAsk` first.
- An Actions token is held by another order only as that order's escrow, taken at its activation by its own action (D523). For an `ExchangeAction` sale whose configured NFT is another order's Actions token, an inner order that ends inside it has the sale order as residual: its NFT comes back through the sale's release (D521) and its free ETH through `forwardSurplus` (D522). A custom action that escrows an Actions token decides itself how that order's backing leaves. ETH forwarded into a live order belongs to whoever owns that order's Actions token when it ends, so a later buyer of a wrapper gets it (D524); a seller prices what the token holds. `ExchangeAction` delivers no NFT to an order, so a bid inside a sale order cannot fill. An NFT sent to an order outside any action has no exit.
- A buyer who stops after `Buy` holds the order's Actions token, not the NFT; wallets show the order's card. Claiming is a separate, free execution.
- Any action may move its own order's Actions token while executing. A buyer of an order's Actions token trusts that order's action for everything the owner receives, and now also not to move ownership without cause. The shipped `ExchangeAction` moves it only on a paid sale.
- Fee recipient or royalty receiver refusing ETH blocks ordinary exchanges until changed; the seller can cancel and recover.

Earlier findings for the order and rights designs remain in git history (`git show 0e8832c:docs/SECURITY.md`).
