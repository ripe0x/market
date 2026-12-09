# Independent economics, architecture, and code clarity assessment

Market release candidate `1.0.0`

Review date: 2026 December 9

## Assessment

I found no confirmed economic implementation defect in the reviewed first party flows. The accounting separates acquisition liabilities from operation capital, the holder and creditor roles remain distinct, and terminal recovery does not follow subsequent receipt ownership. The reference consumer authenticates the accepted core and module, verifies the committed resource operation, buys and exercises atomically, and checks the resource outcome. These conclusions are bounded by the source scope, ordinary local checks, and external assumptions described below.

There are two informational findings: integer rounding in the bid schedule should be stated explicitly, and the current specification retains language that describes the already frozen interface as provisional. Neither finding establishes loss of funds, authority escalation, or a broken supported operation.

The coordinated validation lane completed one clean offline build and 24 selected ordinary correctness tests. All 24 passed, with no failures or skips. I did not execute that build or test batch. I independently checked the archived source evidence and then independently compared the resulting fresh compiler input and artifacts, including all ten selected artifact fingerprints, eight addresses, and eight bound runtime hashes. The exact division of work is recorded in the validation section.

## Exact identity

| Item | Independently observed identity |
| --- | --- |
| Repository | `ripe0x/market` |
| Audit commit | `0a33221f986c96d1e70847baf6399226d17fecc5` |
| Audit root tree | `d3d72324501779c24397284e60a0421d9c682c87` |
| Implementation source commit | `58a03e808a9b6e256af3f72f6f89f3083e8f51d1` |
| Implementation root tree | `b8764717da16c512148ad2c7a73b45b131d181b7` |
| OpenZeppelin actual HEAD | `cab19933c33c2ad1d4c7a84864a3601dddfd16f3` |
| forge std actual HEAD | `f3dae6e6ee381f25eb6a246f7da9b85c91a68219` |
| Foundry binary | `1.10.1`, commit `7c15a1dd0ca75f2b4d6d7961ac55aacbe5cf6378` |
| Solidity binary | `0.8.30+commit.73712a01.Linux.g++` |
| Compiler settings | Prague, optimizer enabled with 200 runs, via IR, fixed remappings |

The isolated source checkout was `/workspace/scratch/246ae0077e80/market-independent-review-20261209/economics`. Its working tree and both actual dependency working trees were clean when inspected. The complete implementation to audit diff names only README, documentation, and verification records. A separate `git diff --exit-code` over production, examples, scripts, artwork sources, configuration, dependency pointers, and tests returned success. The archived compiler inventory was then checked against both local bytes and frozen Git contents, including actual dependency commits. See `archive-check.json` and `source-scope.json` beside this report.

## Independent provenance and reading order

This is a fresh context AI review. I did not implement these contracts. I was given the exact source identities and the current review assignment, without the implementation conversation, previous findings, or another reviewer's conclusions. I first read production source, build configuration, repository instructions, actual dependencies, examples, and Solidity scripts. I then wrote and froze `source-model.md` before opening tests, technical documentation, or release evidence.

The provisional model's SHA256 is `b3a064ef27392e6f6cf06efb5e0cd032e422281f00fea0b6f2477ea55d6bc279`. That file was preserved unchanged.

After that freeze I examined current architecture, specification, module, security, deployment, and reproducibility documentation; selected test bodies and fixtures; and the static release records expressly allowed by the assignment. The permitted current README and specification contain introductory references to prior reviews and links to closure records. I saw those references but did not open the previous findings, remediation, closure, status, decisions, history, validation records, or archived review material. No historical review conclusion or test total is used as evidence here.

The coordinator later supplied only the clean build identity and ordinary execution outcomes and explicitly permitted access to named command and execution log files from the validation lane. I read those files and the fresh compiler artifact, but no peer report, peer source model, or peer finding. This report was frozen before any comparison with prior findings. It is an AI source assessment with limited local validation, not a human audit or a claim that all behavior is correct.

## Scope and review depth

All 19 Solidity files under `contracts/` were reviewed, including the complete account and factory, shared types and interfaces, all five action module files, all four reservation files, and both metadata files. Both contracts under `examples/market/` and every file under `script/market/` were reviewed. The actual default artwork dependency `periphery/RepriseRenderer.sol` and optional compatible `scores/ScoreRenderer.sol` were included.

I followed the import graph through the pinned libraries. The complete production and integration closure is 45 Solidity files: 23 project roots and 22 OpenZeppelin dependencies. Solidity scripts add 20 files, including three project scripts, two OpenZeppelin royalty files, and 15 forge std files. The exact path and SHA256 inventory is in `source-scope.json`; the paths are also reproduced in the appendix. Library assessment concentrated on the implementations and interfaces actually used: clone layout and creation, ERC721 transfer hooks, integer arithmetic, formatting, encoding, royalty interfaces, and script host APIs. This is not an independent audit of every unused library function.

Test review covered the economics, authority, lifecycle, module, discovery, consent, reservation sale, integration, and metadata cases identified below. I reviewed the complete current accounting sequence model and both relevant core and reservation fixtures. I inspected the renderer parity and metadata tests as integration evidence. Only the renderer portions of the mixed historical Reprise test file were used for conclusions. Other retained root contracts were not treated as canonical deployed components merely because they share a name.

## Findings

### Confirmed implementation defects

None identified within this review's source scope and supported economic assumptions. This statement is not evidence about arbitrary third party modules, dishonest collections, arbitrary reservation targets, or every possible execution sequence.

### ECO I01: Specify bid interpolation rounding

**Classification:** Code and documentation clarity. **Severity:** Informational. **Confidence:** High.

**Evidence:** `contracts/actions/NFTBidAction.sol`, `priceAt`, lines 203 through 212; `docs/market/MODULES.md`, line 71; `test/market/Modules.t.sol`, `testFuzzPriceScheduleClampsAndInterpolates`. The implementation subtracts a floored positive change for a decreasing schedule and adds a floored positive change for an increasing schedule. The module documentation says the schedule interpolates linearly and clamps at its endpoints, but does not specify this integer convention.

**Property affected:** An integrator independently calculating exact wei prices should be able to reproduce the contract rule from the public economic description. At an interior time, increasing schedules round the mathematical price down; decreasing schedules round it up. For example, halfway from 10 to 13 wei returns 11 wei, while halfway from 13 to 10 returns 12 wei. Both mathematical interpolations equal 11.5 wei. The existing fuzz expectation repeats the implementation's formula, so it documents consistency with that formula rather than independently establishing a specified rounding policy.

**Rights or value affected:** No wrong contract settlement was established. An external calculation using a different rounding convention can differ by one wei and can unnecessarily fail a tightly chosen seller minimum. Consumers using the contract's current execution quote obtain the implemented value.

**Necessary assumption and severity rationale:** The concern applies when an integrator computes the price independently instead of reading `priceAt` or `quoteExecution`. The discrepancy is bounded integer rounding, not an unbounded accounting error.

**Recommended correction:** State the exact increasing and decreasing formulas, the rounding direction, and that `endTime` controls the interpolation endpoint rather than expiry. Preserve the current behavior unless an intentional new module version changes it.

**Ordinary correctness property:** At both endpoints and zero duration, return the documented endpoint; between endpoints, stay within the two prices and move monotonically. Explicit odd difference midpoint examples should establish the rounding convention without using the same production formula as the expected value. No new test or reproduction code was written for this observation.

### ECO I02: Remove provisional interface wording from the current release specification

**Classification:** Documentation clarity. **Severity:** Informational. **Confidence:** High.

**Evidence:** `docs/market/SPEC.md`, line 150 says names and packing may change before ABI freeze; line 342 calls the interface illustrative; line 481 calls the interface a sketch and defers fully specified encodings to the final ABI. Line 655 still presents array versus linked storage as a choice, while `NFTBidAction` implements a specific array and revision scheme. These sections coexist with the current `1.0.0` scope, compiled types in `contracts/MarketTypes.sol` and `contracts/IActionModule.sol`, current schema identifiers, and release artifact fingerprints.

**Property affected:** The current specification should clearly distinguish the authoritative released encoding and implementation behavior from design options. An integrator should not have to decide whether the current ABI, a proposed sketch, or an unresolved storage choice is intended to be normative.

**Rights or value affected:** No ABI mismatch or incorrect onchain behavior was found. The immediate effect is integration ambiguity and unnecessary review work, particularly when historical contracts have the same names.

**Necessary assumption and severity rationale:** This affects readers treating the current specification as the definitive release reference. The compiled sources, module guide, and deployment guide already provide the correct concrete interfaces, so the issue is informational.

**Recommended correction:** Replace provisional language with explicit references to the frozen source qualified types and ABI. Describe the implemented candidate array and revision behavior. Keep genuine future alternatives in separately identified design material.

**Ordinary correctness property:** Every current public signature, tuple field order, schema string, and discovery description in the release documentation should resolve to the frozen source and artifact selection. A documentation review is sufficient; changing the production implementation is unnecessary.

## Independent system and authority model

### Responsibility boundaries

`Market` combines issuance, canonical membership, and the ownership ledger. `ActionAccount` contains the immutable action commitment, lifecycle, phase, native ask, assets, credits, and recovery policy. Application behavior belongs in a selected module; resource authority belongs in the target; metadata belongs in the renderer. The merged factory and ledger avoid a mutable cross factory mint authority and centralize every ownership update through one hook. The account and ledger call each other through fixed bindings to validate exact transitions. This coupling is deliberate and narrow. Sources: `contracts/Market.sol`, `_create`, `_update`, `coreTransfer`, `finalizeAccount`; `contracts/ActionAccount.sol`, `beginActivation`, `onOwnershipChanged`, `_close`.

The relay is a justified additional contract. It changes the caller identity observed by an ETH withdrawal recipient while forwarding exactly the current payment with empty calldata. It owns no credit ledger and cannot withdraw unrelated account assets. Modules still deliberately call a target as the account, while bid and activation NFT transfers use the module's approval and caller identity. Sources: `contracts/PayoutRelay.sol`; `contracts/ActionAccount.sol`, `_pay`, `call`; `contracts/actions/NFTBidAction.sol`, `onExecute`.

The generic kernel trusts the selected module to define and perform the committed operation. Its limits are phase, module identity, protected liabilities, and core transition authority. It does not constrain an operation to spending only that invocation's supplied value: a module may use preexisting available capital as its committed behavior requires. The direct runtime hash checks do not freeze proxy storage or external behavior. The first party base adds complete context validation and an account specific callback guard. Sources: `contracts/ActionAccount.sol`, `call`, `credit`, `checkModuleCode`; `contracts/actions/ActionBase.sol`, `callback`, `_activating`, `_executing`, `_releasing`.

### Distinct economic principals

| Principal | Implemented right |
| --- | --- |
| Issuer | Permanent factory caller; source of delivery backing and reservation resource authorization; OwnerOnly reservation exercise remainder beneficiary |
| Token owner | ERC721 holder, including a completed receipt or an expired token awaiting finalization |
| Controller | Token owner only while Active and before the action deadline |
| Actor | Authenticated current operation caller; can differ from controller in a bid or public reserved exercise |
| Native seller | Current ask owner, entitled to base proceeds after mandatory deductions |
| Credit beneficiary | Owns a recorded ETH liability independently of all later token transfers and closure |
| Closing holder | Holder captured at terminal transition; frozen asset cleanup beneficiary in the first party modules |
| ETH recovery beneficiary | Closing holder or immutable fixed beneficiary according to the committed core policy |
| Receipt purchaser | Receives the historical token and no old credit, live execution right, or frozen recovery claim |

Sources: `contracts/MarketTypes.sol`; `contracts/ActionAccount.sol`, immutable getters, `controller`, `_close`, credit and recovery methods; `contracts/actions/ActionBase.sol`, `_cleanupRecipient`; `contracts/actions/ReservedAction.sol`, `onExecute`.

ERC721 approval directly authorizes transfers, not listing, cancellation, or OwnerOnly execution. An approved operator can still transfer the position and thereby change who controls it under normal ERC721 semantics. Native acquisition always assigns the token to its caller. A router is therefore the buyer or issuer when it calls those methods; no implicit user identity is forwarded. Sources: `contracts/Market.sol`, inherited ERC721 transfers; `contracts/ActionAccount.sol`, `setAsk`, `cancel`, `_executeFor`, `_acquire`.

### Lifecycle and surviving rights

Successful creation is atomic across clone deployment, membership, module setup, internal mint, optional initial listing, and activation completion. An initial gift cannot be listed by its issuer. Activation membership does not imply a tradable completed issuance. The fixed 103 byte argument header matches the getter offsets and the pinned clone library's 45 byte runtime prefix. Sources: `contracts/Market.sol`, `_create`, `createAndList`; `contracts/ActionAccount.sol`, `ARGS`, `FIXED_ARGS`, immutable getters; pinned OpenZeppelin `Clones.sol`, `_cloneCodeWithImmutableArgs`.

Every transfer, including self transfer, advances the ownership epoch and invalidates the ask before a receiver callback. Execution invalidates an ask even when the module leaves the action active. Completion keeps the receipt. Cancellation and finalized expiry burn it. An elapsed deadline already disables execution, acquisition, and live transfer before finalization, while finalized closure freezes recovery. Sources: `contracts/Market.sol`, `_update`, `finalizeAccount`; `contracts/ActionAccount.sol`, `onOwnershipChanged`, `_executeFor`, `isActive`, `finalizeExpiry`, `_close`.

Core closure is independent of optional module cleanup. A failed collection or target may still prevent resource recovery, but it does not prevent permitted kernel closure or existing ETH withdrawals. Neither core nor later receipt ownership supplies an arbitrary asset sweep. All three first party modules require cancellation and HolderAtClose recovery. Fixed beneficiary collateral is a generic kernel capability demonstrated by the separate test fixture, not an additional shipped financial module. Sources: `contracts/actions/ActionBase.sol`, `_requirePolicies`, `_requireCancelableHolderRecovery`; `contracts/ActionAccount.sol`, terminal methods; `test/market/helpers/CoreFixtures.sol`, `ConditionalCollateral`.

## Conservation and liability analysis

Let `B` be actual ETH balance, `C` total credits, `R` the transient reserved acquisition budget, and `U` available capital. The implemented identity is `U = B - C - R`, with the admission and transition rules preserving `B >= C + R` at observable boundaries. This is supported by the exact changes below, rather than by a test count. Sources: `contracts/ActionAccount.sol`, `availableCapital`, `_creditReserved`, `_recordCredit`, `_withdrawCredit`, `_pay`.

| Operation | Balance and liability effect |
| --- | --- |
| Creation funding or direct donation | Increases `B` and initially `U`; creates no sender credit |
| Acquisition entry with submitted value `V` | Increases `B` by `V` and reserves `R = V` before external reads |
| Acquisition credit `x` | Decreases `R` by `x` and increases `C` by `x`; preserves `U` |
| Designated exercise budget `E` | Releases exactly `E` from `R` into `U` after ownership acquisition |
| Module credit `x` | Increases `C` and decreases `U` by `x`, bounded by available capital |
| Module call value `x` | Decreases `B` and `U` by `x`; any returned ETH separately increases capital |
| Successful credit withdrawal `x` | Decreases `B` and `C` by `x`; preserves `U` absent an intentional returned donation |
| Terminal recovery `x` | Decreases `B` and `U` by `x`; leaves every credit intact |

For a native purchase, let `P` be price, `D` total policy deductions, `S = P - D` seller base proceeds, `E` designated execution value, and `F = V - P - E` buyer refund. Admission requires sufficient payment, the exact offer identity, buyer maximum price and validity, current offer eligibility, valid payouts, and `S >= minSellerProceeds`. The new credit total is `D + S + F = V - E`. Plain `buy` has `E = 0`; combined purchase releases only its designated budget. The static policy cannot spend or change state, and preexisting credits never enter the execution budget. Sources: `contracts/ActionAccount.sol`, `_salePayouts`, `_acquire`, `buyAndExecute`.

For the specification's useful numeric case, start with 1 ETH capital and 0.20 ETH credits. Submit 0.15 ETH for a 0.10 ETH purchase and 0.02 ETH execution. The 0.03 ETH excess becomes the buyer's credit. After purchase allocation and budget release, balance is 1.35 ETH, credits are 0.33 ETH, and capital is 1.02 ETH. Spending 0.02 ETH leaves 1 ETH capital and all 0.33 ETH credits. The selected ordinary numeric test directly asserts these balances and the original actor; its passing execution is attributed to the validation lane. Sources: `test/market/Core.t.sol`, `testCombinedNumericBudgetAndOriginalActor`; `../closure/selected-tests.log`.

Repeated beneficiaries accumulate. A seller's minimum applies to base proceeds even if the seller also receives a policy payout. Zero amount entries create no liability, but count toward the eight entry policy bound. Positive beneficiaries exclude zero, the paying account, and its relay. Refund credits belong to the acquiring caller. A direct donation, including a target refund, carries no automatic claim for its sender. Sources: `contracts/ActionAccount.sol`, `_salePayouts`, `_recordCredit`, `_validBeneficiary`, `_acquire`, `receive`.

Withdrawals debit before the external payment and use the Withdrawing phase. A failure restores the debit. Beneficiaries may redirect their own credit; permissionless release always pays the recorded beneficiary. Closing records the ETH recovery beneficiary once. A later receipt transfer does not change it. These properties make credit settlement and actual wallet payment observably different events. Sources: `contracts/ActionAccount.sol`, `_withdrawCredit`, `_pay`, `withdrawUnallocatedEth`, `releaseUnallocatedEth`, `_close`; `contracts/PayoutRelay.sol`, `pay`.

## Module economic outcomes and assumptions

### NFT delivery

Activation uses the issuer's approval to move precisely the configured token into escrow and verifies custody. Native resale applies `fee = floor(P * feeBps / 10000)`, with `feeBps <= 100`. The current ERC2981 amount is read through bounded strict queries and capped at `P - fee`. The seller receives the remainder, subject to its royalty ceiling and base proceeds floor. At a 1 ETH price with a 1% fee and 5% royalty, credits are 0.01 ETH fee, 0.05 ETH royalty, and 0.94 ETH seller proceeds. Sources: `contracts/actions/NFTDeliveryAction.sol`, `onActivate`, `ownershipSalePayouts`; `contracts/actions/NFTTradeBase.sol`, constructor, `_deductions`, `_royalty`.

Delivery itself accepts zero supplied ETH and moves the NFT to the controller's chosen recipient through `transferFrom`, followed by an ownership read. It has no second trading fee or receiver callback. Terminal cleanup can transfer only the named NFT under the frozen closing holder's entitlement, including if that NFT later returns. Unrelated donated tokens have no cleanup promise. Source: `contracts/actions/NFTDeliveryAction.sol`, `onExecute`, `onRelease`, `_deliver`.

The authoritative ownership observation is still supplied by the accepted collection. A consistently dishonest collection, mutable transfer restrictions, or later failure of its bounded ownership read can invalidate availability or recovery. Royalty data can change between a quote and settlement; seller constraints apply to the actual settlement. An explicit valid lack of ERC2981 means zero royalty, while failed or malformed required reads fail. These are documented external assumptions, not confirmed kernel defects. Sources: `contracts/actions/NFTTradeBase.sol`, `_royalty`, `_supports`, `_ownerOf`; `docs/market/SECURITY.md`.

### Funded bid

A bid purchases eligible NFTs for its current controller. The actor owns the sold NFT and approves the module; execution takes zero new ETH. The current gross price is funded from capital, allocated in full among seller proceeds, fee, and royalty credits, and therefore removed from spendable bid capital. Capacity is consumed before the token transfer, and both recipient ownership and failure rollback are checked. The final fill completes; earlier fills invalidate any native ask. Sources: `contracts/actions/NFTBidAction.sol`, `onExecute`, `_remaining`; `test/market/Modules.t.sol`, `testBidPartialAndFinalFillsAllocateCreditsAndUpdateIndex`.

Native resale of the bid position has no module deduction. Purchase proceeds do not replenish the bid. Buying it changes the future NFT recipient and holder recovery beneficiary under its fixed terms; it does not promise a particular balance or remaining count unless the consumer checks those facts. A schedule can be increasing, decreasing, or zero duration, and remains at the endpoint price after `endTime`. Expiry is a separate account rule. `maxExecutions` counts fills, not distinct token identifiers. Sources: `contracts/actions/NFTBidAction.sol`, configuration, activation, `priceAt`, execution; `contracts/actions/ActionBase.sol`, default ownership policy.

Candidate pages return at most 64 current entries and report stale continuation revisions after insertions or removals. They do not sort by price or guarantee fillability. Funding and a future start can change without index mutation; terminal or expired entries may remain until pruned. `quoteExecution` reports economic facts but does not establish a particular actor's ownership or approval. Sources: `contracts/actions/NFTBidAction.sol`, `candidates`, `prune`, `viewOf`, `quoteExecution`.

### Reserved operation

The target receives two independent authorizations. The account consents to the exact issuer, operator, operation hash, deadline, and value. The module then requests the grant under the resource owner's operator authority. The target helper matches and consumes that consent, prevents executor reuse, and prevents simultaneous live reservations of one scope. A consumed or released executor cannot later receive another grant. Sources: `contracts/actions/ReservedAction.sol`, `onActivate`; `contracts/reservations/ReservedActionTarget.sol`, `approveReservation`, `reserve`.

For exercise price `X` and target value `T`, execution requires exactly `X`, forwards exactly `T`, and credits `X - T`. OwnerOnly credits the immutable issuer. ModuleControlled credits the controller at exercise, even when an independent actor pays. Purchase price is a separate native credit to the seller. With no refund, exercise leaves preexisting capital unchanged because `X` is exhausted by target value and new liability. Any target refund is extra unallocated capital governed by recovery. Sources: `contracts/actions/ReservedAction.sol`, `onExecute`, `viewOf`.

The module verifies the same operation, deadline, and target value both before exercise and in the Consumed record afterward. This proves the accepted target reports consumption; it is not a universal business outcome proof. Raw execution return bytes include the target's ABI encoded `bytes` wrapper. The consumer or an integration must decode that wrapper and verify any extra required outcome. Sources: `contracts/actions/ReservedAction.sol`, `_requireReservation`, `onExecute`; `test/market/Integration.t.sol`, `testReservedExecutionReturnsTheTargetsAbiEncodedBytes`.

Cancellation does not automatically release the target reservation. A separate terminal `release` invokes the target cleanup. Expired scopes can be reused, and cleanup of an old executor cannot clear a newer executor's scope pointer. A perpetual grant to an inactive executor can occupy its scope indefinitely. These are explicit target lifetime and cleanup obligations. Sources: `contracts/reservations/ReservedActionTarget.sol`, contract notice, `isReservationLive`, `_clearScope`; `contracts/actions/ReservedAction.sol`, `onRelease`.

## Independent consumer and composition

`ReservedSwitchConsumer` takes the target and desired resource state from its caller. It discovers the executor from the target, verifies canonical membership and the fixed accepted module, requires OwnerOnly access, compares the exact committed target and operation bytes, obtains a current ownership quote, requires exact purchase plus exercise funding, and passes the caller's purchase limit and deadline into acquisition. It then checks completion and the actual desired switch setting. No offchain order object is required. Source: `examples/market/ReservedSwitchConsumer.sol`, constructor and `acquireAndSet`.

The quote invokes the reservation module's backing policy, so the consumer does not need to duplicate every reservation check itself. Exact payment avoids leaving its own refund credits inside the account. The consumer keeps the completed receipt, freezes itself as the kernel recovery beneficiary, and records the initiating caller as the application beneficiary for capital recovery. Anyone can trigger that fixed payment; only the beneficiary can redirect it. It deliberately has no generic receipt forwarding method. Sources: `examples/market/ReservedSwitchConsumer.sol`, `acquiredFor`, `recoverCapital`; `contracts/actions/ReservedAction.sol`, `ownershipSalePayouts`.

The switchboard uses canonical 64 byte operation encoding and zero target value. A resource transfer or operator revocation does not revoke an existing grant. Its consumer checks the desired resulting state, which may already have that value before execution; it does not prove an observable toggle from the opposite value. This matches the current module guide. Sources: `examples/market/ReservedSwitchboard.sol`, `_authorizeReservation`, `_perform`, `transferResource`; `docs/market/MODULES.md`, independent example.

Cross generation composition is explicitly limited. Delivery rejects live capability backing from its own bound Market; bids reject that whole collection. Other Market generations are external NFT collections and receive no automatic capability validation. The current specification states this limitation, so the source model's provisional concern is not promoted to a confirmed defect. An adapter for another generation must define remaining capital, capacity, target permission, expiry, and recovery behavior before treating its token as a capability. Sources: `contracts/actions/NFTDeliveryAction.sol`, `_validateBacking`; `contracts/actions/NFTBidAction.sol`, `onActivate`, `_eligible`; `docs/market/SPEC.md`, sections 10.2 and 10.3.

## Immutability, presentation, and release identity

The account embeds issuer, module, module runtime hash, deadline, access, cancellation, recovery, fixed beneficiary, and complete config. Activation terms are set once. `MARKET_COMMITMENT` binds chain, Market, implementation, account, those fixed fields, and the activation terms hash. `MARKET_OFFER` binds chain, Market, account, and the full revisioned offer. `market.module.callback` separates transient module guards by calling account. None is a signature or a mutable latest release pointer. Sources: `contracts/Market.sol`, `_create`; `contracts/ActionAccount.sol`, `commitmentHash`, `_offerHash`; `contracts/actions/ActionBase.sol`, callback namespace.

A new module can be explicitly adopted by new accounts under the same core. Changes to shared rules require a new Market and newly bound modules. Neither mechanism rewrites old accounts, old credits, or frozen recovery. Migration can use only an old position's existing permitted exits. The consumer constructor pins the Market and module pair and rejects a mismatched binding. Sources: `contracts/Market.sol`, immutable fields; `contracts/actions/ActionBase.sol`, constructor; `examples/market/ReservedSwitchConsumer.sol`, constructor; `test/market/Integration.t.sol`, explicit new module and new core adoption cases.

Presentation is immutably bound through `IAddressArtwork.svg(address)`. Reprise depends only on the account address; `reprise-neutral-solidity-v1` is distinct from economic protocol `1.0.0`. Completed and expired descriptions distinguish historical receipt ownership from live capability. The normal renderer is bounded by gas and return bytes, and structural fallback depends only on core state. No artwork or handoff file was modified. Sources: `contracts/metadata/ActionsRenderer.sol`; `contracts/ActionMetadata.sol`; `contracts/Market.sol`, `tokenURI`, `defaultURI`; `periphery/RepriseRenderer.sol`.

I independently derived these interface IDs from inspected signatures using the local `cast sig` command and XOR, and checked the manifest fields that declare them:

| Interface | ID |
| --- | --- |
| `IMarket` | `0x0a75cc48` |
| `IActionModule` | `0x233e32a7` |
| `IActionRoyalty` | `0xb4ac553a` |
| `IReservedActionTarget` | `0x970c9f06` |
| `IReservedActionConsent` | `0x8d50a6cf` |
| `IReservedActionDiscovery` | `0xa8cad38a` |

The exact strings `market.nft-delivery.config.1`, `market.nft-bid.config.1`, and `market.reserved-operation.config.1` hash to the manifest's schema values. Deployment salt `market.actions.1.0.0` hashes to `0xf00f257a0a177371bb122fd8db9afc65f8a8c35847066fe48917e65994d9f611`. Environment names are `MARKET_FEE_RECIPIENT` and `MARKET_SOURCE_REVISION`. The manifest correctly distinguishes declared account and module interface version labels from derived ERC165 IDs and ABI fingerprints. The source revision input is a provenance claim whose syntax alone is insufficient; current deployment documentation acknowledges that limit. Sources: `script/market/Deploy.s.sol`; `docs/market/DEPLOYMENT.md`; `interface-check.json`.

## Reproducibility and actual validation

### Checks executed by this lane

I ran read only Git identity, diff, status, dependency identity, and file inspection commands in the economics checkout. The decisive identity commands were `git rev-parse HEAD HEAD^{tree} 58a03e808a9b6e256af3f72f6f89f3083e8f51d1^{tree}`, `git status --short`, `git diff --name-status 58a03e808a9b6e256af3f72f6f89f3083e8f51d1 0a33221f986c96d1e70847baf6399226d17fecc5`, and separate `git -C` HEAD and status commands for each dependency. I directly queried the supplied Forge and Solidity binaries with `--version`. No source or history mutation occurred.

I inspected the complete `script/market/release_evidence.py` recipe and `docs/market/REPRODUCIBILITY.md`. I then ran independent Python standard library checks, rather than assuming a published verification result proves its own contents. These checked gzip decompression, canonical JSON bytes, both exact input hashes, complete source key agreement, every compiler content hash, every original repository hash, frozen Git bytes, dependency pins, allowed test preprocessing, complete tracked root coverage, and the portable envelope digest. The result is `archive-check.json`.

There are exactly 189 compiler inputs: 184 repository files and five Foundry generated files. Three repository tests differ in compiler input bytes: `test/market/Integration.t.sol`, `test/market/Modules.t.sol`, and `test/market/RepriseMetadata.t.sol`. All three have recorded source edits; production and script bytes remain exact repository bytes. The distinct input identities are:

| Identity | SHA256 |
| --- | --- |
| Canonical standard JSON input | `771c873267bcda9d479980af72d8c57a1f8597fe722f09e8d948f51e4ba06cdc` |
| Exact original Forge envelope | `b306c1b7833d461f00f814ba854497c517fce24fe7e1c0e6ec086566b4973bd4` |
| Portable compiler envelope | `c4508c98e16f555ef064894b648d9d5ec835df20fcfce7afa2d6f7eb0157c65e` |

The original Forge envelope includes host context fields `allowPaths`, `basePath`, `includePaths`, and `version`. Those are distinct from the compiler standard input's `language`, `sources`, and `settings`. Matching compiler content does not require the host path or build ID to match. Source bytes and compiler input bytes are explicitly separated in the inventory.

After the clean build completed in the validation lane, I independently read its single coherent `out/build-info/bd69d33b74319960.json`. Its SHA256 is `33ecdb28163f077cfef68ecb69bb9fc678ba738163d867ade0c881fdf8fe5bed`. Its entire standard compiler input equals the archive, and its source edit inventory equals the record. I independently hashed creation bytes, runtime templates, and ABIs for all ten source qualified artifact selections. ABI hashing used `market-abi-entries-1`: only outer declaration entries were sorted; nested parameter and tuple order was preserved. All matched.

I also independently reconstructed the six CREATE2 component addresses, the relay and implementation constructor CREATE addresses at nonces 1 and 2, and all eight deployed runtime hashes after patching compiler immutable references by exact source, declaring contract, and variable identity. These matched the local manifest. The account implementation scan excluded CBOR metadata and skipped PUSH data; neither `DELEGATECALL` nor `SELFDESTRUCT` appeared as an executable opcode. Results are in `fresh-artifact-check.json`. This is artifact analysis of a coordinated build, not a build or deployment executed by this lane.

### Coordinated executions inspected

The independent validation lane ran the following from its isolated checkout, with the pinned binaries:

```text
forge build --force --build-info --sizes --use /workspace/scratch/246ae0077e80/market-tools/solc-0.8.30 --offline
python3 script/market/release_evidence.py verify --build-info out/build-info/bd69d33b74319960.json --source-revision 58a03e808a9b6e256af3f72f6f89f3083e8f51d1 --solc /workspace/scratch/246ae0077e80/market-tools/solc-0.8.30 --forge /workspace/scratch/246ae0077e80/market-tools/forge --cast /workspace/scratch/246ae0077e80/market-tools/cast --manifest docs/market/verification/local-deployment.json
```

Both exited zero. The verifier matched ten artifacts, eight addresses, and eight bound runtime hashes. It intentionally did not request equality of host specific `exactRun` fields. The build's compiler input equality and artifact equality were separately corroborated by this lane's calculations described above. Sources: `../closure/build-command.json`, `../closure/verify-fresh-build-command.json`, `../closure/verify-fresh-build.log`.

The validation lane also ran `forge test` with `--match-path test/market/*.t.sol`, an explicit selected test name expression, `--offline`, and the pinned `--use` compiler. The exact 24 name expression and command are preserved in `../closure/selected-tests-command.json`. I inspected that command and `../closure/selected-tests.log`; compilation was skipped because the clean build was already current. This lane requested these five inspected ordinary tests, all of which passed:

1. `CoreTest.testPlainBuyDoesNotTreatPurchaseAsBacking`
2. `CoreTest.testCombinedNumericBudgetAndOriginalActor`
3. `ModulesTest.testBidPartialAndFinalFillsAllocateCreditsAndUpdateIndex`
4. `IntegrationTest.testContractDiscoversBuysAndExecutesNonTokenActionOnChain`
5. `IntegrationTest.testReservedExecutionReturnsTheTargetsAbiEncodedBytes`

The overall coordinated selection passed 24 tests across seven suites with zero failures and zero skips. It additionally exercised receipt rights, supported independent account composition, delivery cleanup, reservation consent and scope reuse, payable target support, relay destination admission, and expiry metadata. This report does not represent that selection as a full suite rerun or as this lane's own execution.

### Size and deployment coherence

The fresh artifact comparison establishes an 18,579 byte Market runtime and 36,023 byte initcode including its constructor argument, with a 15,655 byte account implementation runtime. Reprise is 18,860 runtime bytes. All ten selected artifacts meet the recorded runtime and complete initcode limits. This supports the present physical factory and ledger merge; it does not establish a gas saving against a different architecture. Source: `fresh-artifact-check.json` and `docs/market/verification/release-build.json`.

`Deploy.s.sol` was reviewed, not executed. It derives the immutable deployment graph, verifies bindings, and emits a script manifest after its broadcast scope. `LocalLifecycle.s.sol` and `Measure.s.sol` were also reviewed, not run. Their local fixture behavior and assertions are consistent with the source model. No local manifest is treated as public deployment evidence, and no gas number from a test harness is treated as a wallet fee estimate.

## Code clarity and assurance limits

Public role names are generally precise. `tokenOwner`, `controller`, `closingHolder`, `resolvedEthRecoveryBeneficiary`, `creditOf`, `suppliedValue`, and `availableCapital` distinguish economic rights and units. Monetary values are native currency wei; fee values are basis points; times are timestamps; execution capacity is a count. `Purchased.refundCredit`, `Credited`, `CreditWithdrawn`, and `ReservationCleanup` make settlement and observations distinguishable from direct payment or a newly caused target transition. The raw reserved result encoding is expressly documented and covered by the inspected ordinary test. Sources: `contracts/MarketTypes.sol`; `contracts/ActionAccount.sol`, events; `contracts/actions/ReservedAction.sol`, execution and cleanup NatSpec.

I found no TODO, FIXME, or temporary implementation note in the canonical production, example, or current script search. Shared module authentication repeats some canonical reads across the guard and phase helpers, but the repetition makes each helper's assumptions local and did not reveal contradictory authority. `ActionMetadata` avoids duplicate lifecycle descriptions across normal and fallback output. Full source qualified artifact selection remains necessary because legacy names coexist. The stale specification phrases are identified in ECO I02 rather than interpreted as unresolved implementation choices.

The accounting sequence invariant is useful but limited: it models one account, four beneficiaries, HolderAtClose recovery, no deadline, no native policy deductions, and eight valid operation selectors. It checks individual credits, total liabilities, capital, owner, terminal state, commitment stability, and cleared context. It does not exercise combined execution budgets, expiry, arbitrary external calls, first party module capacity, reservation bookkeeping, or every fixed beneficiary arrangement in one stateful model. Focused tests cover several of those separately. I inspected the invariant but did not execute it or claim that it proves the whole architecture. Source: `test/market/Invariant.t.sol`.

The following remain external assumptions or assurance limitations, not confirmed defects:

1. Collections and targets must expose truthful state and support the documented transfer, consent, and query behavior. Runtime hashes alone cannot constrain mutable storage, proxies, or dependencies.
2. Bound gas and return limits can reject unusual legitimate integrations. The account's operation call is authority and capital bounded but has no universal target gas or return byte cap.
3. Recipient contracts must be able to manage tokens and exercise their own withdrawal authority. Passive receipt does not create a universal recovery path. Permanently inaccessible beneficiaries remain inaccessible.
4. Perpetual reservations, resource transfers with outstanding grants, cross generation capability wrapping, and custody cycles require explicit application semantics.
5. The selected ordinary tests and source review do not establish all reachable sequences, all numeric inputs, all future modules, or real chain compatibility. The small price fuzz expectation is not an independent mathematical oracle, as noted in ECO I01.
6. Artwork integration and preservation were reviewed without redesign. I did not regenerate the reference corpora, rerun all artwork parity or fuzz tests, or establish parity for every possible address.
7. No live RPC, chain fork, signing, broadcasting, deployment script, exploit code, vulnerability reproduction, or external service interaction was performed. No production source or Git history was modified. Prior findings remain unread at this report's freeze.

The provisional concerns about external code mutability, same Market composition restrictions, cleanup liveness, and source revision provenance were resolved as explicitly documented boundaries after reading the permitted current documents. The two informational findings above are the remaining concrete clarity recommendations from this independent assessment.

## Appendix: Exact source and import closure

The inventories below identify the exact files whose hashes are recorded in `source-scope.json`. Project roots were read in full; dependency review followed the used implementation and interface paths as described in the scope section. Test inspection is separately identified above and is not implied by this production closure list.

### Production and integration roots

```text
contracts/ActionAccount.sol
contracts/ActionMetadata.sol
contracts/BoundedCall.sol
contracts/IActionModule.sol
contracts/IMarket.sol
contracts/Market.sol
contracts/MarketTypes.sol
contracts/PayoutRelay.sol
contracts/actions/ActionBase.sol
contracts/actions/NFTBidAction.sol
contracts/actions/NFTDeliveryAction.sol
contracts/actions/NFTTradeBase.sol
contracts/actions/ReservedAction.sol
contracts/metadata/ActionsRenderer.sol
contracts/metadata/IAddressArtwork.sol
contracts/reservations/IReservedActionConsent.sol
contracts/reservations/IReservedActionDiscovery.sol
contracts/reservations/IReservedActionTarget.sol
contracts/reservations/ReservedActionTarget.sol
examples/market/ReservedSwitchConsumer.sol
examples/market/ReservedSwitchboard.sol
periphery/RepriseRenderer.sol
scores/ScoreRenderer.sol
```

### Transitive production library dependencies

```text
lib/openzeppelin-contracts/contracts/interfaces/IERC2981.sol
lib/openzeppelin-contracts/contracts/interfaces/draft-IERC6093.sol
lib/openzeppelin-contracts/contracts/proxy/Clones.sol
lib/openzeppelin-contracts/contracts/token/ERC1155/IERC1155Receiver.sol
lib/openzeppelin-contracts/contracts/token/ERC721/ERC721.sol
lib/openzeppelin-contracts/contracts/token/ERC721/IERC721.sol
lib/openzeppelin-contracts/contracts/token/ERC721/IERC721Receiver.sol
lib/openzeppelin-contracts/contracts/token/ERC721/extensions/IERC721Metadata.sol
lib/openzeppelin-contracts/contracts/token/ERC721/utils/ERC721Utils.sol
lib/openzeppelin-contracts/contracts/utils/Base64.sol
lib/openzeppelin-contracts/contracts/utils/Bytes.sol
lib/openzeppelin-contracts/contracts/utils/Context.sol
lib/openzeppelin-contracts/contracts/utils/Create2.sol
lib/openzeppelin-contracts/contracts/utils/Errors.sol
lib/openzeppelin-contracts/contracts/utils/LowLevelCall.sol
lib/openzeppelin-contracts/contracts/utils/Panic.sol
lib/openzeppelin-contracts/contracts/utils/Strings.sol
lib/openzeppelin-contracts/contracts/utils/introspection/ERC165.sol
lib/openzeppelin-contracts/contracts/utils/introspection/IERC165.sol
lib/openzeppelin-contracts/contracts/utils/math/Math.sol
lib/openzeppelin-contracts/contracts/utils/math/SafeCast.sol
lib/openzeppelin-contracts/contracts/utils/math/SignedMath.sol
```

### Additional Solidity script graph

```text
lib/forge-std/src/Base.sol
lib/forge-std/src/Script.sol
lib/forge-std/src/StdChains.sol
lib/forge-std/src/StdCheats.sol
lib/forge-std/src/StdConstants.sol
lib/forge-std/src/StdJson.sol
lib/forge-std/src/StdMath.sol
lib/forge-std/src/StdStorage.sol
lib/forge-std/src/StdStyle.sol
lib/forge-std/src/StdUtils.sol
lib/forge-std/src/Vm.sol
lib/forge-std/src/console.sol
lib/forge-std/src/console2.sol
lib/forge-std/src/interfaces/IMulticall3.sol
lib/forge-std/src/safeconsole.sol
lib/openzeppelin-contracts/contracts/token/ERC721/extensions/ERC721Royalty.sol
lib/openzeppelin-contracts/contracts/token/common/ERC2981.sol
script/market/Deploy.s.sol
script/market/LocalLifecycle.s.sol
script/market/Measure.s.sol
```

The remaining current script, `script/market/release_evidence.py`, was read in full after the source model freeze. The current `foundry.toml`, `.gitmodules`, root `CLAUDE.md`, and relevant pinned library instructions were also inspected.
