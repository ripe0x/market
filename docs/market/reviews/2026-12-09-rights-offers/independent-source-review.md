# Independent source review of rights and ordinary offers

Review date: 2026-12-09.

Baseline: `83fc7f734a6f1cd9e07904e08242a876c736fbcc`.

Reviewed candidate: the uncommitted working tree identified by [source-inventory.json](source-inventory.json). The inventory records 28 production and script files after the final formatting changes and the two script corrections described below. It also records a separate byte equality check for the unchanged Reprise renderer. The Git HEAD is context, not the identity of this uncommitted candidate.

## Result

No confirmed contract defect was identified in the inspected authority, lifecycle, accounting, receipt ownership, public interface, discovery, or behavior preservation changes. Two low severity verification script discrepancies were identified and corrected during this review. Both corrections were checked in source. No unresolved contract finding is reported.

This is an independent defensive source and architecture pass. It is not a full audit, a test execution report, a formal proof, or deployment approval. The reviewer left production, script, and test files unchanged. The main task applied the two script corrections. Only this report and its inventory were written by the reviewer.

## Scope and method

The reviewer read `CLAUDE.md`, then the affected production source and its relevant existing dependencies before inspecting tests or technical documentation. The initial model came from the source and the stated product requirements. Prior audit reports were not used as the basis for the source conclusions.

The inspected change introduces a separate maker controlled offer account while retaining action rights and the optional transferable bid position. Review focused on creation identity, the two provenance registries, module callback authentication, partial fills and terminal transitions, protected credits, residual recovery, completion receipt issuance, receipt resale, public integration interfaces, shared NFT economics, and the default deployment graph.

The review compared changed tracked files to the stated baseline and separately read the new files. The source inventory includes the existing `ActionAccount`, `ActionBase`, `NFTBidAction`, bounded static query library, payout relay, and narrow interfaces needed to assess preservation and interactions. It does not imply a new review of the reservation subsystem or historical contracts.

The reviewer used source inspection, Git comparisons, file hashing, Python syntax parsing, and a static count of the evidence script selectors. The reviewer did not invoke Forge, execute lifecycle tests, run a deployment simulation, sign a transaction, access a live chain, or create vulnerability reproduction code. Existing local build metadata was read for orientation and is not claimed as independently produced validation evidence.

## Corrected findings

### R1. Evidence success summary retained the previous component counts

Severity: Low. Status: Corrected in source and independently checked.

The evidence collector added `OfferAccount` and `NFTBidOffer` to its artifact inventory and included nine deployed contracts in its address and runtime comparison. The final success message still printed ten artifacts and eight addresses and runtimes. The comparison logic included the added contracts; the displayed verification scope was stale.

Evidence: `script/market/release_evidence.py:15` declares the twelve component selectors. The manifest field mapping at line 289 contains the nine deployed components. The success summary at lines 476 and 477 now derives its values from `len(build['contracts'])`, `runtime['addressMatches']`, and `runtime['runtimeMatches']`.

Impact: The previous message could mislead a reader about the scope of a completed evidence run. It did not bypass a source, address, or runtime comparison.

Remediation: Calculate the summary from the actual result objects. This was applied. A Python AST parse succeeded, and static inspection counted twelve artifact selectors and nine runtime manifest selectors. This check did not regenerate or verify a release bundle.

### R2. The cold access helper read Market after cooling it

Severity: Low. Status: Corrected in source and independently checked.

The modified measurement helper cooled Market and then evaluated `market.offerImplementation()` as an argument to another `vm.cool` call. That external getter warmed Market again before the timed operation. Consequently, the setup did not fully match its description of cold account access.

Evidence: `script/market/Measure.s.sol:322` defines `_cold`. The corrected lines 323 through 325 resolve the right implementation, offer implementation, and relay before any cooling. Lines 326 through 329 then cool Market and those stored addresses without another Market getter.

Impact: Recorded operation gas could omit a cold Market account access cost where the measured path uses Market. Contract settlement, authority, and payment accounting were unaffected.

Remediation: Read all immutable dependency addresses before cooling any measured account. This was applied and checked in source. New gas values must come from the validation lane executing the corrected script; this reviewer did not measure them.

## Source assessment

### Creation and authority

`Market.createOffer` records the actual caller as maker, resolves a zero recipient to that caller, embeds both identities with the module commitment and complete config, registers only `isOffer`, and completes activation without minting an NFT. The maker and recipient have no setter. Evidence: `contracts/Market.sol:92` and `contracts/OfferAccount.sol:61`.

The rights registry remains separate. `accountOf`, `offerOf`, and `recordOf` enforce their distinct structural domains, and rights callbacks still require `isAccount`. The offer module base requires its bound Market to recognize the caller as an offer and the offer to name that module. Activation, filling, and release additionally validate phase, lifecycle, actor, supplied value where applicable, config, activation terms, and input commitment. Its callback guard is keyed by the calling offer, preserving composition between independent accounts. Evidence: `contracts/Market.sol:41`, `contracts/Market.sol:164`, `contracts/actions/ActionBase.sol:70`, and `contracts/offers/OfferBase.sol:28`.

### Lifecycle and accounting

Offer filling requires an idle, active, unexpired account and the committed module code. A partial fill clears the transient context while retaining Active state. Only module completion invokes the completion transition. Maker cancellation and permissionless expiry finalization are separate core paths and do not depend on a module cleanup callback. Evidence: `contracts/OfferAccount.sol:160`, `contracts/OfferAccount.sol:175`, and `contracts/OfferAccount.sol:183`.

Available capital is balance less total credits. The module can allocate credits only while executing and can send only available capital through the account call path. Release calls cannot carry ETH. Positive credits reject zero, the paying account, and the canonical relay. Withdrawals reduce the beneficiary liability before the relay call, and a failed payout reverts that reduction. A public release can pay only the named beneficiary; only that beneficiary can choose a different withdrawal recipient. Evidence: `contracts/OfferAccount.sol:125`, `contracts/OfferAccount.sol:205`, `contracts/OfferAccount.sol:220`, `contracts/OfferAccount.sol:296`, and `contracts/PayoutRelay.sol:10`.

After closure, residual ETH remains assigned to the immutable maker. Neither recovery path reads receipt ownership, and neither includes protected credits in the recoverable amount. Evidence: `contracts/OfferAccount.sol:240` and `contracts/OfferAccount.sol:250`.

### NFT fill economics and discovery

The first party offer module verifies the authenticated seller owns the selected NFT, checks eligibility, schedule, remaining capacity, funding, and minimum base proceeds, allocates the gross price into credits, and verifies final ownership after transfer. Failed transfers or postconditions revert the fill as a whole. Evidence: `contracts/offers/NFTBidOffer.sol:132`.

The extracted internal library preserves the existing fee cap, fee rounding, strict ERC165 and ERC2981 reads, royalty capping at the price remaining after the fee, and payout admission. It adds no deployed economics dependency. The optional `NFTBidAction` source is unchanged from the baseline and continues to use its current controller as the delivery recipient through the existing rights path. Evidence: `contracts/nft/NFTTradeEconomics.sol:13`, `contracts/actions/NFTTradeBase.sol:30`, and `contracts/actions/NFTBidAction.sol:173`.

Candidate scopes distinguish a collection from a specific token. Pages have a maximum of 64 entries and use a revision to detect membership changes. Completion removes a candidate, and permissionless pruning removes terminal or expired entries without treating temporary lack of funding or a future start as permanent invalidity. Evidence: `contracts/offers/NFTBidOffer.sol:201`, `contracts/offers/NFTBidOffer.sol:214`, and `contracts/offers/NFTBidOffer.sol:236`.

### Completion receipts and metadata

The offer kernel changes to Completed and Finalizing before calling the narrowly authenticated mint endpoint. Market requires an existing canonical offer, that exact terminal context, and absence of an existing token. It mints to the maker without a receiver callback. Later receipt transfers require Completed and Idle and have no offer ownership callback. There is no receipt burn path. These controls make the completion receipt unique while leaving maker recovery and beneficiary credits independent of its owner. Evidence: `contracts/OfferAccount.sol:289`, `contracts/Market.sol:218`, and `contracts/Market.sol:266`.

The NFT delivery module now recognizes completed offer records as eligible receipt backing while continuing to reject live capability backing from the same collection. Both bid modules retain their exclusion of the bound Market collection. Evidence: `contracts/actions/NFTDeliveryAction.sol:177` and `contracts/offers/NFTBidOffer.sol:126`.

The renderer uses the common structural account interface, distinguishes offer descriptions, and renders artwork from the account address. The fallback URI gives a completed offer receipt its maker and fixed recipient. Reprise renderer bytes and the approved handoff paths remain unchanged from the baseline. Evidence: `contracts/metadata/ActionsRenderer.sol:27`, `contracts/ActionMetadata.sol:8`, and `contracts/Market.sol:339`.

### Interfaces and release tooling

The new public factory, account, metadata, and NFT bid interfaces expose the necessary structural and ordinary offer workflow without importing concrete Market implementations. The interface only consumer fixture was inspected after the production model was formed. ABI compatible address and contract return types do not change runtime encoding. This source conclusion is separate from the validation lane compiling and running the consumer.

The default deployment script uses `NFTBidOffer`, retains version `1.0.0` and the 100 basis point default, and records both implementation identities. The Market constructor creates the relay first, the right implementation second, and the offer implementation third. The evidence script reconstructs those three CREATE nonces, includes the optional transferable bid in artifact coverage, and checks both kernels for prohibited executable opcodes. Evidence: `script/market/Deploy.s.sol:29`, `contracts/Market.sol:63`, `script/market/release_evidence.py:253`, and `script/market/release_evidence.py:398`.

## Documentation coordination

During this pass, the existing `STATUS.md` frozen source claims and `MEASUREMENTS.md` current measurements still described the previous source snapshot. This was reported to the main task, which is updating their scope and preserving the historical bundle. In particular, old source and runtime evidence must not be presented as verification of the new offer kernel, and the prior rendered response bound must not silently become a claim about changed offer descriptions.

Those documents were being edited concurrently and are excluded from this report's source inventory. This report does not certify their final wording or the later test and simulation results.

## Coverage limits

No observed test count, fuzz result, invariant result, gas measurement, deployment result, or release bundle verification is attributed to this reviewer. Test names and the ordinary interface consumer fixture were inspected after production source; the full test suite was not systematically reviewed. The honest lifecycle invariant being added by the validation lane is separate work.

The conclusions cover the listed source snapshot and the specific rights and ordinary offers changes. They do not establish correctness of arbitrary permissionless modules, arbitrary NFT implementations or royalty policies, arbitrary reservation targets, or every possible contract composition. The existing reservation subsystem and historical source were not independently reaudited. A later source change requires its own comparison against this inventory.
