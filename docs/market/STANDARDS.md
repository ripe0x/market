# Market standards and ownership design

## Implemented decision, December 10

The canonical source now implements the ERC1155 design approved in R40 and D638 through D642. Quantities are part of this implementation. ERC7513 core conformance and its verification admission lifecycle are omitted by design. The historical analysis below records why those choices were made; it is not the current implementation status. Source bound validation and remaining release gates are tracked in [STATUS.md](STATUS.md).

| Surface | Implemented behavior |
| --- | --- |
| Ownership | One ERC1155 collection with fixed unique, series and receipt kinds; no later replenishment or kind conversion |
| Unique permissions | One unit issued once; reusable Income and Rate authorities retain their bounded policies |
| Quantities | Entire fixed supply issued at creation; independent holder asks, partial fills, consumable or reusable use, protected unit reserves and expiry claims |
| Native acquisition | Unique and series accounts share `INativeMarketAccount`; a unique position accepts quantity one |
| Receipts | Unique completion retains its token; each consumable series use creates a separate supply one historical receipt with no execution or refund authority |
| Execution | Holder controlled and explicit module controlled policies; typed holder, actor, payer and beneficiary context |
| Concrete caller profiles | Unique `ProfiledAction` supports account, shared executor and explicitly authorized holder wallet paths; the supplied wallet example does not implement series execution |
| Admission | Compatible modules enter through ordinary creation and mechanical checks; provenance is automatic, with no central module approval or type enrollment |
| Interface claims | ERC1155 metadata, ERC165 and the actual native interfaces; separate ERC2981 royalty advertisement; no ERC721, ERC4906 or ERC7513 conformance claim |

[Market](../../contracts/Market.sol), [ActionAccount](../../contracts/ActionAccount.sol), [SeriesAccount](../../contracts/SeriesAccount.sol) and [INativeMarketAccount](../../contracts/interfaces/INativeMarketAccount.sol) define these surfaces. `ownerOf` and `tokenURI` are convenience reads, not ERC721 compatibility. Native transfers and mints perform ERC1155 receiver checks. The metadata URI is calculated from current onchain state. Consumers resolve `uri(id)` after the native lifecycle events; the implementation does not emit a stored URI value that would become stale. This follows the programmatic metadata rule in the [ERC1155 metadata extension](https://eips.ethereum.org/EIPS/eip-1155#metadata-extensions).

Market advertises ERC2981 across the collection. An active record needs a supported module royalty hook to quote successfully. Report an unavailable answer for missing or invalid hooks; native settlement uses the account's committed payout policy. A third-party module determines its own advertised calculation. [ERC2981](https://eips.ethereum.org/EIPS/eip-2981)

The execution beneficiary is an authenticated request. Existing unique module inputs retain their declared recipient policies; the kernel cannot certify arbitrary module outputs. The direct native actor and payer are the caller, including a wallet or router. Quantity use also identifies the selected holder and quantity. There is no universal delegated EOA execution or independent payer argument. [EXECUTION-PROFILES.md](EXECUTION-PROFILES.md) records these limits and the concrete target grant model.

The examples implement reserved mint quantities and reusable licenses. The shared executor example scopes resource grants to each native account, operation and actual executor. A newly created compatible account gains no authority over another account's grant. Target resource consent and wallet consent remain distinct from permissionless protocol admission. [QUANTITIES.md](QUANTITIES.md) specifies the implemented accounting and lifecycle rules; [MODULES.md](MODULES.md) specifies module inputs and dependencies.

The native market record retains one address per unique position or series. A series can have several holders and asks, while its actual target caller follows the module's committed execution arrangement. These are the precise quantity and identity extensions to the posted description.

## Historical authority clarification, December 10

The owner confirmed permissionless action type creation without centralized approval roles or registrations and requested a fresh review of ownership, execution authority and address models. [AUTHORITY-AND-EXECUTION.md](AUTHORITY-AND-EXECUTION.md) contains that review and takes precedence on those questions.

The current recommendation preserves a stable native Market account per position or series for commitments, asks, settlement and custody. Its address need not be the final target caller. The bound module must make the execution arrangement explicit: dedicated account, shared executor or an authorized supported wallet. Holder controlled rights preserve holder decision authority; publicly fulfillable positions expose their separate committed conditions. The core has no module enrollment or verification admission lifecycle. Factory creation records remain automatic provenance.

At the time of this clarification, these were design recommendations alongside the ERC1155 proposal. The clarification itself did not implement quantities or execution profiles. The implemented decision above and its linked source now supersede that status.

## Historical recommendation and implementation status

The numbered research sections and their source citations below preserve the December 9 assessment. References to the current or proposed candidate in that assessment concern the inspected source, not the implementation summarized above.

Research completed December 9, 2026, America/New_York. It proposed an architecture decision for owner confirmation. The inspected implementation is `cd285bd99e5b248246a61783df9bbe0ff0d9ec08`; the checkout before this research is `0bfb58d54c18aec7afcd13cfa7217fdc1569cc43`. No production contract was changed by this research.

**Recommend ERC1155 as the canonical ownership transport, with immutable unique position and quantity series modes. Do not make ERC7513 conformance a requirement of the immutable core.**

The owner challenged treating independently tradable quantities as outside the core product. That boundary was never established. A general protocol for creating, owning and trading executable permissions has natural quantity applications, including mint allowances, limited artwork operations and shared licenses. Current ERC721 modules are insufficient grounds for excluding them.

The proposal superseded the earlier recommendation to defer quantities. The candidate inspected in that research remained ERC721 and did not implement the proposed quantity market. Its source review and execution evidence apply to that historical candidate, not to the subsequent ERC1155 implementation.

ERC7513 can be made compatible with Market. Its missing marketplace functions, Draft status and the reference implementation's administrative verifier and delegatecall proxy do not establish an architectural prohibition. The recommendation against core conformance rests on its verification policy and interface commitment, compared with the limited demonstrated interoperability gained. Its manager can be the canonical ledger, so adoption need not add another deployed contract. Its useful ideas should inform a precise native interface.

## 1. What ownership must represent

Separate ownership, usage and execution identity. One person can own an indivisible ten use position. Several people can each own interchangeable one use permissions. A reusable license can authorize unlimited use while held. These are distinct products even when they invoke the same target function.

ERC721 tracks individually identified ownership. ERC1155 tracks balances by ID and supports unique as well as multiple supply IDs, including batch transfers. Neither standard defines execution, collateral, native asks or completion. A contract address per token or per type is a Market design decision, not a rule imposed by either ERC. [S1, S2]

| Product | Ownership representation proposed | Usage policy | Executor identity |
| --- | --- | --- | --- |
| Rate authority | Unique ID, quantity one issued once | Reusable bounded authority | One account for this authority |
| Income authority | Unique ID, quantity one issued once | Reusable collection authority | One account for this authority |
| One position with ten remaining operations | Unique ID, whole position transfers together | Module counts remaining uses | One account for the complete position |
| One hundred equal mint allowances | Quantity ID, independently transferable balances | One unit consumed per mint | One account for the series |
| Limited artwork operations under equal terms | Quantity ID when rights have equal priority and conditions | Consume the exercised quantity | One account for the series |
| Shared execution licenses | Quantity ID held by several users | Balance grants access; use need not consume it | One account for the licensed operation, or an explicitly specified additional execution arrangement |
| One reserved asset or personalized appointment | Unique ID | Individual completion and recovery terms | One isolated account |

Fungibility means equivalent entitlements, not identical outputs. Random mint allowances can be interchangeable. Artwork modification permissions can be interchangeable even when the resulting image depends on execution order. Different deadlines, priority, reserved outputs, refund claims or remaining use counts can make permissions distinct. A license with nine remaining uses and one with two cannot silently share one homogeneous balance.

Several units of a shared license do not automatically convey governance votes, a larger withdrawal allowance or a fraction of revenue. Those are additional economic products. The two fee authorities should remain exclusive supply one positions under ERC1155.

## 2. Why one ERC1155 ownership system

| Architecture | Advantages | Costs and limits | Assessment |
| --- | --- | --- | --- |
| ERC721 for all native rights | Direct owner lookup, standard per token approval, simple whole position lifecycle | Independent quantities need many individually identified positions or another ledger and market | Appropriate for a deliberately indivisible position product; too narrow as an assumed boundary here |
| ERC1155 with immutable ownership modes | One ownership collection and transfer convention for exclusive rights and quantities; native partial trading can share a common interface | Requires quantity aware settlement, lifecycle and discovery; unique owner lookup is an extension | Recommended for the broad protocol |
| Separate ERC721 and ERC1155 ownership families | Standard ERC721 compatibility and distinct operator approval domains; smaller invariants per ledger | Two ownership and integration surfaces; duplicated or routed market operations | Strong alternative if approval separation or actual ERC721 integrations outweigh unified transport |
| Ownership neutral accounts with arbitrary policy ledgers | Maximum extensibility to future entitlement schemes | More ownership and recovery guarantees move into arbitrary policies; markets still need typed semantics | Broader abstraction than the concrete requirements justify |

ERC1155 can preserve each existing singular right. Its unique mode must permanently prohibit issuing a second authority unit, including reissuance after terminal closure, and must not convert into quantity mode later. Its quantity mode must commit issuance, consumption and recovery rules at creation. Merely using ERC1155 with supply one everywhere would leave the substantive quantity decision unresolved.

One ledger does not require one oversized account implementation. Unique and series accounts can use different fixed implementations behind a shared descriptor and trading interface. Ordinary offers can retain their separate maker and recipient model without a live ownership token. The aim is coherent public behavior, not forcing distinct authority models into identical internal code.

The strongest counterargument is approval scope. ERC1155's standard approval is operator wide; ERC721 additionally offers individual token approval. An external operator approved for cheap credits in a shared ledger can also transfer a valuable exclusive permission held in that ledger. Native listing and purchase should require no blanket operator approval. Narrow custom authorization would need explicit integration and would not automatically be used by ordinary ERC1155 clients. This tradeoff remains visible; choosing ERC1155 does not eliminate it. [S1, S2]

Receiver callback behavior also changes. Standard ERC1155 transfers require receiver handling. Its implementation specific transfer rules have qualified exceptions for contracts that are not receivers, but support does not permit ignoring a valid receiver's rejection. Native purchase and immediate exercise therefore need deliberate callback ordering and phase protection. This is implementation work, not an argument that ERC1155 cannot compose. [S2]

No gas benchmark was run. A series can share its executor and committed terms across many units, while today's one account per position model repeats those records. Quantity orders, holder balances, backing and receipts still cost storage and execution. Numerical savings require a comparable implementation.

## 3. Concrete native quantity semantics

### Identity and immutable terms

Each unique action or quantity series has one stable account address. Its descriptor identifies the ownership contract, ID, account kind, fixed module, terms commitment, issuance policy, usage policy, deadline and claim policy. Unique IDs expose an exclusive owner read. Series expose balances and supply; they must not pretend to have one owner.

Each fungible unit does not get its own execution address. In the dedicated account profile, the target sees the series account as caller. A module can instead commit a shared executor or an explicitly authorized wallet integration while retaining the native Market account for trading and settlement. The holder whose units are used, the execution actor and the output beneficiary must be explicit and can differ. ModuleControlled execution can permit a counterparty to fulfill a holder's committed operation; a bare balance check on msg.sender would lose that behavior. The bound account must authenticate both the selected balance and authority to consume it. Targets that authorize one address per reservation, apply account specific limits or bind a particular asset may require unique positions or an appropriate target adapter.

The current reservation helper permits one reservation per executor ever and consumes it on performance. It cannot back a repeated mint or artwork series unchanged. A series target must commit aggregate capacity or another durable authorization. Permission to call an open mint does not by itself reserve inventory. [C4]

### Issuance and use

A finite coupon series commits a maximum issuance and one permission unit per successful operation. Unit consumption and target execution occur atomically; failure leaves the entitlement unconsumed. One holder using a unit does not close the series while other live obligations remain.

A reusable license series commits its issuance rules and checks access without automatically burning units. A unique position can still allow limited or unlimited repeated use. Ownership mode and consumption policy are independent.

Any authority to issue additional units must be explicit and bounded by the creation commitment. The issuer must not gain an unadvertised ability to dilute scarcity, revise existing terms, withdraw committed backing or revoke everyone else's units. A deliberately revocable product would need to advertise that condition; it must not inherit accidental discretionary revocation from a generic administrator.

### Onchain trading

Native orders identify the action or series, seller, order revision, quantity, price terms, expiry and buyer/seller limits. A unique position is the quantity one case. A series supports partial fills, with explicit minimum fill and remaining amount. Quotes read current onchain orders and balances.

Transfers and consumption must invalidate or limit the affected holder's listings. One holder's balance change should not indiscriminately cancel every other holder's order. Module state that affects the quoted entitlement still needs checking at purchase. Stale quotes, capacity changes and partial fills must fail or settle according to the buyer's explicit limits.

Purchase, later exercise and atomic purchase plus exercise remain separate public operations. The kernel must preserve the actual actor and separate acquisition money, exercise value, existing capital and protected proceeds. A forwarding router cannot silently substitute its caller identity for the holder. These are requirements for the proposed public ABI; the exact signatures remain implementation specification work.

### Capital and terminal claims

A pay at exercise coupon need not hold a refundable execution reserve. Its secondary sale price is owed to the seller and creates no automatic refund claim against the issuer.

For a prepaid series, let R be the committed reserve per unused unit. A minimal fixed reserve product requires liabilities for unused units and already allocated refunds to remain covered. Selling a unit transfers its unused claim; already allocated seller proceeds and refund credits stay with their recorded beneficiaries. More complex backing belongs to an explicit immutable module policy.

Expired units can lose execution eligibility while retaining refund rights. Claims must remain possible after the exercise window closes. The present account's one closing holder and one ETH residual beneficiary cannot stand in for a population of claimants. A series needs protected claim accounting and a claim path independent of active execution. It may place those liabilities in the series account, an immutable claims contract or a dedicated module. A separately deployed vault is not mandatory.

Pooling occurs within a series only where its terms explicitly provide shared backing. Separate series must not become one general custody pool. Products requiring individual collateral isolation remain unique positions.

### Completion and receipts

A unique position can preserve its original supply one token as a completed receipt. A quantity series cannot mark its entire live ID completed when one holder consumes a unit. Consumed units must be distinguished from the balances still executable.

To preserve collectible completion, the proposed collection can issue a distinct supply one receipt for a completed exercise, identifying the originating series and quantity consumed. That receipt grants no old execution or refund authority. A repeated license invocation need not create a completion receipt, just as today's continuing fee authority does not complete on each use. Receipt identity, metadata and account resolution need explicit implementation treatment; token ID equaling executor address cannot represent every receipt.

### Acceptance examples before an immutable release

The quantity implementation should demonstrate issuance of 100 permissions backed by 100 target reserved mint slots and a separately accounted fixed refundable exercise reserve per unused unit; purchase of 10; resale of 4; successful use of 3; failed use preserving balances and funds; independent orders from multiple holders; expired unused claims; and receipt ownership separated from old claims. Reserved capacity and refundable money are separate obligations. A reusable license case should demonstrate repeated use and transfer of access. The unique Rate and Income cases should demonstrate that quantity support grants no extra mint, cancellation or policy authority.

These are acceptance scenarios for a changed implementation. They were not run during this design research.

## 4. Why a later wrapper is insufficient as the default answer

A concrete extension is possible on the current kernel. An immutable module can hold a noncancelable ModuleControlled parent position, issue ERC1155 units, authenticate their holders, consume units and call the target through that account. It can settle its own quantity purchases using the account's protected credit functions. This is a genuine extension seam. [C1, C2]

It also has to supply its own per holder asks, quotes, partial fills, transfer revisions, backing, refunds and receipts. The parent's native buy still sells the parent ERC721; its controller is the holding contract; completion produces one parent receipt; and terminal ETH release names one beneficiary. A generic current Market client does not acquire the unit product through the parent's native quote or buy interface.

That construction establishes feasibility, not delivered native quantity support. It is an acceptable application architecture when deliberately chosen. It is a weak substitute for resolving quantities inside the canonical market when those are part of the intended primitive.

Changing to ERC1155 therefore requires production changes before release: ownership and factory creation; unique and series account interfaces; order and quote types; transfer and consumption accounting; terminal claims; receipt issuance and resolution; metadata; module callbacks; and client/consumer integration. Existing tests and reviews do not validate that new source. The first party NFT asset modules also need a separate decision about trading ERC1155 assets; representing permissions as ERC1155 does not automatically implement delivery of arbitrary ERC1155 collections.

## 5. ERC7513: actual requirements and choices

The official proposal remains Draft. Its declared execution interface takes bytes and returns bool. Execution must validate permission; registration initially marks a capability UNVERIFIED; accessibility considers ownership and successful verification; status is queryable. ERC1155 inheritance is SHOULD. The document does not mandate a global administrator, discretionary human verifier, revocation or delegatecall. [S3]

The reference manager implements owner managed validators and requires VERIFIED status plus a positive caller balance. It deploys one implementation per registered token type and mints the requested quantity. Its base execution does not consume units. Its owner controlled proxy delegates code into the user's proxy context. Those are concrete reference choices rather than universal requirements. [R1, R2, R3]

### What does and does not fit

| Topic | Specific Market implication | Assessment |
| --- | --- | --- |
| Quantity ownership | ERC1155 can represent both unique rights and shared units | Good fit; available independently of ERC7513 |
| Separate verification status | A capability must satisfy a verification model in addition to its ownership/execution conditions | An additional protocol commitment to justify |
| Owner versus executor | Some Market modules allow a counterparty to execute a holder's committed operation | The reference caller balance rule does not express that policy |
| Stable action address | Market wants the permission's account to remain the target's caller as ownership changes | Compatible with ordinary calls; the reference delegate proxy has different identity |
| Execution results | Market currently returns arbitrary bytes and tracks completion separately | Current ABI differs; a prelaunch redesign can provide bool and a separate rich result method |
| Native asks, purchases, expiry, credits and receipts | Market needs these semantics whether or not it adopts ERC7513 | Absent from the proposal, but allowed as extensions |
| Interoperability | A real demo exists; broad independent execution support was not established | Benefit must be assessed against the profile applications would actually consume |

### Verification is the substantive product question

A verification authority that can deny a previously usable action would add a way to prevent exercise. The reference's validator list creates that authority. Market should not inherit that power merely to adopt its interfaces.

However, an immutable verifier can be permissionless to invoke and nonrevocable. A registration can start UNVERIFIED, then a fixed check can recognize canonical deployment, code binding and specified structural properties before setting VERIFIED. Those are meaningful verifiable properties. The normative text does not prescribe a comprehensive audit procedure; existing canonical creation and activation checks could supply part of this verification policy.

The remaining issue is meaning. Recognizing the fixed account kernel does not establish the safety of arbitrary third party module logic or external targets. Market already distinguishes canonical provenance from the economic quality of a module. A verified label would need an exact, narrow scope. Automatically approving every module while implying a comprehensive security review would misstate the guarantee.

My recommendation is to keep provenance and executable conditions in the native protocol, and let independent attestations be optional selection inputs. A particular product can require an immutable verification policy through its own committed module. The broad core does not need to make that admission model universal.

### Ownership does not always identify the executor

Consider a transferable funded bid. Alice owns the position and will receive the purchased asset. Bob owns an acceptable NFT and fills the bid. Bob must be able to perform the committed exchange without first acquiring Alice's position. The present NFTBidAction uses ModuleControlled execution for that reason. The reference ERC7513 manager's positive caller balance test would reject that arrangement as written. [C3, R1]

The specification's wording leaves some policy freedom. A custom manager could express delegated or module controlled actors, or a proxy could hold units and authenticate the real caller. The conformance of a broad nonholder policy is an interpretation of underspecified text, not an expressly standardized delegation facility. Market could also expose a separate native counterparty method alongside a strictly holder gated ERC7513 execution method. These are viable design choices. A vanilla license balance check is insufficient to describe Market's full actor model.

### Stable execution identity is compatible with a different proxy

The reference proxy uses delegatecall, so selected code operates using the proxy's address, storage and balance. A permission moving between users does not by itself carry one dedicated execution identity through that path. [R3, S5]

Market's useful property is that a target can authorize the action account once and ownership can subsequently change. A call based ERC7513 dispatcher could preserve that address. It would then need to own the entitlement or use an explicit authorization design because an ordinary call changes the caller seen by the account. ERC7513 does not prohibit solving this. It also does not supply Market's chosen solution.

### The ABI mismatch is real and solvable

Current Market declares execute(bytes) returning bytes. ERC7513 declares the same input signature returning bool. Return types do not distinguish Solidity selectors or overloads, so the current function is not a conforming substitute. A facade also cannot acquire holder authority just by forwarding a call. [C2, S3, S4]

Before deployment, Market could use the bool method and add executeWithResult, or provide another native signature with explicit quantity. Both could share internal logic. This is an API tradeoff and implementation cost. It is not a fundamental reason ERC7513 could never fit.

### Demonstrated adoption

The author's ModuFlow application is a real example: its client constructs action arrays and invokes executeIntent, using custom smartNFTTokenIdOf discovery. The inspected README describes a demo combining swaps and lending. It gives contract addresses but leaves transaction hash sections blank. The inspected main head is dated December 8, 2023. This establishes concrete implementation and client source; it does not establish successful execution in this review, current production usage or volume. [R4, R5]

Bounded web and GitHub searches found the reference, ModuFlow and standard listings. They did not establish an independent wallet, marketplace execution client or SDK that Market would immediately interoperate with merely by claiming ERC7513. Search coverage cannot prove absence. Ordinary NFT transfer compatibility comes from ERC1155 itself; execution compatibility additionally needs the discovery, actor, value and lifecycle profile.

### Adoption decision

Recommend native ERC1155 ownership and a documented Market capability interface, without ERC7513 core conformance. Publish exact discovery, authorization, quantity, purchase, execution result, completion and claim semantics. Keep optional review attestations separate from universal admission authority.

Full ERC7513 adoption remains technically possible. Choosing it would commit Market to a verification policy and compatibility surface that currently provide limited demonstrated benefit beyond the ownership standard we already recommend. This is the affirmative decision from this review, not a statement that ERC7513 lacks permission to implement a marketplace or must be centralized.

## 6. Existing standards and transition consequences

| Surface | ERC721 candidate inspected in this research | ERC1155 design proposed by this research |
| --- | --- | --- |
| Ownership | ERC721 plus metadata | ERC1155 plus metadata, immutable unique/series modes, explicit unique owner lookup |
| Introspection | ERC165 and native interfaces | Keep ERC165; define and advertise the actual revised native interfaces |
| Royalties | ERC2981 advertisement plus separate native economics | Retain where applicable; ERC2981 supports either ownership standard |
| Metadata updates | ERC4906 for the ERC721 collection | Use the appropriate ERC1155 URI/update behavior; do not claim ERC4906 unchanged as though it were ownership neutral |
| Asset receipt | Passive ERC721 and ERC1155 account receivers | Preserve required receivers with deliberately reviewed callback phases |
| ERC7513 | Not implemented or claimed | Do not claim conformance in the recommended native profile |
| Ordinary offers | Fixed maker and recipient, completion receipt only | Preserve the authority distinction; adapt receipt transport and discovery |

ERC2981 applies to either ERC721 or ERC1155. ERC4906 explicitly extends ERC721. Those facts require a standards transition review rather than copying existing interface advertisements unchanged. [S6, S7]

## 7. Relation to the posted tweet

The unique position case continues to have one account address and one ownership token, readable terms and asks, separate acquisition and exercise, and permissionless module development.

A quantity series adds precise distinctions: one series account has multiple independently held permission units, and several holders can post different asks simultaneously. The units share an execution address. Each holder controls the units they own; shared licenses need not confer exclusive authority over the whole target. Public explanation should preserve those distinctions instead of implying a dedicated executor for every fungible unit or one canonical asking price for the entire series.

The broad account, ownership and onchain market idea remains intact. ERC7513 is relevant prior work in executable permissions. Market's contribution is the concrete combination of commitments, native readable acquisition, actor policies, isolated accounts and lifecycle economics. No novelty claim is needed to justify those design choices.

## Sources and review limits

The historical research read official specifications, primary implementations and the cited ERC721 candidate. Its scope was design and static interface comparison; no quantity implementation, gas comparison, new execution test, conformance certification or deployment accompanied that assessment. Subsequent implementation and validation are tracked separately in [STATUS.md](STATUS.md).

### Specifications

S1. [ERC721](https://eips.ethereum.org/EIPS/eip-721).

S2. [ERC1155](https://eips.ethereum.org/EIPS/eip-1155), including implementation specific transfer rules.

S3. [ERC7513](https://eips.ethereum.org/EIPS/eip-7513) and its [author discussion](https://ethereum-magicians.org/t/erc-7513-smart-nft-a-component-for-intent-centric/15696).

S4. [Solidity ABI and function selectors](https://docs.soliditylang.org/en/latest/abi-spec.html#function-selector).

S5. [Solidity delegatecall semantics](https://docs.soliditylang.org/en/latest/introduction-to-smart-contracts.html#delegatecall-and-libraries).

S6. [ERC2981](https://eips.ethereum.org/EIPS/eip-2981).

S7. [ERC4906](https://eips.ethereum.org/EIPS/eip-4906).

### ERC7513 reference and client

R1. [BaseSmartManager at inspected commit](https://github.com/TsengMJ/EIP-7513_Example/blob/6e02e785aa3c5757511efd68e75db8a5d5707ce7/src/SmartManager/BaseSmartManager.sol).

R2. [BaseSmartNFT at inspected commit](https://github.com/TsengMJ/EIP-7513_Example/blob/6e02e785aa3c5757511efd68e75db8a5d5707ce7/src/SmartNFT/BaseSmartNFT.sol).

R3. [BaseIntentProxy at inspected commit](https://github.com/TsengMJ/EIP-7513_Example/blob/6e02e785aa3c5757511efd68e75db8a5d5707ce7/src/IntentProxy/BaseIntentProxy.sol).

R4. [ModuFlow README at inspected commit](https://github.com/TsengMJ/ModuFlow/blob/338b14c73893a8dbed51ba3ede34406b106f5d8b/README.md) and [main history endpoint](https://api.github.com/repos/TsengMJ/ModuFlow/commits?per_page=1).

R5. [ModuFlow execution client at inspected commit](https://github.com/TsengMJ/ModuFlow/blob/338b14c73893a8dbed51ba3ede34406b106f5d8b/web/components/app/CombinationRunDialog.vue).

### Market implementation

C1. [Market factory and ledger](https://github.com/ripe0x/market/blob/cd285bd99e5b248246a61783df9bbe0ff0d9ec08/contracts/Market.sol).

C2. [ActionAccount](https://github.com/ripe0x/market/blob/cd285bd99e5b248246a61783df9bbe0ff0d9ec08/contracts/ActionAccount.sol) and [public account interface](https://github.com/ripe0x/market/blob/cd285bd99e5b248246a61783df9bbe0ff0d9ec08/contracts/interfaces/IActionAccount.sol).

C3. [NFTBidAction](https://github.com/ripe0x/market/blob/cd285bd99e5b248246a61783df9bbe0ff0d9ec08/contracts/actions/NFTBidAction.sol).

C4. [ReservedActionTarget](https://github.com/ripe0x/market/blob/cd285bd99e5b248246a61783df9bbe0ff0d9ec08/contracts/reservations/ReservedActionTarget.sol).

C5. [NFTFeeRights](https://github.com/ripe0x/market/blob/cd285bd99e5b248246a61783df9bbe0ff0d9ec08/contracts/actions/NFTFeeRights.sol).
