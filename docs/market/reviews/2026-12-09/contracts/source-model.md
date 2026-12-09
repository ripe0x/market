# Independent provisional source model

Date: 2026-12-09

This is the initial source model of a fresh context AI reviewer. It records independent understanding before opening tests, current technical documentation, release evidence, or earlier review findings. It is not an audit firm opinion or production approval. The coordinator assigned one separate lane to the complete clean build and release evidence validation. This reviewer has not used that lane's results.

## Identity and reading boundary

Repository: ripe0x/market.

Audit snapshot: `0a33221f986c96d1e70847baf6399226d17fecc5`.

Audit root tree: `d3d72324501779c24397284e60a0421d9c682c87`.

Implementation source commit: `58a03e808a9b6e256af3f72f6f89f3083e8f51d1`.

Implementation root tree: `b8764717da16c512148ad2c7a73b45b131d181b7`.

The assigned isolated checkout reports the expected HEAD and trees, with no output from `git status --short`. OpenZeppelin HEAD is `cab19933c33c2ad1d4c7a84864a3601dddfd16f3`; forge std HEAD is `f3dae6e6ee381f25eb6a246f7da9b85c91a68219`. The diff from the implementation commit to the audit snapshot is confined to documentation and verification evidence; no Solidity or build configuration changed. The names of restricted files appeared in that diff, but their contents have not been opened.

The current assignment and repository `CLAUDE.md` were read. Its generic direction to read status and decisions was deferred under the assignment's specific independent reading order. No ancestor AGENTS.md file was found by the explicit ancestor checks. No tests or technical docs have been read at this checkpoint. No prior review, remediation, closure, history, validation logs, or sibling outputs have been read.

Source inspected: all Solidity under `contracts/`, both `examples/market/` files, all three Solidity scripts under `script/market/`, the complete `periphery/RepriseRenderer.sol`, and optional `scores/ScoreRenderer.sol`. The release evidence Python recipe remains deferred until after this record. Imported OpenZeppelin interfaces, clone implementation, ERC721 state changes and receiver hook, relevant encoding and arithmetic implementations, and imported script runtime declarations were followed. Unused library functions are dependency context, not separately assessed full library products.

Configuration specifies `contracts` as source, Solidity 0.8.30, Prague, optimizer 200, via IR, and explicit remappings with auto detection disabled. The provisional source read has not compiled or executed contracts.

## Component and authority model

### Market

`contracts/Market.sol:Market` is the immutable canonical factory and ERC721 ownership ledger. It deploys its fixed `ActionAccount` implementation and `PayoutRelay` in its constructor. Optional renderer identity is immutable. There is no kernel administrator, fee switch, upgrade endpoint, or global execution lock.

Creation derives issuer from the immediate caller and writes issuer, module, initial module runtime hash, deadline, execution policy, cancellation policy, ETH recovery policy, and complete config into clone code. A zero initial owner means the issuer. The owner may differ from the issuer for a gift, but creation with an initial ask requires the issuer to remain the initial owner. Clone registration occurs before activation so modules can authenticate setup callbacks. Minting occurs after the module returns and before activation becomes active. No receiver hook is invoked on mint.

Every token ID is the numeric clone address and canonical membership is permanent. A token can burn without losing account provenance. Ordinary ERC721 transfer authorization comes from the pinned OpenZeppelin ERC721 implementation. The overridden single update path checks the account phase and lifecycle, rejects account self custody and the payout relay, and invokes the account ownership hook before a safe transfer receiver hook.

The two privileged ledger endpoints are authenticated by canonical caller membership and exact transient pending context. `coreTransfer` accepts only the acquisition's recorded seller and recipient. `finalizeAccount` accepts only the terminal transition's recorded closing holder. Completion keeps a receipt. Cancellation and expiry burn the token.

### ActionAccount

`contracts/ActionAccount.sol:ActionAccount` owns assets and a persistent credit ledger. Its clone points to an implementation deployed by its Market. Constants match the pinned clone's 45 byte runtime prefix and the 103 byte fixed argument layout. Argument access checks that execution is not on the standalone implementation; canonical membership is checked by modules and privileged Market entrypoints, not by this implementation guard alone.

Persistent state is None, Active, Completed, Canceled, or Expired. Transient phase is Idle, Activating, Acquiring, Executing, Releasing, Withdrawing, or Finalizing. Each account has its own phase. Actor, supplied value, input hash, activation owner and value, pending transfer parties, and acquisition budget are transaction context, not permanent authority.

Only the current active controller can set an ask or cancel, when cancellation is permitted. ERC721 token approvals do not authorize execution, cancellation, or arbitrary account calls. An OwnerOnly action authenticates its controller before execution. A ModuleControlled action delegates actor eligibility to its immutable module. Anyone can finalize an elapsed expiry and trigger terminal module cleanup. Cleanup destination authority belongs to module policy, separately from ETH recovery.

Only the configured module can use `call` during activation, execution, or release. During release it cannot send ETH. Only execution permits `credit`. These are ordinary calls; no arbitrary delegatecall or mutable implementation is exposed. The module can manage supported nonnative assets and unallocated capital within its allowed phase. This is meaningful module trust, not a promise that any module is harmless.

All native sales reserve the entire incoming payment before the first external owner or policy read. A bounded static module policy returns at most eight payouts. Each positive payout and seller net must fit the sale price, and net must meet the seller's minimum. The incoming price and overpayment become beneficiary credits. Only the explicitly designated execution value becomes capital for a combined purchase and execution. The buyer is the immediate caller and receives the ownership token directly without a receiver hook.

Offer hashes include the chain, Market, account, seller, price, expiry, seller minimum, ownership epoch, revision, and seller terms. Ownership changes and executions invalidate the previous offer. An execution that leaves the action active still invalidates its ask. Offer expiry is exclusive; the buyer validity limit is inclusive in the implementation.

Closure freezes the token holder and resolved ETH recovery beneficiary. Subsequent transfer of a completed receipt cannot change credits or those frozen rights. Terminal ETH recovery excludes all credits and is independent of whether module release succeeds. Credit owners can choose their payout recipient. Anyone can trigger payment to the recorded beneficiary itself. The relay prevents a payout recipient from receiving the account's execution identity.

### Shared module authentication

`ActionBase` binds one Market immutably. It first checks registry membership and account module binding, then derives a per account callback guard in transient storage. Activation authenticates issuer, phase, immutable config, activation owner and value. Execution and release authenticate phase, actor, value, input hash, config and activation terms. A second account may use the same module concurrently, while the same account cannot enter its callback again.

### NFT delivery

`NFTDeliveryAction` uses OwnerOnly execution and requires cancellation plus holder at close ETH recovery. Activation moves exactly the issuer's configured NFT through the module's token approval and verifies account custody. Execution requires zero supplied ETH and a specified recipient, transfers the configured NFT from the account, and verifies reported ownership afterwards. The current Market's live action token cannot back delivery; completed receipts are allowed. Native ownership sales require present custody and apply immutable module fees plus current collection royalty, bounded by seller terms and the account's seller minimum. Delivery itself has no charge. Terminal cleanup returns any remaining or later returned configured NFT to the frozen closing holder, who may redirect it.

### NFT bids

`NFTBidAction` uses ModuleControlled execution and the same cancellation and ETH recovery policies. It commits a collection, exact token or any token scope, time schedule, and maximum execution count. The action may begin underfunded and later receive capital. Prices clamp at schedule endpoints and interpolate with full precision multiplication and division. The current Market's action collection is excluded.

A seller must currently own the token and approve the module. Supplied ETH is zero. The module verifies eligibility, schedule start, capacity, reported ownership, available capital, minimum seller proceeds and payout recipients. It consumes capacity and allocates the entire price as credits before token transfer. Reported post transfer ownership must be the current controller, who must differ from the seller. Completion occurs on the last capacity unit. Position resale itself has no module payouts.

Discovery stores candidates by committed scope. Pagination is bounded and revision checked. Candidates can be underfunded or future dated. Irreversible closure or elapsed expiry permits pruning. The discovery list is not a present fillability guarantee and should not be interpreted as one during activation.

### Reserved operations

`ReservedAction` supports both access policies. Config commits target, operation bytes, price and target call value. Activation makes the account approve an exact reservation request, then makes the module reserve as the issuer's authorized operator. It verifies the exact operation hash, deadline, value and Reserved state, and records target runtime hash. Execution requires exactly the configured price, forwards exactly targetValue through the account's identity, and verifies the same reservation is now Consumed. The remainder credits issuer for OwnerOnly or current controller for ModuleControlled. Its native resale policy is zero deduction but verifies current reservation and target code.

The canonical execution interface is `contracts/reservations/IReservedActionTarget.sol`, not the historical root copy. Consent and discovery are separate interfaces. The generic helper requires executor consent and inheritor supplied resource authorization, permits only one reservation per executor ever, and only one live reservation per scope. Consumption records terminal state before calling the application operation. Release is idempotent and cannot clear a newer executor's scope pointer. An elapsed pointer may remain stale. A perpetual reservation can remain indefinitely if its executor does not act, as the source explicitly states.

`ReservedSwitchboard` authorizes a resource owner or approved operator, commits a canonical resource and boolean operation, requires zero target payment, and allows reservation rights to survive resource ownership changes. It delegates no authority to Market. `ReservedSwitchConsumer` checks canonical account identity, bound module, OwnerOnly policy, target and exact desired operation, then acquires and exercises atomically with exact total payment. It also checks the resulting resource state. It retains the receipt and records the initiating caller for residual ETH recovery.

### Presentation and deployment

The metadata adapter reads account facts and an immutable artwork `svg(address)` interface. Market bounds renderer call gas and returned data and falls back to structural metadata. Presentation has no execution or accounting authority. Reprise is the default pure address mapping with identity `reprise-neutral-solidity-v1`; Score is compatible optional presentation, not a default deployed collection.

The deployment script derives source qualified init code, a release salt `market.actions.1.0.0`, the default deterministic deployer, and a dependency ordered address graph. It deploys or reuses contracts and checks immutable bindings, schemas and interface advertisements. Its source revision input is validated syntactically, not proved by the EVM. Compiler settings in its manifest are literals and require independent reproducibility checks. Merely reading this script provides no evidence of a public deployment. The other scripts are local lifecycle and measurement harnesses. No scripts have been executed.

## Protected properties and assumptions

1. Canonical membership only arises from atomic factory creation; failed activation must roll back registration, clone creation, minted token, and effects.
2. Only the issuer's genuine callback may use standing approvals during activation. User supplied callback arguments alone confer no authority.
3. Ownership changes, account closure, and same account phase changes cannot occur in an incompatible callback context.
4. ETH balance is at least totalCredits plus reservedBudget. Available capital is exactly the remainder. Module spending and new credits cannot consume older credits or purchase funds.
5. For a successful native sale, module payouts plus seller credit equal price; buyer refund plus price plus execution budget equal supplied purchase value.
6. Frozen entitlements and existing credits do not transfer with a historical receipt. Account provenance survives burns.
7. NFT settlement verifies the external collection's reported custody both before and after the relevant move. This does not prove honesty of the collection or immutability of its implementation.
8. Reservation success verifies the target's reported exact grant and terminal state. A Consumed flag alone is not proof of an arbitrary application's promised effect; the target owns that effect. The example consumer adds a specific observed outcome check.
9. Codehash pins module or target runtime bytes but cannot freeze proxy implementation slots, external dependencies, arbitrary storage or a collection's changing royalty policy.
10. Withdrawal recipients may reject ETH; only their payment is reverted. A beneficiary can redirect its own credit or recovery payment. Nonnative assets require a module with explicit management paths; passive receipt is not generic recovery support.
11. Fixed read budgets establish interface resource limits, not compatibility with every external contract. Discovery and view flags must preserve the distinction between unavailable data and absent backing.
12. Required economic operations do not consult artwork. Malformed or excessive renderer output should use the structural fallback when the caller supplies enough gas.
13. The target chain must support the configured Prague opcode set and transient storage. Compiler, libraries, remappings, source identities and constructor arguments are part of artifact identity.

## Questions to resolve after this checkpoint

No material contradiction in the core authority or liability model is established by this initial source read. The following remain review questions, not asserted defects.

1. Do existing tests independently exercise ledger update provenance, phase context, acquisition reservation accounting, frozen terminal rights and application outcome checks?
2. Do documentation and integration claims preserve the external collection and target trust boundaries, and distinguish direct token transfer from guaranteed recipient capability?
3. Are gas bounded economic reads compatible with the intended module graph, including composition of other Market instances or completed receipts?
4. Are structural discovery flags explicit about phase and external read availability, so consumers do not treat a candidate or active lifecycle state as a guarantee of successful execution?
5. Do the deployment evidence and reproduction recipe actually bind compiler inputs, ABI nested order, source qualified artifacts, immutable bindings, and deterministic address claims to the reviewed commits?
6. Are final comments and public parameter documentation precise about units, call identity, raw returndata, irreversible completion, optional artwork, and unsupported accidental assets?

This model is frozen before beginning test and technical documentation reading. Later conclusions belong in the final report; this file will remain unchanged.
