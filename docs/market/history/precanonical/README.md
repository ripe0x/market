> Historical development record. These names, measurements and pins belong to [snapshot 1cc4497](https://github.com/ripe0x/market/tree/1cc4497f1495b5a281e5c666cf327658210c951b). See [the canonical Market release](../../README.md) for current source and verification.

# Market V2 architecture and integration

V2 implements an immutable market for authorized actions. The [design specification](https://github.com/ripe0x/market/blob/1cc4497f1495b5a281e5c666cf327658210c951b/docs/v2/SPEC.md) records the intended semantics. This document describes the actual contract surface and the decisions an integrator must make. [STATUS.md](https://github.com/ripe0x/market/blob/1cc4497f1495b5a281e5c666cf327658210c951b/docs/v2/STATUS.md) records verification evidence and remaining limits.

## A minimal contract system

`MarketV2` combines the factory and ERC721 ledger. Its constructor deploys a fixed `ActionAccountV2` implementation and a stateless `PayoutRelay`, and commits a renderer address. Creation deploys an OpenZeppelin immutable argument clone, registers canonical membership, runs authenticated module activation, mints internally, and finishes activation atomically. No public mint endpoint or pending setup state is exposed.

`isAccount(account)` authenticates membership in this specific core. `accountOf(tokenId)` authenticates both the address sized identifier and membership. `tokenOwner(account)` returns zero after burn. Ordinary ERC721 `ownerOf` retains its standard nonexistent token revert.

The kernel accepts modules permissionlessly. Membership proves the account's core rules. Consumers also pin the modules and external target assumptions they accept.

## Identities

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

The common types are in `src/v2/MarketTypes.sol`. `CreateSpec` contains the module, exclusive deadline, `ExecutionAccess`, `holderMayCancel`, `EthRecoveryMode`, fixed beneficiary when applicable, and the complete module config. Zero deadline means no deadline. Zero initial owner resolves to the issuer.

```solidity
ActionAccountV2 account = market.create{value: funding}(spec, initialOwner);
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

This sketch assumes the consumer has already authenticated the core, module, commitments and resource. The independent example under `examples/v2` performs those checks and validates the resulting non-NFT resource state.

Native acquisition has no receiver callback and acquires for `msg.sender`. The combined call dispatches execution internally with the original actor. It never temporarily releases the guard, invokes `this.execute`, or relies on `tx.origin`. Any failure reverts acquisition, credits, target effects and execution together.

All ownership routes, including a self transfer, invalidate the ask. Execution invalidates it even when an action remains active. Donations, approvals and credit withdrawals do not. External target changes are not automatically part of an offer hash; consumers still validate the resource conditions they require.

## Capital, settlement and recovery

The invariant is `balance >= totalCredits + reservedBudget`. `availableCapital()` is the balance less both quantities. Native acquisition reserves all incoming ETH before an external read. Each acquisition allocation reduces the reserve and increases the matching beneficiary credit. Only the explicitly designated execution value becomes execution capital before the operation.

Settlement creates credits. It does not promise that every recipient's wallet has already received ETH. `withdrawCredit(recipient)` redirects only the caller's credit. `releaseCredit(beneficiary)` lets anyone trigger payment to that same beneficiary. Failure restores the credit. A refusing recipient does not prevent other beneficiaries from withdrawing.

The relay forwards exactly `msg.value` with empty calldata. A payout recipient sees the relay as caller. Intentional module operation calls still originate from the action account. An NFT bid's authorized `transferFrom` originates from its bound module, which holds the seller's token approval.

Positive credits cannot name zero, the paying account or its canonical payout relay as beneficiary. The relay has no authority to claim or redirect a liability. Fixed ETH recovery cannot name that relay either. Zero amount payout entries create no liability. Another action account remains a valid beneficiary when its own logic can manage the proceeds.

After closure, `HolderAtClose` resolves unallocated ETH to the closing holder. `FixedBeneficiary` resolves it to the committed beneficiary. The beneficiary can call `withdrawUnallocatedEth(recipient, amount)`; anyone can call `releaseUnallocatedEth()` to pay the fixed destination. Neither path can spend credits.

Non-ETH cleanup is separate: `release(input)` invokes the bound module under the terminal cleanup phase. The module follows its explicit backing entitlement. There is no universal owner sweep or migration override.

## Lifecycle and composition

Persistent states are None, Active, Completed, Canceled and Expired. Expiry makes an Active account unexecutable and untransferable immediately, before someone calls `finalizeExpiry`. Completion preserves a receipt. Cancellation and finalized expiry burn it. Core closure does not depend on a successful module cleanup callback.

Transient phases are Idle, Activating, Acquiring, Executing, Releasing, Withdrawing and Finalizing. Public operations require Idle. The bound module may call through the account only during activation, execution or zero value cleanup; it may allocate credits only during execution. It never gains privileged ownership or terminal transition authority merely by calling the Market from an account.

Receiver hooks for ETH, ERC721 and ERC1155 are passive and available in every phase. Receiving a token does not guarantee that the configured module can manage it. Self ownership is rejected. Other contracts and accounts may own positions when their own logic supports them; arbitrary custody cycles have no generic recovery guarantee.

First party module callbacks validate canonical membership, binding, phase, actor, supplied value, exact config, activation terms and input hash. A guard is keyed by the authenticated calling account across activation, execution and release. Independent accounts can compose through the same module within one transaction.

## Economics and discovery

| Module | Native ownership sale | Execution | Discovery |
| --- | --- | --- | --- |
| NFT delivery | Fixed module fee and strict underlying royalty, within seller limits | Zero supplied ETH; deliver configured NFT to selected recipient | Authoritative `ownerOf`, followed by canonical account and typed module validation |
| Funded NFT bid | Explicit empty deduction policy | Zero supplied ETH; funded price, fee, royalty and seller minimum | Separate token and collection candidate scopes with bounded pages |
| Reserved operation | Explicit empty deduction policy | Exact exercise price; exact target value; explicit remainder beneficiary | Target resource scope and recorded executor, followed by terms and reservation validation |

NFT fee rate and recipient are immutable module constructor terms, also exposed in activation terms. The default deployment rate is 100 basis points; the constructor maximum is 100. Changing those terms requires a new module. The core has no fee.

Ownership sale policies use a static call with a 500,000 gas limit and at most eight total payout entries, including zero amounts. Invalid, oversized or reverting results fail. Seller minimum proceeds applies to base proceeds after every deduction, even when the seller is also another payout beneficiary. Required royalties are queried with bounded gas and return data, validated and capped at price less the NFT fee.

Bid pages bound entries examined. They are candidate enumeration, not a best price oracle or a snapshot across transactions. A stale cursor is reported explicitly. A consumer checks present liveness, price, capital, capacity, resource eligibility and its own proceeds limits immediately before filling.

The first funded NFT bid module excludes this Market's ownership collection, including completed receipts. Its token ID and collection criteria do not describe a live action's remaining capital, capacity or external permissions. Live positions retain their native asks and atomic acquisition and execution. A future bid on a capability needs explicit criteria for the state the buyer requires. Other collections remain subject to the chosen collection's semantics.

The release promises supported resource lookups and bounded candidate enumeration. It does not offer a universal registry of arbitrary action meanings or global price ordering.

## Immutability and later changes

Each core and account commits its rules. A new compatible module can use the same core and collection. A change to common lifecycle, accounting or authority requires a new core and collection. Consumers opt in to those addresses explicitly. A website can show multiple generations without giving a new one authority over old positions.

Migration uses permitted old exits and a new creation. Fixed beneficiary collateral, third party credits and binding commitments remain governed by their old terms. An immutable factory can continue creating old generation accounts after applications stop recommending it.

The code hash check detects changes to the bound module's runtime code. It does not freeze a proxy's implementation slot, a collection's royalty configuration, an upgradeable target or an external authority. Those dependencies are accepted and documented per supported module and action.

## Metadata

The metadata adapter binds one artwork contract immutably through `svg(address)`. The V2 deployment uses `RepriseRenderer`, whose `reprise-neutral-solidity-v1` mapping depends only on the account address. It matches its separately versioned reference; it deliberately differs from the original Python handoff's address mapping. The original `ScoreRenderer` remains compatible, and both original artwork handoffs remain unchanged. See [MAPPING.md](https://github.com/ripe0x/market/blob/1cc4497f1495b5a281e5c666cf327658210c951b/reprise/MAPPING.md).

The core bounds rendering gas and return bytes and supplies structural fallback metadata. Required economics and structural reads never depend on rendering. There is no artwork setter. The original completed ownership token is the default receipt; the old optional `Scores` collection is not part of V2 deployment.

Normal and fallback metadata share lifecycle descriptions. An expired action awaiting finalization is described as unavailable for execution or transfer. A completed token is described as a transferable historical receipt whose ownership grants no live execution authority, earlier credits or frozen recovery rights. Its artwork remains tied to the account address.

The full [specification](https://github.com/ripe0x/market/blob/1cc4497f1495b5a281e5c666cf327658210c951b/docs/v2/SPEC.md), [security boundaries](https://github.com/ripe0x/market/blob/1cc4497f1495b5a281e5c666cf327658210c951b/docs/v2/SECURITY.md), [deployment instructions](https://github.com/ripe0x/market/blob/1cc4497f1495b5a281e5c666cf327658210c951b/docs/v2/DEPLOYMENT.md) and [verification record](https://github.com/ripe0x/market/blob/1cc4497f1495b5a281e5c666cf327658210c951b/docs/v2/STATUS.md) complete this reference.
