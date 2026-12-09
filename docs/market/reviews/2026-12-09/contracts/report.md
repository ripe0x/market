# Market 1.0.0 independent contracts review

Date: December 9, 2026.

## Conclusion

I found no material contradiction in the reviewed core authority, accounting, lifecycle, or first party integration rules. No Critical, High, Medium, or Low severity finding was established. Three informational observations concern documentation and test coverage. They do not demonstrate a runtime defect.

This is a fresh context AI source review, not an audit performed by an independent third party audit firm or approval for production. Confidence in the specific observations below is separate from severity. Source inspection and passing selected checks cannot establish the absence of defects.

## Exact reviewed identity and scope

| Item | Independently verified value |
| --- | --- |
| Audit commit | `0a33221f986c96d1e70847baf6399226d17fecc5` |
| Audit root tree | `d3d72324501779c24397284e60a0421d9c682c87` |
| Implementation source commit | `58a03e808a9b6e256af3f72f6f89f3083e8f51d1` |
| Implementation root tree | `b8764717da16c512148ad2c7a73b45b131d181b7` |
| OpenZeppelin actual HEAD | `cab19933c33c2ad1d4c7a84864a3601dddfd16f3` |
| forge std actual HEAD | `f3dae6e6ee381f25eb6a246f7da9b85c91a68219` |
| Tools | Foundry 1.10.1; Solidity `0.8.30+commit.73712a01` |
| Compilation | Prague; optimizer enabled, 200 runs; via IR |

The isolated checkout and dependency working trees were clean. Compiled source, configuration, dependency pins, and the release evidence recipe agreed between the implementation source and audit snapshot.

The source assessment covered all 19 Solidity files under `contracts/`, both `examples/market/` integrations, all three Solidity scripts and the Python evidence recipe under `script/market/`, the deployed `periphery/RepriseRenderer.sol`, and optional `scores/ScoreRenderer.sol` compatibility. The canonical reservation interface was reviewed at `contracts/reservations/IReservedActionTarget.sol`. Relevant OpenZeppelin implementations and imported support code were followed through the deployed call paths. All files under `test/market/` were subsequently read. Historical contracts with identical names were excluded from semantic review; artifacts were selected by complete source and contract identity.

### Independence record

Production source, imports, configuration, and repository instructions were read before tests or current technical documentation. The provisional model was then saved as `source-model.md`, SHA256 `2ffd72ac8ef28fd3de15ef18a50fa150e38d66054f5b9818c1fce5fa4fee64c3`, and preserved unchanged.

Only afterward were current specification, module, security, deployment, and reproducibility documents inspected. Prior findings, closure reports, STATUS, decisions, history, archived reports, and peer conclusions were not read. Unavoidable exposure comprised restricted filenames in Git difference listings, general references to earlier work in permitted documents, and historical test names and short compiler warning excerpts in the expressly authorized fresh build log. These conveyed no prior finding conclusions.

## Independent system and trust model

Market combines the immutable factory, provenance registry, and ERC721 ownership ledger. Each canonical account has fixed issuer, module identity and runtime hash, policies, deadline, configuration, and implementation. Registration authenticates activation callbacks; it does not imply that activation has finished. Minting occurs after activation and before the final transition to Active. All ownership updates pass through the same ledger gate and account hook. [R1]

The account phase and pending transition fields constrain module authority. Modules may make ordinary account calls during activation and execution, and zero value calls during terminal cleanup. They can allocate credits only during execution. Core acquisition and closure endpoints require canonical membership and the exact pending transition. First party callback authentication independently checks the expected Market, module binding, phase, actor, value, input, configuration, and established terms. The callback guard is keyed by authenticated account, preserving composition between separate accounts. [R1, R2]

The accounting relation is `availableCapital = balance - totalCredits - reservedBudget`. Acquisition reserves the entire incoming payment before external reads. Price, deductions, and refund become credits; only the explicit execution allocation becomes capital in a combined purchase. Payout counts and return data are bounded, positive beneficiaries are validated, and seller proceeds are checked before overlapping beneficiaries are aggregated. Withdrawals debit liabilities before payment through the relay, with transaction rollback on failure. [R3]

Closure freezes recovery rights and the closing holder. Completion retains a transferable receipt; cancellation and finalized expiry burn ownership. Later receipt ownership confers neither execution authority nor existing credits or frozen recovery rights. Module failure does not prevent permitted cancellation, expiry finalization, or ETH withdrawal. Module dependent asset cleanup remains separate. [R4]

NFT delivery checks issuer custody at activation and recipient custody after transfer. Bid fills check seller ownership, funding, proceeds, capacity, and final delivery, allocating payment before the external transfer. Bid position resale intentionally does not certify funding or remaining execution capacity. Reservation execution checks the committed grant before and after calling the target; the helper separates resource authorization from exact executor consent. The consumer example additionally checks the actual requested resource outcome. [R5, R6]

These guarantees depend on accepted modules and external contracts behaving according to their inspected semantics. Code hashes do not freeze proxy storage, royalty policies, or target dependencies. A reservation state reported by an arbitrary target cannot independently prove an arbitrary business outcome. Bounded royalty, ownership, and discovery reads can reject expensive or incompatible integrations. Passive token receipt does not create a universal recovery facility. These are explicit integration boundaries, not demonstrated core defects. [R5, R6, R7]

## Informational observations

### IC1. Canonical interfaces omit important semantic documentation

**Severity:** Informational. **Confidence:** High for the documentation gap.

`IActionModule.sol` defines callbacks and payout results with almost no NatSpec; `MarketTypes.sol` defines commitment, offer, limit, and payout fields without field documentation. Security relevant meaning is distributed across implementations and prose. Examples include the authenticated actor, supplied execution value versus total account capital, exclusive account deadlines versus inclusive buyer deadlines, and payout limits. [R8]

**Affected property and assumptions:** Correct integration by a future module author who relies primarily on generated interface documentation. The current first party modules supply the missing checks, so no present authorization bypass is established.

**Remedy:** Add concise NatSpec describing authority, units, zero conventions, deadline boundaries, callback phases, and result semantics, with references to canonical enforcement constants.

**Ordinary verification property:** Generated interface documentation should describe those semantics consistently with `ActionBase` and `ActionAccount`, while preserving every ABI selector and tuple field order.

### IC2. The release specification retains provisional ABI language

**Severity:** Informational. **Confidence:** High.

The specification identifies itself as required behavior for release 1.0.0, yet says creation names and packing may change before freezing, describes the purchase interface as illustrative, and calls the module interface a sketch awaiting final encodings. [R9]

**Affected property and assumptions:** A reader using the specification as the release contract may be uncertain which declarations are frozen. No actual ABI mismatch was established; independently checked artifacts and schemas agreed.

**Remedy:** Mark these sections as descriptions of the frozen release and link the canonical Solidity declarations. Clearly identify any intentionally conceptual material.

**Ordinary verification property:** Every interface described as current should match the pinned declarations and recorded ABI fingerprint; prospective designs should be explicitly separated.

### IC3. Arithmetic and stateful coverage is narrower than the exposed parameter space

**Severity:** Informational. **Confidence:** High for the coverage observation; no implementation failure established.

The bid price fuzz test computes its expected value using the same branch formula and `Math.mulDiv` primitive as production. It samples `uint96` prices and a fixed positive duration, while production accepts `uint256` prices and permits zero duration. The independent accounting sequence is valuable but models one account, one probe module, four participants, no deadline, and holder recovery. [R10]

**Affected property and assumptions:** Future arithmetic or lifecycle regressions outside those tested domains could escape that particular oracle or sequence. Existing unit and integration tests provide additional coverage; this observation does not claim they are absent.

**Remedy:** Add independent mathematical properties for bounds, monotonicity, endpoint behavior, zero duration, and full width prices. Extend ordinary state models only where needed for first party partial fills, expiry, and fixed recovery.

**Ordinary verification property:** Price remains within endpoint bounds with specified rounding; zero duration uses the end price at its start; modeled credits, capital, capacity, and frozen entitlements agree after supported lifecycle sequences.

## Code quality assessment

The separation between ledger, account, module authentication, economic modules, reservation helper, and presentation makes authority review tractable. Names such as `reservedBudget`, `closingHolder`, and `suppliedValue` distinguish materially different concepts. Comments around acquisition reservation, callback isolation, receipt rights, and target code hashes explain important decisions. Repeated checks at core, account, and module boundaries serve different callers and should not be removed merely as duplication. No TODO, FIXME, XXX, or HACK marker was found in the searched production, example, deployment, and artwork scope.

The compact interface documentation and provisional specification wording are the main clarity weaknesses. Assembly is localized to bounded return handling, immutable argument reads, transient guards, and rendering helpers. Artwork compatibility was inspected, but visual equivalence across all possible addresses was not established.

## Checks and attribution

I executed local Git identity and cleanliness checks, tool version and compiler binary hash checks, source searches, and `independent-evidence-check.py`. The resulting `independent-checks.json` has SHA256 `0409972a41f03d18511588fba830f6cc7dc616502d23fa6ecbd04fcdead046dc`.

That independent checker verified:

1. Canonical compiler and Forge archives, their exact recorded hashes, their agreement, and equality of the fresh compiler input with the archive.
2. All 189 compiler source fingerprints against the inventory, including 184 repository sources, five generated helpers, and three preprocessed tests. Repository bytes were checked against frozen Git objects and actual dependency pins.
3. Ten source qualified ABI, creation bytecode, runtime template, and size records against the coherent fresh compiler output, including complete constructor argument lengths and metadata compilation targets.
4. The three common interface IDs and module schema hashes. IDs were `0x0a75cc48`, `0x233e32a7`, and `0xb4ac553a` for Market, module, and royalty interfaces respectively.
5. No DELEGATECALL or SELFDESTRUCT opcode in the account implementation after excluding metadata and PUSH data. This does not characterize arbitrary modules or the proxy forwarding mechanism.

The portable compiler input SHA256 was `c4508c98e16f555ef064894b648d9d5ec835df20fcfce7afa2d6f7eb0157c65e`. The standard input hash was `771c873267bcda9d479980af72d8c57a1f8597fe722f09e8d948f51e4ba06cdc`. Only `allowPaths`, `basePath`, and `includePaths` differed between archived and fresh Forge envelopes.

The coordinated validation lane, not this reviewer, executed the clean offline build using `forge build --force --build-info --sizes --use <pinned-solc> --offline`. Its build ID was `bd69d33b74319960`. I independently checked its authorized compiler output. That lane also ran the release verifier, matching ten artifacts, eight derived addresses, and eight bound runtime hashes, and executed exactly 24 inspected ordinary tests across seven suites: 24 passed, zero failed, zero skipped. All seven tests requested by this reviewer were included. I inspected only its authorized execution records and compiler evidence, not its conclusions. No Solidity tests were executed by this reviewer, and no full suite result is claimed.

## Limits

No deployment script, live RPC, fork, signing, broadcast, or external service was used. No exploit or vulnerability reproduction code was written or executed. No tracked source or history was modified. The local deployment manifest remains local evidence. Public addresses, live runtime state, signer configuration, operational readiness, and arbitrary external integrations were not verified. Dependency code was followed as used, without claiming an exhaustive audit of either dependency project. This report is complete and frozen before any comparison with earlier findings or peer reports.

## Source references

References identify the frozen audit snapshot above; each line locates the relevant declaration or section.

| Reference | Repository locations |
| --- | --- |
| R1 | `contracts/Market.sol:80`, `:139`, `:151`, `:171`; `contracts/ActionAccount.sol:193`, `:229` |
| R2 | `contracts/ActionAccount.sol:329`, `:342`, `:357`; `contracts/actions/ActionBase.sol:30`, `:70`, `:76`, `:86`, `:99` |
| R3 | `contracts/ActionAccount.sol:184`, `:446`, `:482`, `:542`, `:556`; `contracts/PayoutRelay.sol:10` |
| R4 | `contracts/ActionAccount.sol:311`, `:320`, `:371`, `:511`, `:527`; `contracts/Market.sol:151` |
| R5 | `contracts/actions/NFTDeliveryAction.sol:80`, `:117`, `:136`, `:185`; `contracts/actions/NFTBidAction.sol:147`, `:203`, `:229`; `docs/market/MODULES.md:20` |
| R6 | `contracts/actions/ReservedAction.sol:127`, `:150`, `:176`; `contracts/reservations/ReservedActionTarget.sol:39`, `:57`, `:94`, `:113`; `examples/market/ReservedSwitchConsumer.sol:36` |
| R7 | `contracts/actions/ReservedAction.sol:13`; `contracts/actions/NFTTradeBase.sol:18`, `:60`, `:95`; `contracts/BoundedCall.sol:6`; `contracts/ActionAccount.sol:413`; `contracts/Market.sol:235` |
| R8 | `contracts/IActionModule.sol:6`; `contracts/MarketTypes.sol:29`; `contracts/ActionAccount.sol:47`, `:174`, `:495` |
| R9 | `docs/market/SPEC.md:7`, `:150`, `:342`, `:481` |
| R10 | `test/market/Modules.t.sol:980`; `contracts/actions/NFTBidAction.sol:19`, `:203`; `test/market/Invariant.t.sol:19`, `:44`, `:172`, `:190` |
