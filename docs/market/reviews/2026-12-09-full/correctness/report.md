# Market full internal correctness review

## Conclusion

No confirmed implementation correctness defect was identified in the reviewed source. The implementation supports a coherent separation between transferable action authority, maker controlled offers, protected payment credits, and frozen terminal recovery. The Income and Rate permissions use the same account and ownership rules as ordinary rights and do not add a core administrator.

This conclusion comes from a fresh static source review. It does not infer correctness from earlier reviews or passing tests, establish universal compatibility with external contracts, or recommend advancing deployment preparation. The design choices and integration limits below remain material to owner confirmation.

There are no defect severity assignments in this report. Observations are classified as supported implementation behavior, deliberate design choice, integration limitation, documentation clarification, or test coverage limitation.

## Scope, identity, and method

The frozen implementation is commit `cd285bd99e5b248246a61783df9bbe0ff0d9ec08`, tree `623e181af53a5ffca1a2c8098612205a683bcc34`, in `/workspace/scratch/246ae0077e80/market-native-fee-rights`.

All 32 Solidity files under `contracts/` were read completely. Both contracts under `examples/market/` and the full `periphery/RepriseRenderer.sol` source were also read. The reviewed canonical and additional first party source files match the frozen commit byte for byte. Publication and documentation changes make the worktree HEAD differ from that implementation commit; the report is therefore bound to the source inventory rather than to a claim that the current HEAD is the original implementation commit.

The review read `CLAUDE.md` first, then the implementation, examples, and relevant imported dependency behavior. An independent model was recorded in `source_model.md` before any project test, specification, or earlier review conclusion was read. Current requirements and selected existing tests were consulted afterward to check interpretation and coverage. Earlier audit conclusions were not used to establish the result.

The local OpenZeppelin checkout is `cab19933c33c2ad1d4c7a84864a3601dddfd16f3` and has no tracked modifications. Relevant dependency paths included ERC721 ownership, authorization, update, mint, burn and safe transfer behavior; immutable argument clone construction; bounded arithmetic used for fees and schedules; metadata encoding; ERC165 and receiver interfaces. The inventory contains the 57 file transitive source closure: 32 canonical files, 3 additional first party files, and 22 dependency sources. Fifteen dependency files had relevant behavior read; the other seven are identified as inventory only. This is not an audit of all unused OpenZeppelin code.

No source or test files were changed. No builds, tests, execution traces, vulnerability reproduction, managed scans, deployment preparation, signing, broadcasting, or transactions were performed. Existing test files were read only. The companion `source_scope.json` records per file SHA256, size, line count, scope classification, and frozen source equality. `SHA256SUMS` supplies the corresponding checksum list.

## 1. Authority model

### Core and account authority

The Market constructor fixes both account implementations, the payout relay, and the renderer. No setter or replacement endpoint exists for any of them. The core contains no owner, fee administrator, signature authority, arbitrary external call endpoint, or global execution lock. The public metadata refresh method emits an event and changes no commitment or authority. These observations follow from `contracts/Market.sol:37`, `contracts/Market.sol:63`, and `contracts/Market.sol:311`.

The factories register disjoint right and offer provenance before running activation. Registration alone does not establish an active token. Right creation mints only after the activation callback has returned, while offer creation mints no token. The privileged callbacks independently verify account provenance and the exact lifecycle phase. Relevant paths are `Market._create` at `contracts/Market.sol:117`, `createOffer` at `contracts/Market.sol:92`, `coreTransfer` at `contracts/Market.sol:187`, `finalizeAccount` at `contracts/Market.sol:199`, and `finalizeOffer` at `contracts/Market.sol:218`.

| Authority holder | Direct permitted authority | Boundary verified |
| --- | --- | --- |
| Factory caller | Select and fund a new immutable commitment | Becomes issuer or maker; a router does not impersonate its user |
| Active right controller | Set or cancel an ask, exercise OwnerOnly modules, cancel if enabled | Must be the actual token owner; account must satisfy the applicable state, deadline and phase checks |
| ERC721 token or operator approval | Transfer the token | Does not directly authorize account execution, ask changes, cancellation or withdrawal |
| ModuleControlled actor | Request execution | The selected module must validate the actor and operation |
| Offer maker | Cancel before expiry and recover terminal free ETH | Maker is immutable and unaffected by receipt transfers |
| Offer recipient | Receive the configured output | Recipient identity confers no maker or withdrawal authority |
| Bound module | Call through its account in permitted phases and allocate execution credits | Cannot spend liabilities or perform privileged ledger transitions merely by using the account identity |
| Credit beneficiary | Withdraw its credit to a chosen recipient | Another caller can only release the same credit to that beneficiary |
| Frozen recovery beneficiary | Withdraw terminal unallocated ETH | Cannot take protected credits; receipt ownership does not replace this beneficiary |
| Anyone | Finalize elapsed expiry, trigger fixed destination releases, prune eligible candidate entries, initialize fixed fee rights once | Each action preserves the corresponding recorded identity or irreversible state condition |

The approval distinction is exact rather than absolute: an approved ERC721 operator can transfer a right to an address it controls, which legitimately changes the controller. The protocol does not claim that an operator can never gain control through an authorized transfer. This follows from the inherited `ERC721.transferFrom`, `_isAuthorized`, and `_update` paths at `lib/openzeppelin-contracts/contracts/token/ERC721/ERC721.sol:115`, `:164`, and `:216`, together with `ActionAccount._executeFor` at `contracts/ActionAccount.sol:514`.

### Module authentication

`ActionBase` authenticates canonical right membership and module binding before deriving its callback guard. Activation then checks the account argument, None state, Activating phase, immutable issuer, supplied activation value, initial owner, exact config, and input hash. Execution and release check the account phase, actor, supplied value, input hash, config and saved activation terms. The per account transient guard prevents another callback for the same account while allowing a different account to compose through the same module. See `contracts/actions/ActionBase.sol:30`, `:70`, `:76`, `:86`, and `:99`.

`OfferBase` applies the corresponding checks against `isOffer`, maker identity and the offer context rather than reusing right membership. See `contracts/offers/OfferBase.sol:28`, `:43`, `:49`, `:59`, and `:72`. No first party module grants authorization merely because supplied function arguments resemble a valid callback.

## 2. Lifecycle, transitions, and clone initialization

### Right accounts

Activation writes terms once, then uses a dedicated finalization phase for minting. The ledger verifies that the initial owner equals the account's activation owner. There is no receiver callback during this mint interval. `createAndList` restricts initial listing to an issuer owned position, so issuing a gift cannot also list the recipient's right. See `contracts/ActionAccount.sol:195`, `:212`, `:220`, and `contracts/Market.sol:81`, `:239`.

Execution requires Active state and an unelapsed deadline. A successful noncompleting execution invalidates the old ask and returns to Idle. A completing execution captures the current holder and recovery beneficiary before finalization. Completed tokens remain receipts; cancellation and explicit expiry finalization burn the token. Reaching the deadline already disables execution, acquisition and live transfer, before a finalization transaction is submitted. See `contracts/ActionAccount.sol:176`, `:313`, `:322`, `:514`, and `:530`.

Every ownership route reaches `Market._update`. Ordinary and safe transfers, native acquisition, self transfer, initial mint and burn share the ledger bookkeeping. The account ownership hook increments the ownership epoch and invalidates the ask before an inherited safe transfer receiver callback can execute. Completed receipt transfers preserve `closingHolder` and `resolvedEthRecoveryBeneficiary`. Self ownership by the represented account and ownership by the payout relay are rejected. See `contracts/Market.sol:231`, `contracts/ActionAccount.sol:231`, and `lib/openzeppelin-contracts/contracts/token/ERC721/ERC721.sol:133`.

Core closure is independent of a module cleanup callback. A module whose runtime code changes can block future execution or asset cleanup but cannot veto an otherwise permitted core cancellation, expiry finalization, or existing ETH withdrawal. This is a useful availability boundary, not a promise that an external asset controlled by a broken collection or target remains recoverable.

### Ordinary offers

An offer is registered and activated without a token. Each successful fill remains Active until its module returns completion. Completion mints exactly one receipt to the immutable maker, and repeated finalization cannot mint again because the kernel state and existing ownership are checked. Cancellation or expiry produces no receipt. Later receipt transfer cannot change maker, recipient, credits or recovery. See `contracts/OfferAccount.sol:134`, `:160`, `:175`, `:183`, and `:289`; `contracts/Market.sol:218` and `:266`.

### Clone layout

The account accessors agree with the actual immutable argument packing. Right fixed arguments occupy 103 bytes after the 45 byte proxy runtime prefix; offer fixed arguments occupy 100 bytes. Config is the remaining deployed code. The factory deploys each implementation itself and the clone permanently delegates to that implementation. Direct implementation use cannot pass the clone guard or factory lifecycle authority. The relevant paths are `contracts/Market.sol:99`, `:134`, `contracts/ActionAccount.sol:99`, `:133`, `:612`, `contracts/OfferAccount.sol:61`, `:88`, `:339`, and `lib/openzeppelin-contracts/contracts/proxy/Clones.sol:167`, `:279`.

## 3. Accounting and native acquisition

For a right account, define balance B, protected credits C, and reserved acquisition budget R. The source preserves `availableCapital = B - C - R`. Ordinary offers preserve the same relationship with R equal to zero. Direct ETH receipt increases capital and creates no special claim for its sender. See `contracts/ActionAccount.sol:186` and `contracts/OfferAccount.sol:125`.

The native acquisition path reserves all incoming ETH before any external owner or policy read. The required ownership payout policy is static, gas bounded, and limited to eight total entries with exact array shape validation. Each positive payment rejects zero, the paying account itself and its payout relay. Deductions cannot exceed the price, and the seller minimum applies to base proceeds even when beneficiaries overlap. Positive amounts accumulate rather than replace earlier credits. See `contracts/ActionAccount.sol:449`, `:485`, `:545`, and `:551`.

The allocation equation is `purchase price + execution value + refund = msg.value`. Price allocations and refund reduce R while increasing C by the same amount, keeping capital unchanged. Plain purchase ends with no reserved budget. Combined purchase releases exactly the specified execution value into capital and invokes the internal execution path for the original caller, without an intermediate Idle state or an external self call. A revert in execution unwinds ownership, sale credits, refund, module state and target effects together. See `contracts/ActionAccount.sol:296`, `:485`, `:514`, and `:600`.

Module calls and execution credits are separately checked against available capital. Cleanup can make zero value calls but cannot allocate new execution credits or spend existing claims. Credit withdrawal clears its liability before the external payment, and failure reverts that change. The payout relay forwards only the current `msg.value` with empty calldata; it does not expose the account identity or forward an unrelated relay balance. See `contracts/ActionAccount.sol:344`, `:359`, `:559`, `:570`, `contracts/OfferAccount.sol:205`, `:220`, `:296`, and `contracts/PayoutRelay.sol:10`.

No unsupported path was found that turns another beneficiary's assigned credit into the current holder's capital. A beneficiary can deliberately redirect its own withdrawal, including toward another capable account. That is beneficiary consent, not a transfer of another person's claim.

## 4. First party module correctness

### NFT delivery and bid modules

Delivery activation requires the issuer to own the configured token, uses only that token's approval, and verifies resulting account custody. Exercise transfers the configured token from the account to an explicit recipient for zero supplied ETH, then verifies the final owner. Cleanup follows the frozen closing holder and only that holder can redirect the token. It does not sweep unrelated assets. See `contracts/actions/NFTDeliveryAction.sol:83`, `:99`, `:121`, and `:192`.

The delivery resale policy requires readable current custody and applies the accepted module fee plus the current collection royalty within seller limits. Both bid variants bind the seller to the authenticated actor and reported token owner, validate scope, time, capacity, capital and minimum proceeds, allocate the whole gross price, then transfer and verify the NFT. Capacity and credits revert with a failed transfer or failed final ownership observation. `NFTBidAction` directs output to the current controller, while `NFTBidOffer` uses the immutable recipient. The same actor cannot count an NFT already owned by the recipient as a new purchase. See `contracts/actions/NFTDeliveryAction.sol:140`, `contracts/actions/NFTBidAction.sol:150`, and `contracts/offers/NFTBidOffer.sol:141`.

Full precision fee calculation and schedule interpolation use `Math.mulDiv`. With accepted fee rates at most 100 basis points, the fee cannot exceed the gross price. The royalty is capped to the amount remaining after the fee, so fee, royalty and seller base proceeds sum exactly to the gross price. Increasing schedules round the interpolation down; decreasing schedules subtract a rounded down decrement. Schedule end is an interpolation endpoint, not account expiry. See `contracts/nft/NFTTradeEconomics.sol:64`, `contracts/actions/NFTBidAction.sol:209`, and `contracts/offers/NFTBidOffer.sol:201`.

The candidate arrays are bounded discovery pages, not reservations of capital or guarantees of fillability. Completion removes an entry. Cancellation and expiry permit pruning or terminal cleanup. Underfunding and future start time are reversible and therefore do not justify removal. Revision changes make continued pagination explicitly stale. See `contracts/actions/NFTBidAction.sol:233`, `:255`, `:280`, and `contracts/offers/NFTBidOffer.sol:224`, `:246`, `:300`.

### Fee rights

Initialization is permissionless but has no caller selected owners, roles or fee destination. It creates exactly two role accounts for constructor selected owners, atomically, and accepts activation only from its own issuance sequence. Both accounts are perpetual, OwnerOnly, noncancelable and reusable. Execution checks the exact role account as well as the current controller. See `contracts/actions/NFTFeeRights.sol:54`, `:73`, `:107`, and `:133`.

The Rate right can only set `feeBps` from zero through 100. Trading modules bind the policy and income recipient at construction, require exact expected rate consent at activation, and save the accepted tuple. Later quotes, fills and delivery resales decode saved terms without consulting the policy again. A later rate change or unavailable policy cannot reprice an existing account. See `contracts/actions/NFTFeeRights.sol:151`, `contracts/actions/NFTTradeBase.sol:34`, `:47`, `:58`, and `contracts/offers/NFTBidOffer.sol:256`, `:267`.

The Income right accepts at most 32 canonical sources and canonical input encoding. Through its account, it calls only the fixed `withdrawCredit` selector, with itself as withdrawal recipient. Consequently it collects only claims owed to that account, not a source's other credits or remaining capital. It then allocates only its own available capital, preserving existing beneficiary claims, sale proceeds and buyer refunds. A failure unwinds the entire collection. See `contracts/actions/NFTFeeRights.sol:166` and `contracts/ActionAccount.sol:365`, `:559`.

### Reservations and independent consumer

The target helper separates resource authorization from exact executor consent. Consent binds owner, operator, operation hash, deadline and call value. Each executor receives at most one reservation ever, and a scope can have only one live reservation. Consumption records terminal state before application behavior. Old cleanup clears a scope pointer only when the pointer still names that executor. See `contracts/reservations/ReservedActionTarget.sol:39`, `:57`, `:85`, `:94`, and `:113`.

ReservedAction creates consent through the authenticated account, requests the grant under the issuer's module approval, and verifies the exact recorded reservation. Native sale checks the committed target runtime identity and current grant. Execution uses only the committed `performAction` selector and operation, forwards the committed value, verifies exact consumption, and credits the designated remainder. Cleanup verifies the target no longer reports Reserved and reports the observed state without pretending every cleanup call performed a new transition. See `contracts/actions/ReservedAction.sol:110`, `:127`, `:150`, `:176`, and `:196`.

The switchboard's grants intentionally survive resource ownership and operator approval changes. Its operation encoding is canonical and its target value is zero. The independent consumer authenticates the accepted module and operation, bounds acquisition spending, uses exact payment, checks completed account state and the desired target result, and preserves the initiating caller's residual capital claim. See `examples/market/ReservedSwitchboard.sol:63` and `examples/market/ReservedSwitchConsumer.sol:36`, `:72`.

## 5. External reads, metadata, and standards

`BoundedCall.query` performs a static call without an output copy area, checks the complete return size, and only then copies accepted bytes. Callers validate exact scalar shapes or bounded array/string encodings before interpreting them. NFT support, royalty and owner reads distinguish unavailable data from an explicit zero royalty declaration. See `contracts/BoundedCall.sol:6`, `contracts/nft/NFTTradeEconomics.sol:33`, `:78`, `:100`, `:111`, and `contracts/actions/ReservedAction.sol:211`.

Market's royalty advertisement is separate from mandatory native sale settlement. An invalid advertisement reverts rather than inventing a zero answer. Completed receipts advertise zero. Metadata uses a static call with a bounded response and a reserved fallback budget; structural fallback uses kernel commitments rather than full stored activation term bytes or an arbitrary module. Economic entrypoints do not depend on rendering. See `contracts/Market.sol:284`, `:315`, and `:338`.

The metadata adapter binds one artwork address and has no authority over accounts. The default Reprise renderer is pure and derives artwork only from the subject address. Its source was read for the metadata authority boundary; this review does not reestablish visual equivalence with a separate artistic reference or remeasure its gas. See `contracts/metadata/ActionsRenderer.sol:19`, `:27`, and `periphery/RepriseRenderer.sol:77`.

The ledger is ERC721. It keeps unique action ownership and unique completed receipts, uses the inherited approval and balance bookkeeping, and provides safe transfer receiver checks on the standard safe transfer API. The core additionally advertises ERC2981, ERC4906 and project interfaces. It has no ERC1155 balances, quantities, batch ledger transfer, or partial unit consumption rules. Accounts advertise and implement only the ERC1155 receiver side, which accepts custody and does not change the right ownership standard. See `contracts/Market.sol:26`, `:305`, `contracts/ActionAccount.sol:396`, `:416`, and `contracts/OfferAccount.sol:263`, `:283`.

A reusable singleton permission such as the Rate right still has one controller and one account; repeated use alone does not require fungible quantities. ERC1155 would require additional issuance, unit backing, partial consumption, expiry and refund policy. The present source does not implement or advertise an ERC7513 compliance profile. These are design and integration decisions, not defects in the current ledger.

## 6. Material choices and integration limits

| Classification | Observation | Practical implication |
| --- | --- | --- |
| Design choice | Income and Rate are separate perpetual rights; Rate may select zero | Income ownership guarantees neither a minimum future fee nor future volume. There is no recovery administrator or role reassignment |
| Design choice | The fee is fixed per accepted account, while the default is mutable for future activations | Clients must distinguish a module's current `feeBps()` from an existing account's accepted fee |
| Design choice | Native purchase, initial mint, offer receipt mint and first party NFT delivery omit receiver acceptance callbacks | Callers must choose addresses capable of managing the resulting asset. Standard safe ERC721 transfers remain available separately |
| Integration limitation | Runtime codehash fixes identity, not all reachable behavior | A proxy implementation slot, collection royalties, target storage or dependency behavior may change without that address's runtime codehash changing |
| Integration limitation | A collection or target can report internally consistent but false state | Local ownership and reservation postconditions establish reported state. They do not independently prove an arbitrary external business outcome |
| Integration limitation | Asset receivers are passive and there is no universal owner sweep | Unsolicited or unsupported tokens can be accepted without a supported exit. The Rate account has no general donation recovery operation |
| Integration limitation | Bounded reads reject some otherwise useful external contracts | Collections and targets must meet the documented gas and ABI requirements. An unavailable ownership read can also prevent cleanup |
| Design choice | A generic operation call has no universal gas or return size cap | The committed module and target can make an operation expensive or unavailable. Atomic failure preserves kernel state but does not guarantee success |
| Design choice | NFT bids exclude their bound Market collection and delivery wraps only completed local receipts | Live capabilities require explicit economic criteria and supported composition rather than treating every capability token as an ordinary NFT |
| Design choice | Reservation grants survive resource ownership and approval changes | A resource buyer must account for outstanding grants. Perpetual unused grants can occupy a scope indefinitely |
| Integration limitation | Discovery provides candidates and reported backing, not a guaranteed future execution | Consumers requiring current capital, capacity or a business outcome should check those facts in the same transaction as their operation |

These observations were derived from source and then compared with the current architecture documents. They are not severity rated because no implementation failure relative to the stated model was established.

## 7. Existing evidence and concrete coverage limits

The selected existing tests encode meaningful expectations for native purchase accounting and rollback, credit protection, frozen recovery, offer completion and receipt ownership, reservation consent and postconditions, renderer fallback, fee snapshots, and role ownership. Examples include `test/market/Core.t.sol:82`, `:113`, `:136`, `:432`; `test/market/Offers.t.sol:111`, `:214`, `:243`; `test/market/FeeRights.t.sol:302`, `:344`, `:361`; `test/market/FeeSnapshots.t.sol:90`, `:126`, `:157`, `:188`, `:217`; `test/market/ReservationConsent.t.sol:68`; and `test/market/MarketLedger.t.sol:581`, `:597`. Their source was read, but no claim is made here that they were run during this review.

Three concrete additions would increase confidence without changing the design. They are ranked by how directly they address a remaining evidence gap. **None is a new required gate from this source review.** The existing deterministic tests already cover combined purchase and use, preservation of prior claims, partial fills, resales, and changes to future defaults. An unmodeled combination alone does not establish a blocker.

1. **Optional direct validation check: fee policy response admission boundaries.** `test/market/FeeSnapshots.t.sol:25` uses a fixture that returns a valid ABI tuple or reverts. It covers rate changes, recipient changes, cap rejection and unavailability, but does not directly cover the strict return size and canonical scalar checks at `contracts/nft/NFTTradeEconomics.sol:38` and `:47`. A small local deterministic response matrix could establish that malformed responses fail creation without changing custody, funding, candidate membership or accepted old account terms. The source checks are explicit, and the canonical typed policy returns the expected tuple, so this is low practical residual risk for the proposed canonical graph. Its value is direct coverage of the library's wider input contract.

2. **Optional capacity evidence: maximum distinct Income source breadth.** `test/market/FeeRights.t.sol:396` exercises 32 repeated references to one source, which establishes the entry count boundary and repeated empty withdrawal behavior. It does not establish behavior for 32 distinct funded canonical sources with separate protected beneficiaries. A normal mixed right and offer source test would provide stronger evidence for maximum batch usability and confirm that aggregate collection leaves every unrelated claim intact. Existing tests already cover both source kinds and invalid later source rollback. No incorrect transfer or conservation result was inferred from the missing maximum breadth case.

3. **Optional supplemental sequence confidence: fee rights stateful model.** The right handler selects eight ordinary operations at `test/market/Invariant.t.sol:176`; it does not select `buyAndExecute`. The offer handler uses a static fee policy at `test/market/OfferInvariant.t.sol:167` and six ordinary operations at `:171`. Neither stateful model includes Rate changes or Income collection. An additional independent model could cover interleaved snapshots, fills, role ownership changes, collection and withdrawal. This is the lowest priority addition because deterministic scenarios already test the core interactions and source reasoning found no unresolved transition discrepancy. It is a future confidence improvement rather than a prerequisite to reviewing or confirming the design.

No new tests were written or executed because the coordinating review reserved test execution and source changes for its own adjudication. These items are proposed confidence improvements, not newly demonstrated failure paths or mandatory design changes. This report does not request another full suite merely to repeat the same source coverage or increase a test count.

## 8. Documentation clarification resolved during review

The initial reading found that historical requirement R32 still described an immutable constructor fee rate while later candidate documents described future Rate right changes. This was reported as a traceability observation, not as a source defect. The coordinating agent appended R37 and R38, preserving the historical rows. R37 now explicitly supersedes R32 only for future activations while preserving accepted account fees, fixed income destination, fee ceiling and fee free core. R38 records the requirement for design confirmation and the renewed full internal review before deployment preparation. The updated entries were read at `OWNER-REQUIREMENTS.md:139` and `:140`.

No source correction is recommended on the basis of this correctness review alone. The next review decision is to distinguish the documented owner choices from the integration assumptions, adjudicate the concrete coverage additions, and combine this source review with the other independent review tracks. Production identity must remain attached to the frozen source and its checksum inventory throughout that process.
