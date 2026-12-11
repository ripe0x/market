# Owner requirements

The owner's own words, numbered and dated, each pointing at the outcome that measures it. Later decisions are appended, never rewritten. Build and audit requests point here.

## Requirements

From the owner's brief, 2026-11-10.

| # | Owner's words | Measured by |
| --- | --- | --- |
| R1 | "Finish preparing Market as a small, permissionless Ethereum protocol for trading authorized onchain executions." | O4, O10 |
| R2 | "Do not introduce a global execution lock, intent solver network, privileged registry, protocol fees, token, upgradeability, or shared custody." | O4 |
| R3 | "Do not combine NFTSale and NFTBid merely to reduce the number of contracts." | D304 |
| R4 | "Do not remove ERC2981 royalty support or the buyer and seller protections already implemented." | O1, O2, O3, O5 |
| R5 | "ERC2981 royalties, paid atomically and never silently skipped." | O2, O5 |
| R6 | "Explicit buyer expenditure and seller proceeds limits." | O1, O3 |
| R7 | "Safe cancellation and asset recovery." | O6 |
| R8 | "The shared approval authority must be described accurately." | O8 |
| R9 | "Do not treat emitted events or successful external calls as proof of an economic outcome without considering their authenticity." | O8, D302 |
| R10 | "Do not deploy to mainnet without my explicit authorization." | DEPLOYMENT.md checklist |

Deployment rules, 2026-11-10: deploy only from `main`, sign with `--account ripe0x`, use Tenderly's public gateways on every chain, never a Ledger.

## Approved outcomes

Approved by the owner on 2026-11-16 ("go with your recs"). P is the schedule price at the fill, R the ERC2981 royalty capped at P − F, F the fee: the rate locked to the order when `Market` created it, at most 1% of P, rounded down (D306, D307). Changing any line voids its approval: O2, O3, O4 and O9 were revised for the earlier fixed 0.5% fee (D305), and O2, O3, O4, O5 and O9 were revised again on 2026-11-16 for the settable fee and the royalty cap (D306 to D308); the owner approved the revised O2, O3, O4, O5 and O9 on 2026-11-16 ("approved").

| # | Outcome | Number |
| --- | --- | --- |
| O1 | The sale buyer pays exactly the current price, never more; any overpayment is refunded in the same transaction, and the buyer can set a maximum price. | Buyer's net spend = P. Refund = amount sent − P. |
| O2 | Sale money goes only to the seller, the royalty receiver and the fee recipient. The royalty is the collection's ERC2981 amount, capped at P − F and never above the seller's royalty cap. The order ends empty. | Seller P − F − R, receiver R, fee recipient F, order 0 ETH and 0 tokens. Example at P = 1 ETH, 5% royalty, 1% fee: seller 0.94, receiver 0.05, fee recipient 0.01. |
| O3 | A bid never spends more than it holds. Each fill pays the current price; the seller gets at least their minimum, net of royalty and fee. The bid closes after its last allowed fill. | Total spent ≤ deposited. Seller P − F − R ≥ their minimum. |
| O4 | `Market` takes nothing and has no owner or admin; it only records each order's creation time (D306). The fee terms for `NFTSale` and `NFTBid` live in a shared `FeeConfig` with a separate admin and recipient (D309): the rate starts at 1%, the admin alone can change the rate up to a 1% cap and change the recipient, and each order keeps the rate in force when it was created. The admin need not be the recipient, and both are changeable by the admin. | `Market` 0%, holds 0 ETH. NFT handlers F = the order's locked rate × P, at most 1% of P. |
| O5 | The royalty is paid up to what the fee leaves (P − F) and is never silently dropped: a collection asking more is paid that capped amount, not zero, and the fill settles. The fill still fails, and the owner can close and recover, if the lookup reverts, the receiver refuses ETH, or a nonzero royalty names no receiver. A royalty above the sale seller's cap (checked against the capped amount) also fails. | 0 fills settle with the royalty dropped to zero. A royalty above P − F is paid as P − F. |
| O6 | The owner can always recover everything, and nobody else can. Nothing is returned automatically. | 100% recoverable. Close 47,129 gas, NFT withdrawal 64,080 gas. |
| O7 | Accepted gaming: a bid open to any token pays its full price for the cheapest token; a matcher between a falling sale and a rising bid keeps the gap. | Sepolia arena: matcher kept 0.0047 of a 0.006 bid. |
| O8 | `NFTBid` moves a token only when its holder is filling. Holders choose per-token approval or approval for all (decision 7). | 0 tokens moved without the holder filling. |
| O9 | Users pay gas, and sellers the fee (at most 1%) out of the price. | Create about 117,000 gas (NFTSale 117,318, NFTBid funded 117,709; about 22,000 more than before D306 for the creation-time record). Sale fill 143,176 (fixed, no royalty) to 195,129 (falling, royalty, refund). Bid fill 146,770 (last fill, closes) to 186,861 (rising, royalty). Reading the shared `FeeConfig` adds about 5,100 per fill over the previous revision (D309). After one rate change a fill costs about 7,800 more (150,995 for the fixed sale), growing only with the logarithm of the number of changes. Mainnet cost measured at the canary. |
| O10 | Nothing restarts on its own; there is no keeper. A stuck order stays until its owner closes it. | 0 automatic actions. |

## Decisions

- 2026-11-16: owner review items 1, 3, 4, 7 and 8 resolved as recorded in [docs/DECISIONS.md](docs/DECISIONS.md#owner-review).
- 2026-11-16: the owner chose a fixed fee in `NFTSale` and `NFTBid` ("why not have the fee in the nft contracts? ... not a market protocol fee, but there is one on those things that run on it") at 0.5% (D305). R2's "protocol fees" is read as applying to the `Market` core.
- 2026-11-16: the owner raised the fee to 1% and made it updateable, capped at 1% ("set fees to 1%"; "the fee should be updateable post-deploy, but capped at 1%"), to live on the shared handler rather than each order ("the updateable fee should only be on the factory, not on the deployed contracts"), with the recipient unchanged ("keep the fee recipient as is"). The owner chose option "B": each order pays the rate in force when it was created, and `Market` records each order's creation time (D306, D307). Recording the time in `Market` is a core change under CLAUDE.md rule 2; it moves `Market`'s address, so the Sepolia `Market` must be redeployed. R2's "protocol fees" still reads as applying only to the `Market` core, which takes nothing.
- 2026-11-16: the owner capped royalties instead of letting a high one revert the fill ("having a high royalty brick it is not acceptable"; "we should just cap royalties at 99% then or 100% - our fee"). A royalty above `price − fee` is now paid as `price − fee` and the fill settles (D308). This narrows R5 and O5: "never skipped" now means the royalty is paid up to what the fee leaves, not in full when the collection asks more.
- 2026-11-16: the owner approved the revised outcomes O2, O3, O4, O5 and O9 ("approved").
- 2026-11-16: the owner made the fee recipient editable post-deploy and separate from the admin, moving the fee terms into a shared `FeeConfig` ("the fee recipient shouldn't be required to be the same as the admin."; "can the order contracts call the factory or something to get the fee recipient? so it can remain editable post-deploy?"), with fee recipient `0xD4ba7cA95f3983514DDa317C4428CDb8F59c7e72` and admin/deployer `0xCB43078C32423F5348Cab5885911C3B5faE217F9` (D309). This reverses the earlier "keep the fee recipient as is" (D307). `Market` stays ownerless and fee-free, so the terms live in `FeeConfig`, not `Market` (R2, rule 2). O4 and O9 are revised again by this change and await the owner's confirmation.
- 2026-11-16: the owner approved the revised O4 and O9 for the shared `FeeConfig` (D309) ("Confirm both").
- 2026-11-16: the owner will not use a Safe ("i'm not using safe"). The `FeeConfig` admin stays the keystore key `0xCB43078C32423F5348Cab5885911C3B5faE217F9`; its powers and the mitigation are in SECURITY.md, residual risk 23.

## Transferable rights direction, 2026-11-17

The owner explicitly approved a new product direction and core architecture in the 2026-11-17 brief. These requirements supersede earlier order-only design decisions where they conflict. The historical order outcomes O1–O10 above remain the approved outcomes for **ordinary orders and their NFT trading handlers**. In particular, O6's owner recovery applies to a cancelable order, not to an active right; O4's statement that Market only records order creation time is historically true of that release, not the redesigned core. The right economics below are **prospective acceptance outcomes from the new brief**, not a newly signed numeric release scorecard.

| # | Owner's words | Acceptance outcome |
| --- | --- | --- |
| R11 | "Someone should be able to acquire the right to perform an onchain action, hold that right, sell it to somebody else, or eventually exercise it." | O11, O12 |
| R12 | "Acquiring or transferring the right must not execute the underlying action." | O11 |
| R13 | "While a right remains live, its original issuer cannot withdraw the backing or change the committed terms through Market. The holder can transfer the entitlement, but cannot bypass its exercise conditions to take the backing." | O12, O13 |
| R14 | "An order is a cancelable offer to exchange something or perform an immediate transaction. A right is a transferable entitlement to execute a committed operation later." | O11, O14 |
| R15 | "Token ownership must be the authoritative source of who currently holds the right." | O12 |
| R16 | "For the first version, implement one successful exercise per right." | O12 |
| R17 | "A right with a deadline must become unexercisable at that deadline even if nobody submits a finalization transaction." | O13 |
| R18 | "A beneficiary refusing eth must not veto an otherwise valid supported exercise." | O15 |
| R19 | "Do not automatically apply the underlying nft's royalty policy to every resale of a right token." | O16 |
| R20 | "Do not deploy contracts, broadcast transactions, use real assets, merge into main, or push changes without explicit authorization." | Local-only delivery |
| R21 | "Require residualBeneficiary == issuer when activating a covered nft right, using the account’s authenticated, immutable issuer"; "Keep the core’s configurable residual beneficiary." | O18, D410 |
| R22 | "Support two distinct withdrawal paths"; "add a permissionless releaseCredit(beneficiary) while retaining the existing beneficiary-controlled withdrawCredit(recipient)". | O19, D411 |

| # | Prospective outcome | Number and asset destination |
| --- | --- | --- |
| O11 | Issue, sell, resell and exercise or expire a backed right without moving its backing during transfers. | 1 backing account per token; 0 underlying actions on acquisition or transfer. |
| O12 | Holder authority comes from the canonical token; issuer has no privileged active recovery; successful exercise consumes it. | 1 active token per right; at most 1 successful exercise; 0 live issuer withdrawals or holder bypasses. |
| O13 | Time and terminal rules apply without a keeper. | At `timestamp >= deadline`, 0 exercises and 0 live transfers; anyone may finalize. `deadline = 0` is perpetual. |
| O14 | Canceling a sale listing leaves the underlying right intact. | 1 token returned to listing owner; 0 changes to right config, activation terms or deadline. |
| O15 | Covered NFT exercise credits payment beneficiaries without requiring callbacks and reserves the liability. | If exercise price is P and committed royalty R, credit R to royalty recipient and P − R to proceeds beneficiary; terminal recovery may take only `balance − totalCredits`. Exact payment P. |
| O16 | Premium and exercise economics are separate. | Primary or resale premium L pays the ordinary trading fee F and no underlying NFT royalty; listing seller receives L − F. One exercise payment P carries one committed royalty R and no trading fee. Ordinary direct NFT sales retain historical O1–O5. |
| O17 | Reserved artwork action is target enforced, including through artwork transfer. | 1 allowed modification, 0 artwork ownership transfer, 0 owner revocations or replacements of a live reservation. No permanent color guarantee. |
| O18 | Covered NFT activation requires the immutable issuer as residual beneficiary. Buyer surrender or expiry of an activated right releases collateral to that issuer; issuer surrender while holding or after buyback remains allowed. | 0 activations with non-issuer residual; an activated right's buyer receives 0 NFT and pays 0 exercise ETH after surrender or expiry; issuer recovers 1 NFT. A successful 1 ETH exercise at 5% committed royalty credits 0.05 ETH royalty and 0.95 ETH proceeds. Surrender and expiry create 0 exercise royalty. |
| O19 | A third party can pay an accepting recorded beneficiary; only the beneficiary can redirect. Failed payout preserves completed exercise and all remaining liability. | For a 0.05 ETH royalty credit, third-party release sends exactly 0.05 ETH to that receiver and 0 ETH to caller. A refusing receiver keeps its 0.05 ETH credit; the 0.95 ETH proceeds credit remains independently withdrawable. |

No exact gas, premium, exercise price, royalty rate, deadline length or release cap is approved here; those depend on a particular right and the release candidate. The economic scorecard must supply concrete launch-scale examples and measured gas before a real deployment decision.

O18 applies after activation. A rejected Pending setup has no right token; its configured residual beneficiary still controls recovery after issuer cancellation or deadline finalization. An issuer must inspect the residual address before depositing collateral into any pending account.

The historical O9 gas measurements do not apply to the right-enabled bytecode. D409 and [STATUS.md](docs/STATUS.md) record the current measured costs; O1–O5 payment destinations and the 1% NFT trading fee remain unchanged.

## Approved focused improvements, 2026-11-18

R22. Authenticate Artwork reservations through its configured immutable Market before supplied getters; preserve active reservations through transfer and exercise.
R23. Remove everMinted and its getter with no replacement historical storage.
R24. Preserve premium/exercise separation, zero strike, exact payment, activation royalty and issuer-only covered activation residual. A 1 eth premium/zero strike pays zero underlying royalty; a one wei strike can round royalty to zero; zero premium/full strike pays zero premium trading fee.
R25. Enforce independent listing/right eligibility, correct expired escrow cleanup in Positions, and exact-byte authenticated terminal manual recovery without rewriting the core residual authority.
R26. Regenerate artifacts after final source/comments; public deployment, merges and production cutover require separate authorization.


## V2 implementation direction, 2026-12-08

The owner requested a fresh architectural review for a fully onchain market covering actions beyond NFTs, accepted the resulting direction, requested the complete change specification, then asked: "Can you implement these changes directly in the repo yourself?" The accepted design is recorded in [the historical design specification](https://github.com/ripe0x/market/blob/1cc4497f1495b5a281e5c666cf327658210c951b/docs/v2/SPEC.md). The following acceptance outcomes apply to V2 and explicitly supersede conflicting historical generation-specific behavior. They do not rewrite earlier deployment records or authorize a public deployment or merge.

| ID | V2 acceptance outcome | Evidence location |
| --- | --- | --- |
| R27 | Supported opportunities can be discovered, authenticated, priced, acquired and exercised from contract state without an offchain order payload. | V2 module lookup tests and independent non-NFT consumer integration |
| R28 | The core stays asset agnostic, fee free and immutable; no admin, upgrade pointer or global execution lock is added. | V2 core, interfaces and phase tests |
| R29 | Native ownership purchase preserves actor identity and keeps acquisition price, execution value, refund credits and preexisting capital separate. | Core accounting tests and independent sequence model |
| R30 | Execution access, cancellation and ETH recovery are committed at creation. Fixed beneficiary collateral cannot be taken merely by buying and canceling the position. | Conditional collateral fixture and recovery tests |
| R31 | Completed receipts remain transferable without changing live authority, frozen recovery or credited liabilities. | Core and ledger receipt tests |
| R32 | The initial NFT modules preserve the 100 bps default and 100 bps maximum but make fee rate and recipient immutable. Native bid/reservation resale has explicit empty deductions. Required royalties fail explicitly on unavailable or malformed data and retain the price-minus-fee cap. | Module tests and typed economics reference |
| R33 | New compatible modules deploy at new addresses. Common rule changes deploy a new core and collection. Existing accounts never switch automatically; consumers explicitly accept new versions. | Generation compatibility tests and release manifest |
| R34 | Preserve the approved artwork while removing mutable metadata indirection from the default deployment. Rendering failure cannot affect required economic operations. | Renderer fallback tests and unchanged artwork source |

The implemented candidate, exact validation commands, measured costs and remaining limitations are recorded in [the historical verification record](https://github.com/ripe0x/market/blob/1cc4497f1495b5a281e5c666cf327658210c951b/docs/v2/STATUS.md). Historical gas numbers and source verification claims do not apply to V2. Public broadcasting, funded signing, real asset operations, merging into main and production cutover remain separate decisions.

## Canonical first release naming, 2026-12-09

The owner identified this implementation as the canonical first release before public launch. This decision supersedes the development label and source layout in the preceding section. The accepted behavior in R27 through R34 continues to apply.

| ID | Acceptance outcome | Evidence location |
| --- | --- | --- |
| R35 | Publish the first canonical release as Market, version `1.0.0`. Use plain contract and interface names in `contracts/`, current scripts in `script/market/` and current documentation in `docs/market/`. Keep prior implementations, deployment records, review snapshots and artwork handoffs as historical records. Regenerate release evidence for the canonical names and identity domains. | D623 in [docs/DECISIONS.md](docs/DECISIONS.md), canonical source and [current verification](docs/market/STATUS.md) |

## Ongoing commit publication, 2026-12-09

The owner explicitly instructed: "please push all commits as you wrk on them."

| ID | Acceptance outcome | Boundary |
| --- | --- | --- |
| R36 | Publish committed Market work to its corresponding GitHub review branch as work proceeds, including completed implementation, documentation and verification commits. This is standing authorization; do not ask again for each push. | Supersedes R20's separate push approval gate for this ongoing project work. Merging into main, funded signing, public deployment, real asset transactions and production cutover retain their existing separate authorization requirements. |

Use the connected `ripe0x` GitHub account for this repository. If command line write credentials are unavailable, publish through the supported GitHub connector and verify the exact file tree. Preserve original local commits and explicitly record any changed commit identity caused by publication metadata. Do not silently relabel validation or review evidence as a different implementation.

## Native permissions and internal design confirmation, 2026-12-09

The latest permission implementation follows the owner's instruction that the protocol should embody tradable permissions itself, explicitly including changing the fee percentage. D632 through D637 record that implementation direction. The owner subsequently said: "no, i want to confirm the design and do another full review internally first," and asked to confirm the EIP and ERC721 versus ERC1155 decisions and their rationale.

| ID | Acceptance outcome | Boundary |
| --- | --- | --- |
| R37 | Represent assigned NFT module income and the bounded future fee default as separate, ordinary, reusable Market rights. Existing trading accounts retain their exact accepted fee terms. | Supersedes R32's immutable constructor rate for future activations only. The zero through 100 bps ceiling, fixed income account, fee free core and existing commitments remain fixed. D632 through D637 describe the implemented candidate, which remains subject to the requested renewed review. |
| R38 | Confirm the complete design and conduct another full internal review before advancing deployment preparation. Include architecture, authority, accounting, economics, lifecycle, composition, standards and alignment with the posted tweet. | Existing local tests and narrower reviews are evidence, not a substitute for this renewed review or owner design confirmation. Retain R36's standing publication authorization. Record recommendations separately from choices the owner has confirmed. |

## Permissionless action types and fresh architecture assessment, 2026-12-10

The owner specified: "the idea is for anyone to be able to create their own action types permissionlessly here and build on them, so i don't want to have any centralized approval roles or registrations." The owner also asked whether ownership should be distinct from execution and instructed the review to question the existing address model against the broader goals.

| ID | Acceptance outcome | Boundary |
| --- | --- | --- |
| R39 | New compatible action modules can be independently deployed and used through ordinary action creation without a centralized approval role, module admission list or separate module registration requirement. | Automatic factory records and mechanical creation, authorization, funding and lifecycle checks remain provenance and validity checks. This does not give an issuer authority over someone else's target resources or certify arbitrary module safety. The permissionless requirement is confirmed; the proposed ownership and execution profiles remain design recommendations for review. |

The analysis is recorded in [AUTHORITY-AND-EXECUTION.md](docs/market/AUTHORITY-AND-EXECUTION.md). Existing source, test and deployment attribution remains unchanged.

## Approved ownership and execution redesign, 2026-12-10

The owner accepted the reassessment and instructed: "great. record those decisions and implement these changes, then review, verify, validate, and make revisions until it's the best possible system here."

| ID | Acceptance outcome | Boundary |
| --- | --- | --- |
| R40 | Implement D638 through D642: native ERC1155 unique positions and quantity series, native partial trading and unit claims, explicit execution authority and identities, permissionless compatible modules, and a concrete supported wallet execution profile. Record the decisions, review the implementation independently, validate its behavior and revise confirmed defects. | Supply one fee permissions, accepted fee terms, protected credits, fixed implementation bindings and the immutable fee free core remain. ERC7513 core conformance is deliberately omitted. R36 authorizes publication of completed commits as work proceeds; public deployment, funded transactions and merge remain separate. |

The earlier ERC721 validation counts describe only their frozen source. They do not validate this redesign. New source and evidence are recorded in the canonical verification record as implementation proceeds.

## Fresh canonical deployment, 2026-12-10

The owner said: “Yeah, we're scrapping the December 7th mainnet deployment and we will redeploy everything when we're ready”.

| ID | Acceptance outcome | Boundary |
| --- | --- | --- |
| R41 | Supersede the December 7 mainnet deployment as the canonical launch target. Prepare a fresh deployment of the full accepted Market graph. | Prior deployment records remain historical. The current stage is local verification and internal review. Sepolia and mainnet deployment, initial permission owners and transactions require separate owner confirmation. |

## Optional ordinary offer receipts, 2026-12-10

The owner approved making the ordinary offer receipt a separate claim so an ERC1155 receiver cannot block a fill.

| ID | Acceptance outcome | Boundary |
| --- | --- | --- |
| R42 | Complete an ordinary offer independently of receipt issuance. Its fixed maker may claim one optional receipt later to a chosen recipient. | Supersedes D628's synchronous issuance rule. The NFT delivery, credits and maker recovery stay bound to the offer. Failed receipt acceptance leaves a retryable claim and preserves completed settlement. |


## Scoped action replacement, 2026-12-10

The owner approved the scoped-action design and instructed its implementation, iterative review and validation. The [decision record](docs/market/scoped-actions/DECISIONS.md) and [specification](docs/market/scoped-actions/SPEC.md) define the replacement direction on `codex/market-scoped-actions`. This supersedes incompatible design decisions for the replacement only, including separate series and offer execution kernels and privileged modules. Shared custody is limited to settled credits; action backing and bid escrow remain segregated. The [qualification record](docs/market/scoped-actions/STATUS.md) distinguishes tested behavior, implementation tradeoffs requiring acceptance and unclosed release gates. Earlier outcomes remain historical evidence for their respective versions. No merge or public deployment is authorized by this decision.


## Canonical release preparation, December 11, 2026

The owner instructed completion of the reconciled work. The approved functional reductions are recorded in [docs/market/DECISIONS.md](docs/market/DECISIONS.md). The canonical Market 1.0.0 candidate under contracts/, script/market/, examples/market/, test/market/ and docs/market/ implements the layout portion of R35. Prior files remain exactly accessible at 378901aa3ffa42ea50960521c2558f42e30a92a7 on archive/market-before-canonical-cutover. Historical deployment and evidence records are not current instructions. All public deployment and release approvals remain separate; source relocation requires fresh qualification.
