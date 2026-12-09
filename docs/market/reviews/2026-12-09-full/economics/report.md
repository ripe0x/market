# Market internal economic and composition review

Review date: December 9, 2026.

Frozen production commit: `cd285bd99e5b248246a61783df9bbe0ff0d9ec08`.

Frozen tree: `623e181af53a5ffca1a2c8098612205a683bcc34`.

Repository inspected: `/workspace/scratch/246ae0077e80/market-native-fee-rights`.

## Verdict and limits

The reviewed economic implementation is coherent with the current specification. I found no confirmed implementation defect in the allocation of native purchase money, NFT fill proceeds, royalties, accepted fees, income collection, or terminal capital. I also found no contradiction between ordinary offer authority and the intended distinction between owning a right and filling an offer. This conclusion comes from reading the canonical source and reconstructing its state and money flows, followed by comparison with requirements, specifications, and selected test bodies.

The most consequential design choice is permanent fee acceptance. A temporarily low default can remain in force for a long lived account after the Rate holder raises the default. An ordinary offer preserves that benefit for its immutable maker and recipient; a transferable bid position can carry it to later owners; a delivery right preserves it through repeated native resales. This follows the stated commitment model and is not an implementation defect. It materially limits the economic power and valuation of the Rate right, and should be explicitly understood before release.

The Income right also has no guaranteed revenue floor. Its value depends on actual credits, future use of the selected modules, the existing population of accepted fee commitments, and a separately owned Rate permission. Permissionless alternative modules and ordinary ownership transfers do not create a mandatory revenue franchise.

My design recommendation is to retain both the separate Income and Rate rights and lifetime acceptance of account fee terms. Each right represents a distinct useful operation, and preserving the accepted fee avoids giving a later Rate owner authority over another user's existing contract. The economic cost is deliberate: Income ownership includes no veto over future defaults, and the Rate right can price only newly accepted commitments. If the intended business promise instead requires a minimum revenue stream or repricing all later volume, the current design cannot make that promise. That would require an explicit different authority and commitment model. I recommend confirming these consequences and sharpening their description, rather than changing the frozen implementation for an unproven correctness concern.

This was a source and design review, not a new execution campaign, a formal proof, an external audit, or a deployment decision. No tests were run, no new reproduction was constructed, no live transaction or managed scan was used, and no production source was edited. Existing tests are evidence of specified assertions, not proof that those assertions were executed in this review. Historical pass counts were not used as the basis for correctness.

The 60 entry SHA256 inventory covers all canonical contracts, the two current examples, the two referenced artwork implementations, their recursive local Solidity imports, and build configuration. Every inventoried byte matched the frozen commit or its pinned dependency commit. An inventory entry does not imply that every dependency or renderer implementation received an economic review. Source citations below use repository relative paths and individual line numbers.

## 1. Independent model of the system

The economic unit is an isolated account. Its account kind determines which identities can control it, while its module determines what operation is offered. ERC721 ownership is authoritative for a live right. An ordinary offer instead has permanent maker and recipient identities, with no ownership token before completion.

| Object | Live authority | What a counterparty does | Who receives unallocated terminal ETH | What a later token owner obtains |
| --- | --- | --- | --- | --- |
| NFT delivery right | Current right controller | Buy the right, then deliver its escrowed NFT, optionally atomically | Frozen closing holder | Live control before completion; only a receipt after completion |
| Ordinary NFT bid | Fixed maker controls cancellation | An NFT owner fills the committed conditions without acquiring a position | Fixed maker | Completion receipt only |
| Optional NFT bid position | Current controller owns future acquisitions and cancellation | An NFT owner publicly executes a qualifying fill | Frozen closing holder | Future acquisitions and remaining capital before closure; receipt only afterward |
| Reserved operation right | Holder or admitted public actor, as committed | Exercise a target enforced operation | Frozen closing holder under the shipped module | Live permission before closure; receipt only afterward |
| Income right | Current controller | Collect assigned source claims and allocate available ETH | No terminal path | The continuing collection permission |
| Rate right | Current controller | Set the default offered to future NFT accounts | No terminal path | The continuing bounded rate permission |

The implementation supports these distinctions directly. `Market.create` issues a right, while `Market.createOffer` fixes maker and recipient and issues no live token. `Market.finalizeOffer` mints a receipt only at completion. `ActionAccount.controller` returns the token owner only while active and unexpired. `OfferAccount.maker` and `recipient` read immutable clone arguments. Sources: `contracts/Market.sol:74`, `contracts/Market.sol:92`, `contracts/Market.sol:217`, `contracts/ActionAccount.sol:172`, `contracts/OfferAccount.sol:63`, and `contracts/OfferAccount.sol:72`.

This is an economically useful separation. Ordinary bidders need to cancel their own conditions and recover their unused funding; making those powers an automatically tradable asset adds a second product. The optional position module deliberately supplies that second product without imposing it on the default bid journey. `docs/market/OFFERS.md:21`, `docs/market/OFFERS.md:23`, and decision D630 at `docs/DECISIONS.md:25` agree with the source model.

## 2. Conservation of money and separation of settlement

For an action account, let `B` be actual ETH balance, `C` protected credits, and `R` the reserved native purchase budget. Its usable capital is `B − C − R`. For an ordinary offer it is `B − C`, because it has no ownership acquisition path. Modules may create execution credits or make value carrying calls only within the committed phases and available capital. Sources: `contracts/ActionAccount.sol:186`, `contracts/ActionAccount.sol:344`, `contracts/ActionAccount.sol:359`, `contracts/OfferAccount.sol:125`, `contracts/OfferAccount.sol:205`, and `contracts/OfferAccount.sol:220`.

### Native ownership purchase

`ActionAccount._acquire` reserves all incoming ETH before its first external ownership read. A static module policy supplies deductions. Each deduction, the seller's net price, and the buyer's overpayment becomes a credit while the corresponding reserved amount is removed. Only the explicitly specified execution budget is released into usable capital by `buyAndExecute`. The buyer is the actual caller, and the combined call preserves that actor when dispatching execution. Sources: `contracts/ActionAccount.sol:485`, `contracts/ActionAccount.sol:449`, `contracts/ActionAccount.sol:545`, and `contracts/ActionAccount.sol:296`.

This prevents the important economic confusion in which the seller's sale proceeds become newly available backing for an operation the buyer can spend. It also keeps a buyer's overpayment from becoming the next owner's capital.

For example, begin with 1.00 ETH of available capital and 0.20 ETH of existing credits. A caller supplies 0.15 ETH to buy at 0.10 ETH and execute with 0.02 ETH. The remaining 0.03 ETH is a buyer credit. Before execution, protected credits total 0.33 ETH and available capital is 1.02 ETH. If the operation uses the designated 0.02 ETH, the account retains 1.00 ETH of capital and 0.33 ETH of claims. No part of the 0.10 ETH seller payment or 0.03 ETH refund is included in capital. This is a derived arithmetic example, also represented by the assertions in `test/market/Core.t.sol:82`.

The native quote caps the sum of deductions at price, rejects invalid positive beneficiaries, and enforces the seller's floor on base proceeds. Repeated beneficiary addresses accumulate. When the seller also receives a royalty or other policy payout, that overlap does not relax the base proceeds floor. Sources: `contracts/ActionAccount.sol:472`, `contracts/ActionAccount.sol:481`, and `contracts/ActionAccount.sol:551`. Selected confirming test bodies are `test/market/Core.t.sol:152` and `test/market/Core.t.sol:168`.

### NFT fill settlement

Both bid modules allocate the entire gross price as seller, royalty, and fee credits before the NFT transfer, then verify delivery. The funding and capacity checks occur before allocation. A failed transfer or postcondition reverts capacity, claims, and token effects together. The three deductions sum exactly to gross price, including zero amounts and overlapping beneficiaries. Sources: `contracts/actions/NFTBidAction.sol:170`, `contracts/actions/NFTBidAction.sol:182`, `contracts/offers/NFTBidOffer.sol:161`, and `contracts/offers/NFTBidOffer.sol:173`.

At a gross 1 ETH, an accepted 100 bps fee and a collection royalty of 0.05 ETH produce 0.94 ETH seller base proceeds, 0.05 ETH royalty credit, and 0.01 ETH income credit. If the collection asks for at least the whole price, the royalty is capped at 0.99 ETH and base proceeds become zero. A seller requiring positive base proceeds then rejects that fill through `minProceeds`. The capped amount is retained rather than silently discarded. Source: `contracts/nft/NFTTradeEconomics.sol:64`.

### Withdrawal and closure

Credit ownership does not follow position or receipt ownership. Withdrawal removes the beneficiary's claim and total liability before payment; a failed relay payment reverts that removal. Permissionless release pays the named beneficiary, while only that beneficiary can redirect their claim. The relay forwards exactly the current amount and exposes its own identity to the receiving contract. Sources: `contracts/ActionAccount.sol:559`, `contracts/OfferAccount.sol:296`, and `contracts/PayoutRelay.sol:10`.

Action closure freezes the closing holder and the committed ETH recovery beneficiary. Ordinary offer closure preserves the immutable maker's entitlement. Credits remain excluded in either case. A receipt purchaser obtains neither old claims nor recovery power. Sources: `contracts/ActionAccount.sol:530`, `contracts/ActionAccount.sol:373`, `contracts/OfferAccount.sol:240`, and `contracts/Market.sol:265`.

These are credited settlement semantics. ETH may remain inside the account until a later withdrawal. User facing descriptions should continue to distinguish a settled claim from money already received by a wallet.

## 3. Fee acceptance and the economic reach of the Rate right

### What is frozen

Each NFT trading module fixes its policy address and fee recipient at construction. Activation reads the current tuple, requires the creator's exact `expectedFeeBps`, validates the 100 bps cap, and saves the tuple. Existing economic paths decode saved activation terms. They do not ask the current policy for a new rate. Sources: `contracts/actions/NFTTradeBase.sol:34`, `contracts/actions/NFTTradeBase.sol:47`, `contracts/actions/NFTTradeBase.sol:58`, `contracts/offers/NFTBidOffer.sol:65`, `contracts/offers/NFTBidOffer.sol:256`, and `contracts/offers/NFTBidOffer.sol:267`.

Exact equality applies even when a changed default is lower. That gives a clear acceptance boundary. It can also cause creation attempts to revert during ordinary transaction ordering if the Rate holder changes the default before activation. It does not impose the changed value on a successful account. Once activated, policy unavailability cannot by itself veto existing fees, fills, or delivery sales. NFT and module dependencies can still have their own failure conditions.

### Persistent earlier fees

The consequence is broader than protection for an already funded short order:

1. Account deadlines may be zero.
2. Bid activation requires positive fill capacity but does not require a minimum amount of funding.
3. Fill capacity is a `uint64` count, with a maximum representable value of 18,446,744,073,709,551,615.
4. Funding by direct ETH receipt does not change accepted terms or increase capacity.
5. Schedule `endTime` is the endpoint of interpolation. After it, the ending price continues until the separate deadline, cancellation, or completion.

Sources: `contracts/Market.sol:93`, `contracts/ActionAccount.sol:176`, `contracts/OfferAccount.sol:115`, `contracts/interfaces/INFTBidOffer.sol:19`, `contracts/offers/NFTBidOffer.sol:126`, `contracts/offers/NFTBidOffer.sol:201`, `contracts/OfferAccount.sol:259`, and the parallel right implementation at `contracts/actions/NFTBidAction.sol:134` and `contracts/actions/NFTBidAction.sol:209`.

Consequently, raising a default from zero to 100 bps does not make previously accepted zero fee capacity pay 100 bps. An ordinary offer preserves its earlier fee for the fixed maker and recipient under the original collection, criteria, schedule, and remaining count. The optional bid position also preserves its fee when sold to another controller. An escrowed delivery right preserves its fee across native resales until it is delivered, canceled, or expired. Source: `contracts/actions/NFTDeliveryAction.sol:152` and the fill decoders cited above.

The strongest counterargument is that these are fixed, bounded commitments, not unrestricted reusable trading accounts. A particular bid cannot change collection, token criteria, recipient in the ordinary offer case, schedule, or maximum count. A delivery right remains tied to one escrowed NFT. Low fee capacity is therefore useful only within those commitments. Nonetheless, there is no guaranteed short economic lifetime, and the nominally finite count can be very large.

This behavior conforms to specification D23, decision D633, and the explicit preservation of later funding in `docs/market/FEE_RIGHTS.md:84`. I would retain it if the intended product is an immutable accepted contract. I would not describe the Rate holder as controlling the fee on all future trading volume, because much later volume may occur inside earlier commitments. A temporary promotional default should be treated as potentially persistent for those accounts.

There is a corresponding asymmetry when rates fall. A holder or maker can voluntarily cancel a cancelable account, recover permitted assets or unused capital, and create a new commitment at the current lower fee. Doing so costs transactions and may change the account identity. Existing claims remain at the old account. The relevant economic comparison is the expected fee saving on future eligible volume against those switching costs, not a claim that all old high fee accounts will remain in use. Sources: `contracts/ActionAccount.sol:313`, `contracts/OfferAccount.sol:175`, and the respective recovery methods.

## 4. Income and Rate rights: ownership, incentives, and claim boundaries

Initialization creates exactly two role accounts for constructor fixed owners. Both have no deadline, no holder cancellation, no completing execution, and no universal recovery authority. The authoritative accounts are fixed during their one time issuance sequence. The module validates the real canonical caller, issuer, expected role, activation owner, and lifecycle policy. Sources: `contracts/actions/NFTFeeRights.sol:54`, `contracts/actions/NFTFeeRights.sol:73`, and `contracts/actions/NFTFeeRights.sol:107`.

Both are ordinary owner controlled rights. ERC721 transfer approval alone does not authorize executing a rate change or income claim. A successful execution invalidates the current ask, even though the right remains active. Sources: `contracts/actions/NFTFeeRights.sol:140`, `contracts/ActionAccount.sol:514`, and `contracts/ActionAccount.sol:522`.

### Income follows its fixed account until allocation

The Income operation accepts at most 32 canonical sources from the same Market. It calls only `withdrawCredit(incomeAccount)` through the Income account, which means the calling beneficiary can withdraw only that account's own credit. It then allocates all of its available capital to the chosen recipient, subject to a minimum. Sources: `contracts/actions/NFTFeeRights.sol:166`, `contracts/actions/NFTFeeRights.sol:177`, and `contracts/actions/NFTFeeRights.sol:188`.

The protected objects are distinct:

| Economic item | Owner after Income NFT transfer |
| --- | --- |
| Credits still owed by source accounts to the fixed Income account | Collectible under the new controller's permission |
| ETH already delivered to Income but still unallocated | Available to the new controller's collection operation |
| Future assigned fee credits | Attached to the same Income account |
| Credits already allocated to a chosen beneficiary | Still owed to that beneficiary |
| Native sale proceeds owed to the former Income holder | Still owed to the former seller |
| Native purchase overpayment owed to the buyer | Still owed to the buyer |

The separation is maintained by the ordinary kernel ledger. Income collection reads `availableCapital`, so it cannot count its own native sale proceeds or acquisition refund liabilities as income. A purchase and claim can enforce a minimum atomically. A failed minimum restores acquisition and source withdrawals. Selected assertions are present in `test/market/FeeRights.t.sol:302`, `test/market/FeeRights.t.sol:344`, and `test/market/FeeRights.t.sol:361`; the source allocation boundary is the primary evidence.

The minimum measures capital allocated in that particular collection, not all fee claims across the system, recurring revenue, or the provenance of every wei. An empty source list can allocate ETH already present, including donations. The buyer must supply or discover the relevant source set and value the remaining right separately. Duplicate sources consume the 32 entry allowance and yield zero after the first successful withdrawal. Any source failure reverts the batch. There is no aggregate revenue registry or completeness guarantee.

### Separation of powers also separates incentives

The Rate holder may set any value from zero through 100 bps for new commitments without consent from the Income holder. The Income holder cannot change rates, force new account adoption, or redirect other beneficiaries' proceeds. The Rate holder cannot take income or replace its recipient. Source: `contracts/actions/NFTFeeRights.sol:147` and `contracts/actions/NFTFeeRights.sol:151`.

These narrow permissions are technically clear. Economically, separate owners can have different objectives. An Income purchaser bears the possibility of zero future defaults, continued use of earlier discounted commitments, declining module usage, and competition from other modules. A Rate owner with no Income interest has no contractual duty to maximize that stream. Holding both rights can align the decision maker's interests, but still does not force users to adopt the modules or produce volume.

The strongest counterargument is that a permission need not guarantee investment returns to be useful. The split makes the authorized operations explicit, transferable, and usable through the same account interface. That is a sound product if it is presented as assigned income collection plus bounded prospective pricing authority. It should not be presented as protocol governance, ownership of all Market economics, or a guaranteed yield instrument. The documentation already acknowledges most of this at `docs/market/FEE_RIGHTS.md:150`.

Neither right has an administrator recovery path. Lost control can strand the relevant authority. The Rate account cannot recover unrelated donated ETH or tokens through its module. Income can allocate available ETH but cannot sweep arbitrary tokens. Native sale claims remain withdrawable under the core even though these rights never close. This is an intentional permanence and custody choice, not a failure to distinguish income from sale proceeds.

## 5. Ordinary offers and transferable bid positions

### Fixed maker, fixed recipient, and funding

In an ordinary offer, maker and recipient are permanently separate roles. Maker receives unused terminal ETH and the completion receipt. Recipient receives purchased NFTs. Receipt transfer changes neither role. A contract calling the factory becomes maker, so a wrapper must expose the cancellation and recovery behavior its user needs. Source: `contracts/Market.sol:97`, `contracts/OfferAccount.sol:61`, `contracts/OfferAccount.sol:175`, and `contracts/OfferAccount.sol:240`.

Any address can top up an offer by sending ETH. That creates available capital without issuing shares or a refund claim to the sender. The maker ultimately receives unused capital. An ordinary NFT fill requires zero supplied ETH, so an accidental nonzero fill payment reverts instead of becoming an ambiguous overpayment. Sources: `contracts/OfferAccount.sol:259` and `contracts/offers/NFTBidOffer.sol:149`.

For example, fund a two fill offer with 2.5 ETH, with both fills priced at 1 ETH. After one fill, 1 ETH is protected claims and 1.5 ETH is available capital. If the maker cancels, the 1.5 ETH returns under maker authority, the first NFT remains with the fixed recipient, and the first fill's seller, royalty, and fee claims remain payable. If the second fill completes instead, the account holds 2 ETH of claims and 0.5 ETH of recoverable maker capital, and mints exactly one receipt to the maker. `test/market/Offers.t.sol:111` and `test/market/Offers.t.sol:214` express these separate outcomes.

Funding does not change the fee snapshot, the fixed identities, or the fill count. Neither a third party funder nor a later receipt buyer inherits a refund claim. This is correct for a maker funded offer and unsuitable as a shared investment pool without a different module and liability model.

### Fills count deliveries, not unique inventory

`maxFills` and `maxExecutions` count successful purchase events. There is no set of previously purchased token identifiers. Each event requires that its authenticated seller currently own the eligible NFT and that the delivery recipient differ from that actor, then verifies recipient ownership after transfer. Sources: `contracts/offers/NFTBidOffer.sol:154`, `contracts/offers/NFTBidOffer.sol:168`, `contracts/offers/NFTBidOffer.sol:173`, and `contracts/actions/NFTBidAction.sol:163`.

A recipient can subsequently dispose of a purchased NFT. Therefore a count of completed fills does not certify that the recipient holds that many distinct NFTs, or that a particular token could never qualify again. This is not contradicted by the specification's purchase count semantics. A user intending to acquire a number of distinct items needs explicit distinct token criteria or a future module that tracks that property. When maker and recipient differ, the maker is also choosing whose later asset management behavior affects its intended inventory outcome.

The strongest counterargument is that a market normally settles each qualifying transfer and does not constrain the buyer's future ownership. Adding permanent uniqueness would change repeat purchase semantics, require additional storage, and may be undesirable for some strategies. The current design is reasonable, but `maxFills` should be described as purchases rather than guaranteed distinct holdings.

### Optional funded position value

Buying `NFTBidAction` ownership transfers future delivery control and the right to remaining capital under its holder recovery policy. Its native resale has no module deduction and does not certify a minimum funding amount or remaining count. Every successful fill invalidates the native ask, preventing a prior ask identifier from silently surviving capacity consumption. Donations preserve the ask because they add capital without weakening its commitment. Sources: `contracts/actions/ActionBase.sol:48`, `contracts/actions/NFTBidAction.sol:177`, `contracts/ActionAccount.sol:522`, and `contracts/ActionAccount.sol:392`.

A consumer valuing that position must check capital, capacity, price schedule, expiry, fee terms, and accepted collection in the acquisition transaction. It should not value all raw ETH as holder capital, because part may belong to former sellers or other creditors. Selling a position for less than recoverable capital is a holder's pricing choice, not a kernel guarantee of fair pricing.

## 6. Royalty and fee economics

The shared rule is `fee = floor(price × acceptedFeeBps / 10,000)`, `royalty = min(queriedRoyalty, price − fee)`, and `sellerBaseProceeds = price − fee − royalty`. The fee receives priority within the price cap. The royalty cap can leave zero proceeds, subject to the seller's explicit minimum and delivery royalty limit. Source: `contracts/nft/NFTTradeEconomics.sol:64` and `contracts/actions/NFTDeliveryAction.sol:154`.

ERC165 and royalty reads are bounded and structurally validated. An explicit absence of ERC2981 support produces zero royalty. A failed or malformed required query does not. A nonzero royalty naming zero is rejected; effective positive settlement payouts also reject the paying account and the canonical relay. Zero amount entries create no liability. Sources: `contracts/nft/NFTTradeEconomics.sol:78`, `contracts/nft/NFTTradeEconomics.sol:100`, and `contracts/nft/NFTTradeEconomics.sol:121`.

Collection royalties remain dynamic external behavior. The accepted fee snapshot does not freeze a collection's future royalty. A native delivery seller can set a royalty ceiling and minimum proceeds, and a bid seller supplies minimum base proceeds at fill. Those limits are enforced at settlement, with the transaction failing if the current answer cannot meet them. A quote alone reserves neither terms nor order of execution. The strongest counterargument to strict failure is reduced compatibility with collections whose required reads fail or exceed the budget; accepting them as zero would violate the required economic promise. A separate supported integration is the appropriate place for other royalty or transfer models.

Native ownership purchase and NFT execution are distinct economic events. Delivery charges the NFT module fee and royalty on each native ownership sale, with no second charge for delivery. Bid position resale, reserved right resale, and fee right resale have explicit empty deduction policies; actual NFT bid fills charge their accepted NFT economics. This avoids applying a royalty for a future NFT acquisition to the transfer of the funded bid position itself. Sources: `contracts/actions/NFTDeliveryAction.sol:140`, `contracts/actions/NFTDeliveryAction.sol:108`, and `contracts/actions/ActionBase.sol:46`.

Ordinary ERC721 transfers do not invoke native sale settlement. An external venue decides how to honor the royalty advertisement, and the advertised royalty is separate from the native module fee. Consequently native fee and royalty collection is not enforced on all possible ownership transfers. That openness supports normal transfers and external integration; it also bounds revenue claims. Source: `contracts/Market.sol:231` versus `contracts/ActionAccount.sol:485`, and `contracts/Market.sol:282`.

At a 100 bps fee, a gross value below 100 wei rounds the module fee to zero. This is the specified integer rounding rule. No minimum fee or minimum economically meaningful price is enforced. Collection bids likewise apply their full committed price to any qualifying token, with no built in quality or valuation oracle. Those are deliberate pricing and criteria choices.

## 7. Reserved operations and composition

### Who receives the execution spread

The reserved operation's ownership price and exercise price are independent. It requires exactly `price` as supplied execution value, forwards exactly `targetValue`, verifies consumption of the committed reservation, and credits `price − targetValue`. In holder only mode that spread goes to the immutable issuer. In public module controlled mode it goes to the current controller. Source: `contracts/actions/ReservedAction.sol:157`.

A holder therefore needs to consider both acquisition and exercise expenditure. For example, acquiring for 0.10 ETH and exercising a 0.03 ETH operation with 0.01 ETH of target value requires 0.13 ETH before transaction costs. The 0.10 ETH ownership payment becomes seller claims. The 0.01 ETH reaches the target, and the remaining 0.02 ETH is credited to the mode's stated payee. External target refunds become available capital and follow the frozen recovery policy. This last destination is not inferred from who economically funded the target call.

### Authority and observed outcome

Activation obtains the exact executor's consent and verifies the resource authorized reservation. Ownership pricing checks the current recorded grant and target runtime code. Execution uses the account's identity at the target and verifies the exact grant became consumed. These checks are stronger than treating a successful call or event as economic proof, but they cannot prove that a consistently dishonest target reports truthful state or that a proxy's implementation and mutable dependencies are fixed. Sources: `contracts/actions/ReservedAction.sol:127`, `contracts/actions/ReservedAction.sol:110`, `contracts/actions/ReservedAction.sol:196`, and `contracts/reservations/ReservedActionTarget.sol:57`.

The independent switch consumer pins the Market and reservation module, verifies the committed target and desired operation, funds purchase plus execution exactly, and checks the resulting target state. It records the initiating caller's residual capital entitlement because the consumer contract itself is the acquiring controller. Source: `examples/market/ReservedSwitchConsumer.sol:27`, `examples/market/ReservedSwitchConsumer.sol:43`, `examples/market/ReservedSwitchConsumer.sol:57`, and `examples/market/ReservedSwitchConsumer.sol:72`.

| Interaction | Identity observed by the next contract | Integration consequence |
| --- | --- | --- |
| Contract calls `create` or `createOffer` | The contract is issuer or maker | Its user does not implicitly inherit cancellation or recovery |
| Contract calls native `buy` | The contract becomes controller | The contract must support holding and using that right |
| Module calls a target through the account | Target sees the account | Target authorization must be granted to that exact executor |
| NFT bid module transfers an approved NFT | NFT sees the module as operator | Approval must be for that accepted module and the actor must own the token |
| ETH credit is withdrawn | Recipient sees the payout relay | Withdrawal must not act as arbitrary account authority |

Locks and module callback guards are per account. Independent accounts can compose in one transaction without a global Market lock. This is useful for consumers executing several compatible operations atomically. It does not make arbitrary custody graphs recoverable. An account receiving another right or token needs a module that can manage it, and a router must deliberately map its users' proceeds and recovery rights. Sources: `contracts/actions/ActionBase.sol:30`, `contracts/offers/OfferBase.sol:28`, and the account call restrictions cited earlier.

The target helper preserves a granted reservation through resource ownership or operator approval changes. It grants at most one reservation per executor ever, and a scope can remain reserved indefinitely under a zero deadline until the executor consumes or releases it. A future resource buyer inherits that existing commitment. This is an intentional durability promise that needs application level visibility. Sources: `contracts/reservations/ReservedActionTarget.sol:11`, `contracts/reservations/ReservedActionTarget.sol:66`, and `examples/market/ReservedSwitchboard.sol:48`.

Both NFT bid modules exclude the bound Market's entire collection. Delivery accepts only completed records from that same Market as backing. Those restrictions avoid pretending a token identifier fully describes live capability value, remaining capital, capacity, or recovery obligations. Other Market generations are external collections and receive no implicit capability validation. Source: `contracts/actions/NFTDeliveryAction.sol:180`, `contracts/actions/NFTBidAction.sol:143`, and `contracts/offers/NFTBidOffer.sol:134`.

## 8. Concrete bounds and integration costs

| Bound | Source and consequence |
| --- | --- |
| Fee default and accepted fee at most 100 bps | `NFTFeeRights.sol:20` and `NFTTradeEconomics.sol:13`; neither role can raise this ceiling |
| At most 32 income source entries | `NFTFeeRights.sol:21` and `NFTFeeRights.sol:166`; large portfolios need several claims or prior permissionless releases |
| At most eight native payout entries | `ActionAccount.sol:30` and `ActionAccount.sol:470`; extra distribution requires a compatible splitter |
| At most 64 bid candidates per page | `NFTBidOffer.sol:22` and `NFTBidOffer.sol:224`; a page is candidates rather than a sorted set of executable offers |
| 30,000 gas per ERC165 read | `NFTTradeEconomics.sol:14`; malformed or unavailable required responses fail explicitly |
| 200,000 gas per collection royalty read | `NFTTradeEconomics.sol:15`; complex unsupported royalty queries can make settlement unavailable |
| 50,000 gas per ownership or current policy read | `NFTTradeEconomics.sol:16` and `NFTTradeEconomics.sol:17`; accepted fees avoid repeated policy dependence |
| 500,000 gas for native sale policy and separate module royalty advertisement | `ActionAccount.sol:31` and `Market.sol:31` |
| 100,000 gas for reservation discovery reads | `ReservedAction.sol:19` |
| Positive `uint64` purchase capacity | `INFTBidOffer.sol:24` and `NFTBidAction.sol:32`; finite count, with no small product level ceiling |

Bounded queries do not imply bounded total search cost. Many valid unfunded or future bids can remain indexed. Pagination revisions identify membership changes, but funding and scheduled prices can change without membership revision. A consumer must decide which scopes and how many pages to examine, then validate its chosen offer at execution. There is no cheapest or best offer guarantee. Sources: `contracts/offers/NFTBidOffer.sol:224`, `contracts/offers/NFTBidOffer.sol:246`, and `docs/market/OFFERS.md:70`.

Income collection also has per source cost. A source creates an isolated credit liability; collecting it performs the source withdrawal, relay payment, and Income allocation. Small fragmented claims may cost more to collect than their nominal amount at a particular network fee. Batching at most 32 entries amortizes some overhead but provides no profitable collection guarantee. The selected source list can omit zero, busy, or unsuitable sources and process the remainder separately.

The existing measurement document records local execution observations for creation, purchase, fill, credit withdrawal, and candidate pages. Its own scope expressly excludes isolated costs of issuing, buying, and exercising the Income and Rate rights, and uses a static policy fixture for its individual trading operation measurements. This review did not rerun those measurements or treat the broader lifecycle total as a per transaction wallet estimate. Source: `docs/market/MEASUREMENTS.md:47` and `docs/market/MEASUREMENTS.md:75`. Before presenting retail economics, transaction intrinsic cost, calldata, approval, withdrawals, and the intended network environment need to be counted alongside the measured operation.

## 9. ERC721, ERC1155, and EIP adoption rationale

The current local design selects ERC721 for each singular right and completed receipt. A right may be repeatedly exercised while still representing one indivisible permission. Income and Rate are each singular authorities: dividing their token balance would require defining who can select recipients or rates and how conflicting holders are resolved. A funded position similarly has one account, capital balance, schedule, current controller, and terminal recovery rule. Replacing that token with a quantity interface would not resolve shared authority or liability allocation.

Ordinary funded offers have a numerical fill capacity but no live ownership token. That count is an execution condition, not a supply of fungible permissions owned by counterparties. The receipt identifies one completed history and carries no residual claim. The source ownership graph and `docs/market/OFFERS.md:98` support this choice.

ERC1155 remains a reasonable future profile for genuinely equivalent units. It would need explicit rules for issuance, backing per unit, partial consumption, transfer of remaining balances, deadlines, refunds, shared account liabilities, and terminal receipts. Those are economic requirements before they are interface requirements. Passive ERC1155 receipt in the account is compatible with future modules, but does not imply the Market collection or default NFT modules implement an ERC1155 quantity market. Source: `contracts/ActionAccount.sol:401` and `contracts/OfferAccount.sol:268`.

Local decision D631 defers ERC7513 compliance and calls for an explicit interoperability profile. This economic review does not independently assert its current external status or repeat an external standards compliance analysis. The relevant local conclusion is that adoption must map its permission and verification model to the actual account, holder, actor, backing, and consumption rules, and demonstrate a useful consumer interaction. Draft status alone supplies no economic reason to adopt or reject it. Source: `docs/DECISIONS.md:26` and `docs/market/OFFERS.md:104`.

The existing ERC165, ERC721 metadata, ERC2981 advertisement, and ERC4906 surfaces are integration interfaces. None substitutes for accepted module identity or proof of economic behavior. In particular, the ERC2981 read does not collect the native module fee and cannot guarantee payment by outside venues. Source: `contracts/Market.sol:282` and `contracts/Market.sol:305`.

## 10. Findings by category

### Confirmed implementation defects

None identified within this review's economic and composition scope. This statement does not certify arbitrary third party modules, external collections, target business logic, or every possible execution sequence.

### Intentional tradeoffs requiring clear design confirmation

| ID | Decision to understand | Assessment |
| --- | --- | --- |
| E1 | Previously accepted low fees can persist through long lived, later funded accounts and repeated delivery resales | Material valuation and product semantics; implemented as specified; retain if immutable accepted commitments are the goal |
| E2 | Income and Rate owners may differ, with no revenue floor, agreement requirement, or exclusive module adoption | Material incentive separation; narrow technical authority is correct; avoid broader franchise or yield claims |
| E3 | Third party top ups create no independent refund right; maker and recipient are permanent in ordinary offers | Correct ordinary offer semantics; incompatible with implicit shared funding claims |
| E4 | Purchase capacity counts events, not guaranteed distinct items or retained inventory | Correct for the stated fill count model; distinct inventory acquisition would require another condition |
| E5 | Native fees and royalties apply to native settlement, while normal ownership transfers remain available | Correct interoperable ownership model; native revenue estimates must not assume fees on every transfer |
| E6 | No generic rescue, perpetual role recovery, or universal account custody recovery | Consistent immutable authority boundary; supported recipient and adapter behavior matters |
| E7 | Target grants are durable, and target observations cannot establish truth beyond accepted dependencies | Necessary integration trust boundary; business outcomes need consumer postconditions |

### Future features, not release corrections

Potential future modules include equivalent quantity permissions, bids with distinct item criteria, typed capability bids, alternative settlement currencies, robust multi page discovery consumers, deliberately shared funding liabilities, and explicit standards profiles. They should preserve the distinction between account authority, operation conditions, and beneficiary claims. A policy wanting expiring promotional rates would be a different accepted fee contract, not a retroactive modification of existing snapshots.

### Documentation refinement

The current documents already disclose fee snapshot preservation, top up ownership, separated Rate incentives, outside venue royalty discretion, and missing universal rescue. Two concise additions would sharpen economic understanding without changing source: explain that a short low fee period can preserve a long lived earlier commitment, and state that `maxFills` measures purchases rather than distinct retained inventory. These are explanatory refinements, not findings that the current implementation contradicts an explicit requirement.

## 11. Verification evidence read and unresolved coverage

Canonical economic source was read before the current specification and prior evidence. Review covered `Market`, both account kernels, `PayoutRelay`, `BoundedCall`, callback bases, all shipped action and offer modules including the optional bid position, the shared NFT economics library, relevant public interfaces, the reservation helper, and the independent consumer examples.

After deriving the model, I compared it with `OWNER-REQUIREMENTS.md`, current decision records, and the Market specification, offer, module, security, and fee rights references. Historical O1 through O19 were treated as historical outcomes where later current requirements explicitly supersede them. No earlier audit verdict was adopted.

Selected test bodies were inspected for native budget isolation, beneficiary overlap, partial fill ask invalidation, ordinary maker recovery and receipt independence, royalty caps and query failures, accepted fee preservation, separated role authority, Income claim minima and rollback, and independent model coverage. Especially relevant locations are:

1. `test/market/Core.t.sol:65`, `:82`, `:113`, `:136`, `:168`, `:239`, `:252`, `:368`, and `:432`.
2. `test/market/Modules.t.sol:297`, `:316`, `:341`, `:629`, and `:664`.
3. `test/market/Offers.t.sol:111`, `:214`, `:243`, `:325`, `:344`, and `:408`.
4. `test/market/FeeSnapshots.t.sol:90`, `:126`, `:157`, `:188`, `:217`, and `:261`.
5. `test/market/FeeRights.t.sol:191`, `:217`, `:235`, `:271`, `:302`, `:344`, `:361`, `:377`, `:396`, and `:427`.
6. `test/market/Invariant.t.sol:190` and `test/market/OfferInvariant.t.sol:183`.

The existing accounting sequence models are useful bounded models. The right model uses a generic probe and four participants. The ordinary offer model uses honest local NFT and recipient fixtures, a static fee policy, four fills, and a fixed 1 ETH price. Their source does not establish coverage of all interacting fee rights, changing defaults, external target behavior, complex custody graphs, or arbitrary modules.

The fee snapshot tests I read directly cover a decrease from 100 to 25 bps, retained fees on repeated resale and remaining fills, stale consent rejection, and unavailable policy behavior. They do not directly combine a zero fee acceptance, a later increase, subsequent top up, a long lived high capacity bid, and ordinary maker recovery in one regression. The expected behavior of that combination is clear from the source and the separate existing assertions. I did not classify the absence of that combined case as an implementation defect or run additional tests merely to raise a test count. If the owner confirms E1, one focused regression for the complete economic scenario would help preserve that decision in future revisions.

No revenue forecast, market adoption assumption, gas profitability threshold, collection compatibility blanket claim, or guarantee of future target behavior is established by this review. The outcome supports the current design as a consistent collection of narrow rights and ordinary offers, subject to the explicit economic choices above and the separate release review process.
