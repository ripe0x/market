# Market module schemas and discovery

The implemented ownership collection is ERC1155, with immutable unique positions, quantity series and separate receipt kinds. The core has no NFT asset assumption. First party modules cover NFT delivery and bids, reserved operations, the two native fee permissions, reserved mint quantities, reusable licenses and explicit execution profiles. `NFTBidAction` remains an optional transferable bid position module. [QUANTITIES.md](QUANTITIES.md) defines ownership and native acquisition; this page defines the module policies layered on them.

| Account family | Module interface | Provenance and callback base |
| --- | --- | --- |
| Unique position | `IActionModule`, `IActionRoyalty` | `IMarket.isAccount`, `ActionBase` |
| Quantity series | `ISeriesModule`, `IActionRoyalty` | `ISeriesMarket.isSeries`, `SeriesBase` |
| Ordinary offer | `IOfferModule` | `IOfferMarket.isOffer`, `OfferBase` |

Each base authenticates its own fixed Market, account kind, module binding and callback context. Factory provenance admits compatible code without a separate module approval or registration. It does not grant authority over a target's resources or certify implementation behavior.

The modules in the following table expose `SCHEMA_ID` for their exact config encoding. The additional series and profile modules use the declared Solidity structs documented below; they do not expose that getter. Interface support describes a callable surface, not a review of its behavior.

Each `SCHEMA_ID` is `keccak256` of the exact UTF-8 string below:

| Module | Schema string |
| --- | --- |
| `NFTDeliveryAction` | `market.nft-delivery.config.fee-terms.1` |
| `NFTBidOffer` | `market.nft-bid-offer.config.fee-terms.1` |
| `NFTBidAction` | `market.nft-bid.config.fee-terms.1` |
| `ReservedAction` | `market.reserved-operation.config.1` |
| `NFTFeeRights` | `market.nft-fee-rights.config.1` |

## Execution context

Unique accounts expose transient `holder`, `actor`, `payer`, requested `beneficiary`, `suppliedValue` and `inputHash` during execution. `IActionModule.onExecute` retains its actor, value, config, terms and input arguments; modules can authenticate the additional account fields. Existing NFT, reservation and Income inputs retain their documented destination rules. `executeTo` authenticates a request, but cannot make arbitrary module code obey it. `ProfiledAction` explicitly binds its target output to that request.

Series callbacks receive `SeriesExecutionContext` with holder, actor, payer, beneficiary, quantity and supplied value. OwnerOnly requires the caller to be the selected holder. ModuleControlled leaves fulfillment conditions to the committed module. The direct native actor and payer are the actual caller; these interfaces do not provide universal signatures, delegated EOA execution or an independent payer argument. A wallet or router is itself that caller. Context clears after the invocation. [EXECUTION-PROFILES.md](EXECUTION-PROFILES.md) describes the implemented limits.

## Economic outcomes

In the table, the acquisition price is the account's native ask. The execution price is the module's separate committed or scheduled amount. Credits stay owed to their named beneficiaries until withdrawn, independently of later position or receipt ownership.

| Module and access | Ownership purchase | Execution and destination | Credits created by execution | Terminal recovery |
| --- | --- | --- | --- | --- |
| NFT delivery, `OwnerOnly` | Buyer pays the ask and receives the position. Seller, module fee recipient and required royalty recipient receive the quoted credits. | Controller supplies zero ETH and selects the recipient of the configured NFT. Successful delivery completes the action. | None; any native purchase allocates its deductions and seller proceeds separately. | Unallocated ETH belongs to the frozen closing holder. Cleanup can return the configured NFT if it remains in, or later returns to, the account. |
| Ordinary NFT bid, `OfferAccount` | No live ownership token or acquisition path. | An eligible NFT owner supplies zero ETH to `fill`; the scheduled purchase delivers to the fixed recipient. | Seller's chosen `proceedsTo` receives net proceeds; the fee and required royalty go to their beneficiaries. | Unallocated ETH belongs to the immutable maker. After completion, the maker can claim one receipt. Its ownership has no effect on recovery. |
| NFT bid, `ModuleControlled` | Buyer pays the ask, credited in full to the seller, and receives control of the position. This does not certify its current funding or capacity. | An eligible NFT owner supplies zero ETH. The account allocates the scheduled gross price from available capital to credits and delivers the NFT to its current controller. | Seller's chosen `proceedsTo` receives net proceeds; the module fee and required royalty go to their respective beneficiaries. | Remaining unallocated ETH belongs to the frozen closing holder. Filled NFTs have already gone to the controller; module cleanup removes the candidate entry. |
| Reserved operation, `OwnerOnly` | Buyer pays the ask, credited in full to the seller, and receives the position. Quote and settlement require current recorded backing. | Controller supplies exactly `price`. The account forwards exactly `targetValue` to the committed target and requires consumption of the exact grant. | The issuer receives `price - targetValue`. | Unallocated ETH belongs to the frozen closing holder. Module cleanup asks the target to release the grant and reports its observed final state. |
| Reserved operation, `ModuleControlled` | Buyer pays the ask, credited in full to the seller, and receives the position. Quote and settlement require current recorded backing. | Any actor satisfying the module and target conditions supplies exactly `price`; exactly `targetValue` reaches the target. | The controller at exercise receives `price - targetValue`. | The same holder recovery and target cleanup rules as the owner only mode apply. |
| NFT income permission, `OwnerOnly` | Buyer pays the ask, credited in full to the seller, and receives the collection permission. | Controller supplies zero ETH and names a beneficiary, minimum amount and at most 32 canonical sources. The account collects its assigned source credits and remains active. | All available capital is credited to the selected beneficiary. Existing credits and reserved acquisition amounts are excluded. | No terminal path: no expiry, cancellation or completion. The bounded collection operation remains the income exit. |
| NFT rate permission, `OwnerOnly` | Buyer pays the ask, credited in full to the seller, and receives the rate permission. | Controller supplies zero ETH and selects a future default from zero through 100 bps. Existing account terms remain fixed; the right remains active. | None. | No terminal path or general capital recovery. The account is issued with zero activation funding. |

Native acquisition overpayment becomes a credit to the acquiring caller. `buyAndExecute` keeps that refund and the acquisition price separate from its explicit execution budget. Failed combined execution reverts acquisition and all associated effects. Existing credits survive every closure and remain excluded from unallocated ETH recovery.

Successful settlement events describe credits or completed module operations. Receipt of a credited ETH payout is established by a successful withdrawal. Market's ERC2981 advertisement is a separate compatibility quote; native settlement uses the mandatory ownership sale policy and its full deductions. Outside venues decide whether to honor an advertised royalty.

## NFT fee commitments

Every NFT trading module takes an `INFTFeePolicy` in its constructor. The module permanently binds that policy address and the recipient returned during construction. `feeBps()` reads the policy's current default for a new activation. Each creation config includes `expectedFeeBps`, which must equal that default exactly. A changed rate causes activation to revert, even when the new rate is lower. The caller can read the new rate and explicitly accept it in a new request.

Activation snapshots `abi.encode(uint16 feeBps, address feeRecipient)` before NFT custody calls. Every later quote, fill and delivery ownership sale reads that account's snapshot. Partial fills, later funding, ownership changes and repeated delivery ownership resales retain the accepted rate and recipient. Existing economic reads do not depend on another successful current policy query. `viewOf(account)` exposes the accepted fee; the module's `feeBps()` getter is not the fee of every account it has issued.

The canonical policy is `NFTFeeRights`, initialized before the trading modules are constructed. Its starting default is 100 bps and its Rate NFT can change future defaults from zero through 100. Its income account never changes. The core permits alternative modules and policies; canonical membership alone does not certify them. The different NFT schema strings above identify the addition of exact fee consent to config.

## NFT delivery

Constructor: `NFTDeliveryAction(IMarket market, INFTFeePolicy feePolicy)`.

Config: `abi.encode(NFTDeliveryAction.Config(IERC721(nft), tokenId, expectedFeeBps))`.

Required core policies: `OwnerOnly`, holder cancellation enabled, `HolderAtClose`, zero fixed beneficiary. Activation checks that the issuer currently owns the configured NFT, uses that issuer's approval to the module to escrow it, then verifies custody. A configured NFT already sent to a prospective account cannot substitute for issuer origin. Unrelated ETH or NFTs at the address do not block issuance.

Activation terms: `abi.encode(uint16 feeBps, address feeRecipient)`, accepted once under the exact fee consent above.

Execution input: `abi.encode(address recipient)`. Supplied execution value must be zero. The recipient must be nonzero and different from the delivering account. For an external ERC721, the module calls `transferFrom` from the account, verifies `ownerOf`, and completes; that path invokes no ERC721 receiver callback. For an eligible completed receipt from the bound Market, it instead transfers one ERC1155 unit with `safeTransferFrom` and performs the required receiver check. A receiver rejection rolls back delivery.

Native ownership sale terms: empty bytes means a maximum royalty of 10,000 basis points. Otherwise encode `abi.encode(uint16 maxRoyaltyBps)`, at most 10,000. Both the quote and settlement require a bounded `ownerOf` read confirming that the account still holds the configured NFT. An unavailable read or different owner fails the sale. The gross price pays the account's committed NFT fee, the capped required royalty, and seller base proceeds. The account separately enforces `minSellerProceeds`. Native ownership purchase and delivery are separate operations, so there is no second fee when the holder executes delivery. Standalone purchase confirms present custody; only `buyAndExecute` can also require delivery to succeed in that same transaction.

Terminal cleanup: empty input returns the configured NFT to the frozen closing holder. That holder may encode another recipient. Anyone may trigger cleanup to the fixed closing holder. While the NFT is absent, repeated cleanup returns `abi.encode(false)`. If that same configured NFT later returns to the account, the frozen closing holder's entitlement still applies and cleanup can deliver it again. A failed ownership query is explicit. Cleanup never searches for or sweeps unrelated NFTs.

Typed reads:

| Method | Result |
| --- | --- |
| `configOf(account)` | Collection, token ID and exact activation fee consent |
| `viewOf(account)` | Config, lifecycle, active flag, custody known flag, escrow flag, fixed fees and closing holder |
| `accountForToken(nft, tokenId)` | Matching active account derived from authoritative custody, including an unlisted account; zero for no match; failed ownership read reverts |
| `quoteOwnershipSale(account, buyer)` | Native account ownership quote and required deductions |

A consumer starts with a collection and token ID, finds the custodian, authenticates membership and module binding, checks the config and native ask, then calls `buyAndExecute` and verifies final custody. An unlisted entitlement remains discoverable and executable by its holder.

This module refuses current-generation live action tokens, including expired tokens awaiting finalization. Those positions use their own native ask. Completed receipts can be delivered as collectibles because their ownership conveys no live execution or recovery authority. Other generations require explicit integration review.

## Ordinary funded NFT bids

Constructor: `NFTBidOffer(IOfferMarket market, INFTFeePolicy feePolicy)`.

Create through `Market.createOffer(OfferSpec(module, deadline, recipient, config))`. The maker is the actual factory caller; zero recipient resolves to the maker. Configuration is `abi.encode(INFTBidOffer.Config(nft, anyToken, tokenId, schedule, maxFills, expectedFeeBps))`, using schema `market.nft-bid-offer.config.fee-terms.1`. Activation terms encode the accepted fee tuple once. No live NFT is minted.

Fill through `IOfferAccount.fill(abi.encode(tokenId, minProceeds, proceedsTo))` with zero supplied ETH. The authenticated actor must own the selected token and approve the module. Delivery goes to the fixed offer recipient, which must differ from that actor. The whole gross price is allocated into protected credits, and delivery is checked. The final permitted fill settles the offer. The maker can claim one collectible receipt in a later call after completion.

The module exposes `configOf`, `viewOf`, `quoteFill`, `fills`, `remaining`, `priceAt`, `scopeFor`, `scopeOf`, `candidateCount`, `candidates` and `prune` through `INFTBidOffer`. Its schedule interpolation, NFT fee and royalty policy, seller minimum, criteria and bounded pagination follow the rules below. The shared NFT economic library has no external deployment or mutable state. The [offer specification](OFFERS.md) defines account authority, funding, recovery and receipt semantics.

## Optional transferable NFT bid positions

Constructor: `NFTBidAction(IMarket market, INFTFeePolicy feePolicy)`.

Config uses schema `market.nft-bid.config.fee-terms.1` and encodes `NFTBidAction.Config` in this field order:

| Field | Type | Meaning |
| --- | --- | --- |
| `nft` | `IERC721` | Accepted collection |
| `anyToken` | `bool` | Collection scope when true |
| `tokenId` | `uint256` | Specific token; canonical zero for collection scope |
| `schedule` | `Schedule` | `startPrice`, `endPrice`, `startTime`, `endTime` |
| `maxExecutions` | `uint64` | Positive total fill capacity |
| `expectedFeeBps` | `uint16` | Exact rate accepted when the account activates |

Required policies: `ModuleControlled`, holder cancellation enabled, `HolderAtClose`, zero fixed beneficiary. Funding is available execution capital and can be replenished by direct ETH donations. The schedule interpolates linearly and clamps at the endpoints; `endTime` is the interpolation endpoint, not the account expiry. Fills independently require the start time to have arrived and the account to be active.

Between the endpoints, let `elapsed = timestamp - startTime` and `duration = endTime - startTime`. Increasing schedules use `startPrice + floor((endPrice - startPrice) * elapsed / duration)`. Decreasing schedules use `startPrice - floor((startPrice - endPrice) * elapsed / duration)`. The mathematical price therefore rounds down while increasing and up while decreasing, in whole wei. Halfway from 10 to 13 wei the price is 11 wei; halfway from 13 to 10 wei it is 12 wei. A zero duration schedule uses `endPrice` at or after its start, and `startPrice` before it. The contract's `priceAt` and `quoteExecution` expose this exact rule.

Activation terms are the same accepted fee tuple as delivery and remain fixed through every partial fill and ownership transfer.

`maxExecutions` counts successful purchases. It does not establish distinct token IDs or retained inventory. The account may purchase an otherwise qualifying token again after its recipient has disposed of it; a strategy requiring uniqueness must express that condition separately.

Execution input: `abi.encode(uint256 tokenId, uint256 minProceeds, address proceedsTo)`. Supplied execution value must be zero. The actor must own the eligible token and approve this module. The current controller must differ from that actor, so a no-op self transfer cannot consume capacity as a purchase. The module validates funding and deductions, consumes capacity, creates protected credits for the whole gross price, moves the actor's token to the current controller, and verifies ownership. Failure restores capacity, credits and token state together. The final permitted fill completes; an earlier fill leaves the account active and invalidates its ownership ask.

Native ownership resale has an explicit empty deduction policy. Buying a funded bid position transfers control of its remaining operation and its holder recovery entitlement under the committed terms. The ownership quote does not certify funding, remaining capacity or immediate fillability; a consumer purchasing for those properties checks them in the same transaction. Purchase proceeds and refund credits stay protected inside the account and never increase its spendable bid capital.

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

## Native NFT income and rate permissions

Constructor: `NFTFeeRights(IMarket market, uint16 initialFeeBps, address incomeOwner, address rateOwner)`. The initial rate must be at most 100 bps. The owners are fixed, nonzero destinations other than the policy itself or the canonical payout relay.

Anyone may call `initialize()` once. It creates both accounts atomically through ordinary `Market.create` calls and returns their addresses. The module accepts activation only from its own issuance sequence, with the expected role, actual canonical account, owner and complete policies. Calling the factory independently cannot create an additional authoritative fee right. `currentFee()` is unavailable until initialization completes.

Config is `abi.encode(NFTFeeRights.Role.Income)` or `abi.encode(NFTFeeRights.Role.Rate)`, with enum values zero and one. Activation terms are `abi.encode(Role role, uint16 maximumFeeBps)`, where the maximum is 100. Both accounts use `OwnerOnly`, deadline zero, `holderMayCancel == false`, `HolderAtClose` with a zero fixed beneficiary, and zero activation funding. Both always return `complete == false`; neither has a release operation.

Income input is `abi.encode(address recipient, uint256 minimumAmount, address[] sources)`. At most 32 entries may name canonical unique action, series or offer accounts from this Market, excluding the income account itself. Each call requests only that income account's `withdrawCredit` amount to itself. The operation then allocates all `availableCapital()` to the selected beneficiary and returns `abi.encode(uint256 creditedAmount)`. It enforces the minimum and rejects zero, the income account and the canonical relay as beneficiary. Empty source lists are allowed. All source transfers and allocations revert together on failure. The operation creates a protected credit; the beneficiary withdraws separately through the usual account API.

Rate input is `abi.encode(uint16 newFeeBps)`, bounded from zero through 100. The operation updates the future default and returns `abi.encode(uint16 newFeeBps)`. Both roles require zero supplied ETH and the exact role account's current controller. ERC721 approval alone confers no execution authority.

Typed reads are `incomeAccount()`, `rateAccount()`, `initialIncomeOwner()`, `initialRateOwner()`, `initialized()`, `feeBps()`, `MAX_FEE_BPS()`, `MAX_SOURCES()` and `currentFee()`. The last returns `(uint16 feeBps, address feeRecipient)` under `INFTFeePolicy`, which the module also advertises through ERC165. Inspect each returned account's canonical membership, binding, config, immutable policies and current native ask before acquiring it.

Income rights transfer with pending credits assigned to their fixed account and future fees, subject to the accepted module rules and actual trading activity. Already allocated beneficiary credits and native sale proceeds remain separate liabilities. A claim can also allocate unallocated ETH previously received by the income account. The rate holder may set future defaults to zero. There is no minimum income, guaranteed volume, global income enumeration, administrator rescue or arbitrary account call path. Native ownership resale of both permissions uses the inherited empty payout policy. [FEE_RIGHTS.md](FEE_RIGHTS.md) provides the full integration and transfer semantics.

## Reserved operations

Constructor: `ReservedAction(IMarket market)`.

Config: `abi.encode(ReservedAction.Config(target, operation, price, targetValue))`, using the `IReservedActionTarget` interface. `operation` is the complete committed operation bytes. `targetValue <= price`.

Core policies: holder cancellation enabled, `HolderAtClose`, zero fixed beneficiary. `OwnerOnly` restricts execution to the controller; `ModuleControlled` permits the module's public exercise flow. The module does not duplicate that choice in config.

The target must implement `IReservedActionConsent` as well as `IReservedActionTarget`. During authenticated activation, the module first calls the target through the account to approve one exact reservation request: issuer, module as operator, operation hash, deadline and target value. The module then calls `reserve` as the issuer's authorized operator. The target must match and consume the executor's approval, independently authorize the resource owner and operator, and record the grant. The module checks the recorded reservation afterward. Activation terms encode the target's runtime code hash.

`ReservedActionTarget` supplies this consent and reservation bookkeeping. `reservationApproval(executor)` is the hash of the pending request, scoped to that executor and target. An executor can replace or clear its pending approval. A successful grant consumes it; a failed grant reverts the entire change. Clearing an approval does not revoke a granted reservation. Each executor can still receive at most one reservation ever, and a live grant retains its original operation, deadline and value. The historical helper remains at its original source path.

The target's `_authorizeReservation(owner, caller, operation, value)` hook validates resource authority and its application-specific operation and payment constraints before a grant is recorded. A target may accept a nonzero value when its operation uses that payment. The helper itself does not select a payment recipient or application economics.

Native ownership sale policy requires the committed target code hash and a bounded readable reservation with matching operation hash, deadline, target value and Reserved state. Both `quoteOwnershipSale` and purchase settlement enforce this policy; neither allocates a module deduction. A successful check establishes the target's current recorded grant. The buyer still accepts the target's behavior and mutable dependencies, and a consumer requiring a particular result checks that result after atomic acquisition and execution.

Execution takes exact supplied value equal to `price`. It calls only the committed target's `performAction(operation, input)` through the account, forwards exactly `targetValue`, and verifies the reservation became consumed with matching terms. The target validates any dynamic `input`.

The execution result is the raw low level call returndata. Since `performAction` returns `bytes`, decode the result once as `bytes` before decoding the target's inner payload. For the switchboard, use `abi.decode(abi.decode(result, (bytes)), (bool))` to read its resulting setting.

The remainder `price - targetValue` becomes a credit. For `OwnerOnly`, its beneficiary is the issuer. For `ModuleControlled`, it is the controller at exercise. Native ownership resale has no deduction. External target refunds received by the account become capital and follow the account's recovery policy.

Terminal cleanup takes empty input and calls the committed target's idempotent `releaseReservation`. It verifies that the reservation no longer remains Reserved and emits `ReservationCleanup(account, target, state)` with the observed resulting state. The event reports a cleanup observation, so repeated cleanup or cleanup after consumption does not claim that a new release transition occurred. It never chooses a generic NFT or ETH residual recipient. Releasing an old reservation must not erase a newer reservation at the same target scope; the reusable target helper enforces this.

Typed reads: `configOf`, `viewOf` and `accountForScope(target, scope)`. The view reports operation, price, target value, state, deadline, access, payee, target code match, whether the reservation read succeeded and the recorded reservation terms. It does not return a scope. Discovery starts with a resource: use the target's resource-to-scope derivation, then `accountForScope(target, scope)`. That lookup validates the scope pointer's core, module, target, runtime code commitment, liveness and reservation terms. The consumer also checks the desired operation. There is no generic reverse scope lookup or global action index.

`IReservedActionDiscovery` is a separate optional ERC165 extension exposing `scopeExecutor`. The target helper's pointer may remain after expiry. A nonzero pointer is not a live offer. The lookup and consumer validate current liveness rather than treating it as one.

### Independent non-NFT example

`ReservedSwitchboard` owns named resources with a boolean configuration. A controller authorizes a reservation for one exact change. Its `scopeOf(resource)` and `scopeExecutor(scope)` expose the opportunity directly. `ReservedSwitchConsumer.acquireAndSet` accepts a target, resource, desired setting, maximum purchase price and buyer deadline; it discovers the account, authenticates the chosen core and module, reads all committed operation and offer data, acquires and exercises, and verifies the resulting resource state.

The example admits only the canonical 64 byte `abi.encode(bytes32 resource, bool desiredValue)` operation and a zero target value. It rejects unsupported operation encodings or nonzero target values before recording a reservation. An action can still charge a positive execution price, all of which becomes the access mode's designated payee credit. The switchboard needs no application payment balance or withdrawal mechanism. Generic reservation targets remain able to accept nonzero target value under their own explicit economics.

The grant remains valid if the resource changes controller or its old controller revokes operator approval. This preserves the granted entitlement for its stated lifetime. A resource integrator must expose outstanding grants to prospective resource owners and choose any transfer acknowledgement or restrictions the application requires.

The consumer retains the historical receipt and records the initiating caller's residual capital entitlement. Anyone may trigger recovery to that beneficiary; only the beneficiary may redirect it. Exact acquisition plus exercise funding avoids refund credits left inside the consumer. Its postcondition checks the desired resulting setting; the setting may already have had that value before execution.

## Quantity modules

Both modules below derive from [SeriesBase](../../contracts/actions/SeriesBase.sol), require OwnerOnly, authenticate the complete `SeriesExecutionContext`, and use the account's bounded ordinary calls. Their native sale policy takes no deductions and their separate royalty advertisement is zero.

| Module | Config | Required usage and input | Result |
| --- | --- | --- | --- |
| [ReservedMintSeries](../../contracts/series/ReservedMintSeries.sol) | `abi.encode(Config(target))` | Consumable; nonzero deadline; reserve per unit equals the target price; empty execution input and zero supplied ETH | Consumes the selected units and mints that quantity of NFTs to the authenticated beneficiary |
| [ReusableLicenseSeries](../../contracts/series/ReusableLicenseSeries.sol) | `abi.encode(Config(target, artwork))` | Reusable; zero reserve; quantity one; `abi.encode(bytes32 value)` and zero supplied ETH | Updates the licensed artwork value without consuming the held unit |

Reserved mint activation reserves the entire committed supply in the target and snapshots its runtime hash, unit price and reserved capacity. Execution spends only the consumed units' reserve, checks returned token ownership and reservation accounting, and returns encoded token IDs. The example target supports at most 128 mints per invocation. Terminal cleanup releases unused target capacity independently of native refund claims.

Reusable license activation binds the artwork to its series and snapshots the target runtime hash. Execution verifies the new value and revision. Its target accepts one series per artwork permanently, with no artist edit override or replacement path. Cleanup has no additional asset operation.

The concrete targets, funding rules, claims and acceptance scenarios are detailed in [QUANTITIES.md](QUANTITIES.md). The kernel's native ETH reserve is separate from any external asset obligation a different module introduces.

## Typed execution profile

[ProfiledAction](../../contracts/execution/ProfiledAction.sol) is a unique position module. Config is `abi.encode(ExecutionProfileConfig(identity, target, operation, executionValue, maxChoice, completeOnSuccess))`; input is `abi.encode(ExecutionProfileInput(choice))`. It requires OwnerOnly and the exact exercise value. Its activation terms bind the profile version and config hash. Native ownership resale has no module deduction.

The immutable identity selects the action account, its fixed shared executor or an explicitly consenting supported holder wallet. The module verifies the target's returned and recorded result. This concrete wallet integration does not implement series execution, ERC7579 or universal wallet adaptation. See [EXECUTION-PROFILES.md](EXECUTION-PROFILES.md) for the exact authorization boundary.

The example `ProfiledOperationTarget` requires a separate immutable grant for `(native account, operation, actual executor)`, plus a valid live execution context. Grant capacity is per combination, not a global supply cap. The resource controller can withdraw earned exercise payments with `withdrawRevenue`; that target holds no native Market credits or refund reserves. Withdrawal cannot edit or replenish a grant, and a failed payment leaves its balance unchanged.

## Bounds and dependency assumptions

NFT queries use 30,000 gas per ERC165 check, 200,000 for a collection royalty and 50,000 for ownership. The core's separate module royalty advertisement allows 500,000. Delivery accepts only completed receipts from its bound Market, whose core royalty advertisement returns zero without calling a module. Reservation and scope reads use 100,000. Replies have exact bounded encodings. A failed required query is reported explicitly. A valid explicit lack of ERC2981 support means zero underlying royalty; malformed ERC165 support is not accepted as that declaration.

A current fee policy read is bounded to 50,000 gas and an exact 64 byte tuple. Rates above 100 bps or an invalid positive fee recipient fail. Every activation must preserve the module's constructor recipient binding and the caller's exact rate consent. Saved activation terms receive the same fee validation. Positive execution and ownership payout quotes reject the paying account and the canonical relay as well. Zero amount entries create no liability; unrelated action accounts remain valid payees.

External NFT collections use the ERC721/ERC165 interaction model documented here. Delivery additionally supports completed native ERC1155 receipts from its bound Market through the explicit one unit route above. General ERC1155 asset lots and other permission systems, including a legacy marketplace with its own transfer API, need an appropriate module. The generic account can support those modules without rewriting NFT semantics into the core.

Runtime hashes do not freeze external storage, proxy implementation slots, royalty policies or target administration. Consumers choose which dependencies they accept. A new version of a first party module is deployed at a new address and explicitly accepted by clients.
