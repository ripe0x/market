# Market internal design review

December 10, 2026. The owner approved the revised ownership and execution design in R40 and D638 through D642, then requested implementation, review, verification and revision. This page records the resulting design and the corrections made during that work. Final source identities and executed release checks are recorded in [STATUS.md](STATUS.md). The subsequent [owner review](reviews/2026-12-10-erc1155/owner-review.md) adds the acceptance cross-check, economic scorecard and unresolved design choices.

The earlier ERC721 review remains preserved in [its original reports](reviews/2026-12-09-full/README.md) and [the previous version of this document](https://github.com/ripe0x/market/blob/78e09e37614b734d47234ef803b6541ff4a0dc6e/docs/market/INTERNAL-REVIEW.md). Its test counts and conclusions are not evidence for this ERC1155 implementation.

## Implemented decisions

| Question | Implemented decision | Reason |
| --- | --- | --- |
| ERC721 or ERC1155 | One native ERC1155 ledger, with permanently distinct unique positions, quantity series and receipt kinds | Independently tradable quantities are a core capability. Unique permissions still have exactly one unit and one controlling holder. |
| Unique versus fungible authority | Unique supply stays one; each series issues its complete fixed supply once | A fee control permission must never become a replenishable balance. Multiple equivalent uses or reusable licenses need honest quantity accounting. |
| Ownership and execution | Holder controlled execution is enforced by the kernel; explicit ModuleControlled actions may accept other actors under committed conditions | A holder can own an exclusive capability or a committed conditional position. Module flexibility cannot bypass a chosen holder only policy. |
| Holder, actor, payer and beneficiary | Explicit context fields, with the selected module responsible for its actual output policy | Paying for execution, submitting it, owning the units and receiving the result are different roles. A requested beneficiary is not a universal proof of target effects. |
| Verification and creation | Any compatible module can be used without type enrollment, a protocol verifier or discretionary admission | Provenance authenticates the account and callback. Resource grants and application predicates establish the particular operation's authority and conditions. |
| Execution address | Stable native account per unique position or series, plus demonstrated account, shared executor and explicitly authorized supported wallet profiles | The account remains a readable market and settlement object; the downstream caller can match the resource's requirements. |
| ERC7513 | No conformance claim or mandatory verification model | Adoption is technically possible without a central admin or arbitrary delegation, but its additional semantics are not required by this chosen native interface. |
| Core authority | Fixed implementations, no upgrade admin, no global resource approval, no protocol fee or universal rescue | New applications can compose with deployed commitments without changing other holders' accepted rules. |
| Native fee permissions | Income and Rate remain separate, reusable, supply one rights issued once | Rate remains bounded to zero through 100 bps for future NFT activations. Income collects assigned funds without acquiring other beneficiaries' claims. |

[QUANTITIES.md](QUANTITIES.md), [EXECUTION-PROFILES.md](EXECUTION-PROFILES.md), [STANDARDS.md](STANDARDS.md) and [FEE_RIGHTS.md](FEE_RIGHTS.md) contain the precise interfaces and tradeoffs.

## What was implemented

The native quantity account has per holder asks, partial purchases, resale, exact offer revision checks and a common quantity acquisition interface. Consumable use burns only the selected units and issues a separate historical receipt. Reusable permissions preserve their balances. Both modes retain fixed issuance and module bound execution.

Each unconsumed unit can carry an immutable ETH refund amount. Secondary prices are independent of that reserve. Expiry claims burn only the claimant's units, require no functioning module and preserve the claimant's allocated credit. Terminal surplus can be withdrawn only to the fixed residual beneficiary, after preserving every outstanding unit reserve and every protected credit.

Two concrete modules exercise these semantics. The reserved mint series has target enforced aggregate capacity, fixed exercise funding, partial acquisition, resale, consumption and unused capacity cleanup. The reusable artwork license checks current units for repeated modification and cannot be silently replaced by another license series. These examples do not imply generic backing guarantees for arbitrary modules.

The execution profiles use ordinary calls. The shared executor binds every target grant to the specific native account, operation and actual executor. The supported wallet requires explicit local authorization and an authenticated per invocation context. It supplies narrow trading, execution, credit withdrawal, cancellation and terminal recovery paths. It is a concrete supported integration, not a general wallet or an ERC7579 conformance claim.

Canonical ERC1155 metadata covers unique positions, live series, completed offer receipts and consumed use receipts. The approved Reprise mapping remains unchanged. Structural metadata is independent of optional artwork and economic execution, with bounded rendering and an explicit outer return budget.

## Review findings and revisions

| Finding | Revision | Verification |
| --- | --- | --- |
| Shared executor target capacity was initially scoped too broadly | Bind the target grant to native account, operation and actual executor; require independent grants for separate accounts | Focused profile cases cover separate account grants, direct target calls, fixed capacity and wallet changes. |
| Supported wallet could not recover terminal unallocated ETH | Add owner authorized canonical account forwards for recovery, cancellation and bounded cleanup | Profile cases cover completed receipt transfer, frozen recovery ownership, refused payments and cancellation. |
| Terminal surplus unnecessarily waited for every holder to claim | Permit withdrawal of available terminal capital while preserving all outstanding reserves and credits | A series can release surplus with every unit outstanding and still honor later complete refunds. The accounting invariant includes this path. |
| An example target accepted earned exercise payments without a payout path | Add resource controller withdrawal of its own earned ETH, with payment failure rollback | Profile cases preserve grants, exhausted capacity, counters and receipts during failed and successful payout. |
| Moving rendering to a helper needed return processing gas in Market | Reserve gas outside the helper for the maximum accepted return value | The existing maximum response and fallback tests pass without weakening their budgets or assertions. |
| Core creation had almost no transaction gas estimation margin | Predeploy the stateless structural metadata helper and bind its exact runtime hash | Final verification measures each corrected deployment transaction with the EIP7825 limit enforced. |
| ERC1155 batch transitions needed direct integration coverage | Add mixed unique and quantity, duplicate entry, receiver state, rejection rollback, singleton, empty and zero transfer checks | Six focused batch cases exercise the actual Market ledger and account hooks. |
| Series credit sources extended Income's money path | Add collection checks using a live, funded series with independent holders and claims | Only assigned Income credit moves; reserves and unrelated credits remain. A noncanonical source makes the whole collection revert. |

The independent [architecture report](reviews/2026-12-10-erc1155/architecture-review.md) and [correctness report](reviews/2026-12-10-erc1155/correctness-review.md) distinguish read source, new tests, reported tests and their fingerprinted scopes. Review findings were corrected and checked. These internal reviews are not an external audit or a proof over arbitrary modules and targets.

## Alignment with the posted tweet

The central description remains accurate: Market provides onchain objects whose capabilities can be acquired separately from execution, held, sold and composed with by other contracts. Its terms, lifecycle and native asks are readable onchain, and new action types do not require a core upgrade or protocol admission role.

| Posted idea | Current behavior | Precise scope |
| --- | --- | --- |
| An action has its own contract address and ownership NFT | Each unique position has its own account and a supply one ERC1155 token | A quantity series has one shared account and multiple equivalent units; it does not deploy one account per unit. |
| Buy today, hold, sell or execute later | Separate and atomic purchase and execution paths remain | Indefinite holding requires a zero deadline and compatible target conditions. |
| Terms, asking price and state are onchain | Commitments, config, activation terms, balances, lifecycle and native asks are readable | A quantity series may have several holders asking different prices simultaneously. |
| An exclusive execution right is ownable | Holder controlled execution follows the unique token or selected series balance | Explicit ModuleControlled actions can represent conditional public fulfillment. Ownership does not universally make every action exclusive. |
| Changing a fee recipient, artwork or minting can be tradable | Native fee permissions and concrete artwork, mint and typed operation modules demonstrate transferable authority | A target must grant the relevant authority. Market's own Income address is fixed; its collection authority is what changes hands. |
| Anyone can develop new action types | Module creation and compatible account creation require no central enrollment or verifier | Target owners still decide who can use their particular resource, and consumers decide which modules they trust. |
| Systems can acquire and execute actions onchain | The native common interface and consumer examples support this sequence | Generic discovery cannot infer the meaning or value of arbitrary third party code. |

The earlier Permanent Collection and CryptoPunks story is the owner's supplied background. This review verifies Market's side of that comparison; it does not independently audit Permanent Collection. The quantity clarification expands the original description and should be reflected in precise technical documentation.

## Material boundaries

ERC1155 transfer approval covers all IDs in this collection, including unique fee permissions. An operator does not acquire direct execution authority merely by approval, but unrestricted transfer authority can move a permission to a holder it controls. Native asks and purchases do not require that blanket approval.

ERC1155 receiver acceptance applies to issuance and transfer. A contract that owns consumable units must accept its use receipt for atomic execution to finish. On the reviewed snapshot, the fixed maker had to accept its completion receipt for the final fill to finish. D653 supersedes that rule. Makers now claim ordinary offer receipts separately, after settlement.

Historical receipt ownership conveys no prior execution authority, consumed units, protected credits or frozen terminal recovery. Native NFT delivery supports completed native receipts; it does not turn live quantity positions into the supplied ERC721 delivery product.

A module runtime commitment does not freeze external proxies, target storage or unrelated administrative powers. Permissionless modules can have different trust and backing assumptions. Native ETH reserves protect only the declared ETH liabilities; ERC20, NFT and external resource promises need their own enforced backing and claim rules.

Income and Rate may have different owners. Rate has no power to reprice existing activation terms, so accounts created during a low fee period may retain that fee indefinitely. Income has no guaranteed minimum revenue, veto over Rate or claim to every application built on Market.

## Release boundary

The accepted design has been implemented and reviewed internally. [STATUS.md](STATUS.md) binds final tests, scripts, sizes, deployment constraints and compiler evidence to the published implementation. Earlier evidence remains attached to its own source.

Public deployment, funded signing, mainnet transactions and merge authorization remain separate. The next release stage uses the frozen candidate for any external review, followed by explicitly authorized Sepolia acceptance transactions and readbacks. Actual initial Income and Rate holders and chain specific addresses must be selected and verified at that stage.
