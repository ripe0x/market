> Historical development record. These names, measurements and pins belong to [snapshot 1cc4497](https://github.com/ripe0x/market/tree/1cc4497f1495b5a281e5c666cf327658210c951b). See [the canonical Market release](../../README.md) for current source and verification.

# V2 module schemas and discovery

The core has no NFT assumption. These are the three initial operation modules. Every module accepts one fixed `IMarketV2` constructor binding and authenticates accounts against it. `SCHEMA_ID` identifies the config encoding, and ERC165 advertises the common `IActionModule` and `IActionRoyaltyV2` interfaces. Interface support describes decodability; a consumer must still accept the actual implementation and external dependencies.

## NFT delivery

Constructor: `NFTDeliveryAction(IMarketV2 market, uint16 feeBps, address feeRecipient)`.

Config: `abi.encode(NFTDeliveryAction.Config(IERC721(nft), tokenId))`.

Required core policies: `OwnerOnly`, holder cancellation enabled, `HolderAtClose`, zero fixed beneficiary. Activation checks that the issuer currently owns the configured NFT, uses that issuer's approval to the module to escrow it, then verifies custody. A configured NFT already sent to a prospective account cannot substitute for issuer origin. Unrelated ETH or NFTs at the address do not block issuance.

Activation terms: `abi.encode(uint16 feeBps, address feeRecipient)`.

Execution input: `abi.encode(address recipient)`. Supplied execution value must be zero. The recipient must be nonzero and different from the delivering account. The module calls the NFT from the account using `transferFrom`, verifies `ownerOf`, and completes. A recipient contract is responsible for managing received tokens; no ERC721 receiver callback is invoked by delivery.

Native ownership sale terms: empty bytes means a maximum royalty of 10,000 basis points. Otherwise encode `abi.encode(uint16 maxRoyaltyBps)`, at most 10,000. Both the quote and settlement require a bounded `ownerOf` read confirming that the account still holds the configured NFT. An unavailable read or different owner fails the sale. The gross price pays the immutable module fee, the capped required royalty, and seller base proceeds. The account separately enforces `minSellerProceeds`. Native ownership purchase and delivery are separate operations, so there is no second fee when the holder executes delivery. Standalone purchase confirms present custody; only `buyAndExecute` can also require delivery to succeed in that same transaction.

Terminal cleanup: empty input returns the configured NFT to the frozen closing holder. That holder may encode another recipient. Anyone may trigger cleanup to the fixed closing holder. While the NFT is absent, repeated cleanup returns `abi.encode(false)`. If that same configured NFT later returns to the account, the frozen closing holder's entitlement still applies and cleanup can deliver it again. A failed ownership query is explicit. Cleanup never searches for or sweeps unrelated NFTs.

Typed reads:

| Method | Result |
| --- | --- |
| `configOf(account)` | Collection and token ID |
| `viewOf(account)` | Config, lifecycle, active flag, custody known flag, escrow flag, fixed fees and closing holder |
| `accountForToken(nft, tokenId)` | Matching active account derived from authoritative custody, including an unlisted account; zero for no match; failed ownership read reverts |
| `quoteOwnershipSale(account, buyer)` | Native account ownership quote and required deductions |

A consumer starts with a collection and token ID, finds the custodian, authenticates membership and module binding, checks the config and native ask, then calls `buyAndExecute` and verifies final custody. An unlisted entitlement remains discoverable and executable by its holder.

This module refuses current-generation live action tokens, including expired tokens awaiting finalization. Those positions use their own native ask. Completed receipts can be delivered as collectibles because their ownership conveys no live execution or recovery authority. Other generations require explicit integration review.

## Funded NFT bids

Constructor: `NFTBidAction(IMarketV2 market, uint16 feeBps, address feeRecipient)`.

Config uses schema `market.v2.nft-bid.config.2` and encodes `NFTBidAction.Config` in this field order:

| Field | Type | Meaning |
| --- | --- | --- |
| `nft` | `IERC721` | Accepted collection |
| `anyToken` | `bool` | Collection scope when true |
| `tokenId` | `uint256` | Specific token; canonical zero for collection scope |
| `schedule` | `Schedule` | `startPrice`, `endPrice`, `startTime`, `endTime` |
| `maxExecutions` | `uint64` | Positive total fill capacity |

Required policies: `ModuleControlled`, holder cancellation enabled, `HolderAtClose`, zero fixed beneficiary. Funding is available execution capital and can be replenished by direct ETH donations. The schedule interpolates linearly and clamps at the endpoints; `endTime` is the interpolation endpoint, not the account expiry. Fills independently require the start time to have arrived and the account to be active.

Activation terms are the same immutable fee tuple as delivery.

Execution input: `abi.encode(uint256 tokenId, uint256 minProceeds, address proceedsTo)`. Supplied execution value must be zero. The actor must own the eligible token and approve this module. The current controller must differ from that actor, so a no-op self transfer cannot consume capacity as a purchase. The module validates funding and deductions, consumes capacity, creates protected credits for the whole gross price, moves the actor's token to the current controller, and verifies ownership. Failure restores capacity, credits and token state together. The final permitted fill completes; an earlier fill leaves the account active and invalidates its ownership ask.

Native ownership resale has an explicit empty deduction policy. Buying a funded bid position transfers control of its remaining operation and its holder recovery entitlement under the committed terms. Purchase proceeds and refund credits stay protected inside the account and never increase its spendable bid capital.

Typed reads include `configOf`, `viewOf`, `remaining`, `priceAt` and `quoteExecution(account, tokenId)`. The execution quote reports deductions, liveness, start status, token eligibility, remaining capacity, capital and delivery recipient. It does not certify a particular seller's ownership or approval. It may revert when required royalty data is unavailable.

### Candidate pages

Derive `scopeFor(nft, false, tokenId)` for a specific token and `scopeFor(nft, true, 0)` for the collection. The scopes are distinct. Query each relevant scope separately.

```solidity
(address[] memory accounts, uint256 next, uint256 revision, bool stale) =
    bids.candidates(scope, 0, 0, 32);
```

The first page uses cursor zero and expected revision zero. Continue with the returned cursor and revision. `next == 0` marks the end. The page size must be from 1 through 64; at most that many entries are examined and returned. No scan tries to fill a page with only currently executable bids.

The index stores current membership in an array. Insertion or swap-and-pop removal advances the scope revision. A continuation using an old revision returns `stale == true` with no entries; restart traversal. Pages across transactions are not a consistent historical snapshot.

Completed fills remove themselves. Terminal cleanup or permissionless `prune(account)` removes canceled, completed or irrevocably expired entries. Cancellation itself does not call module cleanup, so a stale candidate can remain until pruned. Underfunded and not-yet-started bids remain members because their availability can change. Consumers inspect each candidate and apply their own price, capital, capacity, timing, ownership, approval and proceeds conditions. There is no sorting or best bid guarantee.

The bound Market's entire ownership collection is rejected at activation, for both specific token and collection bids. This includes completed receipts. A token identifier and deadline cannot express the capital, remaining uses or target permissions a buyer expects from a live action. Native ownership asks continue to serve those positions. A future capability bid needs typed economic conditions; receipt bids would need an explicit collectible criterion or module. Other Market generations are external collections and receive no implicit capability validation.

## Reserved operations

Constructor: `ReservedActionV2(IMarketV2 market)`.

Config: `abi.encode(ReservedActionV2.Config(target, operation, price, targetValue))`, using the proposed `IReservedActionTarget` interface. `operation` is the complete committed operation bytes. `targetValue <= price`.

Core policies: holder cancellation enabled, `HolderAtClose`, zero fixed beneficiary. `OwnerOnly` restricts execution to the controller; `ModuleControlled` permits the module's public exercise flow. The module does not duplicate that choice in config.

The target must implement `IReservedActionConsent` as well as `IReservedActionTarget`. During authenticated activation, the module first calls the target through the account to approve one exact reservation request: issuer, module as operator, operation hash, deadline and target value. The module then calls `reserve` as the issuer's authorized operator. The target must match and consume the executor's approval, independently authorize the resource owner and operator, and record the grant. The module checks the recorded reservation afterward. Activation terms encode the target's runtime code hash.

`ReservedActionTargetV2` supplies this consent and reservation bookkeeping. `reservationApproval(executor)` is the hash of the pending request, scoped to that executor and target. An executor can replace or clear its pending approval. A successful grant consumes it; a failed grant reverts the entire change. Clearing an approval does not revoke a granted reservation. Each executor can still receive at most one reservation ever, and a live grant retains its original operation, deadline and value. The unversioned helper preserves the previous generation's behavior.

Execution takes exact supplied value equal to `price`. It calls only the committed target's `performAction(operation, input)` through the account, forwards exactly `targetValue`, and verifies the reservation became consumed with matching terms. The target validates any dynamic `input`.

The execution result is the raw low level call returndata. Since `performAction` returns `bytes`, decode the result once as `bytes` before decoding the target's inner payload. For the switchboard, use `abi.decode(abi.decode(result, (bytes)), (bool))` to read its resulting setting.

The remainder `price - targetValue` becomes a credit. For `OwnerOnly`, its beneficiary is the issuer. For `ModuleControlled`, it is the controller at exercise. Native ownership resale has no deduction. External target refunds received by the account become capital and follow the account's recovery policy.

Terminal cleanup takes empty input and calls the committed target's idempotent `releaseReservation`. It verifies that the reservation no longer remains Reserved. It never chooses a generic NFT or ETH residual recipient. Releasing an old reservation must not erase a newer reservation at the same target scope; the reusable target helper enforces this.

Typed reads: `configOf`, `viewOf` and `accountForScope(target, scope)`. The view reports operation, price, target value, state, deadline, access, payee, target code match, whether the reservation read succeeded and the recorded reservation terms. The lookup validates the scope pointer's core, module, target, runtime code commitment, liveness and reservation terms. The consumer also checks the desired operation against the target's resource-to-scope derivation.

`IReservedActionDiscovery` is a separate optional ERC165 extension exposing `scopeExecutor`. The target helper's pointer may remain after expiry. A nonzero pointer is not a live offer. The lookup and consumer validate current liveness rather than treating it as one.

### Independent non-NFT example

`ReservedSwitchboard` owns named resources with a boolean configuration. A controller authorizes a reservation for one exact change. Its `scopeOf(resource)` and `scopeExecutor(scope)` expose the opportunity directly. `ReservedSwitchConsumer.acquireAndSet` accepts a target, resource, desired setting, maximum purchase price and buyer deadline; it discovers the account, authenticates the chosen core and module, reads all committed operation and offer data, acquires and exercises, and verifies the resulting resource state.

The consumer retains the historical receipt and records the initiating caller's residual capital entitlement. Anyone may trigger recovery to that beneficiary; only the beneficiary may redirect it. Exact acquisition plus exercise funding avoids refund credits left inside the consumer. Target value is a permanent application payment in this minimal example; `totalValueReceived` is cumulative accounting and has no withdrawal promise.

## Bounds and dependency assumptions

NFT queries use 30,000 gas per ERC165 check, 200,000 for a collection royalty and 50,000 for ownership. The core's separate module royalty advertisement allows 500,000. Delivery accepts only completed receipts from its bound Market, whose core royalty advertisement returns zero without calling a module. Reservation and scope reads use 100,000. Replies have exact bounded encodings. A failed required query is reported explicitly. A valid explicit lack of ERC2981 support means zero underlying royalty; malformed ERC165 support is not accepted as that declaration.

A positive immutable NFT fee requires a recipient other than zero or the canonical payout relay. Positive execution and ownership payout quotes reject the paying account and that relay as well. Zero amount entries create no liability; unrelated action accounts remain valid payees.

These NFT modules require the ERC721/ERC165 interaction model they document. A different token standard or permission system, including a legacy marketplace with its own transfer API, needs an appropriate module. The generic account can support those modules without rewriting NFT semantics into the core.

Runtime hashes do not freeze external storage, proxy implementation slots, royalty policies or target administration. Consumers choose which dependencies they accept. A new version of a first party module is deployed at a new address and explicitly accepted by clients.
