# Native ownership and quantity permissions

This is the implemented ERC1155 design accepted in R40 and D638 through D642. The canonical source is `contracts/`. Verification is recorded against specific source snapshots in [STATUS.md](STATUS.md). Earlier ERC721 results do not validate this implementation.

## One collection, fixed modes

| Kind | Ownership | Use | Terminal behavior |
| --- | --- | --- | --- |
| Unique | One unit, issued once | The module may complete the position or keep it active | Completion retains the original unit as a receipt; cancellation or finalized expiry burns it |
| Series | The entire committed supply is issued once | Consumable units burn on use; reusable units remain held | Unused units remain claims after expiry; no holder inherits everyone else's reserve |
| Offer receipt | One unit the maker can claim after an ordinary offer completes | No execution authority | Transfer does not move the maker's capital or credits |
| Use receipt | One new unit for each successful consumable invocation | No execution or refund authority | Records its source series, original holder, actor, beneficiary, quantity and use ordinal |

`kindOf(id)` is immutable. A unique ID cannot become a series or gain a second unit. A series cannot be replenished. A fresh series is a fresh commitment and address. Fixed supply is an issuance policy; usage is separately selected as Consumable or Reusable. The Income and Rate permissions remain unique, perpetual, reusable positions.

`Market` implements ERC1155, its metadata URI interface and ERC165. It advertises ERC2981 as a separate royalty read. It does not advertise ERC721 or ERC4906. `ownerOf(id)` is a convenience for unique positions and receipts, and reverts for series. Integrations use `balanceOf(holder,id)` and `totalSupply(id)` for quantities. There is no ERC721 per token approval or three argument transfer method.

ERC1155 operator approval covers the owner's whole collection. It grants transfer authority, including over valuable unique permissions held in the same collection. It grants no direct exercise or cancellation authority, but an operator can ordinarily transfer units to itself and then exercise as holder. Native asks and purchases need no operator approval.

## Record and receipt identity

Unique, series and ordinary offer IDs encode their account address. `accountOf`, `seriesOf` and `offerOf` authenticate their distinct kinds. `recordOf` resolves any known record, including a record with no current token. `isAccount`, `isSeries` and `isOffer` are automatic creation provenance, with no separate module enrollment or approval operation.

Use receipts have IDs beginning at `1 << 160`, outside the account address range. `recordOf(receiptId)` resolves their originating series. `receiptOf` returns the immutable execution record. Transferring that receipt changes no series balance, consumed quantity, frozen claim or credit.

Every ERC1155 mint and transfer performs the required contract receiver check. Balances, unique owner caches, supply and fixed account hooks update before that callback. Issuance and native acquisition remain in guarded phases during the callback. A rejection rolls back the entire operation. A maker claims an ordinary offer receipt separately after settlement. A quantity use still requires its holder to accept the use receipt during the use transaction.

## Creation

`createSeries(SeriesSpec, owner)` creates a stable series account and issues its whole fixed supply. A zero owner means the actual caller. `createSeriesAndList` adds an initial ask only if the caller is also the initial holder. An issuer cannot list a gift on its recipient's behalf.

The committed spec contains:

| Field | Meaning |
| --- | --- |
| module | Fixed compatible module address, with runtime code hash recorded |
| deadline | Exclusive execution deadline; zero means no deadline |
| executionAccess | OwnerOnly or ModuleControlled |
| usageMode | Consumable or Reusable |
| holderMayCancel | Whether a holder can surrender its own units before expiry |
| supply | Positive fixed quantity, issued once |
| refundPerUnit | Fixed ETH reserve attached to every unused unit |
| residualBeneficiary | Fixed recipient of free residual ETH once the series expires or is exhausted |
| config | Complete immutable module configuration |

Activation must be fully funded for `supply * refundPerUnit`. A positive reserve requires a finite deadline or holder cancellation. Both creation paths enforce this before creating the account. The reserve is protected before the module's activation callback. Overflow, invalid destinations and invalid module code are rejected. The module establishes its resource authorization or backing during activation and records readable activation terms once. A compatible module is admitted through ordinary creation without an administrator, allowlist, type registration or verification status.

Runtime code identity does not freeze a module's proxy implementation, external target state or dependencies. Consumers choose the module and target commitments they accept.

## Native orders and a common acquisition interface

A series holder can post one current ask for some or all of its balance. Different holders have independent asks. Each order contains remaining quantity, unit price, minimum proceeds per unit, minimum fill, optional exclusive expiry, revision and module seller terms.

A partial fill leaves the remaining order available with a new revision. The final remainder may be filled in full even when it is below the original minimum fill. An ordinary outgoing transfer, a self transfer with positive quantity, consumption or cancellation invalidates that holder's order. Incoming units preserve an existing order. A zero amount transfer emits the standard event and performs the receiver check without changing orders or authority.

Both unique and quantity accounts implement `INativeMarketAccount`:

```solidity
quoteUnits(seller, quantity, buyer)
buyUnits(seller, quantity, limits)
buyUnitsAndExecute(seller, quantity, limits, executionValue, beneficiary, input)
```

A unique account accepts quantity one. Its existing whole position `buy` and `buyAndExecute` methods remain available. `SeriesBuyLimits` binds the exact offer hash, maximum total price and optional inclusive buyer deadline. The total price is unit price multiplied by quantity. The quote exposes that total, seller proceeds and required module payouts.

Required sale policy calls are static, bounded and explicit. Invalid or unavailable results do not become a zero deduction. Seller proceeds are checked after every deduction, including when the seller is also a payout beneficiary. Purchase always acquires for the actual caller. A router or wallet becomes that caller and needs its own explicit relationship with its user.

Acquisition reserves incoming ETH before external reads, allocates price and overpayment to protected credits, and releases only the designated execution value before a combined invocation. Failure of the invocation or a receiver callback restores the purchase, order, ownership, credits, target state and backing together.

## Execution authority and identities

A quantity invocation uses `execute(holder, quantity, beneficiary, input)`. The context separately records holder, actual actor, actual payer, requested beneficiary, quantity and supplied execution value. A zero requested beneficiary resolves to the holder. The fixed module validates the complete context and its own output policy.

OwnerOnly requires the actual caller to be the holder whose units are used. Token transfer approval does not pass that check. ModuleControlled permits an independently acting counterparty only under the committed module's conditions. It deliberately supports public fulfillment without pretending that every such actor owns the position. A module must bind consumption and output choices to the intended holder and conditions.

For consumable use, the kernel burns the chosen units under an exact pending core transition, then invokes the module. That releases only those units' fixed reserve. The module and target effects share the transaction; failure restores everything. A successful invocation creates one separate use receipt for the consumed holder, even when the output beneficiary differs. It does not mark other holders' units completed.

For reusable use, the holder's units remain held and its ask is invalidated. No completion receipt is minted. Access can move through later transfer.

Global series state becomes Completed only when no units remain. Metadata calls this exhausted. `consumedQuantity`, `claimedQuantity` and `completedUses` distinguish actual exercise from surrender or expired claims. A series is not described as entirely exercised merely because all holders claimed refunds.

## Accounting, claims and recovery

The invariant is:

```text
ETH balance >= protected credits + outstanding units * refundPerUnit + reserved purchase budget
```

Only the remainder is free capital. Remaining unit reserves and all existing beneficiary credits stay protected during creation, trading, execution, cleanup and withdrawal.

A successful consumable invocation has a deterministic funding priority. Supplied execution value funds spending first, then the consumed reserve, then preexisting free capital. After the callback, the kernel preserves the preexisting free capital baseline and credits unused invocation funds to the consumed holder up to the released reserve, then to the actual payer for remaining supplied value. Explicit module credits count as spending. This is an accounting rule, not tracing individual wei. A module should not promise a different refund priority.

A holder can call `cancel(quantity)` before expiry only when the creation policy permits it. After expiry it can call `claim(quantity)` without a functioning module. Both burn only that holder's units and allocate exactly their fixed reserve to its protected credit. The native premium paid on a primary or secondary trade is not part of this refund. The refund rule applies to both execution modes because a consumable operation can fail indefinitely. The supplied perpetual artwork license module requires zero refundable reserve. Any separate free capital follows the committed spending and terminal recovery policy.

Expiry does not erase unused balances. They remain transferable claim units, with native asks and execution unavailable. A transfer before claim moves the fixed reserve entitlement with the units. Once a claim is allocated, `creditOf` and `claimedUnitsOf` stay with the claimant regardless of later transfers. `claimedUnitsOf` also lets a separate external backing module attribute its own obligations to the right claimant; it does not itself pay external assets or certify their backing.

Credit withdrawals are independent of ownership. A beneficiary can redirect its own payment; anyone can release it to that beneficiary's fixed address. Receiver failure restores the credit. Cleanup cannot spend native ETH reserve or credits. General unallocated ETH recovery is available after expiry finalization or exhaustion and goes only to the fixed residual beneficiary. Remaining unit reserves and allocated credits stay fully covered, so an inactive holder cannot lock unrelated surplus forever. The final holder cannot take another holder's reserve, and the issuer has no cancellation or residual shortcut.

## Concrete backed examples

`ReservedMintSeries` works with `ReservedMintTarget`. The target fixes a resource issuer, maximum NFT supply and price. Activation authenticates a canonical series created by that resource issuer and reserves its whole aggregate capacity. It fixes the matching supply, deadline and per unit ETH reserve. Existing reservations cannot be revoked or edited.

The module consumes quantity and spends exactly that quantity's reserved ETH to mint to the authenticated beneficiary. It rejects additional exercise ETH. The target supports at most 128 mints per invocation, allocates the whole batch before receiver hooks, and checks its cumulative mint count against the kernel's consumed quantity. Expired or exhausted series can release unused target capacity without removing outstanding ETH refund liabilities.

The acceptance sequence issues 100 backed units, purchases 10, resells 4 and uses 3. It verifies remaining balances, independent orders, a failed delivery rolling everything back, a receipt with no authority and exact expired unit claims. Separate tests cover atomic purchase and use, underfunding, overbooking, minimum fills and output recipients different from holders.

`ReusableLicenseSeries` works with `LicensedArtworkTarget`. An artwork binds to one series permanently. A positive license balance permits repeated updates under the module's rules. The artist has no edit override or replacement series path. Use does not consume the license, and transfer moves access. Holding more units does not implicitly convey a larger share of revenue, a governance vote or control over other holders.

## Boundaries

Native purchases and reserves use ETH. New modules can define other backing and operations, but must implement their own asset obligations, output validation and cleanup. There is no universal external asset refund, arbitrary wallet adapter or global best price index.

Unique permission, quantity, target resource and wallet authorization are separate concepts. [EXECUTION-PROFILES.md](EXECUTION-PROFILES.md) documents the concrete execution environments. [STANDARDS.md](STANDARDS.md) preserves why ERC1155 was chosen and why ERC7513 core conformance was omitted.
