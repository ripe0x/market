# Market internal design review

December 9, 2026. The source review of the ERC721 candidate is complete. Architecture confirmation remains open, including the subsequent quantity and ERC7513 reassessment.

## Subsequent standards reassessment

The owner challenged excluding independently tradable quantities from the core product. The updated [standards analysis](STANDARDS.md) recommends one ERC1155 ownership system with immutable unique position and quantity series modes. It also corrects the earlier ERC7513 rationale: full adoption is technically possible; missing market functions, centralized verification and delegatecall are not mandatory incompatibilities. The proposed native profile omits ERC7513 conformance for the specific authority, verification and interoperability reasons recorded there.

This proposal supersedes this review's recommendation to retain the entire ownership architecture. It is not implemented or owner approved. All source findings and execution evidence below remain attached to the inspected ERC721 implementation. They do not validate an ERC1155 redesign.

## Conclusion for the inspected ERC721 candidate

Retain the current architecture for the defined first release. The three separate internal source reviews found no confirmed implementation defect in their inspected architecture, correctness, economics or composition scope. Root checked their findings against the implementation, current requirements, standards, supporting execution evidence and the posted tweet. No production correction is justified by this review.

The design supports owned executable permissions with their own account addresses, readable onchain commitments and native asks. Acquisition and execution can be separate or atomic. Ordinary funded offers use a distinct authority model. The canonical core stays immutable and permissionless, and its two supplied fee permissions use the same ordinary rights as other actions.

The consequential choices are explicit. ERC721 represents singular positions, repeated exercise is a module policy, Income and Rate can have different owners, and an account keeps the fee it accepted for its lifetime. The last choice means a temporary low fee can remain available through old commitments. These are recommended design decisions for owner confirmation, rather than newly recorded owner approval.

This is an internal AI source review with defined coverage. It is not an external audit, formal proof, certification of arbitrary modules or deployment approval. [The complete reports and inventories](reviews/2026-12-09-full/README.md) preserve the scope and reasoning behind each conclusion.

## Source and review basis

| Item | Identity or result |
| --- | --- |
| Published implementation | `cd285bd99e5b248246a61783df9bbe0ff0d9ec08` |
| Implementation tree | `623e181af53a5ffca1a2c8098612205a683bcc34` |
| Original local implementation | `1ea401ff58dfb1fa558adeac7a24e1bf470f9fab` |
| Publication equivalence | Exact complete Git tree equality; original commits preserved |
| Architecture pass | All 32 canonical contracts, renderer, two examples and four scripts; 69 inventoried inputs with coverage classifications |
| Correctness pass | All 32 canonical contracts, both examples, full Reprise renderer and relevant dependency behavior; 57 source inventory entries |
| Economics pass | Full economic and composition model; 60 inventoried source and configuration entries |
| Independent source modeling | Each pass formed its model before consulting prior review conclusions |
| Root reconciliation | Standards, requirements, key implementation paths, complete reviewer reports, posted tweet and validation attribution |
| Production source changes in this review | None |
| New executable tests in this static review | None; existing execution evidence remains separately attributed |

All three inventories include the same 32 canonical contracts and match their frozen bytes. Supporting documentation changed only to record publication, review priority and explanatory refinements. [source-verification.json](reviews/2026-12-09-full/source-verification.json) checks source equality and preserves the snapshot of documentation reviewed before those refinements. [PUBLICATION.md](verification/native-fee-rights/PUBLICATION.md) maps the original and published commits.

## Design assessed in this source review

| Decision | Current implementation | Recommendation and reason |
| --- | --- | --- |
| Owned rights | One ActionAccount and one ERC721 ownership token per right | Keep. The executor and its commitment stay identifiable while ownership changes. |
| Repeatable operations | A module can return incomplete execution and leave a right active | Keep. One continuing permission can authorize many operations without becoming a quantity product. |
| Ordinary bids | OfferAccount has fixed maker and recipient, no live NFT, and completion only receipt issuance | Keep. Fulfilling a bid does not require buying control of its capital. |
| Tradable bid positions | NFTBidAction remains an optional module | Keep optional. Owning future acquisitions and terminal capital is a separate useful product. |
| Core evolution | Fixed implementations and commitments; new modules deploy independently, new core rules require voluntary adoption of another deployment | Keep. Existing rights retain the rules their holders accepted. |
| Protocol fee permissions | Separate, reusable Income and Rate rights | Keep. Each represents a narrow operation that can itself be acquired and exercised through Market. |
| Existing fees | Each NFT account saves its accepted rate and recipient | Keep. Later Rate ownership must not grant authority to reprice someone else's existing commitment. |
| Receipts | Completed rights retain their original NFTs; completed offers mint a receipt to the maker | Keep. Historical collectibility stays separate from old claims and execution authority. |
| Discovery | Supported modules and targets expose appropriate lookups and candidate pages | Keep. A universal index would not establish the meaning or quality of arbitrary actions. |
| Bids on native capabilities | No supplied generic bid module for the bound Market collection | Keep as a visible scope boundary. A future bid needs conditions describing the remaining capability and backing it accepts. |

The implementation basis is [Market](../../contracts/Market.sol), [ActionAccount](../../contracts/ActionAccount.sol), [OfferAccount](../../contracts/OfferAccount.sol), [NFTFeeRights](../../contracts/actions/NFTFeeRights.sol), and the distinct [right](../../contracts/IActionModule.sol) and [offer](../../contracts/IOfferModule.sol) interfaces. Decisions D627 through D637 in [DECISIONS.md](../DECISIONS.md) record the last architectural and permission changes.

## Standards conclusion at the time of source review

The following records the earlier conclusion. The subsequent proposal and complete comparison in [STANDARDS.md](STANDARDS.md) take precedence for current design discussion.

The recorded and implemented choice is ERC721 for individualized rights and receipts. The previous idea of making every action a consumable ERC1155 unit was superseded. The choice is based on the ownership model, not on whether a permission can be used more than once.

The Rate NFT illustrates this directly. One holder controls one permission to select future fee defaults. Repeated changes do not create multiple equivalent holders or independently tradable uses. The Income NFT likewise represents one continuing collection authority. A position with ten permitted operations can remain one ERC721 whose remaining capacity declines with each operation; its holder transfers the remaining position as a whole.

A quantity product would answer a different ownership question. It might let several holders own equivalent units or reusable access licenses under one set of terms. That requires its own issuance, backing, authority, consumption, cancellation and refund rules. ERC1155 may be appropriate for that product, but those semantics have not been supplied by the current ownership ledger.

Both account kinds can receive ERC1155 assets. This does not make the Market collection ERC1155 or provide a default ERC1155 trading module. A future separate token layer and module must establish its own correct integration. The existing core's ownership collection will remain ERC721.

ERC7513 has not been adopted, and the project makes no compliance claim. Its permission and verification model requires an explicit mapping to Market and a useful interoperability path. Draft status is not the deciding factor. The recommendation is to preserve the current permissionless model and evaluate any profile against a concrete consumer need. [STANDARDS.md](STANDARDS.md) contains the official specification comparison, supported interfaces and important approval distinctions.

## What the latest implementation includes

The last previous thread decisions are present in source:

1. Ordinary funded offers have their own accounts, fixed maker and recipient, protected credits and no live ownership NFT. The default NFT bid path is NFTBidOffer. NFTBidAction remains optional.
2. Two native fee permissions are implemented by NFTFeeRights. The deployment script initializes both once before constructing the NFT trading modules, minting them directly to constructor fixed owners. They begin unlisted. Calling initialization does not let another caller select owners or create extra permissions.
3. Income controls pending and future credits assigned to the fixed Income account and available capital already there. Allocated beneficiary credits, sale proceeds and purchase refunds remain independent claims.
4. Rate controls the default for future NFT account activations, from zero through 100 bps. Exact expected fee consent is required. Existing accounts preserve their accepted fees through remaining fills, funding and ownership changes.
5. Both fee rights are reusable, have no expiry or cancellation, and carry no additional deployer authority. Selling either transfers that permission. Selling both leaves the deployer no separate administration over these contracts.
6. The renderer and artwork bindings are fixed. Historical metadata administrators and FeeConfig contracts remain outside the canonical deployment graph.

No new Solidity change was made in this review. Documentation now records the fee requirement supersession, the review before deployment priority, source publication equivalence, the standards rationale and the economic consequences below. The repository has public Solidity interfaces and examples, but no packaged frontend or SDK whose migration can be certified here.

## Alignment with the posted tweet

The tweet remains an accurate description of the implemented owned action idea. It does not need a corrective post on the basis of this review. Precise technical explanations should retain the following scope.

| Posted idea | Implementation evidence | Qualification |
| --- | --- | --- |
| Contracts can read a market and interact directly with it | Native quotes and asks, module discovery, reservation scope lookup and the independent consumer example | Discovery follows a supported module or target schema; there is no universal best opportunity search. |
| An execution right can be bought separately from execution | Distinct buy and execute methods, plus buyAndExecute | A particular target must actually authorize the account to perform the operation. |
| Hold, resell or execute later | ERC721 transfer and native asks, with committed lifecycle policy | A zero deadline permits indefinite holding. Some rights have deadlines or external conditions. |
| Each action has its own address and ownership NFT | Each owned right has one ActionAccount and address derived token ID | Ordinary funded offers are separate objects and have no live NFT. |
| Terms, asking price and state are accessible onchain | Full config, activation terms, commitment, lifecycle, owner, native ask and module views | Interface support or canonical origin alone does not certify arbitrary module behavior. |
| Permissions can change protocol settings, artwork or minting | Native fee rights and the generic reserved operation pattern | The supplied example changes a boolean resource. A particular artwork or mint system still needs its own authorized target integration. |
| The core is immutable and new action types can be developed independently | Fixed core and account implementations, permissionless module creation | Fixed code identity does not freeze external target storage, proxies or royalty policies. |
| Other contracts can build around acquiring and executing actions | ReservedSwitchConsumer discovers, authenticates, prices, acquires and performs an operation, then checks the result | The consumer deliberately manages its own ownership and its user's residual capital entitlement. |

The fee recipient example in the tweet is a valid possible action when the target permits that change. Market's own implementation uses a permanently fixed Income account and trades who controls collection from it. It does not expose a mutable recipient address setter. That is a specific implementation of tradable economic authority, not a contradiction of the broader example.

The strongest concrete evidence for the CryptoPunks inspired experience is [ReservedSwitchConsumer](../../examples/market/ReservedSwitchConsumer.sol) and its [integration tests](../../test/market/Integration.t.sol). The earlier Permanent Collection and CryptoPunks factual story was provided by the owner; this review verifies Market's side of the comparison rather than independently auditing that separate project.

## Material tradeoffs and root adjudication

### Accepted fees can remain low for a long time

A new default does not reprice existing accounts. This remains true when an old bid receives more ETH, has substantial remaining capacity, or has no deadline. A schedule's end time stops interpolation but does not close the account. Delivery rights retain their fee through native resales until closure.

Thus a temporary zero fee period can create commitments that keep zero after the default returns to 1%. Their original collection, criteria, schedule, fixed recipient where applicable and remaining capacity still constrain them. They are not unrestricted trading accounts.

Retain this rule. It is the direct consequence of fixed accepted terms. Rate should be described as controlling newly accepted commitments, not all future volume. A promotion that expires for an existing account would be a different committed fee product. [FEE_RIGHTS.md](FEE_RIGHTS.md) now states this consequence directly.

### Income and Rate can have conflicting incentives

Income ownership gives no veto over Rate. A separate Rate holder can choose zero for new accounts. Other modules can offer other economics, and ordinary ERC721 transfers do not invoke native settlement fees. The Income right therefore provides control over actual assigned income without a guaranteed floor or exclusive claim on all Market activity.

Retain the separate rights. They are distinct operations, and initial ownership can be held together if desired. Combining them permanently would change the permission product. A future buyer must be able to understand the precise right being sold. The code and fee documentation make these boundaries inspectable.

### Ordinary offers are funded conditions

Top ups create no ownership share or separate refund claim. Unused terminal capital belongs to the immutable maker. A receipt transfer changes neither the maker nor the recipient. Fill counts describe successful purchases, not guaranteed distinct NFT identifiers or retained inventory.

Retain these semantics and describe them directly. A shared funding pool or distinct inventory strategy needs an explicit product. [OFFERS.md](OFFERS.md) and [MODULES.md](MODULES.md) now clarify the fill count distinction.

### Composition has explicit trust boundaries

The core permits new modules without globally approving their behavior. Consumers must select the module and external systems they accept. Reserved actions require actual target authority, and durable grants can survive resource ownership changes. Native asks trade live rights, while the supplied generic NFT bid modules exclude the bound Market collection.

These boundaries are appropriate for this candidate. A future typed capability bid or quantity permission is an additional module design, not functionality already supplied. The existing non NFT consumer demonstrates the intended pattern without promising universal compatibility.

### Ownership and recovery need precise integrations

ERC721 approval authorizes transfer and can therefore give an operator eventual holder authority. It does not directly authorize the account's exercise method. Completed receipts convey no prior claims. Passive receivers can accept assets the selected module cannot manage, and there is no universal administrator rescue.

Keep the narrow authority model. Recipient capability, approved operator exposure and product specific recovery are integration requirements. These limits are documented in [SECURITY.md](SECURITY.md), the standards reference and the complete review reports.

## Validation and remaining uncertainty

The supporting execution record already contains 643 passing nonfork tests across 75 suites, including 182 canonical tests and 24 focused fee rights and snapshot tests. Both canonical accounting invariants completed 128 runs and 8,192 calls with zero handler reverts. Local lifecycle and deployment simulations and exact invocation evidence verification also passed. These counts belong to the recorded runs; the renewed static review did not repeat them or relabel them as another execution campaign.

The original and published implementation trees match exactly. The latest evidence verification identifies 13 artifacts, 12 addresses and 12 bound runtimes. Tests and scripts remain unchanged. The complete build was recovered and its compiler input checked; a separate native standard JSON replay was not repeated for this candidate. [STATUS.md](STATUS.md) and [validation.json](verification/native-fee-rights/validation.json) state the attribution and limits.

No new blocking test gate was identified. Concrete optional confidence improvements are ranked as follows:

1. A small fee policy response admission test for strict return shape validation. The canonical typed policy makes the practical residual risk low.
2. A normal maximum batch with 32 distinct populated Income sources, preserving each unrelated beneficiary claim. Existing maximum count coverage repeats one source.
3. If the accepted fee consequence is confirmed, a single scenario combining zero fee creation, a later default increase, subsequent funding and maker recovery would preserve that product decision in future revisions.
4. A dedicated fee rights stateful model could add sequence confidence. Existing deterministic cases already cover key transfers, atomic acquisition, fee snapshots and protected claims, so it is lower priority.

None of those gaps establishes a failure, and no exploit or vulnerability reproduction was constructed. The review does not certify arbitrary external tokens, targets, proxies, modules or holder contracts. It does not reprove visual parity, predict adoption or income, or establish public chain behavior.

## Next internal decision

The recommended design is the table above. The two economic consequences that most warrant explicit owner confirmation are lifetime accepted fees and independently owned Income and Rate permissions. ERC721 remains the recommended ownership standard, ordinary offers remain separate, and ERC7513 stays outside the first release unless a concrete interoperability requirement changes the design goal.

Discuss and settle any objection to those choices, record the final owner decisions, and make a targeted implementation and review pass only where a decision changes behavior. The current internal review is complete for this frozen source. Deployment preparation remains a later task under the owner's stated priority.
