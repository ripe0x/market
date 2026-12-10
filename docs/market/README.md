# Market architecture and integration

Market `1.0.0` is the first canonical release of the immutable market for authorized actions. The implementation is under `contracts/`; [historical records](HISTORY.md) describe earlier experiments. The [design specification](SPEC.md) records the intended semantics. This document describes the actual contract surface and the decisions an integrator must make. [STATUS.md](STATUS.md) records verification evidence and remaining limits.

See [Market’s purpose](PURPOSE.md) for the goals and decisions behind these interfaces, and the [deployment readiness review](reviews/2026-12-10-erc1155/release-readiness.md) for current gaps.

## A minimal contract system

`Market` combines the factories and ERC1155 ledger. Its constructor checks the exact code hashes of three stateless kernel deployers and a predeployed structural metadata helper, obtains fixed ActionAccount, OfferAccount and SeriesAccount implementations through caller bound CREATE2, deploys a stateless PayoutRelay, and commits an optional renderer address. Right creation deploys an OpenZeppelin immutable argument clone, registers canonical membership, runs authenticated module activation, mints through the standard ERC1155 receiver check, and finishes activation atomically. Ordinary offer creation follows its separate authenticated activation path without minting an ownership token. There is no public mint endpoint. Callbacks can inspect membership and the current setup phase, but no unfinished issuance persists between successful transactions. Membership during activation does not imply an active, owned or tradable position.

`isAccount(account)` authenticates a right account in this specific core. `isOffer(offer)` authenticates an ordinary offer. `isSeries(account)` authenticates a quantity series. These registries are disjoint. `accountOf(id)` accepts only right records; `offerOf(id)` accepts only ordinary offers; `recordOf(id)` accepts every known kind, including a use receipt that resolves to its originating series. Account IDs encode their addresses; use receipt IDs have their own range above the address space. Lookups validate kind and provenance independently of token existence. `tokenOwner(record)` returns zero without a token, including a live offer or burned right. The custom ownerOf convenience accepts unique units and receipts, reverts without a token and rejects series. ERC1155 balanceOf(holder,id) and totalSupply(id) describe quantities. ERC721 is not advertised.

The kernel accepts modules permissionlessly. Membership proves the account's core rules. Consumers also pin the modules and external target assumptions they accept.

## Identities

The following table describes unique right accounts. Native quantity creation, per holder orders, common acquisition, claims and receipts are specified in [QUANTITIES.md](QUANTITIES.md). Concrete account, shared and wallet execution are specified in [EXECUTION-PROFILES.md](EXECUTION-PROFILES.md). Ordinary offers have a fixed maker and recipient, with no live controller or ownership token. Their [complete semantics](OFFERS.md) cover fills, partial completion, cancellation, accounting and historical receipts.

| Read | Meaning |
| --- | --- |
| `issuer()` | Authenticated factory caller, permanently committed |
| `tokenOwner()` | Current ownership token holder, including completed receipts |
| `controller()` | Current holder while active and before the exclusive action deadline; zero otherwise |
| `actor()` | Authenticated actor during activation, acquisition, execution or release; zero while idle and not set by withdrawal, direct cancellation or expiry finalization |
| `closingHolder()` | Holder captured at the first terminal transition |
| `resolvedEthRecoveryBeneficiary()` | Frozen beneficiary for unallocated terminal ETH |
| `creditOf(beneficiary)` | Separate ETH liability owed to that beneficiary |

A consumer contract calling `buy` becomes the owner. A router calling `create` becomes the issuer. Neither call impersonates its own user. Use an explicitly designed consumer or adapter when identity matters.

## Creating an action

The common types are in `contracts/MarketTypes.sol`. `CreateSpec` contains the module, exclusive deadline, `ExecutionAccess`, `holderMayCancel`, `EthRecoveryMode`, fixed beneficiary when applicable, and the complete module config. Zero deadline means no deadline. Zero initial owner resolves to the issuer.

```solidity
ActionAccount account = market.create{value: funding}(spec, initialOwner);
```

`createAndList(spec, initialOwner, ask)` also initializes a native offer. It is valid only when the initial owner resolves to the issuer. A gift is created unlisted so its recipient retains the decision to sell it.

The module's runtime code hash and complete config are embedded in clone code. Activation terms are written once. `commitmentHash()` includes chain, core, implementation, account, fixed terms and activation terms. Readable values remain available alongside the hash.

First party modules validate the core policies they require. A future conditional module can use `FixedBeneficiary` recovery so acquiring the position does not grant unconditional withdrawal of its collateral.

## Native ownership offers

`setAsk(AskParams)` is controlled by the live holder. `AskParams` contains gross price, optional exclusive offer expiry, minimum seller base proceeds and module seller terms. `offer()` returns the full stored `Offer`, structural availability and its identity hash. `quoteOwnershipSale(buyer)` adds the module's required deductions and seller proceeds; an unavailable or invalid required policy reverts instead of fabricating a zero deduction.

`BuyLimits` binds an exact offer, maximum gross price and optional buyer freshness deadline. The buyer deadline is inclusive. The account and offer deadlines are exclusive.

```solidity
(Offer memory terms, bool available, bytes32 offerHash) = account.offer();
require(available, "unavailable");
BuyLimits memory limits = BuyLimits(offerHash, maximumPrice, validUntil);
account.buyAndExecute{value: terms.price + executionValue}(
    limits, executionValue, operationInput
);
```

This sketch assumes the consumer has already authenticated the core, module, commitments and resource. The independent example under `examples/market` performs those checks and validates the resulting non-NFT resource state.

Native acquisition acquires for msg.sender and performs the required ERC1155 receiver callback while the account remains in Acquiring. The combined call dispatches execution internally with the original actor. It never temporarily releases the guard, invokes `this.execute`, or relies on `tx.origin`. Any failure reverts acquisition, credits, target effects and execution together.

All positive quantity unique ownership routes, including a self transfer, invalidate the ask. Zero amount ERC1155 transfers do not change asks. Execution invalidates it even when an action remains active. Donations, approvals and credit withdrawals do not. External target changes are not automatically part of an offer hash; consumers still validate the resource conditions they require.

## Capital, settlement and recovery

The invariant is `balance >= totalCredits + reservedBudget`. `availableCapital()` is the balance less both quantities. Native acquisition reserves all incoming ETH before an external read. Each acquisition allocation reduces the reserve and increases the matching beneficiary credit. Only the explicitly designated execution value becomes execution capital before the operation.

Settlement creates credits. It does not promise that every recipient's wallet has already received ETH. `withdrawCredit(recipient)` redirects only the caller's credit. `releaseCredit(beneficiary)` lets anyone trigger payment to that same beneficiary. Failure restores the credit. A refusing recipient does not prevent other beneficiaries from withdrawing.

The relay forwards exactly `msg.value` with empty calldata. A payout recipient sees the relay as caller. Intentional module operation calls still originate from the action account. An NFT bid's authorized `transferFrom` originates from its bound module, which holds the seller's token approval.

Positive credits cannot name zero, the paying account or its canonical payout relay as beneficiary. The relay has no authority to claim or redirect a liability. Fixed ETH recovery cannot name that relay either, and the ledger rejects it as an ownership destination on issuance and every transfer route. Zero amount payout entries create no liability. Another action account remains a valid beneficiary when its own logic can manage the proceeds.

After closure, `HolderAtClose` resolves unallocated ETH to the closing holder. `FixedBeneficiary` resolves it to the committed beneficiary. The beneficiary can call `withdrawUnallocatedEth(recipient, amount)`; anyone can call `releaseUnallocatedEth()` to pay the fixed destination. Neither path can spend credits.

Non-ETH cleanup is separate: `release(input)` invokes the bound module under the terminal cleanup phase. The module follows its explicit backing entitlement. There is no universal owner sweep or migration override.

## Lifecycle and composition

Persistent states are None, Active, Completed, Canceled and Expired. Expiry makes an Active account unexecutable and untransferable immediately, before someone calls `finalizeExpiry`. Completion preserves a receipt. Cancellation and finalized expiry burn it. Core closure does not depend on a successful module cleanup callback.

Transient phases are Idle, Activating, Acquiring, Executing, Releasing, Withdrawing and Finalizing. Setting or canceling an ask, acquisition, execution, cancellation, expiry finalization, cleanup and ETH withdrawals require Idle at their public account entrypoints. Authenticated module callbacks and core transitions operate in their assigned phases. Structural reads, passive receivers, ERC1155 operator approval changes and metadata refresh do not impose that account phase gate. The bound module may call through the account only during activation, execution or zero value cleanup; it may allocate credits only during execution. It never gains privileged ownership or terminal transition authority merely by calling the Market from an account.

Receiver hooks for ETH, ERC721 and ERC1155 are passive and available in every phase. Receiving a token does not guarantee that the configured module can manage it. Self ownership and ownership by the canonical payout relay are rejected. Other contracts and accounts may own positions when their own logic supports them; arbitrary custody cycles have no generic recovery guarantee.

First party module callbacks validate canonical membership, binding, phase, actor, supplied value, exact config, activation terms and input hash. A guard is keyed by the authenticated calling account across activation, execution and release. Independent accounts can compose through the same module within one transaction.

## Economics and discovery

| Module | Native ownership sale | Execution | Discovery |
| --- | --- | --- | --- |
| NFT delivery | Fixed module fee and strict underlying royalty, within seller limits | Zero supplied ETH; deliver configured NFT to selected recipient | Authoritative `ownerOf`, followed by canonical account and typed module validation |
| Ordinary funded NFT bid | No live ownership token or native ownership sale | `fill` with zero supplied ETH; funded price, fee, royalty and seller minimum; fixed recipient | Separate token and collection candidate scopes with bounded pages |
| Optional transferable NFT bid position | Explicit empty deduction policy | Zero supplied ETH; funded price, fee, royalty and seller minimum; current controller receives the NFT | Separate token and collection candidate scopes with bounded pages |
| Reserved operation | No deductions; requires the committed target code and a readable matching Reserved grant | Exact exercise price; exact target value; explicit remainder beneficiary | Target resource scope and recorded executor, followed by terms and reservation validation |
| NFT fee income right | No deductions | Current holder supplies zero ETH, collects assigned credits from bounded canonical sources and allocates available capital to a beneficiary | Fixed `incomeAccount()` lookup on the accepted fee policy |
| NFT fee rate right | No deductions | Current holder supplies zero ETH and sets a default from zero through 100 bps for future activations | Fixed `rateAccount()` lookup on the accepted fee policy |

Each NFT trading module binds an `INFTFeePolicy` address and its income recipient immutably at deployment. The canonical `NFTFeeRights` policy starts at 100 basis points and exposes the fixed income account plus a bounded current default. A creator's `expectedFeeBps` must match that default exactly during activation, which saves `abi.encode(uint16 feeBps, address feeRecipient)` once. Quotes, fills, partial fills and delivery ownership resales use those saved terms for the account's lifetime. The module's `feeBps()` getter describes new activations; `viewOf(account)` describes the account's accepted rate. The core has no fee.

`NFTFeeRights.initialize()` issues the Income and Rate NFTs atomically to the constructor's fixed initial owners. Both are ordinary `OwnerOnly` rights with no expiry or cancellation, and every successful exercise leaves them active. The Income holder selects up to 32 canonical sources per claim and credits the collected available capital to a beneficiary. The Rate holder can set a future default from zero through 100 basis points. Native asks and `buyAndExecute` apply to both. See [FEE_RIGHTS.md](FEE_RIGHTS.md) for the encodings, authentication and transfer semantics.

Pending credits assigned to the income account and future fees remain attached to that account when its NFT changes hands. Credits already allocated to another beneficiary, including the previous holder's native sale proceeds, remain that beneficiary's property. There is no universal income index, guaranteed trading volume, minimum future fee, or administrator recovery path. The permissionless core remains available to alternative modules and fee policies.

Ownership sale policies use a static call with a 500,000 gas limit and at most eight total payout entries, including zero amounts. Invalid, oversized or reverting results fail. Seller minimum proceeds applies to base proceeds after every deduction, even when the seller is also another payout beneficiary. Required royalties are queried with bounded gas and return data, validated and capped at price less the NFT fee.

The reservation sale policy verifies current backing in both the ownership quote and settlement. It checks the target code commitment and the grant's operation hash, deadline, target value and Reserved state. This establishes the target's current recorded grant; it does not freeze later target behavior or prove an arbitrary business outcome. A consumer acquiring for immediate use can require its own outcome after `buyAndExecute` in the same transaction.

An ownership quote for the optional transferable bid position does not certify its capital, remaining fills or current fillability. Consumers acquiring a position for those properties check the typed bid views and their required conditions in the acquisition transaction. Ordinary `NFTBidOffer` accounts have no ownership acquisition path. The [module economic outcomes](MODULES.md#economic-outcomes) distinguish ownership purchase, execution, fills, credits and terminal recovery for each supported mode.

Market's ERC2981 response advertises the bound module's ownership royalty. Native sale settlement instead uses the mandatory payout policy, including its module fees and seller limits. An advertised royalty is neither the total native deduction nor evidence that an outside venue paid it.

Bid pages bound entries examined. They are candidate enumeration, not a best price oracle or a snapshot across transactions. A stale cursor is reported explicitly. A consumer checks present liveness, price, capital, capacity, resource eligibility and its own proceeds limits immediately before filling.

Both funded NFT bid modules exclude their bound Market's ownership collection, including completed receipts. Their token ID and collection criteria do not describe a live action's remaining capital, capacity or external permissions. Live positions retain their native asks and atomic acquisition and execution. A future bid on a capability needs explicit criteria for the state the buyer requires. Other collections remain subject to the chosen collection's semantics.

The release promises supported resource lookups and bounded candidate enumeration. It does not offer a universal registry of arbitrary action meanings or global price ordering.

## Immutability and later changes

Each core and account commits its rules. A new compatible module can use the same core and collection. A change to common lifecycle, accounting or authority requires a new core and collection. Consumers opt in to those addresses explicitly. A website can show multiple generations without giving a new one authority over old positions.

Changing the future NFT fee default is an explicitly committed operation under those fixed rules. It cannot change a module or policy address, the income account, the 100 bps ceiling, or any existing activation terms. Changing those bindings or the permitted authority requires a new deployment and explicit adoption.

Migration uses permitted old exits and a new creation. Fixed beneficiary collateral, third party credits and binding commitments remain governed by their old terms. An immutable factory can continue creating old generation accounts after applications stop recommending it.

The code hash check detects changes to the bound module's runtime code. It does not freeze a proxy's implementation slot, a collection's royalty configuration, an upgradeable target or an external authority. Those dependencies are accepted and documented per supported module and action.

## Metadata

The fixed structural helper handles fallback metadata, bounded artwork calls and royalty advertisement. The metadata adapter binds one artwork contract immutably through `svg(address)`. The Market deployment uses `RepriseRenderer`, whose `reprise-neutral-solidity-v1` mapping depends only on the account address. It matches its separately versioned reference; it deliberately differs from the original Python handoff's address mapping. The original `ScoreRenderer` remains compatible, and both original artwork handoffs remain unchanged. See [MAPPING.md](../../reprise/MAPPING.md).

The core bounds rendering gas and return bytes and supplies structural fallback metadata. Required economics and structural reads never depend on rendering. There is no artwork setter. A completed unique position retains its original token as a receipt. Consumable series use creates a separate receipt for that invocation. The old optional `Scores` collection is outside Market deployment.

Normal and fallback metadata share lifecycle descriptions. An expired unique action awaiting finalization is described as unavailable for execution or transfer. Unused expired series units remain transferable claims, while execution and native asks are unavailable. A completed token is described as a transferable historical receipt whose ownership grants no live execution authority, earlier credits or frozen recovery rights. Its artwork remains tied to the account address.

The full [specification](SPEC.md), [security boundaries](SECURITY.md), [standards decisions](STANDARDS.md), [internal design review](INTERNAL-REVIEW.md), [deployment instructions](DEPLOYMENT.md) and [verification record](STATUS.md) complete this reference.
