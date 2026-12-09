# Native fee rights: independent economics and composition review

Review date: December 9, 2026.

Comparison baseline: `cfd1bdc10f188a8b47be823570a73ff2778b020e`.

The reviewed source snapshot is identified by the SHA-256 inventory in [source-inventory.json](source-inventory.json). This review covers the native fee rights change and relevant existing accounting and authority paths. It is an independent AI source inspection, not a deployment approval, certification, or complete audit of every contract in the repository.

## Result

No confirmed contract correctness defect was found in the inspected change. The implementation preserves the distinction between a transferable permission, an existing payment claim, and the terms accepted by a particular trading account.

One documentation statement overstated the Rate permission's influence on future income. It was corrected during review. No production contract change was needed for that item.

The design achieves the intended demonstration with one narrowly scoped module and two ordinary Market action accounts. It reuses the existing ownership ledger, asks, acquisition, execution and credit accounting. The inspected behavior does not require another administrator, upgrade mechanism, governance system, generic permissions registry or new core authority.

## Scope and method

The primary source inspected was:

* `NFTFeeRights` and `INFTFeePolicy`.
* `NFTTradeBase`, `NFTTradeEconomics` and the changed activation, view, quote and settlement paths in `NFTDeliveryAction`, `NFTBidAction` and `NFTBidOffer`.
* The public `INFTBidOffer` config and fee getters.

Supporting inspection covered the relevant factory and ownership paths in `Market`, callback authentication in `ActionBase` and `OfferBase`, capital and credit accounting in `ActionAccount` and `OfferAccount`, `PayoutRelay`, `BoundedCall`, shared types and public factory declarations. The deployment sequence and binding checks in `Deploy.s.sol` and the real fee rights journey in `LocalLifecycle.s.sol` were read for consistency with the economics.

The reviewer inspected the assertions in `FeeRights.t.sol` and `FeeSnapshots.t.sol`. No compilation, test execution, simulation, signing, deployment, public chain access or transaction was performed in this review lane. Execution evidence belongs to the coordinating session and [STATUS.md](../../../STATUS.md). Reading test assertions establishes intended coverage, not that those tests passed.

Documentation inspection focused on the fee rights guide and the changed economic and authority sections in the canonical README, module guide, offer guide, specification, security boundaries and deployment guide. Historical audit reports and archived source snapshots were outside this change review.

## Economic model verified in source

### 1. Two existing permissions become two real ownership tokens

The policy constructor fixes the initial Income and Rate owners. `initialize()` creates both accounts atomically through `Market.create` and can complete only once. The module authenticates its own issuance sequence, canonical account provenance, actual issuer, role, owner and lifecycle policy. Calling initialization first does not choose the recipients.

The deployment script initializes the policy before constructing the trading modules. Each owner receives a live Market NFT during that setup. Listing is a separate holder authorized action. No later administrative minting decision is required, and no additional role can be created through this policy after initialization.

Both rights use `OwnerOnly` execution, no deadline, no holder cancellation and repeatable execution that returns `complete == false`. The holder can retain, transfer, list or sell the permission. ERC721 operator approval provides transfer authority without independently authorizing execution.

Evidence: `NFTFeeRights.constructor`, `initialize`, `onActivate` and `onExecute`; `Market._create` and `_update`; `ActionAccount._executeFor`; `Deploy._run`.

### 2. Income ownership follows the fixed account

The Income NFT controls collection from canonical source accounts that already owe a credit to its permanent account address. Collection calls the existing withdrawal selector as that beneficiary and sends the withdrawn ETH to that same income account.

After collection, the module allocates `availableCapital()` to the selected recipient. It does not allocate the account's entire balance. Existing beneficiary credits and purchase payment liabilities remain excluded.

| Item | Entitlement after the Income NFT is sold |
| --- | --- |
| Source credits still assigned to the income account | New holder can collect them through the same account |
| Unallocated ETH already received by the income account | New holder can allocate it through collection |
| Future fees assigned to the income account | Follow the account and its current holder |
| Previously allocated beneficiary credits | Remain owed to the named beneficiaries |
| Proceeds from selling the Income NFT | Remain a protected credit owed to the seller |
| Acquisition overpayment | Remains a protected credit owed to the buyer |
| Rate authority | Remains attached to the separate Rate NFT |

The minimum claim amount applies to the available ETH actually allocated in that execution. Combined acquisition and collection can therefore require a concrete current result. Failure rolls back the acquisition and source withdrawals. This does not establish a minimum future revenue stream.

The collection operation can include other unallocated ETH and credits from other compatible canonical modules. Its economic meaning is broader than a special ledger containing only NFT fees.

Evidence: `NFTFeeRights._collect`; `ActionAccount.availableCapital`, `_acquire`, `buyAndExecute`, `credit` and `_withdrawCredit`; corresponding offer credit accounting; `PayoutRelay.pay`.

### 3. Rate ownership changes future creation terms

The Rate NFT authorizes a value from zero through 100 bps. It cannot change the fee ceiling, income account, module binding, implementation or another account's stored fee tuple.

Each NFT config includes `expectedFeeBps`. Activation reads the policy once, validates the cap and the pinned recipient, requires an exact rate match and records the accepted tuple before NFT custody setup. A changed default can require resubmission even if the new value is lower.

Existing account economics consistently read stored activation terms:

* Delivery views and native ownership sale payouts.
* Transferable bid views, quotes and fills.
* Ordinary offer views, quotes and fills.

The current policy is no longer a required successful read for those existing settlement paths. The module level `feeBps()` getter deliberately reports a different fact: the default available to a new activation.

Later funding does not create a new fee commitment. Both bid modules have positive finite fill capacity; replenishing capital does not increase that capacity. Remaining permitted fills continue using the original fee. A delivery right likewise retains its accepted rate through later ownership resales while it remains active.

Evidence: `NFTTradeBase._snapshotFee` and `_decodeFeeTerms`; `NFTTradeEconomics.currentFee` and `decodeFeeTerms`; each NFT module's activation, typed views and settlement functions; bid `maxFills` or `maxExecutions` checks.

### 4. The permissions compose through the ordinary market

The two account getters provide bounded, direct discovery from an accepted policy. A consumer can inspect canonical membership, role configuration, lifecycle, holder, native ask and quote. Acquisition and execution use the same account interface as other Market rights.

The default sale policy for these rights has no module deduction. This keeps ownership purchase consideration separate from collecting income or selecting a default fee. The core continues to charge no fee.

Successful exercise clears a prior ask under the existing account rules. A holder who uses a listed permission and still wants to sell it must list again. This is particularly useful for income collection because the previous listing should not silently remain current after the holder allocates available income.

An ordinary NFT bid remains distinct: its seller supplies the requested NFT and receives payment, without acquiring either permission. Both current bid modules still exclude the Market collection. This change adds native asks for the fee permissions through existing functionality; it does not add a general capability bid design.

Evidence: `ActionBase.ownershipSalePayouts`; `ActionAccount.setAsk`, `_invalidateOffer` and `_executeFor`; policy account getters; NFT bid activation eligibility.

## Material design tradeoffs

These are explicit consequences of the implemented authority model, rather than findings requiring a code fix.

1. **The two owners can have different incentives.** The Rate holder can set the default for future activations to zero. The Income NFT promises no minimum new account revenue, trading volume or exclusive adoption of these modules. Existing accounts still retain their accepted rates.

2. **A default change is not control over every later trade.** Long lived delivery positions and remaining fills of existing bids keep their original terms. A new default may therefore have a gradual effect on realized income. This follows directly from the user commitment guarantee.

3. **There is no global income total.** The owner supplies up to 32 canonical source addresses per collection. Each source's credit is readable onchain. The source list and minimum do not prove that every outstanding credit in the system was included. Larger lists can be processed in separate claims.

4. **A source must be available for withdrawal.** A busy or failing source makes that collection attempt revert. The holder can choose another source list. Claims do not require arbitrary module execution on each source; they use canonical credit withdrawal.

5. **The rights are perpetual and have no administrative recovery.** Losing control of a holder address can make its permission inaccessible. The Rate account has no general recovery operation for donated ETH or tokens. Income collection can allocate available ETH, but it is not a universal token rescue interface.

6. **Contracts can be holders, with the corresponding responsibilities.** A contract that acquires a right must expose suitable logic to execute or transfer it. A receiver hook or an interface declaration alone does not supply that logic.

7. **Crosschain address equality has an additional condition.** The fee policy and trading modules use CREATE2 inputs, while the two ordinary permission accounts use Market's creation nonce. Matching module addresses alone does not prove matching income account bindings or runtime code across chains. Public receipt and state readbacks remain necessary.

## Corrected documentation item

### ECO-DOC-01: precision of zero fee authority

Severity: low documentation precision.

The original changed `SECURITY.md` stated that the rate authority could reduce future fee income to zero. That could be read as authority over income from previously activated accounts. The source correctly preserves those accounts' accepted fees.

The coordinating author changed the sentence to state that the authority can set the default for future activations to zero and that existing accounts retain their accepted rates. The reviewer confirmed that correction. The corrected document's SHA-256 is recorded in the inventory.

Disposition: resolved in documentation. No production code change was needed.

## Limits and release use

This review found no need to expand the core or introduce another administration layer for these two permissions. It does not establish universal compatibility with arbitrary NFTs, external royalty policies, alternative fee policies, future modules, arbitrary contract holders or all possible contract compositions.

The immutable code and the explicit mutable default must remain separately described. A fixed deployment does not mean all application state is constant. A new implementation, different ceiling or changed authority model requires a separate deployment and explicit adoption; it cannot rewrite existing account commitments or beneficiary claims.

Link a published source commit to this report by checking equality with the accompanying file inventory. Any changed inspected file requires a scoped followup. The inventory records the specific bytes reviewed and does not broaden this review into certification of unrelated repository content.
