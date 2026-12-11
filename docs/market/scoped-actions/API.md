# Scoped Market integration reference

This document describes the replacement review graph in `contracts/scoped/`. Market is the product name; `ScopedMarket` is the current implementation artifact name, to distinguish it from the preserved previous candidate. This is not a public deployment guide.

## Core concepts

One native ERC1155 action ID represents interchangeable units of a committed operation. The ID is the uint160 encoding of its isolated Action address. A native order trades these units only. Market has no privileged execution module, external-asset bid account, collection bid, mutable implementation pointer or protocol fee. The target supplies application semantics and actual external authority. A policy is an optional bounded read-only dependency, not an executor. Provenance is not certification.

### Create

- `create(spec,owner)` issues a positive fixed supply. It does not establish external backing by itself or assert the action is safe to exercise.
- `createAndAsk(spec,owner,price,minNetPerUnit)` issues and lists the fresh supply in one transaction, after the mint receiver hook and required backing check. This is initial issuance only; the issuer cannot list existing balances of another holder. A helper must obtain consent from its initial owner. After creation only the actual holder may set/cancel an ask.
- `predictAction(issuer,owner,spec,nonce)` computes the unlisted action address; `predictListedAction(issuer,owner,spec,nonce,price,minNetPerUnit)` binds the initial listing in a separate address domain. Do not grant an unlisted address's authority to a different predicted address. The exact initial owner, issuer, full terms and issuer nonce are part of the address commitment. Listed terms are included in the address, not frozen as later order prices.
- For canonical NFT custody, the optional `NFTListings.list(nft,tokenId,expectedFeeBps,price,minimumNet)` uses the actual caller as owner. First approve the helper for the exact token. It deposits that token directly into the predicted listed Action address, creates and lists the action, and confirms discovery. Failure rolls back all custody and issuance. The helper is the authenticated issuer, not an impersonated caller. No general-purpose execution or approval is given to the Market or the policy.
- For a cooperating application, use the target's explicit grant interface; inspect the terms before granting. The target may use the deterministic address to establish authority before issuance. A predeposit made in a separate transaction can be stranded if the planned action is never created; prefer an atomic helper where appropriate.

### Spec

`target`, `targetHash`, `selector`, `words`, `minNumber`, `maxNumber`, `supply`, `maxUnits`, `consumable`, `cancelable`, `deadline`, `backingPerUnit`, `backingSpentPerUnit`, `valuePerUnit`, `refundTo`, `surplusTo`, `gasLimit`, `policy`, `policyHash`, `policyConfig` are written once. View them with `Action.spec()`, and bind the action's `commitment()` when relying on a specific commitment. All quantities and prices are integers; ETH amounts are wei. Deadline zero is perpetual; otherwise the deadline is exclusive.

Supply is positive, maxUnits is positive and no greater than initial supply. Issuance funding is exactly supply times backingPerUnit. Reusable actions cannot spend protected backing; refundable positive reserves need cancellation or expiry. Refunds belong to actual holder at burn when refundTo is zero, otherwise the fixed recipient. Unrelated ETH is surplus, recoverable only to the fixed surplus recipient. No general token rescue. The address is not a general wallet; do not send unrelated assets or credits to it.

The executor constructs exact calldata: one committed selector followed by up to eight 32-byte words. Sources: Fixed, Self, Holder, Beneficiary, Units, Number (at most one bounded unsigned scalar). Non-fixed template words have zero literal values. No arbitrary bytes, runtime selector/target, generic multicall or account delegatecall. A fixed word template constrains bytes, not the external target's ABI interpretation. Inspect the target and its dependencies.

### Discover and quote

Start with a native action ID; `actionOf`, `isAction`, `live`, `totalSupply`, `balanceOf`, `Action.spec` give provenance, lifecycle and terms. A target can expose its own resource-to-action index. `NFTPolicy.actionForToken(collection,id)` uses the actual escrow owner and validates the canonical template; zero means no matching live action for a successfully read owner; a failed owner query reverts. It is not a universal external NFT registry. A no-policy action's backing is unknown. `Action.requireBacked()` checks the committed code and required policy, not the honesty or future behavior of arbitrary external code.

`askOf(id,seller)`, `bidOf(id,bidder)`, `bestAsk(id)`, `bestBid(id)` return records with quantity, gross unit price, minimum net per unit (ask), revision and insertion priority. `sellers` and `bidders` provide heap-order pages of up to 64, not price-sorted or stable across mutations. A root is the best gross listed/funded record. It may not be fillable for the desired quantity, because of expiry, backing, sale economics or receiver compatibility. Use named alternative orders. `quoteBuy` and `quoteSell` check the selected order and return gross, net and revision. Quote success is not a guarantee of later settlement.

### Trade

`ask(id,q,price,minNetPerUnit)` is holder-only; `cancelAsk` removes only that ask. `bid(id,q,price)` requires exact q*price in ETH; bids are independent and remain until their bidder cancels or they fill. Higher orders never remove lower ones. `cancelBid` works after action expiry/exhaustion and credits unused escrow. To reprice, cancel then repost. Fixed prices, partial fills, no collection bids, no matching engine or standing-order expiry.

`buy(id,seller,q,revision,maxGross,validUntil)` requires exact quoted gross ETH; `sell(id,bidder,q,revision,minNet,validUntil)` spends only that bid's escrow. Zero validUntil means no transaction deadline. Both authenticate the actual parties, preserve price/proceeds limits, update balances and orders before receiver hooks, hold a same-ID lock, and recheck required backing after the hook. Purchase does not invoke the target. A callback that invalidates required backing cannot complete the standalone sale. A later independent revocation remains external risk.

An ordinary outgoing transfer invalidates the sender's ask, even through ERC1155 operator approval; incoming units leave the recipient's ask unchanged. Native partial ask fills retain the remainder with a new revision. Execution, surrender, and bid acceptance remove the affected holder's ask. Direct transfers use OpenZeppelin's standard authorization and receiver hooks; they do not collect native sale fees or check economic backing.

### Exercise and recovery

`execute(id,q,beneficiary,number)` authenticates the actual holder and exact funding. `buyAndExecute(id,seller,q,revision,maxGross,validUntil,useUnits,beneficiary,number)` atomically purchases q then exercises at most q acquired units; supply the exact sum of gross price and caller exercise value. `Action.funding(q)` returns callerValue and targetValue; `preview(context)` constructs the invocation for inspection but does not authorize it. The kernel burns consumable units before invocation and commits only if all required checks succeed. Reusable units remain. No ERC1155 operator exercise rights.

`cancel(id,q)` surrenders live units if permitted; `claim(id,q)` surrenders expired units. Each releases exact protected reserve to the committed refund rule, independently of target/policy availability. Expired units may be transferred as claims. `sweepSurplus(id)` credits only fixed surplus recipient above live reserves. For perpetual NFT delivery, cancel the ask or exercise to oneself. No arbitrary recovery call.

Successful consumable use records a historical receipt ID; later `claimReceipt(id,recipient)` is optional and only the recorded holder may claim. Reusable execution returns zero receipt ID. Rejecting a receipt cannot undo exercise. Historical receipts are standard transferable ERC1155 units but excluded from native action trading. An integrating contract that is the exercising holder must implement a separate authenticated receipt claim if it wants callers to collect; see MintBuyer.

### Payments and policies

`Payments.creditOf`, `totalCredits`, `withdraw(recipient,amount)`, `moveAllCredit(recipient,minimum)` operate on settled beneficiary balances. Only the actual credited address can debit its credit. Bid escrow stays in Market and backing stays in Action. Settlement credits do not invoke beneficiaries. Direct donations to the vault must name a recipient. Forced ETH outside liabilities is not someone else's credit.

A policy implements validate, backed, verify, payouts and royaltyInfo (zero royalty if none). All calls from the core are bounded static calls. Native payouts are capped by gross; policy failure fails the required operation. The optional external ERC2981 read reports the royalty only, not the Market-native fee. For the canonical NFT policy, native deductions use accepted fee snapshot plus underlying ERC2981 capped by remaining gross; external royalty is capped by gross without subtracting a native fee. External marketplace royalty payment is voluntary; direct transfer or third-party sale cannot enforce the native fee. Expired/exhausted actions and receipts advertise zero.

Income and Rate are ordinary reusable actions targeting Payments and FeePolicy. Only the Rate Action address may update the fee for future canonical NFT issuances, bounded at 100 basis points. Income moves its own aggregate credit to the authenticated beneficiary subject to caller minimum. No special privileged execution module.

### Gas

The committed target allowance and read-only policy cap are safety boundaries. A transaction must provide sufficient gas remaining to forward those caps and finish accounting even when the target uses much less gas. Gas used by a prior successful simulation is not necessarily an adequate transaction gas limit. Estimate with exact sender/calldata/value/current state and adequate forwarding headroom; do not treat a small receipt gasUsed as a safe limit. The local rehearsal's explicit gas allowances are fixture-specific, not universal mainnet estimates. Insufficient gas, false required checks and external failure revert atomically.

## Integration examples

- NFT: approve/list using NFTListings, discover using NFTPolicy, quote, buy or sell, then exercise; no NFT-specific executor.
- Mint: examples/scoped/ReservedMint.sol and MintBuyer.sol; discover primaryAction, buy and execute quantity, verify minted IDs, claim optional receipt separately. The target independently reconciles canceled/expired capacity.
- Artwork: ArtworkPermission grants a reusable operation; holder changes through standard transfer and target can reissue after expiry.
- Prepaid ETH redemption: test/scoped/Release.t.sol uses Payments.depositFor as the target, with Beneficiary word and backingSpentPerUnit equal to valuePerUnit; no application-specific module or policy.

## Remaining boundaries

Unconditional standing bids buy current live rights, not frozen target state. Receiver rejection can obstruct a top order but not cancel other bids. A mutable/proxy target or dishonest policy can change semantics, fail, or lie despite a stable code hash. Direct pre-funding of a not-yet-created account, unrelated deposits and unsafe external token transfers can strand funds; no blanket rescue. The optional initial-listing helper is not a general transaction wallet. A shared settled-credit vault merits independent review. None of these caveats authorizes open execution.
