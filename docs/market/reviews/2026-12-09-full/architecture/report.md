# Fresh internal architecture and design review

## 1. Verdict and recommended design

The architecture should be retained for the currently defined Market product. It implements the central idea of a transferable permission tied to a stable executor address, with onchain terms, separate acquisition and exercise, optional atomic composition, and new action types supplied by independently deployed modules. I found no independently substantiated architectural implementation defect in this source review.

That conclusion has a precise scope. The supplied system is a general framework with specific supported discovery and trading paths. It does not supply universal discovery of arbitrary actions, default bids for native Market permissions, automatic authority over existing targets, or universal custody recovery. Those limits are materially relevant to explaining the product and should remain visible when the owner confirms the design. They are deliberate boundaries supported by current requirements and source, rather than undisclosed failures of a promised primitive.

My recommended decisions for confirmation are:

1. Keep one ERC721 token for each individualized ownership position. The position may be exercised once, several times, or indefinitely according to its module. Keep ERC1155 quantity products and an ERC7513 profile as separately designed integrations.
2. Keep ordinary funded offers without a live NFT. Retain the optional transferable bid position for users who actually want to trade control of future acquisitions and terminal capital.
3. Keep the immutable, permissionless core with fixed account implementations, per account accounting, explicit module acceptance, and no global administrator or execution lock.
4. Keep Income and Rate as separate reusable rights. Rate changes affect only future account activation, within the fixed zero through 100 bps bound. Existing trading accounts retain their accepted fee tuple.
5. Keep native fixed ETH asks as the common ownership market. Require typed criteria before supplying bids on live capabilities.
6. Keep discovery specific to accepted modules and target schemas. Keep target cooperation and real target authority explicit.
7. Keep deadlines and cancellation as committed policies. Holding indefinitely is possible when the chosen right permits it; it is not a property imposed on every action.
8. Keep historical receipts distinct from live authority and frozen financial claims.

These are review recommendations, not a record of new owner approval. This report provides no deployment authorization, rollout plan, or claim that the implementation is free of defects. Correctness and economics workstreams remain independent.

## 2. Identity, method and evidence limits

| Item | Review basis |
| --- | --- |
| Repository | /workspace/scratch/246ae0077e80/market-native-fee-rights |
| Frozen implementation commit | cd285bd99e5b248246a61783df9bbe0ff0d9ec08 |
| Frozen implementation tree | 623e181af53a5ffca1a2c8098612205a683bcc34 |
| Documentation HEAD at inventory capture | f56a3be7ff0313280e394a9dd2d11619f0db9b66 |
| Complete primary source scope | All 32 Solidity files under contracts, RepriseRenderer, both market examples and all four market scripts |
| Source correspondence | All 39 primary source, example, renderer and script files match the frozen implementation bytes |
| Supporting review | Current requirements and design documents, selected acceptance test bodies, public interfaces and relevant dependency excerpts |
| Excluded activities | Executable tests, simulations, scans, public chain calls, deployment commands, exploit construction and vulnerability reproduction |

I read CLAUDE.md, reconstructed the model from source, and recorded it in source-model.md before consulting substantive requirements, specification or previous design decisions. I did not read previous audit reports or use their conclusions as evidence. Later decision documents necessarily refer to past review history; the conclusion here was derived independently.

The source model was then compared with README.md, docs/market/README.md, SPEC.md, OFFERS.md, FEE_RIGHTS.md, current D601 through D637, OWNER-REQUIREMENTS.md and selected test assertions. Root's subsequently published STANDARDS.md was read as a corroborating standards synthesis after the source model. This workstream did not independently recheck the official EIP texts.

inventory.json records exact SHA256, byte count, line count, scope and coverage for 69 input files. inventory.md is the readable version, and inventory.sha256 supplies the digest list. Full source review, selected test bodies, declaration only inspection and helpers merely inventoried are explicitly distinguished. Hashing a file is not a claim that its entire contents were reviewed.

Line references below are relative to the reviewed repository and refer to the inventoried bytes. Test references describe assertions found in source, not newly observed passing runs.

## 3. Independent architectural model

### 3.1 Three different objects

The important distinction is between a right, an ordinary offer and a receipt.

| Object | Live authority | Economic destination | Ownership token |
| --- | --- | --- | --- |
| Action right | Current owner under OwnerOnly, or actors admitted by the committed module policy | Account specific credits and committed recovery policy | One live ERC721 |
| Ordinary funded offer | Immutable maker may cancel; admitted counterparties may fill | Fixed recipient receives the acquired asset; fixed maker retains terminal free capital | None while active |
| Completed receipt | No former execution authority | Earlier claims and recovery remain with their recorded beneficiaries | Transferable historical ERC721 |

Market is the factory, canonical provenance registry and ERC721 ledger. It creates fixed ActionAccount and OfferAccount implementations and a stateless payout relay in its constructor. It does not expose a module allowlist administrator, pause mechanism, upgrade pointer, arbitrary mint authority or core fee setter. Each record chooses its module at creation.

A right has a fixed executor address whose integer representation is its token ID. Its immutable configuration binds issuer, module, module runtime hash, deadline, execution access, cancellation policy, ETH recovery policy and complete module config. Activation terms are stored once and included in the commitment. The readable values remain available alongside the commitment hash. Modules can establish custody or target authorization during atomic activation.

An ordinary offer instead fixes its actual caller as maker and resolves its delivery recipient once. Its capital is not silently converted into a transferable position. This distinction persists after completion: trading its receipt does not replace maker or recipient.

Evidence: Market.sol lines 37 to 42, 63 to 162 and 164 to 227; ActionAccount.sol lines 99 to 165 and 195 to 229; OfferAccount.sol lines 61 to 157; MarketTypes.sol.

### 3.2 Lifecycle is independent of token standard

A successful action can return complete=false and remain active. A completed right retains the same NFT as a receipt. Cancellation or finalized expiry burns it. Deadline expiry disables live operation before anyone submits the explicit finalization transaction. A completed offer mints its receipt to the fixed maker; canceled or expired offers mint none.

Consequently, token ownership alone is insufficient to infer live exercise authority. Integrations must authenticate provenance and inspect lifecycle and module policy. The tokenOwner read deliberately differs from controller. An unfinalized expired token can still have an ERC721 owner while conferring no live controller authority.

Evidence: ActionAccount.sol lines 168 to 184, 308 to 342 and 514 to 542; OfferAccount.sol lines 160 to 203 and 289 to 294; Market.sol lines 199 to 280. ActionMetadata.sol consistently explains this distinction.

### 3.3 Acquisition and execution remain separate

The native ask belongs to the account. It binds seller, ownership epoch, ask revision, price, expiry, minimum seller proceeds and module interpreted seller terms. Transfers and successful exercises invalidate it. A buyer supplies the expected ask hash, maximum price and optional transaction time bound.

A plain buy changes ownership without executing the target action. buyAndExecute performs acquisition and exercise atomically, using the original buyer as actor and a separately specified execution budget. Purchase payment, refund liabilities and existing capital remain distinct. The account reserves incoming acquisition funds before external reads and allocates seller, fee and refund amounts as protected credits. The bound module cannot treat those liabilities as free execution capital.

Evidence: ActionAccount.sol lines 261 to 305, 422 to 512 and 514 to 528; Market.sol lines 187 to 195. Core.t.sol lines 65 to 150 asserts separate capital, original actor, execution value and atomic rollback.

### 3.4 Caller identity is explicit

| Interaction | Identity observed |
| --- | --- |
| Factory create or createOffer | Actual caller becomes issuer or maker |
| Account execute or fill | Actual calling contract or address becomes actor |
| Reserved target operation | The individual account is msg.sender |
| NFT activation or bid transfer | The selected module uses the issuer or actor's token approval |
| Native ownership acquisition | The buyer becomes owner without an intermediate recipient callback |
| Credit or capital payout | The stateless payout relay sends ETH |
| Completed receipt transfer | New receipt owner gains no earlier beneficiary claim |

This is suitable for autonomous contracts: the consuming application can become owner and execute within one transaction. It also means a general router does not automatically represent its end user. It must deliberately manage ownership, cancellation, proceeds and recovery. There is no tx.origin substitution.

The reserved switch consumer is a concrete example. It discovers an accepted target scope, authenticates the account and module, checks exact operation and price, buys and exercises, then verifies the target outcome. The consumer contract retains the receipt and separately records its external caller for residual capital recovery.

Evidence: examples/market/ReservedSwitchConsumer.sol lines 36 to 78; Integration.t.sol lines 77 to 153; OFFERS.md lines 27 to 33; PayoutRelay.sol; ActionBase.sol lines 70 to 118 and OfferBase.sol.

## 4. Alignment with the intended concept

| Intended property | Source result | Necessary qualification |
| --- | --- | --- |
| Every owned action has a fixed executor and NFT | Supported by ActionAccount and address based token identity | Ordinary funded offers intentionally are not owned actions |
| Contracts can inspect opportunities onchain | Complete configuration, accepted terms, provenance, asks and typed module views are readable | Consumers must know an accepted module or target schema |
| Acquire, hold, resell and exercise independently | Native buy and execute are separate, with ordinary transfers and asks | Availability follows committed deadline, backing and module policy |
| Acquire and exercise atomically | Native buyAndExecute retains actor and budgets | Caller must accept module behavior and can verify its own postconditions |
| New action types are permissionless | New modules can be supplied to creation without a global registration authority | Canonical origin does not certify the module or its dependencies |
| Immutable core, no hidden administrator | Fixed implementations, immutable dependency addresses, no privileged core role found | Application state and external targets can still change under their own rules |
| Useful permissions inside the protocol | Income and Rate use ordinary reusable rights | They govern accepted NFT modules, not every possible module on Market |
| Artwork or mint controls | Reserved target interface and switch example establish the integration pattern | Actual target authorization is indispensable; no specific mint module is supplied |
| Indefinite holding is possible | Deadline zero and reusable fee rights implement it | Every target need not guarantee perpetual external usability |

The posted concept does not require every right to expire, every exercise to consume the NFT, or every target operation to redirect a fee recipient. The current design correctly treats those as module or target decisions. The reusable fee permissions are particularly useful evidence that ERC721 ownership and single consumption have not been conflated.

## 5. Material architecture decisions and counterarguments

### A1. Separate right and offer accounts

Classification: recommended design choice. No defect severity assigned.

The strongest objection is added code: two factories, two account implementations, separate callback interfaces and two lifecycle paths increase the source surface. A single account with flags could share more implementation.

The counterargument is the distinct authority. A fixed maker's funded offer should not silently grant a seller control of the buyer's capital, nor require the seller to acquire a token before satisfying the bid. A transferable funded position is a legitimate additional product, with different acquisition destination and recovery authority. Explicit types make that difference readable and auditable.

The implementation shares structural metadata and internal NFT economics while keeping canonical authentication separate. This is a reasonable boundary. I recommend retaining it, including NFTBidOffer as the default and NFTBidAction as optional. A future refactor should require a concrete simplification benefit and preserve explicit authority types.

Evidence: Market.sol lines 92 to 115 and 164 to 178; OfferAccount.sol; IOfferModule.sol; offers/OfferBase.sol; actions/NFTBidAction.sol; offers/NFTBidOffer.sol; DECISIONS.md D627 to D630; OFFERS.md lines 7 to 23.

### A2. Fixed accounts with open modules

Classification: recommended design with integration assumptions. No defect severity assigned.

The core authenticates account origin and immutable binding. The module runtime hash prevents unnoticed replacement of that runtime, and module calls are ordinary calls rather than delegatecall into application code. Per account phases and callback context constrain privileged kernel operations.

The strongest objection is that a recognized Market account may still contain dishonest logic or depend on mutable external contracts. This is true. Runtime hashing cannot freeze a proxy's implementation, external storage, royalty policy or another contract's behavior. Even a fixed first party module can rely on a changing target.

A universal certification registry would add authority and governance that the user did not request. The better boundary is explicit consumer selection of module and target assumptions. The source and current documentation do that. I recommend retaining permissionless creation and avoiding language that equates canonical provenance with approved semantics or permanent economic backing.

Evidence: Market.sol lines 92 to 108 and 123 to 144; ActionAccount.sol lines 190 to 193 and 344 to 363; ActionBase.sol lines 70 to 118; ReservedAction.sol lines 14 to 17 and 110 to 171; OFFERS.md line 96; SPEC.md lines 737 to 798.

### A3. Discovery is useful and scoped

Classification: documented integration limit. No defect severity assigned.

Delivery uses current NFT custody to find its account. Reservations use an accepted target's scope pointer. Bid modules provide bounded candidate pages, separate token and collection scopes, and revision information. These are actionable onchain discovery mechanisms rather than reliance on an offchain order payload.

The strongest objection is that a generic contract cannot start with only Market and enumerate every possible action type, then find an optimal executable opportunity. That broader product is not supplied. Candidate pages also contain opportunities that may be future dated, underfunded or otherwise presently unfillable. A quote does not reserve ordering or guarantee seller ownership and approval.

A universal index would not solve semantic acceptance of arbitrary modules, and global optimal selection cannot be made free or bounded merely by adding a registry. For the present product, module specific discovery is the more coherent choice. Retain it and phrase the guarantee as discovery of supported opportunities. New modules should expose useful resource discovery when their product requires it.

Evidence: NFTDeliveryAction.sol lines 71 to 80; ReservedAction.sol lines 83 to 106; NFTBidAction.sol lines 233 to 263; NFTBidOffer.sol candidate page and prune functions; SPEC.md lines 652 to 702; DECISIONS.md D610; OWNER-REQUIREMENTS.md R27.

### A4. No supplied generic bid for native capability NFTs

Classification: deliberate product boundary and potential future module. No defect severity assigned.

Both first party bid modules reject the bound Market's entire ERC721 collection, including Income and Rate. Native asks remain available. The delivery module permits completed receipts but rejects live rights from the same core.

The strongest objection is that a general market should allow bidding as well as asking for its own permissions. That is a fair future requirement. A token ID or collection membership does not, however, describe remaining execution capacity, pending income, accepted fee terms, target backing or recovery restrictions. Treating all native capabilities as ordinary NFTs would imply value conditions that the bid does not encode.

The present choice is preferable to misleading generic capability bids. If bid support becomes a required launch product, design a typed module whose conditions express the desired remaining rights and validate them at fill. The open core leaves room for that work but does not prove it completed.

Evidence: NFTBidAction.sol lines 134 to 147; NFTBidOffer.sol lines 126 to 138; NFTDeliveryAction.sol lines 180 to 190; Offers.t.sol lines 431 to 450; DECISIONS.md D622; OFFERS.md line 74.

### A5. Durable target grants and actual business outcomes

Classification: recommended design with target integration limits. No defect severity assigned.

A reservation requires both executor consent and resource authorization. The target records the exact operation hash, deadline, value and executor. The grant survives later resource ownership or approval changes. Execution consumes the grant before the target hook, and a failed transaction rolls back that state.

The strongest objections are that a perpetual unused grant can occupy a scope indefinitely, and a generic adapter cannot independently prove an arbitrary target's intended business outcome. Both follow from the chosen semantics. A promised durable right would be weaker if a later owner could revoke it unilaterally. An honest module can check the target's recorded reservation without proving every consequence of a target's own logic.

Use finite deadlines when a target wants finite exclusivity. Targets that require revocable authority need a different explicitly disclosed product. Consumers needing a particular outcome should verify it in the same atomic transaction, as the switch example does. An adapter for an existing contract needs genuine target authority; the fixed executor address alone creates none.

Evidence: ReservedActionTarget.sol lines 39 to 115; ReservedAction.sol lines 127 to 189; ReservedSwitchboard.sol lines 69 to 82; Integration.t.sol lines 104 to 115, 261 to 364; DECISIONS.md D619 and D624.

### A6. Separate reusable Income and Rate rights

Classification: recommended explicit permission design. No defect severity assigned.

NFTFeeRights creates exactly two canonical rights for constructor fixed owners. Initialization is permissionless and one time, so calling it does not let the caller select new owners. Both rights are OwnerOnly, perpetual, noncancelable and reusable. The module authenticates the actual canonical role account, not merely a config claiming the role.

Rate changes only the future default within zero through 100 bps. NFT modules require exact creator consent to the current rate and save rate and fixed recipient in activation terms. Existing trades therefore retain their accepted economics through later policy changes, additional funding and partial fills.

Income can withdraw only credits already assigned to its own account from explicit canonical source accounts, at most 32 per execution. It then allocates available capital to a beneficiary subject to a minimum. The function does not confer arbitrary access to seller proceeds or offer capital. Pending assigned income follows the right; previously allocated beneficiary claims do not.

The strongest objection is economic: a separate Rate holder can select zero and reduce future Income value, while competing modules may use other economics. Combining the rights or guaranteeing a minimum rate would change the desired permission product. Current source and D636 explicitly choose separation and no guaranteed volume or revenue. I recommend retaining that choice and describing Income as authority over assigned income rather than a protocol wide entitlement.

Evidence: NFTFeeRights.sol lines 54 to 159 and 166 to 194; NFTTradeBase.sol; NFTTradeEconomics.sol; FEE_RIGHTS.md; DECISIONS.md D632 to D637; OWNER-REQUIREMENTS.md R37. FeeSnapshots.t.sol lines 90 to 287 and FeeRights.t.sol lines 85 to 442 assert the relevant boundaries.

### A7. ERC721 approvals, recipient capability and recovery

Classification: documented integration limits. No defect severity assigned.

Account execution, ask changes and cancellation use controller checks rather than ERC721 operator approval. This is a useful API distinction, but approval still conveys control indirectly: an approved operator can transfer the token to itself and then exercise the holder's authority. Applications must treat approval accordingly.

Core minting, native acquisition and the first party NFT transfers intentionally avoid receiver callbacks. This supports simple contract consumers and prevents a callback between ownership acquisition and combined execution. The recipient must nevertheless be capable of managing the asset or permission.

Both account kinds accept passive ETH, ERC721 and ERC1155 transfers in all phases. Receipt is not a universal wallet feature. A module may lack a path to recover unrelated assets, and a perpetual Rate account has no general donation rescue. Arbitrary custody cycles between accounts have no guaranteed escape.

The strongest objection is user protection: safe transfers and a general rescue mechanism could prevent some unusable custody. Adding either changes callback and authority semantics; a general rescue would undermine precisely scoped permissions. I recommend keeping the current minimal kernel and requiring capable recipients and product specific recovery. A separate delivery adapter may choose safe transfer semantics where useful.

Evidence: Market.sol lines 231 to 280; ActionAccount.sol lines 392 to 420; OfferAccount.sol lines 259 to 287; NFTDeliveryAction.sol lines 192 to 198; NFTFeeRights.sol lines 162 to 164; Core.t.sol lines 481 to 552 and 703 to 734; SPEC.md lines 270, 549 and 617. STANDARDS.md line 63 now makes the approval consequence explicit.

### A8. Receipts, sale policy and external venues

Classification: recommended lifecycle and trading boundary. No defect severity assigned.

A completed receipt preserves the historical address and artwork while leaving live authority and liabilities behind. That is coherent with the collectible receipt requirement, but external applications must not infer remaining permission from an ERC721 balance.

Native ownership sales apply mandatory module payout policy. Ordinary ERC721 transport remains possible, so an outside sale or gift does not necessarily pass through those native deductions. ERC2981 advertises a royalty; it does not turn every external transfer into enforceable settlement.

The strongest objection is that unified receipt and live right NFTs require more careful integrations, and direct transfers can bypass a module's native trading fee. Restricting all transport or separating receipts into another ledger would sacrifice interoperability and introduce additional rules. Those are substantial product changes rather than defect fixes. Retain the current boundary and precise metadata.

Evidence: Market.sol lines 199 to 280 and 284 to 309; ActionMetadata.sol; NFTDeliveryAction.sol lines 140 to 178; Offers.t.sol lines 111 to 201 and 470 to 520; SPEC.md lines 640 to 648.

## 6. EIP and ownership standard decisions

### 6.1 Where ERC721 and ERC1155 landed

ERC721 remains the ownership ledger for individualized positions and completed receipts. The present positions each have one account, one current owner, one configuration and one recovery policy. Repeated execution changes the permitted use of that position; it does not create interchangeable holders or units.

ERC1155 currently appears as receiver compatibility in both account kinds. The supplied protocol does not issue ERC1155 permission balances. This is an intentional distinction between assets that an account can receive and the standard used to represent ownership of the account's right.

ERC1155 could represent a supply of one, fungible permission quantities, consumable uses, or reusable access licenses. None of those possibilities is rejected on principle. The present question is whether multiple holders own equivalent units. For Income, Rate and the optional bid position, one exclusive authority bundle is the supplied product, so ERC721 fits without introducing quantity semantics.

A quantity extension must define unit equivalence, issuance, backing, simultaneous authority, expiration, cancellation, partial use, refunds and receipts where applicable. Use need not consume units. An external token layer and new modules may be possible, but passive receiving and conceptual compatibility do not establish a correct extension. Changing the existing ownership ledger itself would require a new immutable core and collection.

Evidence: Market.sol inheritance and supportsInterface; ActionAccount.sol lines 396 to 420; OfferAccount.sol lines 263 to 287; NFTFeeRights.sol lines 133 to 159; DECISIONS.md D631; OFFERS.md lines 98 to 106. Root's official specification synthesis is STANDARDS.md lines 23 to 49.

### 6.2 ERC7513 is an integration decision

The implementation does not claim ERC7513 compliance. Its protocol specific account, provenance, execution and native sale interfaces must be assessed on their actual behavior.

Root's official specification review, summarized in STANDARDS.md lines 51 to 59, identifies Smart NFT, Smart Manager and Intent Proxy interfaces, ownership plus verification semantics, a trusted verifier role, and a recommended ERC1155 manager for reusable access. Draft status has no decision weight. A superficially similar execute method or an ERC1155 ledger would not establish compliance.

I recommend keeping D631. Adoption should answer a concrete interoperability need and explicitly map verification, ownership, actors, quantities and execution outcomes. No global verification authority should be added to this permissionless core merely to obtain a label. An optional profile is a separate design question.

### 6.3 Other standards and runtime assumptions

| Surface | Source decision | Practical consequence |
| --- | --- | --- |
| ERC721 metadata and ERC165 | Standard ledger plus declared protocol interfaces | Interface support identifies a surface, not trusted semantics |
| ERC2981 | Separate royalty adapter and strict underlying collection queries | Native settlement includes additional payout rules; outside enforcement is not promised |
| ERC4906 | Interface advertised, transition updates and permissionless batch refresh | Refresh changes no authority; time expiry cannot emit a transaction by itself |
| Passive ERC1155 receiving | Both single and batch hooks accepted | No quantity ledger or arbitrary asset rescue implied |
| Fixed clones | OpenZeppelin immutable argument clones, immutable implementation addresses | Clone delegation does not create an upgrade mechanism |
| Transient phase state | Account and first party module context uses transient storage | Runtime compatibility depends on the configured EVM capabilities |
| EIP 7702 delegation modules | Creation rejects the delegation designator shape | An externally delegated account is not accepted as a stable module commitment |

Evidence: Market.sol lines 63 to 70, 92 to 108, 284 to 335; ActionAccount.sol lines 48 to 58; OfferAccount.sol lines 30 to 35; ActionBase.sol lines 30 to 39; foundry.toml uses Solidity 0.8.30 and Prague; the reviewed OpenZeppelin Clones.sol excerpts describe immutable arguments and their code bound. This is a source comparison, not exhaustive standards conformance testing.

## 7. Minimalism and deployment semantics

The minimality claim is strongest when applied to the economic kernel rather than the entire repository. The core has one native fixed ETH ask mechanism, isolated account liabilities, narrow authenticated module calls and no generalized owner wallet execution. Specialized NFT economics and target reservations live in modules. Artwork remains outside economic authority.

There is still meaningful complexity: seven account phases, two account kinds, immutable argument encodings, payout admission, royalties, fee permissions and candidate indexes. Each corresponds to a distinct obligation. The phases distinguish setup, acquisition, operation, cleanup, withdrawal and finalization. Removing them without an alternative state model would obscure which callbacks are legal. Merging account kinds would entangle fixed maker and owner authority. A generic custody rescue or global index would expand scope substantially.

RepriseRenderer is large, but it is a pure address derived renderer with bounded construction, outside the kernel's required economic calls. Market bounds rendering and has a structural fallback. I reviewed the complete renderer source for this boundary and its bounded construction; I did not reprove image parity or measure execution gas.

The deployment script explicitly instantiates the dependency graph, initializes fee rights before constructing trading modules and reads back bindings. Public code contract addresses use CREATE2 prediction. Fee permission account addresses arise from Market's CREATE nonce at actual initialization. Earlier unrelated account creation can change those account addresses without changing the fixed intended owners. Modules pin the resulting actual income account. The evidence script distinguishes derivable fresh addresses from reused state.

This was a read only assessment of deployment semantics. No runner, manifest, address plan or operational rollout was prepared. No deployment script was executed.

Evidence: BoundedCall.sol; Market.sol lines 315 to 386; metadata/ActionsRenderer.sol; periphery/RepriseRenderer.sol; script/market/Deploy.s.sol lines 67 to 217 and 219 to 361; script/market/release_evidence.py.

## 8. Requirement and assertion reconciliation

| Requirement or decision | Assessment | Evidence |
| --- | --- | --- |
| R27 onchain discovery and composition | Satisfied for supported schemas, without universal enumeration | Delivery custody lookup, reservation scope lookup, candidate pages, Integration.t.sol |
| R28 immutable asset agnostic fee free core | Supported by source; module fee state is outside core | Market constructor and public API, NFTFeeRights, D632 to D636 |
| R29 actor and budget separation | Explicit in acquisition and execution paths | ActionAccount.sol lines 485 to 528; Core.t.sol lines 65 to 150 |
| R30 committed access, cancellation and recovery | Explicit creation fields and frozen terminal authority | MarketTypes.sol; Core.t.sol lines 252 to 432 |
| R31 receipts preserve earlier liabilities | Implemented for rights and ordinary offers | Market finalization; Offers.t.sol lines 111 to 201 |
| R32 versus new native fee permissions | Historical constructor rate requirement explicitly superseded for future activation by R37 | OWNER-REQUIREMENTS.md lines 109 and 139; D632 to D637 |
| R33 new modules and core generations require opt in | Fixed commitments and example consumer acceptance agree | Integration.t.sol lines 155 to 229; SPEC.md lines 755 to 798 |
| R34 artwork and economic isolation | Architecture preserves immutable renderer binding and fallback | Market tokenURI; ActionsRenderer; RepriseRenderer |
| R35 canonical naming | Current contracts, scripts, interfaces and domains use canonical Market names | Canonical source tree and D623 |
| R38 renewed review before preparation | This workstream performs source design review without operational preparation | Scope and inventory in this report |

Selected assertions reinforce the intended semantics. Core tests explicitly distinguish original actor, account target caller, protected credit liabilities and purchase budget. Ledger tests assert callback free issuance, canonical recovery encoding, provenance after burn and zero royalty for completed receipts. Integration tests assert durable grants across resource transfers, consumer postconditions and explicit new generation acceptance. Offer tests assert no live NFT, fixed maker recovery and transferable receipts. Fee tests assert reusable canonical roles, exact rate consent and unchanged accepted terms after a later default change.

Those assertions are valuable specification evidence. They do not independently establish that every implementation path is correct, that an existing reported test run applies to modified bytes, or that every adversarial composition has been considered. The exact selected ranges and unreviewed test bodies are disclosed in inventory.json.

## 9. Final design judgment and limits

The source establishes a coherent ownership and execution model. Its strongest property is the separation of a stable executor from changing ownership, coupled with committed lifecycle and recovery rules. Its strongest composability property is a common native acquisition interface that preserves actor and budget semantics while leaving target behavior in explicitly chosen modules.

The architecture does not need an ERC1155 rewrite, a mandatory ERC7513 manager, a universal verifier, or a generic account wallet to satisfy the stated current concept. Those additions would require new product semantics and authority decisions. The appropriate next design confirmation is whether the owner accepts the specific product boundaries identified above, with the recommended answers already stated in section 1.

No production edit is proposed from this architecture workstream. The earlier ambiguity between immutable constructor fees and native Rate permissions was a requirement traceability issue, and the parent added R37 while this review was in progress. I reread that addition and consider the documentary conflict resolved. The new standards document also states the ERC721 approval consequence clearly.

The conclusion remains limited to source level architecture and the inventoried materials. This workstream did not execute tests, verify compiler outputs or deployed bytecode, perform formal verification, independently audit all dependency code, quantify gas, prove renderer parity, verify future external target behavior, or certify every token standard interaction. No production defect severity is assigned because no independently substantiated architectural defect was established. The root's correctness and economics findings must be adjudicated alongside this report before treating the complete internal review as finished.

