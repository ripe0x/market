# Native NFT income and rate rights

`NFTFeeRights` defines two permissions used by the canonical NFT trading modules. The Income NFT authorizes collection of credits assigned to a fixed account. The Rate NFT authorizes setting the default fee offered to future NFT accounts, within an immutable 100 basis point ceiling. Both permissions use ordinary Market accounts, native asks, ownership transfers and execution.

The core remains fee free and has no administrator or upgrade path. The NFT fee policy is an immutable module with one bounded mutable value: the default accepted by future activations. Existing accounts keep the rate and recipient they accepted when created.

This document describes the current candidate's semantics. [STATUS.md](STATUS.md) records actual validation and remaining release boundaries. Earlier review snapshots do not establish coverage of changed code.

## The two permissions

| Property | Income NFT | Rate NFT |
| --- | --- | --- |
| Canonical account lookup | `incomeAccount()` | `rateAccount()` |
| Config | `abi.encode(Role.Income)` | `abi.encode(Role.Rate)` |
| Role enum value | `0` | `1` |
| Execution authority | Current account controller | Current account controller |
| Operation | Collect assigned credits and allocate available capital to a beneficiary | Set the default for future NFT activations |
| Supplied execution ETH | Zero | Zero |
| Completion | Always remains active | Always remains active |
| Expiry and cancellation | Neither is available | Neither is available |
| Native ownership sale deductions | None | None |
| General administration or asset rescue | None | None |

Their token IDs are their account addresses encoded as integers, as with other Market rights. The original NFTs continue to represent live authority after every exercise. They never turn into completion receipts. ERC1155 operator approvals provide ordinary transfer authority; they do not independently authorize execution or changing an ask.

The two owners can be the same address or different addresses. Owning the Income NFT gives no rate authority. Owning the Rate NFT gives no right to collect income.

## Creation and permanent bindings

The constructor is:

```solidity
NFTFeeRights(
    IMarket market,
    uint16 initialFeeBps,
    address incomeOwner,
    address rateOwner
)
```

The initial rate must be from zero through 100 bps. The canonical release starts at 100. Both initial owners are fixed in the constructor and must be nonzero, different from the policy itself and different from the canonical payout relay. Core ownership validation also applies when each account is issued.

After deployment, anyone can call:

```solidity
(address income, address rate) = policy.initialize();
```

The caller supplies no owner, role, fee or recipient arguments. Initialization creates both accounts atomically through ordinary `Market.create` calls and can succeed only once. The fixed owners receive the rights regardless of who submits the transaction. A failure issuing either account reverts the complete initialization. `currentFee()` is unavailable until initialization has completed.

The module accepts activation only during this issuance sequence. It authenticates the canonical account, actual issuer, expected role, fixed initial owner and complete account policy. An external factory call that merely names this module cannot create another authoritative fee right.

Each account has deadline zero, `OwnerOnly` access, `holderMayCancel == false`, `HolderAtClose` recovery with a zero fixed beneficiary, and zero activation funding. The schema is `keccak256("market.nft-fee-rights.config.1")`. Activation terms encode `(Role role, uint16 maximumFeeBps)`, with a maximum of 100.

Deploy and initialize the policy before constructing any trading module that binds it. The trading constructors are:

```solidity
NFTDeliveryAction(IMarket market, INFTFeePolicy feePolicy)
NFTBidOffer(IOfferMarket market, INFTFeePolicy feePolicy)
NFTBidAction(IMarket market, INFTFeePolicy feePolicy)
```

`NFTBidAction` remains optional. Each module fixes its policy address and the recipient returned by that policy at construction. The canonical recipient is the Income account. Neither role can replace those bindings, increase the ceiling, replace module logic or change core rules. The source qualified deployment process and address evidence belong in [DEPLOYMENT.md](DEPLOYMENT.md).

## Exact fee consent and existing accounts

The narrow `INFTFeePolicy` interface exposes:

```solidity
function currentFee() external view
    returns (uint16 feeBps, address feeRecipient);
```

Before creating an NFT trading account, its issuer or maker reads the current default and includes that exact value as `expectedFeeBps` in config. Activation requires an exact match. A changed default causes the creation to revert, including when the new rate is lower. The caller can inspect the new terms and submit another creation with an explicitly accepted rate.

The supported config field order is:

| Module | Config fields | Schema string |
| --- | --- | --- |
| `NFTDeliveryAction` | `nft, tokenId, expectedFeeBps` | `market.nft-delivery.config.fee-terms.1` |
| `NFTBidOffer` | `nft, anyToken, tokenId, schedule, maxFills, expectedFeeBps` | `market.nft-bid-offer.config.fee-terms.1` |
| `NFTBidAction` | `nft, anyToken, tokenId, schedule, maxExecutions, expectedFeeBps` | `market.nft-bid.config.fee-terms.1` |

Activation saves `abi.encode(uint16 feeBps, address feeRecipient)` once, before any NFT custody call. All subsequent fee calculations use that snapshot. Partial bid fills, later funding, ownership changes and repeated native sales of a delivery right retain the same accepted rate and recipient. The policy's current default or current availability does not replace those saved terms.

For example, an account created at 100 bps continues using 100 bps after the Rate holder selects 40 bps. A new account must explicitly accept 40 bps and retains that rate if the future default later becomes zero. A new default alone never edits an existing ask, bid, account commitment or beneficiary credit.

The reverse direction is equally permanent. An account accepted at zero keeps zero after the default rises to 100 bps. Bid accounts can have no deadline, receive later funding and retain substantial remaining fill capacity. A schedule's end time ends interpolation; it does not close the account. A short low fee period can therefore produce commitments that keep that fee for a long time. Each such commitment remains restricted to its original collection, criteria, schedule, recipient where fixed, and remaining capacity. The Rate NFT controls new accepted commitments rather than the fee on every later trade.

The trading module's `feeBps()` getter reports the current default for new activations. To inspect an existing account, read its activation terms or the fee fields in `viewOf(account)`. Consumers must keep those meanings separate.

The module fee is `floor(grossPrice * acceptedFeeBps / 10_000)`. Delivery applies it to native ownership purchases, with no second delivery fee. Both NFT bid modes apply it to fills. The underlying NFT royalty and seller minimum still follow the documented strict query and payout rules. Native resale of a bid position, reserved operation, Income NFT or Rate NFT has no module deduction.

## Exercising the Income permission

The current controller calls the income account with zero supplied ETH:

```solidity
IActionAccount income = IActionAccount(policy.incomeAccount());
bytes memory result = income.execute(
    abi.encode(recipient, minimumAmount, sources)
);
uint256 creditedAmount = abi.decode(result, (uint256));
```

Here `recipient` is an address, `minimumAmount` is a `uint256`, and `sources` is an `address[]`. The operation follows this sequence:

1. Authenticate the current controller and the exact canonical Income account.
2. Require canonical input encoding and at most 32 source entries.
3. Require every source to be a canonical action or offer account from this Market, excluding the Income account itself.
4. Call only `withdrawCredit(incomeAccount)` on each source, through the Income account with zero ETH.
5. Read the Income account's `availableCapital()`, which excludes protected credits and any reserved acquisition budget.
6. Require that amount to meet `minimumAmount`, then allocate all of it as a credit to `recipient`.

The beneficiary must be nonzero and different from the Income account and canonical payout relay. The fixed withdrawal selector collects only credits already assigned to the Income account. It cannot redirect another beneficiary's claim or take a source's remaining capital. Source withdrawals pay through the normal relay into the Income account's passive ETH receiver.

An empty source list is allowed. It allocates capital already received by the Income account, including income delivered through permissionless source release or other unallocated ETH. A zero balance is valid when the minimum is zero and creates no credit. Duplicate sources are allowed and count toward the limit; a later withdrawal of the same exhausted credit returns zero. Any source failure, invalid input or unmet minimum reverts the entire collection, including earlier source withdrawals.

The result is a protected credit. Its beneficiary withdraws using `incomeAccount.withdrawCredit(destination)`, or anyone can trigger `incomeAccount.releaseCredit(beneficiary)` to pay that same beneficiary. A failed recipient payment restores the credit. Changing the Income NFT's owner afterward does not change who can withdraw that allocated credit.

## What follows the Income NFT

| Balance or permission | Effect of transferring the Income NFT |
| --- | --- |
| Credits on source accounts owed to the fixed Income account | Remain collectible by the new controller through the same account |
| Unallocated ETH already received by the Income account | Remains available to its collection operation under the new controller |
| Future fees assigned to the Income account | Remain attached to the fixed account and its current controller |
| Credits already allocated by an earlier collection to a named beneficiary | Remain owed to that beneficiary |
| Seller proceeds from selling the Income NFT | Remain protected credits owed to that seller |
| Buyer overpayment credit from acquiring the Income NFT | Remains a protected credit owed to that buyer |
| Rate authority | Remains with the separate Rate NFT |

There is no accounting cycle or distribution date. Before selling, the holder can collect available income into a beneficiary credit. That successful exercise invalidates its current ask, so a later sale requires a fresh ask. A buyer who requires a concrete amount can use `buyAndExecute` with zero execution value and the income claim input. Its minimum is checked in the same transaction as acquisition; failure reverts ownership, sale credits and source withdrawals together.

The minimum applies to the available capital actually allocated in that execution. It does not certify all outstanding income across the system or future revenue. Sources are supplied explicitly and remain individually queryable through `creditOf(incomeAccount)`. A claim can include any permitted canonical source, even if the credit was assigned by another compatible module. There is no global income index, universal scan or promise that the supplied list is complete. Larger source sets can be processed in separate bounded claims.

## Exercising the Rate permission

The current controller calls the rate account with zero supplied ETH:

```solidity
IActionAccount rate = IActionAccount(policy.rateAccount());
uint16 newFeeBps = 40;
bytes memory result = rate.execute(abi.encode(newFeeBps));
uint16 selectedRate = abi.decode(result, (uint16));
```

The selected rate must be from zero through 100 bps. The operation records the new default and emits `FeeChanged`. It always leaves the permission active and invalidates any current native ask. The same value can be selected again. No core approval, administrator signature or transfer of the Income NFT is required.

A buyer can use the ordinary native purchase path or acquire and set a rate atomically with `buyAndExecute`. Only the authenticated caller becomes controller. A contract doing so must be designed to hold, execute and transfer the resulting right itself.

## Economics, availability and later changes

The Income NFT establishes a collection permission over actual assigned income. It guarantees no trading volume, future fee amount or exclusive use of these modules. Other modules can choose different economics on the same permissionless Market. Users can continue interacting with old accounts at their originally accepted rates or create accounts under other supported modules.

The Rate holder may set future defaults to zero. The Income and Rate owners can differ and need not agree. There is no minimum default, governance vote, delay or implicit obligation to preserve the Income NFT's valuation. Changing these authority rules requires a separate deployment and explicit adoption.

Income ownership includes no veto over the Rate holder's decisions. Holding both rights may align their holder's incentives, but it still creates no claim on trades through other modules or ordinary ERC721 transfers. The [internal review](INTERNAL-REVIEW.md) treats this separation and persistent accepted fees as explicit economic choices, rather than implementation defects.

Neither permission has an expiry, cancellation, completion or administrator recovery path. Losing access to an owner can make its permission unusable. The Rate account has no general recovery operation for donated ETH or tokens. The Income account can allocate its available ETH through the collection operation but has no universal token rescue. A recipient contract must be able to manage any right or credit it receives.

Existing accounts remain bound to their original modules and saved terms if later modules or policies are deployed. Old credits stay at their source or beneficiary account until withdrawn under the old rules. A new release cannot redirect them or force migration.

## Onchain inspection and release evidence

Start from an explicitly accepted policy address. Read `initialized()`, `incomeAccount()`, `rateAccount()`, `initialIncomeOwner()`, `initialRateOwner()`, `feeBps()`, `MAX_FEE_BPS()` and `MAX_SOURCES()`. `currentFee()` supplies the rate and recipient tuple, and the policy advertises `INFTFeePolicy` through ERC165.

For each role account, authenticate its Market membership, module, issuer, config, activation terms and lifecycle policy. Read `controller()`, `offer()` and the native ownership quote for its present sale state. Interface support and an account address alone do not prove that a different policy is the accepted implementation.

Release evidence must identify the exact source, build settings, code hashes, policy address, both initialized account addresses and owners, initial rate, immutable limits and every trading module's policy and recipient binding. Validation must cover exact fee consent, old account fee preservation, bounded source collection, ownership transfer, native acquisition and execution, protected existing credits and ordinary withdrawal failure behavior. [STATUS.md](STATUS.md) records which checks actually ran. The earlier artwork handoffs and historical audit evidence remain unchanged.


## ERC1155 ownership

Income and Rate remain unique positions in the canonical ERC1155 collection. Each is issued once with quantity one; series support adds no second unit, replenishment, conversion or additional authority. Standard operator approval is collection wide transfer permission, while direct exercise still requires the current holder. Native listing and acquisition require no operator approval. The Income source path also accepts canonical SeriesAccount credits through the same narrow withdrawCredit selector, without access to outstanding unit reserves or any other beneficiary's credits.
