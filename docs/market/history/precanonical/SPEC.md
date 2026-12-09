> Historical development record. These names, measurements and pins belong to [snapshot 1cc4497](https://github.com/ripe0x/market/tree/1cc4497f1495b5a281e5c666cf327658210c951b). See [the canonical Market release](../../README.md) for current source and verification.

# Market V2 design specification

## Status and scope

Date: December 8, 2026.

Baseline: `ripe0x/market` at commit `c10daa7db68b8c4a9fa30fb02b052ed11141e0c6`. The repository head was checked again while preparing this document and matched that revision. [Baseline source](https://github.com/ripe0x/market/tree/c10daa7db68b8c4a9fa30fb02b052ed11141e0c6)

This document records the design for the V2 implementation before public launch. It turns the architecture review into contract responsibilities, behavioral requirements, interface shapes, economic rules, source changes, and acceptance criteria. It is a design and implementation handoff. The implementation lives in the versioned V2 paths. Current build, test, and deployment evidence is recorded separately in [STATUS.md](https://github.com/ripe0x/market/blob/1cc4497f1495b5a281e5c666cf327658210c951b/docs/v2/STATUS.md); this design document is not an execution report.

The requirements below describe the V2 release design, including the subsequent audit remediation decisions D618 through D622. They do not describe the behavior of the currently deployed generation. Historical deployment records and prior approvals remain intact; explicitly superseding decisions apply only to the new V2 candidate.

The central objective is a market that another contract can use directly: locate a relevant action, authenticate it, read its commitments and price, acquire it, execute it, and verify the result without relying on an offchain order payload or a private service.

The evolution policy is equally important: existing actions retain their original rules. Compatible new capabilities ship as new modules. Changes to common account, ownership, settlement, or lifecycle rules ship as a new immutable core generation.

## Contents

1. [Decisions and release boundaries](#1-decisions-and-release-boundaries)
2. [Terms and identities](#2-terms-and-identities)
3. [Contract architecture](#3-contract-architecture)
4. [Creation and atomic activation](#4-creation-and-atomic-activation)
5. [Lifecycle, phases, and authority](#5-lifecycle-phases-and-authority)
6. [Ownership and historical receipts](#6-ownership-and-historical-receipts)
7. [Native ownership offers and acquisition](#7-native-ownership-offers-and-acquisition)
8. [ETH accounting and settlement](#8-eth-accounting-and-settlement)
9. [Module interface and callback authentication](#9-module-interface-and-callback-authentication)
10. [Initial action modules and economics](#10-initial-action-modules-and-economics)
11. [Readable commitments and typed views](#11-readable-commitments-and-typed-views)
12. [Onchain discovery](#12-onchain-discovery)
13. [Cleanup and withdrawals](#13-cleanup-and-withdrawals)
14. [Composition and target adapters](#14-composition-and-target-adapters)
15. [Immutability, versions, and migration](#15-immutability-versions-and-migration)
16. [Metadata, artwork, and optional Scores](#16-metadata-artwork-and-optional-scores)
17. [Source change map](#17-source-change-map)
18. [Invariants and acceptance tests](#18-invariants-and-acceptance-tests)
19. [Implementation order and release gates](#19-implementation-order-and-release-gates)
20. [Verification status and sources](#20-verification-status-and-sources)

## 1. Decisions and release boundaries

| ID | Decision |
| --- | --- |
| D01 | Keep an isolated account for each action and an ERC721 token representing its ownership. The underlying operation does not have to concern an NFT. |
| D02 | Begin with the factory, canonical membership registry, and ERC721 ledger in one immutable `Market` contract. Retain a separate fixed account implementation. Confirm the physical merge against code size and gas measurements. |
| D03 | Put one fixed ETH ownership ask on every live action account. Remove ownership trading from individual action execution callbacks. |
| D04 | Provide native purchase and native purchase plus execution. Both acquire ownership for the authenticated caller. |
| D05 | Commit execution access, holder cancellation, and ETH recovery policies at creation. Require the module to validate those policies during activation. |
| D06 | Protect seller payments, module payouts, and buyer refunds as credits. Reserve incoming purchase funds before external policy evaluation. |
| D07 | Route general ETH withdrawals through an immutable, stateless payout relay. Intentional operation calls continue to originate from the action account. |
| D08 | Authenticate complete callback context, including activation configuration and execution or cleanup input. Keep module call phases separate from privileged core transitions. |
| D09 | Keep creation and activation atomic. Permit authenticated module setup calls, without introducing a universal pending setup lifecycle. |
| D10 | Split the current ExchangeAction into NFT delivery and funded NFT bid modules. Retain a reserved operation module. |
| D11 | Require useful typed reads and discovery for every shipped module. Reuse authoritative custody or reservation pointers where possible. |
| D12 | Provide bounded bid candidate queries where multiple bids share a subject. Do not maintain a universal best bid or global action search engine. |
| D13 | Preserve full caller identity through acquisition, execution, refunds, and module authorization. Routers do not receive implicit authority to impersonate another issuer or buyer. |
| D14 | Preserve a completed ownership token as the historical receipt. Freeze recovery entitlements independently of later receipt ownership. Cancel and expiry burn the token. |
| D15 | Keep artwork outside authority and accounting. Remove mutable metadata indirection from the default deployment where a stateless renderer solves the dependency cycle. |
| D16 | Keep the core free of protocol fees, administrators, upgrade pointers, global execution locks, and shared custody. |
| D17 | Ship module changes as new addresses. Ship common core changes as a new Market, account implementation, and collection. |
| D18 | Treat migration as voluntary replacement under the old action's permitted exits. Do not add a universal holder controlled asset sweep or migration override. |

### Initial scope

The first release includes ETH settlement for native ownership purchases, separate NFT delivery and funded bid modules, a reserved operation module, typed discovery, and a concrete non-NFT consumer example. It also includes a test module exercising fixed beneficiary collateral recovery.

The general action model can support other assets and operations through modules. That does not require a generic core ledger for every token standard or settlement currency.

The following are outside this release: native auctions, native price curves, ERC20 ownership purchase settlement, global enumeration of every action, automatic best offer selection, arbitrary account upgrades, generic custody graphs, universal migration, a protocol fee switch, governance, or a required protocol token.

The funded bid module may retain its existing price schedule because that schedule is part of the bid's operation. It does not become a second ownership asking mechanism.

## 2. Terms and identities

| Term | Definition |
| --- | --- |
| Market | One immutable core generation and its canonical ownership collection. |
| Action account | An isolated fixed implementation clone containing one action's commitments, backing, credits, lifecycle, and native offer. `ActionAccount` is the proposed name for the current `Order` role. |
| Module | The fixed implementation defining an action's particular operation, validation, economics, and cleanup. |
| Issuer | The authenticated caller of `Market.create`. It is permanently recorded. A router calling the factory is the issuer unless a separate explicit authorization design says otherwise. |
| Token owner | The ERC721 owner, including the holder of a completed receipt or an expired token that has not yet been finalized. |
| Controller | The current owner while the action is active and unexpired. Returns zero once expired or terminal. |
| Actor | Authenticated activation, acquisition, execution or release actor, passed through internal dispatch. Withdrawal, direct cancellation and expiry finalization do not set this context. |
| Closing holder | The token owner captured when the action enters a terminal state. It never changes afterward. |
| ETH recovery beneficiary | The party entitled to unallocated ETH after closure under the action's immutable recovery policy. |
| Credit beneficiary | The party to whom a recorded ETH credit is owed. Credits are independent of ownership and recovery policy. |
| Acquisition price | The gross amount paid to acquire ownership of the action. |
| Execution value | The explicitly designated ETH supplied for the underlying operation. |
| Execution capital | ETH available to module execution after protected credits and any in-flight reserved budget are excluded. |
| Target | The contract enforcing or performing the underlying operation. |
| Scope | A module or target specific identifier for a resource and operation. The core does not impose an NFT or universal asset schema. |

Avoid a single ambiguous `owner` or `residual` getter for all these roles. An implementation can retain compatibility aliases when useful, but the canonical interfaces and documentation must distinguish control, token ownership, cleanup, and ETH recovery.

## 3. Contract architecture

### 3.1 Market

The proposed `Market` combines factory, provenance registry, and ERC721 ownership ledger.

Responsibilities:

- Deploy the fixed account implementation and bind the payout relay and canonical renderer.
- Create accounts with immutable commitments, forwarding the designated creation value.
- Register canonical membership before activation callbacks so modules can authenticate the account.
- Orchestrate atomic activation and mint internally after successful activation.
- Maintain ordinary ERC721 ownership, balances, approvals, and transfers.
- Perform narrowly authenticated native purchase ownership changes and terminal token handling.
- Expose canonical account lookup from token ID.

The token ID remains `uint256(uint160(account))`. IDs outside the address range and addresses without canonical membership are invalid.

Use ordinary stored ERC721 ownership initially. Remove lazy issuer derived ownership. Reintroducing that optimization would require a measured benefit and equivalent behavior across every mint, transfer, burn, and receipt path.

The merged design must have no external equivalent of the current `Actions.mint`. The factory can mint internally for the account it just created. If code size requires a separate ledger, that ledger must remain immutably bound to the same core generation and retain the same authority guarantees.

### 3.2 ActionAccount

Each account uses a fixed implementation and immutable arguments. It holds:

- Issuer, module identity and recorded runtime code hash.
- Deadline and full module configuration.
- Execution access, holder cancellation, and ETH recovery policy.
- Activation terms written once.
- Lifecycle state and phase specific authenticated context.
- Native ownership offer and revisions.
- Credit ledger, total liability, and temporary reserved budget.
- Frozen closing holder and resolved ETH recovery beneficiary after closure.

There is no owner or issuer arbitrary call path. Modules use ordinary calls through the account, never `delegatecall` into module code. The clone's delegation to its own fixed implementation is the only required delegation.

### 3.3 Modules

Modules authenticate accounts against an accepted immutable Market and their own binding. Mutable state is keyed by account. They implement operation specific behavior, typed views, and their native ownership sale policy.

Canonical Market membership proves that an account uses that core's rules. It does not certify that an arbitrary module is useful, immutable in all dependencies, or economically sound. Consumers explicitly choose the modules they support.

### 3.4 PayoutRelay

The relay forwards exactly `msg.value` to the requested recipient with empty calldata and reverts on failure. It has no administrator, credit ledger, configurable implementation, arbitrary calldata forwarding, or spending authority over other funds.

The relay must never forward its entire balance. Unrelated or forced ETH is not part of the current payment. The account remains the holder of all credit accounting and beneficiary authorization.

### 3.5 Periphery

Readers, renderers, previews, and specialized consumers are optional. Core ownership, execution, cancellation, and withdrawals must work without a functioning website, indexer, renderer, or convenience router.

## 4. Creation and atomic activation

### 4.1 Creation commitments

Use a creation structure with these semantics. Names and packing may change before the ABI is frozen.

```solidity
enum ExecutionAccess { OwnerOnly, ModuleControlled }
enum EthRecoveryMode { HolderAtClose, FixedBeneficiary }

struct CreateSpec {
    address module;
    uint64 deadline;
    ExecutionAccess executionAccess;
    bool holderMayCancel;
    EthRecoveryMode ethRecoveryMode;
    address fixedEthRecoveryBeneficiary;
    bytes config;
}
```

These policies are chosen explicitly in the creation request and committed by the account. The module validates permissible combinations during activation. It does not silently select different kernel policies in its return value.

Validation requirements:

- A finite deadline must be in the future. Zero means no deadline.
- The module must have acceptable contract code. Preserve the existing rejection of delegation designators unless a separately specified design supports them.
- A fixed ETH recovery beneficiary must be nonzero and cannot be the new account itself.
- Holder recovery must use a canonical empty fixed beneficiary field.
- The initial token owner must be nonzero after resolving the issuer default and cannot be the account itself.
- Configuration must fit the chosen immutable argument format and implementation limits.
- The module must validate its required access, cancellation, funding, and recovery rules.

Retain issuer authentication as `msg.sender` of creation. Do not add an unauthenticated `issuer` argument.

### 4.2 Creation sequence

1. Validate basic creation input.
2. Deploy the fixed clone, forwarding the explicit creation value.
3. Register canonical membership and emit creation data.
4. Enter authenticated activation with the actual issuer, requested initial owner, designated creation value, full configuration, and committed policies.
5. Invoke the bound module's activation callback.
6. Allow the module to establish backing or permissions through account calls during this phase.
7. Verify module specific backing and store returned activation terms once.
8. Enter a core finalization phase where module account calls are disabled.
9. Mint internally in Market, without an arbitrary recipient callback in the unfinished issuance interval.
10. Finalize the account as active and idle.

Failure anywhere reverts deployment, membership, external setup, and minting in the same transaction.

An optional creation convenience can include an initial native ask. It must use the same offer rules as later listing. For the first release, an issuer may create an initial ask only when it is also the initial controller. Creating a gift for another owner must not silently authorize selling that owner's new position. Otherwise, create the action unlisted and let its controller list it.

### 4.3 Setup authority

Activation calls are restricted to the immutable bound module and the authenticated activation context. Shared module approvals can move only the issuer's configured assets into its account or establish the authorized target reservation.

Do not carry forward the current activation assumption that configuration needs no separate check because account calls are forbidden. Full configuration and context checks are required once setup calls are allowed.

Prefunding or unsolicited tokens at a prospective account address must not alone block issuance. Do not require that an address have no prior balance or unrelated holdings. Do not depend on granting authority to the factory's next predicted CREATE address. Establish authority against an already deployed authenticated account or adapter.

Membership during activation is a provenance fact, not a claim that the action is already active, owned, backed, or tradable.

## 5. Lifecycle, phases, and authority

### 5.1 Persistent lifecycle

Use persistent states equivalent to `Uninitialized`, `Active`, `Completed`, `Canceled`, and `Expired`.

Terminal states never return to active. A finite deadline becomes effective at `block.timestamp >= deadline`, even if no one finalizes expiry.

`isActive()` means persistent state is Active and the deadline has not passed. It must not include the current transient phase. An executing action remains active until completion, so a target can correctly inspect it during execution.

Offer availability separately requires an idle account. Neither `isActive()` nor a quote guarantees successful execution for arbitrary input or future external state.

### 5.2 Phase boundaries

Exact enum names are an implementation detail. The following authority separation is mandatory.

| Phase | Module may request account calls | Module may allocate execution credits | Privileged core ownership operation |
| --- | --- | --- | --- |
| Idle | No | No | Ordinary ERC721 transfer under lifecycle rules |
| Activating | Yes, using authenticated setup context | No in the initial core | None |
| Acquiring | No | No | Only the exact pending native purchase movement |
| Executing | Yes, within available capital | Yes | None |
| Releasing | Yes, with zero ETH value | No | None |
| Withdrawing | No | No | None |
| Finalizing | No | No | Exact creation, completion marking, or terminal burn |

Operational state changes require idle unless they are a specifically authenticated callback or core transition. Structural views and passive ETH or token receiver hooks must remain usable during activation, execution, and withdrawal so backing receipt and target refunds can succeed. Passive hooks must not initiate another operation or confer lifecycle authority. Combined purchase and execution must never expose an idle interval between its stages.

The bound module must not be able to reach mint, burn, completion marking, or privileged ownership transfer through an account call merely because the downstream contract sees the account as `msg.sender`.

Any remaining account to Market privileged endpoint must check canonical membership, the correct dedicated phase, the exact pending transition, and the expected holder and destination where applicable. Only account kernel code can set that pending transition.

### 5.3 Authority table

| Operation | Authority and conditions |
| --- | --- |
| Set ask | Current controller, active and idle |
| Cancel ask | Current token holder while the action is still in persistent Active state and idle; also allowed after its deadline because this only clears an already unusable offer |
| Buy | Any caller satisfying an active offer and buyer limits; ownership goes to that caller |
| Execute in OwnerOnly mode | Current controller, active and idle, plus all module conditions |
| Execute in ModuleControlled mode | An actor accepted by the module, active and idle |
| Cancel action | Current controller, active and idle, with committed `holderMayCancel == true` |
| Finalize expiry | Anyone, after a finite deadline, while persistent state is Active and idle |
| Module cleanup | Terminal and idle; module derives the permitted actor and destination from its committed asset policy |
| Withdraw own credit | Recorded beneficiary, idle; recipient chosen by that beneficiary |
| Release credit to beneficiary | Anyone, idle; recipient fixed to the recorded beneficiary |
| Withdraw unallocated ETH | Resolved ETH recovery beneficiary, terminal and idle |
| Trigger unallocated ETH payment to beneficiary | Anyone, terminal and idle; recipient fixed to that beneficiary |

ERC721 approval is transfer authority. It does not independently authorize execution, ask changes, cancellation, or collateral withdrawal. An operator can still exercise its standard transfer authority, which may change who owns the action.

### 5.4 Terminal transition

The kernel must capture the token owner as closing holder, resolve the ETH recovery beneficiary, invalidate the offer, and enter the terminal state under a core only finalization phase.

Completion preserves the token as a receipt. Cancellation and finalized expiry burn it. The account's structural records and credits remain readable after any burn.

A module returning `complete == false` leaves the action active, subject to deadline and remaining module conditions. Successful partial execution still invalidates the old offer.

Cancellation and expiry finalization must not depend on a successful module cleanup callback. Cleanup is separately callable, so a failing external target does not prevent the core from recording closure. This does not guarantee that every external asset can be recovered from a broken target.

## 6. Ownership and historical receipts

All ownership changes use one bookkeeping path: initial mint, ordinary transfer, safe transfer, native purchase, self transfer, and terminal burn.

Every relevant change updates ownership epoch and offer revision and invalidates the previous ask. This must happen before a safe transfer recipient callback can run. Do not retain a privileged movement path that bypasses the normal ownership bookkeeping.

Live transfers require an idle, active, unexpired action. Self ownership by the account is prohibited. A self transfer by the current holder may follow ordinary ERC721 behavior, but it must still invalidate the offer.

Native purchase uses a callback free transfer to the authenticated caller. Calling purchase is the caller's explicit acceptance of ownership.

Do not preserve blanket prohibitions against all other Market accounts as recipients. Factory membership does not describe a recipient's asset management capability. An account or application that receives a child action must have a module capable of managing it; unsupported or unsolicited holdings do not gain a universal recovery guarantee.

Completed receipts can transfer while the account is idle, independently of the old execution deadline. Receipt transfers must not change closing holder, ETH recovery beneficiary, credited balances, or asset cleanup authority. Completed receipts have no native live action ask.

Core views must distinguish:

- `controller()`: live authority, zero when expired or terminal.
- `tokenOwner()`: current token holder when a token exists, zero after burn.
- `closingHolder()`: immutable historical holder recorded at closure.
- `resolvedEthRecoveryBeneficiary()`: immutable destination of unallocated ETH after closure, unset before closure.

Market's ERC721 `ownerOf` retains ordinary nonexistent token behavior. Account inspection must not inherit that revert when a zero or terminal status is sufficient.

## 7. Native ownership offers and acquisition

### 7.1 Offer semantics

Each live account has at most one current fixed ETH ask. Store or expose at least:

- Seller.
- Gross acquisition price.
- Ask expiry, with zero meaning no additional expiry beyond the account deadline.
- Seller minimum base proceeds.
- Bound ownership epoch and offer revision.
- Module specific seller terms for this ownership sale, such as a royalty limit.

`minSellerProceeds` must not exceed the price. A finite ask expiry must be in the future when set. An ask never extends the underlying action deadline.

An expected offer identifier must bind the account, seller, price, expiry, seller constraints, seller terms, and relevant revisions. Include chain and core identity if the identifier will be consumed outside direct account calls. It is a state commitment, not a new signature authorization system.

Offer revisions are monotonic and never reused. Transfers away and back to the same owner cannot restore an old ask.

### 7.2 Invalidation rules

Invalidate an offer after:

- Any ownership transfer, including a self transfer.
- Ask replacement or cancellation.
- Any successful execution, including partial use.
- A terminal transition.

Deadline expiry makes the offer unavailable without requiring a transaction. An ETH donation, a mere approval change, or an ordinary credit withdrawal does not invalidate it.

Mutable external target state can still affect an action without changing its native offer revision. A consumer must validate the conditions it cares about. Expected offer identity is not a universal commitment to all external state.

### 7.3 Buyer limits and API shape

```solidity
struct BuyLimits {
    bytes32 expectedOffer;
    uint256 maxPrice;
    uint64 validUntil;
}

function buy(BuyLimits calldata limits) external payable;

function buyAndExecute(
    BuyLimits calldata limits,
    uint256 executionValue,
    bytes calldata input
) external payable returns (bytes memory result);
```

The interface is illustrative. Final ABI choices must preserve these semantics.

`maxPrice` bounds the gross acquisition price. `validUntil` is a buyer selected transaction deadline; zero disables the extra buyer deadline. A finite value is valid through that timestamp and invalid afterward. The account deadline remains exclusive and independently enforced. A buyer needing a minimum remaining action lifetime can choose a corresponding transaction deadline.

Ownership always goes to the caller. There is no unauthenticated buy on behalf of another actor in the initial core. Gifts can use ordinary transfers; execution output recipients remain typed module input.

### 7.4 Acquisition flow

Before the first external call, capture the caller, seller, expected offer, price, current revisions, buyer freshness limit, and optional execution input hash. Enter the acquisition guard and reserve all incoming ETH.

Validate the local offer and limits. Obtain one bounded native sale policy result from the bound module using authenticated account state and explicit seller, buyer, price, and seller terms. Validate that result and allocate all acquisition payments and any overpayment refund as credits.

Consume the offer and perform the exact pending core ownership transfer to the caller. Preserve one continuous guard.

For plain purchase, finish with all incoming acquisition funds allocated and no reserved budget remaining.

For purchase plus execution, release only the designated execution budget, install authenticated execution context for the original caller, and invoke the normal internal execution dispatcher. Do not call `this.execute()` or use `tx.origin`.

If execution fails, purchase, credits, refund, ownership, offer consumption, module effects, and target effects revert together.

### 7.5 Native sale policy

Make native sale settlement an explicit method of the bound module interface. `ActionBase` can implement a clear empty payout default. A revert, malformed answer, or unsupported policy implementation must never be treated as that empty default.

The policy returns a bounded list of beneficiary and amount pairs. Use a fixed protocol limit; eight total payout entries, including zero entries, is the proposed initial limit and must be validated against measured query and settlement costs before ABI freeze. Zero amounts may be ignored but still count toward that bound. The policy can use a beneficiary splitter if a supported action requires more distribution destinations.

Requirements:

- Sum of deductions cannot exceed price.
- Nonzero payouts cannot name zero or the paying action account itself.
- Repeated beneficiaries accumulate correctly.
- Seller base proceeds equal price minus total deductions.
- Seller minimum proceeds applies to that base amount, even if the seller also receives another policy payout.
- Invalid or unavailable required royalties cause an unavailable quote or failed acquisition.
- Policy execution uses a static call and bounded result handling.
- Policy evaluation cannot consume action capacity, transfer ownership, modify backing, or spend credits.

Native settlement must not rely on optional ERC2981 compatibility fallback that silently returns zero after a failure.

## 8. ETH accounting and settlement

### 8.1 Canonical balance model

Let B be the actual account balance, C the sum of protected credits, and R the current operation's reserved ETH budget.

```text
availableCapital = B - C - R
B >= C + R
```

At every point observable through an external call, liabilities and reserved budget must be fully covered. Canonical capital reads must exclude both.

Module code must not use raw ETH balance as a substitute for available execution capital.

### 8.2 Acquisition reservation

At payable entry, incoming ETH already appears in B. For native acquisition, place all `msg.value` into R before calling an external sale policy or target.

An allocation from R must reduce R and increase both the beneficiary credit and C by the same amount. There must be no externally visible interval in which purchase money becomes free capital.

For purchase plus execution:

```text
msg.value >= acquisitionPrice + executionValue
buyerRefund = msg.value - acquisitionPrice - executionValue
```

Allocate the acquisition price and buyer refund as credits. Release exactly executionValue from R immediately before module execution. The module receives `suppliedValue == executionValue`, not the full payable entry amount.

For a direct `execute`, the module receives the caller's exact `msg.value` as supplied value. The first party modules specify exact payment requirements. Future modules permitting unused execution value must explicitly credit or otherwise account for it; the core cannot infer its owner from remaining balance.

### 8.3 Credits

Credits belong to named beneficiaries independently of action ownership. They survive transfers, completion, cancellation, expiry, receipt transfer, and version replacement.

Reject nonzero credits to zero, the paying account itself or its canonical payout relay. A liability owed to the account itself can otherwise be released back into the same balance and become execution capital without an independent creditor's decision. The relay has no authority to claim or redirect a liability and rejects payments to itself. Fixed ETH recovery and positive immutable NFT fee configuration also reject that relay. Zero amount entries create no liability. Credits to other Market accounts remain allowed.

When beneficiaries overlap with the seller, buyer, or other payout recipients, add amounts to the existing ledger. Never overwrite prior credits.

Execution credits consume available capital. They do not consume protected credits or reserved acquisition funds. Terminal cleanup cannot create new credits from unallocated ETH in the initial core.

### 8.4 Donations

Direct ETH receipt creates no credit or special recovery claim for the sender. It increases available capital and eventually follows the committed ETH recovery policy. It does not invalidate the ask.

Incoming ETH designated as acquisition payment or execution value must not be relabeled as a donation to evade its accounting rules.

### 8.5 Numerical acceptance example

Start with 1.00 ETH capital and 0.20 ETH existing credits. A combined purchase uses a 0.10 ETH acquisition price, 0.02 ETH execution value, and 0.03 ETH overpayment.

| Point | B | C | R | Available capital |
| --- | ---: | ---: | ---: | ---: |
| Before transaction | 1.20 | 0.20 | 0 | 1.00 |
| Incoming 0.15 reserved | 1.35 | 0.20 | 0.15 | 1.00 |
| Purchase and refund credited | 1.35 | 0.33 | 0.02 | 1.00 |
| Execution budget released | 1.35 | 0.33 | 0 | 1.02 |
| Operation spends 0.02 | 1.33 | 0.33 | 0 | 1.00 |

If the action closes with that capital remaining, its recovery beneficiary may receive 1.00 ETH. The protected 0.33 ETH remains owed to its recorded beneficiaries. A failing combined execution must restore the entire pretransaction state.

### 8.6 Payment terminology

Settlement creates protected credits atomically. It does not necessarily deliver ETH to every beneficiary's wallet within the purchase transaction. User interfaces, events, documentation, and tests must distinguish credited settlement from completed withdrawal. Withdrawals can be batched where recipient behavior permits it.

## 9. Module interface and callback authentication

Move shared types and interfaces out of implementation files. Use explicit interface or schema versions for breaking changes. The following shape captures the required responsibilities:

```solidity
interface IActionModule {
    function onActivate(address account, bytes calldata config)
        external returns (bytes memory activationTerms);

    function onExecute(
        address actor,
        uint256 suppliedValue,
        bytes calldata config,
        bytes calldata activationTerms,
        bytes calldata input
    ) external returns (bool complete, bytes memory result);

    function onRelease(
        address actor,
        bytes calldata config,
        bytes calldata activationTerms,
        bytes calldata input
    ) external returns (bytes memory result);

    function ownershipSalePayouts(
        address account,
        address seller,
        address buyer,
        uint256 price,
        bytes calldata sellerTerms
    ) external view returns (Payout[] memory payouts);
}
```

This is an interface sketch, not a compiled implementation. Payouts and limits must have fully specified encodings in the final ABI.

Before activation, execution, module cleanup, or authority relevant native sale policy evaluation, the account kernel must compare the module's current runtime code hash with its recorded commitment. A mismatch fails that module dependent operation. Structural reads, permitted cancellation, expiry finalization, and ETH withdrawals remain independent of module callbacks. This check does not freeze proxy implementation storage or other external dependencies.

Authority bearing callbacks must authenticate canonical membership against the expected Market, bound module identity, phase, actor, supplied value where applicable, immutable configuration, established activation terms, and the exact operation input.

Use readable phase specific context or a context commitment that includes input hash and all authority bearing fields. Activation context includes issuer, initial owner, designated creation value, and kernel policies. Execution and release context include the original actor and exact input hash.

First party module callback handling must prevent reentry into another authority bearing callback for the same account while its callback is active. Key this guard by the authenticated calling account, never an unchecked supplied account parameter, and apply it across activation, execution, and release. Clear it on successful return; a revert restores it on failure. Different accounts must remain able to compose through the same module. Complete context matching does not by itself establish single entry.

Read only previews authenticate the candidate's provenance and binding, but they do not require an execution phase or confer authority. They may return explicit unavailable results or revert under their documented interface.

The core's module call API permits:

- Setup calls during Activating.
- Authorized value bearing calls during Executing, within available capital.
- Zero value cleanup calls during Releasing.

Only execution may allocate ordinary module credits in the initial core. Remove module ownership transfer authority.

Each first party module must verify its actual economic outcome through authoritative state where available. An emitted event, successful low level call, or untrusted return value alone is insufficient proof of delivery or reservation consumption.

## 10. Initial action modules and economics

### 10.1 Explicit initial economic policy

The following are the proposed release defaults. They resolve details left open in the architecture discussion and must appear in the implementation documentation and acceptance examples.

| Module and operation | Acquisition economics | Execution economics |
| --- | --- | --- |
| NFTDeliveryAction | NFT trading module fee plus underlying NFT royalty under seller limits | Zero execution payment and no second delivery charge |
| NFTBidAction ownership resale | No ownership sale fee or underlying NFT royalty by default | Separate from the bid's eventual fills |
| NFTBidAction fill | Does not acquire the bid position | Funded NFT purchase price, module fee, royalty, and minimum seller proceeds |
| ReservedAction ownership resale | No ownership sale charge by default | Separate committed exercise price |
| ReservedAction exercise | Does not add an acquisition charge | Exact exercise price, exact target call value, remainder credited under the module's declared payee rule |

Retain the current first party NFT trading default of 100 basis points and the current maximum of 100 basis points. Fix the fee and recipient in the module deployment, or commit both at activation. The recommended default is immutable module constructor terms, also exposed in readable activation terms. Changing these terms requires a new module address on the same compatible core.

Remove mutable FeeConfig from the default deployment. This preserves a fee free core while making each issued action's relevant module fee terms fixed. The fee free resale of a bid or reserved position is an explicit choice; the core must not silently apply the NFT delivery fee to all action ownership transfers.

### 10.2 NFTDeliveryAction

This module represents unconditional delivery of one escrowed NFT to its controller's chosen recipient.

Required policies: OwnerOnly execution, holder cancellation enabled, HolderAtClose ETH recovery. Non-ETH cleanup returns the configured NFT to the frozen closing holder or a destination that holder authorizes.

Activation must authenticate the issuer, validate the configuration, escrow only the configured issuer asset using the module approval, and verify custody with the NFT's ownership state. Prefunding alone does not authorize taking somebody else's NFT.

Execution requires zero supplied ETH. It transfers the configured NFT to the explicit valid recipient, verifies resulting ownership, and completes. A recipient equal to the paying/delivering account cannot count as delivery. Direct output to another contract is allowed under documented recipient semantics; factory membership alone is not a rejection rule.

Use a documented ERC721 transfer method consistently and verify custody afterward. For the initial module, preserve callback free `transferFrom` delivery and make the caller responsible for choosing a recipient capable of managing the asset. A separate safe delivery adapter can be added when required.

Native ownership sale policy first requires a bounded ownership query confirming custody of the configured NFT. It then applies the fixed NFT trading fee and the underlying NFT's ERC2981 royalty. Query and validate support and results. Preserve the existing cap at price minus module fee, then apply the seller's royalty limit and minimum base proceeds. A failed required lookup or invalid nonzero recipient cannot silently become zero royalty. Standalone purchase checks present custody; acquisition and execution together additionally require successful delivery.

Do not recursively unwrap other action accounts to infer royalties. The first party delivery module is not a universal wrapper for live capabilities. Reject this generation's active or expired but unfinalized action tokens as delivery backing; native ownership asks already serve those positions. Completed receipts may be handled as ordinary collectible tokens because they carry no live authority. Other generations or assets with unusual lifecycle behavior require explicit integration semantics rather than a promise of universal recovery.

Remove ExchangeAction's Side, SaleMode, module asks, initialSeller, sale schedule, purchase/refund handling, transferOwnership calls, ClaimRequired, recursive royalty descent, and nested expired wrapper cleanup from this module.

### 10.3 NFTBidAction

This module represents a funded offer to purchase eligible NFTs for the current controller.

Required policies: ModuleControlled execution, holder cancellation enabled, HolderAtClose ETH recovery. Execution requires zero supplied ETH; payment comes from available capital.

Keep validated token specific or collection wide criteria, a committed price schedule, maximum fills, and observable remaining capacity. State is keyed by account. A future change in ownership changes the purchase beneficiary, not the committed token criteria or schedule.

On fill, authenticate the original actor, validate token eligibility, funding, deadline, and remaining fills, and compute the current gross price and deductions. Apply the same strict ERC2981 support/result validation and price-minus-fee royalty cap used for NFT delivery sales. A failed required lookup or invalid nonzero receiver must fail the fill rather than erase the royalty. Enforce the seller's minimum proceeds and the core's zero/self-beneficiary credit rules. Move only the actor's chosen eligible NFT using the module's approval, verify delivery to the current controller, and allocate seller, royalty, and module fee credits. Advance fill count before any path that could reuse the same capacity, with full transaction rollback on failure.

Complete after the final permitted fill. Partial fills invalidate a native ownership ask. Replenishing capital does not.

Reject both specific token and collection bids on the bound Market's ownership collection, including completed receipts. Generic NFT criteria do not describe a live action's remaining capital, capacity or external permissions. Native ownership asks continue to serve live positions. Any later capability bid must define the economic conditions it accepts. Other generations are external collections and receive no implicit capability validation. The initial bid configuration contains no minimum action lifetime field; its encoding is identified by `market.v2.nft-bid.config.2`.

Native ownership resale of the bid position uses the empty payout policy by default. It does not apply a royalty for an NFT that has not yet been purchased.

Add the bounded candidate index described in section 12.

### 10.4 ReservedAction

This module represents a target enforced reservation for a committed operation.

Preserve target, operation, exercise price, target value, deadline, and runtime code commitment. Move the owner only choice into the core execution access policy instead of maintaining two potentially conflicting flags.

For the initial module, require holder cancellation enabled and HolderAtClose ETH recovery. No initial ETH funding is required for its normal exact payment flow; unrelated ETH remains subject to the declared recovery policy.

Activation must authenticate the issuer's authority and obtain the executor's consent before requesting the target reservation. The module calls the consent target through the authenticated account to approve the exact issuer, module as operator, operation hash, deadline and target value. The target consumes that approval when granting the matching resource-authorized reservation. The module then verifies recorded executor, operation hash, deadline, target value and reserved state. A successful reserve call by itself is not proof. Pending consent can be replaced or cleared by its executor; granted reservations retain their original lifetime and cannot be overwritten.

Execution requires exact supplied value equal to the committed exercise price. It forwards targetValue, calls the precise target entry point, and verifies consumption. Preserve the current documented payee rule: OwnerOnly execution credits the remainder to the issuer; ModuleControlled execution credits it to the current controller. Expose this rule explicitly in typed views. Additional beneficiary arrangements belong in a separately specified module version.

Target input may remain dynamic where the target's operation contract validates it. The module must call the committed method with the committed operation; it does not provide an arbitrary target/calldata escape path.

The returned execution result is raw call returndata. Consumers decode the ABI encoded `bytes` wrapper before interpreting the target's inner result.

Terminal cleanup releases the reservation according to the target's rules. It does not infer a token or ETH recipient from a universal residual address.

### 10.5 Conditional collateral test module

Include a small test module proving that owning an action does not grant unconditional withdrawal of its backing.

An issuer commits collateral with FixedBeneficiary ETH recovery, a holder may acquire and transfer the action, and only satisfying its exercise condition grants the specified result. Cancellation or expiry returns unused collateral to the committed beneficiary. Existing payment credits remain independent.

This is a verification fixture for the generic architecture. It does not require shipping a new financial product in the initial production deployment.

## 11. Readable commitments and typed views

Core structural reads must remain available without executing arbitrary module or renderer code.

Expose equivalent views for Market identity, account implementation identity, issuer, module, module runtime code hash, configuration, activation terms, commitment hash, token ID, state, phase, deadline, active status, controller, token owner, closing holder, execution access, holder cancellation, ETH recovery policy, resolved beneficiary, available capital, total credits, individual credit, offer, ownership epoch, and offer revision.

The commitment hash must be domain separated by chain and core generation and cover the complete fixed terms. It must not imply that mutable target state, current price, ownership, or remaining balances are immutable. Full readable data must accompany hashes; hashes alone are insufficient for onchain consumers to reconstruct an action.

Typed module views must expose meaningful operation facts:

| Module | Required typed information |
| --- | --- |
| NFT delivery | Collection, token ID, custody, delivery restrictions, fee terms, royalty policy, and ownership quote |
| NFT bid | Collection, token criteria, price schedule, remaining fills, available capital, eligibility, gross price, deductions, and net seller proceeds |
| Reservation | Target, committed operation, scope when supported, reservation state, exercise price, target value, deadline, access mode, and payee rule |

Separate an ownership purchase quote from an execution quote. Display the acquisition price, execution value, and deductions as distinct amounts.

A structural read must not fail merely because the action is terminal, its token was burned, a royalty query is unavailable, or a renderer is broken. ERC721 ownership and typed economic queries retain their own documented errors.

Interface identifiers describe decodable interfaces, not trustworthy economic behavior. A consumer must authenticate accepted core and module identities.

### External token compatibility

Retain ERC721, ERC165, metadata, and ERC4906 behavior in the merged ledger. Keep royalty advertisement as a separate module read interface, with an explicit zero-royalty implementation in ActionBase. NFT delivery advertises its declared underlying royalty; the initial bid and reservation modules advertise zero for their ownership tokens. A completed receipt advertises zero.

Market's ERC2981 adapter must validate and bound the answer, cap it at the requested price, and fail explicitly when a required answer is unavailable or malformed. Do not preserve the current catch-and-return-zero behavior for a module query failure. Native settlement still uses its own mandatory payout policy, which also includes module fees and seller constraints. Royalty advertisement alone does not enforce payment in an outside venue.

Modules that omit the compatibility read interface do not acquire a fabricated zero-royalty answer. Their native action path may remain usable, while consumers requiring that compatibility quote must report it unavailable. First party modules implement the explicit default or their supported royalty policy.

## 12. Onchain discovery

### 12.1 General requirement

Every shipped module must expose a useful lookup for the way a consumer identifies its opportunity. Discovery is a contract callable interface. Offchain event indexing may improve a website, but it is not a substitute for the promised onchain path.

Do not put a generic NFT asset registry into the core. The core records membership; modules and targets provide subject specific discovery.

### 12.2 NFT delivery lookup

Provide an equivalent of `accountForToken(collection, tokenId)`.

Read the NFT's owner as a candidate account, then authenticate it against the module's immutable accepted Market and expected module. Compare its committed collection and ID, confirm custody, and check active lifecycle.

Return a live entitlement independently of whether it has an ownership ask. A companion query can include the offer. Distinguish no matching entitlement, unlisted entitlement, listed entitlement, and unsupported or failed underlying query.

Avoid duplicate current-account storage for ordinary escrowed ERC721s. Native resale leaves the NFT in the same account, so its ownership pointer already locates custody.

Do not accept an arbitrary account's self-reported `market()` as a trust anchor and then trust that unknown market's membership response.

### 12.3 Reserved operation lookup

Retain the authoritative target scope mapping. Standardize discovery as a separately detectable extension if the base target execution interface should remain minimal.

First party targets must expose the relevant resource-to-scope derivation and scope-to-executor lookup. The consumer authenticates the executor and verifies operation, target, deadline, required value, reservation state, action lifecycle, and native ask.

A nonzero scope pointer is not proof of a live reservation. Existing stale pointers after expiry must be handled explicitly. Releasing an old reservation must not clear a newer reservation occupying that scope.

### 12.4 Bid candidate lookup

Add a module scoped candidate index populated during authenticated activation. Keys derive from validated configuration. Token specific and collection wide scopes must be distinct and discoverable separately.

Expose a bounded page and continuation cursor. Bound entries examined, not only live results returned. A call must not scan unbounded history to fill its output page.

Support removal or pruning of irrevocably terminal and expired candidates. Do not permanently remove temporarily underfunded bids or bids whose price window has not begun.

The initial implementation should use a simple current-membership structure with explicit bounded pagination and no sorting by price. Array versus linked storage is a measured implementation choice; document cursor behavior under concurrent insertion and removal. A cursor cannot promise a consistent historical snapshot across transactions. A removed cursor must yield an explicit restart/stale result rather than silently claim complete traversal.

Every candidate requires current checks of funding, deadline, capacity, schedule, token eligibility, and actual net proceeds. Returning a candidate is not a fillability guarantee.

Do not maintain a global best pointer. Consumers may choose the best acceptable candidate among the bounded set they examined. A true single-current-bid market requires separate replacement and collateral rules and is outside this generic bid module.

### 12.5 Cross-version discovery

A target scope may point to an executor from any generation. A consumer accepts only the core and module versions it supports. Unknown versions return unsupported instead of inheriting trust from a mutable latest-version directory.

Public discovery claims must remain precise: supported resource lookups and bounded candidate enumeration are provided; cheap global search, complete enumeration of arbitrary third party semantics, and universally optimal pricing are not.

## 13. Cleanup and withdrawals

### 13.1 Separate ETH and asset entitlements

Replace the current universal `release(recipient,input)` authorization with an account entry point equivalent to `release(input)` and a module callback receiving authenticated actor and input.

The module derives the rightful beneficiary for each asset from committed terms or frozen closing holder. Only that beneficiary can authorize a different recipient. Third parties may trigger cleanup to the fixed entitled destination where the module permits it.

The ETH recovery beneficiary does not automatically own an NFT, reservation, target role, or archive entitlement. Current receipt ownership authorizes none of those merely by being token ownership.

Cleanup remains terminal only, under the account guard, with zero value account calls and no new execution credits. Returned ETH follows the already resolved recovery policy. A more complex terminal distribution requires a deliberately specified module or backing adapter; it cannot silently rewrite the core ETH promise.

Specify repeated cleanup behavior for each module. Repeated cleanup must not transfer an unrelated asset, repeat a consumed permission, or erase a new reservation. NFT delivery cleanup returns a defined no-op while its configured NFT is absent. If that same NFT later returns, the frozen closing holder's entitlement applies again.

### 13.2 Credit withdrawals

Retain two paths:

- `withdrawCredit(recipient)`: the beneficiary redirects its own credit.
- `releaseCredit(beneficiary)`: anyone triggers payment to that beneficiary itself.

Debit before calling the payout relay and use the Withdrawing phase. A failed relay or receiver call reverts the withdrawal and restores the credit. It does not undo an earlier completed acquisition or exercise.

Withdrawals must remain available across terminal states and receipt transfers without relying on mutable module code or metadata.

### 13.3 Unallocated ETH recovery

After terminal transition, expose beneficiary controlled withdrawal of a specified amount to a chosen recipient. Permit a third party to trigger payment only to the resolved beneficiary itself. This general fixed-destination release replaces the current special case limited to another Market account.

Every amount is bounded by available unallocated ETH. Recovery cannot spend or reassign credits. A refusing beneficiary can later choose another recipient through its own authorized withdrawal; a third party cannot redirect it.

The payout relay is used for these transfers too. Credit or recovery recipients observe the relay's identity. Intentional account-originated operation calls preserve the action account's identity. Direct module calls under shared approvals, such as a bid module moving the authenticated actor's NFT, correctly identify the module as the caller.

## 14. Composition and target adapters

The primary composition example is an ordinary independent consumer contract using several accounts. Locks remain per account, including module callback guards. No module-wide or Market-wide execution lock may block otherwise independent actions.

A consumer can authenticate and read an action, call native buy and execute, inspect the resulting resource state, and revert the full transaction if its conditions are not met. It need not hold a long lived action or depend on a universal router.

A contract buying an action becomes its controller. A generic router calling purchase becomes the controller too. Preserve that fact; do not conceal it behind an unauthenticated execute-for parameter. Use the consumer's own account or an explicit authorized adapter when identity matters.

An action account may manage another action only through a module that expressly supports its acquisition, use, and recovery. Native self-acquisition gives a positive path for such a module without classifying every Market account as an invalid recipient. The initial release does not add recursive custody recovery or universal ownership cycle detection. Self ownership is prohibited; more complex cycles are an application responsibility.

Some existing targets require setup by their current authority, including initiating or accepting ownership changes. Use a narrowly configured target adapter where the newly created account cannot establish that authority by itself.

An adapter must state which operation it permits, how its authority is established, whether that authority can be revoked, how it is held while the action is live, and how it is returned. It cannot promise stronger permission than the target actually grants.

Reservation-backed promises should be target enforced. A revocable role or upgradeable target remains a disclosed external dependency. Runtime code hash does not freeze proxy storage or another administrator's privileges.

## 15. Immutability, versions, and migration

### 15.1 Immutable generation

Each core generation fixes its account implementation, ownership rules, acquisition settlement, phase boundaries, recovery rules, relay, and relevant presentation binding. Existing accounts pin their modules and commitments.

There is no upgradeable proxy, beacon, admin-editable module pointer, or runtime dependency on a recommended/latest core for existing action execution.

Ordinary state changes remain possible under those fixed rules: ownership transfers, ask changes, execution, funding, credit withdrawal, and closure.

### 15.2 New modules

New operation types, integrations, and module logic changes deploy at new addresses. A compatible module may use the existing core and collection. Existing accounts never switch to it automatically.

First party modules should use immutable implementations and committed economics. A permissionless third party module may have mutable external assumptions; the core's provenance does not certify otherwise. Typed views and documentation must make supported dependency rules explicit.

### 15.3 New core

Common rule changes or core defects require a new Market, fixed account implementation, and ownership collection. Modules immutably bound to the old Market need an explicit new binding or deployment.

Accept the new collection address. Do not introduce a privileged multi-factory mint registry or flexible execution dispatcher merely to retain collection identity. A frontend may display generations together while their onchain addresses and authority remain distinct.

A release directory is informational. Consumers pin the generations they accept. Existing fixed consumers do not automatically support unknown future semantics because a directory marks them current.

### 15.4 Migration

Migration is a voluntary action specific replacement using permitted old exits.

- An escrowed asset may be recovered and reissued when its holder has that authority.
- A funded bid may be canceled, its capital recovered, and a new bid created.
- A reservation may require the resource controller's consent to replace the old executor.
- Fixed beneficiary collateral cannot be moved merely because a holder chooses a new version.
- Binding commitments without early exit must follow their existing terms.
- Protected credits remain the original beneficiaries' property at the old account unless they independently withdraw or authorize movement.

A migration helper must state the exact holder, beneficiary, backing, deadline, fee, and authority invariants it preserves. Failure should revert the supported replacement transaction. Do not claim universal equivalence between old and new arbitrary module semantics.

The factory caller becomes the new issuer. A router must not accidentally redirect issuer dependent payments or authorization when recreating an action.

No generic holder controlled migration function may sweep all assets, rewrite exercise conditions, or reassign other beneficiaries' credits.

### 15.5 Bugs and deprecation

A new deployment cannot patch old bytecode or guarantee recovery from an old defect. Recovery depends on exits that actually exist in the old deployment.

Applications can stop recommending an old generation and publish corrected deployments. An immutable permissionless factory remains callable and can continue creating old-generation actions. Deprecation is not an onchain shutdown.

### 15.6 Release manifest

Publish chain ID, source revision, compiler and settings, Market/collection address, account implementation, relay, first party modules, renderer, runtime code hashes, interface and schema versions, and any mutable external assumptions. Include bytecode/source verification references and distinguish required contracts from optional periphery.

A release's stateful bindings must never be repointed in a way that silently changes an older release. Pure libraries and stateless renderers may be shared when their behavior and interface are fixed.

## 16. Metadata, artwork, and optional Scores

Keep canonical structural metadata available from core commitments and state. Economic operations and structural reads must not depend on a renderer.

Prefer a stateless canonical renderer accepting an authenticated account or canonical render context. It should not need the Market address in its constructor. Deploy it first and pin it in Market. This removes the current circular dependency that uses a mutable metadata source to connect a renderer back to Actions.

Retain a built-in fallback. Bound external rendering gas and return-data handling; an unrestricted high-level copy of arbitrary renderer output is not a complete failure boundary. Optional module-provided artwork must remain subordinate to canonical identity and state and must have no economic authority.

Keep the original completed Actions token as the single default receipt. Both normal and fallback descriptions must identify its historical status and explain that receipt ownership grants no live execution authority, previously allocated credits or frozen recovery rights. Describe unfinalized expiry as unavailable for execution and transfer. Exclude Scores from the required deployment and lifecycle.

If optional Scores archives remain, their entitlement must be based on the completion holder or another explicitly committed art beneficiary. The current residual-based archive entitlement cannot be reused after ETH recovery becomes independently configurable. Receipt ownership and collateral recovery are different rights.

Keep the approved visual system and renderer reference material intact. This architecture work does not require redesigning the artwork or editing its approved source handoff.

## 17. Source change map

Implementation layout decision: preserve the deployed V1 source and its test suite at their existing paths. V2 uses `src/v2`, `actions/v2`, `periphery/v2`, `examples/v2`, `test/v2`, and `script/v2`. The table below records logical replacements within V2, not deletions of the historical generation.

Paths below are relative to the repository. New names are proposed and can be adjusted consistently before the ABI is frozen.

| Current or proposed path | Change |
| --- | --- |
| `src/Market.sol` | Merge canonical ERC721 ownership; retain fixed clone factory and membership; orchestrate internal mint; add exact privileged purchase/terminal endpoints; pin relay and renderer; implement one ownership bookkeeping path. |
| `src/Order.sol` | Replace with or rename to `src/ActionAccount.sol`; add policies, native offers, acquisition, reserved budgets, full context, closing holder, ETH recovery, and relay withdrawals; remove module ownership transfer. |
| `src/Actions.sol` | Remove the separately deployed ledger in the merged design; move required ERC721 behavior to Market; remove lazy issuer ownership and public mint/move authority. |
| New shared interfaces/types | Define CreateSpec, policies, offer/buyer limits, payout types, account reads, module callbacks, and schema identifiers outside implementation files. |
| New `src/PayoutRelay.sol` | Add exact stateless ETH forwarding with no administrator or custody ledger. |
| `actions/ActionBase.sol` | Strengthen full phase/context authentication, activation validation, input commitments, and per-account callback guard; provide explicit empty native sale policy. |
| `actions/ExchangeAction.sol` | Replace with separate NFTDeliveryAction and NFTBidAction; remove intrinsic ownership trading, wrapper dependency, recursive royalty inference, and blanket Market account bans. |
| New `actions/NFTDeliveryAction.sol` | Implement escrow, owner delivery, NFT native sale payouts, typed reads, and custody-derived lookup. |
| New `actions/NFTBidAction.sol` | Implement funded fills, credits, capacity, typed quotes, and bounded subject candidate queries. |
| `actions/ReservedAction.sol` | Adopt core access policy and stronger authentication; preserve reservation checks; expose operation and payee semantics; use asset-aware cleanup. |
| `actions/FeeConfig.sol` | Remove from the default new deployment; replace with fixed module fee terms or explicit issuance commitments. Preserve historical source/deployment records. |
| `reservations/IReservedActionTarget.sol` | Retain execution protocol; add a separate discoverable scope lookup extension where appropriate. |
| `reservations/ReservedActionTarget.sol` | Preserve authoritative scope state; explicitly distinguish stale pointers and liveness; retain old-reservation cleanup protection. |
| `examples/Artwork.sol` | Adapt interfaces while preserving scope derivation and target enforced reservation semantics. |
| New non-NFT example/consumer | Demonstrate a contract finding, buying, using, and verifying a reserved operation on a resource without a token. |
| `periphery/FillVerifier.sol` | Retain existing generic static query and transient snapshot logic unless a concrete integration requires changes; update usage examples for native acquisition and new reads; keep optional and do not turn it into an identity-changing execution router. |
| `periphery/ActionsRenderer.sol` | Accept account/context explicitly; remove constructor dependency on one Actions deployment; retain canonical fields. |
| `periphery/ActionsMetadata.sol` | Remove mutable bootstrap from default deployment; if retained temporarily during development, do not include an unfrozen indirection in the final immutable release. |
| `scores/Scores.sol` | Optional only; replace residual-based archive entitlement if archive support remains. |
| `script/Deploy.s.sol` | Deploy a fresh generation with explicit version identity, fixed bindings, no fee/metadata admin setup, and no mandatory Scores; emit a complete manifest. |
| Lifecycle and showcase scripts | Replace wrapper sale flows with native acquisition; demonstrate credits, typed discovery, caller preservation, and non-NFT use. |
| Existing tests | Replace obsolete module ask, lazy ownership, wrapper recovery, and blanket recipient assumptions; retain meaningful economic protections. |
| `README.md`, `docs/SPEC.md`, `docs/ACTIONS.md` | Document the new core, interfaces, module economics, queries, and explicit limits. |
| `docs/SECURITY.md` | Update authority boundaries, shared approvals, credit identity, callback phases, dependency mutability, and immutable bug limits. |
| `docs/DECISIONS.md`, `OWNER-REQUIREMENTS.md` | Append the superseding proposed/approved decisions with their real status; preserve prior history. |
| `docs/DEPLOYMENT.md`, `docs/RELEASE.md`, `docs/STATUS.md` | Separate old and new deployments, record exact validation, publish manifest, and avoid unverified gas or safety claims. |

Update every script, test, UI, renderer, and documentation reference that assumes `market.actions()` points to a different deployed contract or that `residual()` is the universal entitled party. If a compatibility getter returns the merged collection, document it explicitly.

## 18. Invariants and acceptance tests

### 18.1 Permanent invariants

| ID | Invariant |
| --- | --- |
| I01 | An account's fixed core, bound module, configuration, activation terms, deadline, and kernel policies cannot change after activation. |
| I02 | At externally observable accounting boundaries, balance covers protected credits plus reserved budget. |
| I03 | Execution and recovery cannot spend another beneficiary's protected credit. |
| I04 | Native acquisition funds do not increase preexisting execution capital before their explicit allocation. |
| I05 | Only the authenticated caller becomes controller through native acquisition, and combined execution preserves that actor. |
| I06 | Every ownership route invalidates the old offer, including transfer away and back and self transfer. |
| I07 | Module account call authority cannot invoke privileged core mint, move, completion, or burn transitions. |
| I08 | A terminal transition is irreversible and freezes closing holder and ETH recovery entitlement. |
| I09 | Receipt transfer does not transfer execution authority, credits, or recovery rights. |
| I10 | Expiry disables control, native acquisition, and live token transfer immediately, before finalization. |
| I11 | Independent accounts can compose in the same transaction without a global execution lock. |
| I12 | Structural reads and core withdrawals do not depend on a working renderer or mutable module callback. |
| I13 | Required native sale deductions are never silently waived because policy evaluation fails. |
| I14 | General ETH payout recipients observe the relay. Intentional account-originated calls preserve account identity; direct module approval calls preserve module identity. |
| I15 | New releases and release directories cannot rewrite existing account authority or liabilities. |

### 18.2 Creation and authority cases

- Failed activation reverts registration, backing movements, and minting.
- Successful activation with a non-issuer initial owner creates exactly one token and the correct controller.
- An issuer cannot attach an initial ask to a gift without the specified ownership condition.
- Policy/config mismatch is rejected by each first party module.
- Account-originated setup cannot mint early or invoke privileged terminal/ownership transitions.
- Full context authentication rejects mismatched actor, value, config, terms, and input.
- Same-account callback reentry is blocked; independent accounts using the same module can compose.
- No arbitrary owner, issuer, token operator, or receipt holder account-call path exists.
- Prefunded future account addresses do not alone stall subsequent creation.

### 18.3 Trading and accounting cases

- Plain acquisition preserves preexisting execution capital.
- The numeric example in section 8 holds at every observable stage.
- Purchase proceeds and refund credits cannot fund the purchased operation.
- Overlapping seller, buyer, royalty, and fee recipients accumulate correctly.
- Nonzero self credits and self policy payouts are rejected.
- Excessive, malformed, invalid, or reverting payout policies fail the purchase.
- Seller base proceeds and buyer gross price limits both hold.
- A delayed purchase respects validUntil.
- Transfer away and back, self transfer, partial execution, and ask replacement invalidate stale offers.
- Donations and ordinary credit withdrawal leave valid offers intact.
- A failing combined execution restores ownership, offer, credits, target state, and module capacity.
- A recipient refusing a later withdrawal preserves its credit and does not affect other beneficiaries' credits.
- A relay never distributes unrelated ETH and cannot become an alternate account execution path.

### 18.4 Recovery and receipt cases

- HolderAtClose returns only unallocated ETH to the closing holder.
- FixedBeneficiary returns only unallocated ETH to the committed beneficiary.
- Buying and canceling a conditional claim cannot bypass its exercise conditions to take fixed-beneficiary collateral.
- ETH recovery and non-ETH cleanup may name different beneficiaries and remain independently enforced.
- A third party can trigger only fixed-destination payments or authorized cleanup.
- Receipt transfer changes no recovery destination or credited balance.
- Canceled/expired token burns do not break structural account inspection or withdrawals.
- Module cleanup failure does not prevent core closure.
- Repeated cleanup cannot affect an unrelated asset or a newer reservation.

### 18.5 Complete consumer integrations

1. **NFT delivery:** given collection and token ID, derive custody, authenticate the account/module, inspect a native ask, buy and execute, and verify final custody. No event scan or offchain order object is needed.
2. **Unlisted entitlement:** remove its ask and show that the delivery entitlement remains discoverable and owner executable.
3. **Non-NFT reservation:** given a target resource and operation scope, locate the executor, authenticate its terms, acquire and execute, and verify the actual resource change from an independent consumer.
4. **Reservation replacement:** an expired pointer is not advertised as available; a new reservation can occupy its scope; old cleanup cannot erase the new one.
5. **Funded bid:** query bounded token and collection candidates, apply current eligibility and proceeds checks, fill an acceptable bid, and verify capital, capacity, credits, and delivery.
6. **Collateral claim:** acquire, transfer, exercise, surrender, and expire a position whose collateral belongs to a fixed beneficiary unless its condition is met.
7. **Compatible module release:** issue new accounts on a new module under the same core and prove old accounts still use the old module.
8. **New core generation:** demonstrate explicit consumer opt-in and unchanged old commitments; a shared UI does not confer onchain trust.
9. **Metadata failure:** exercise all required economic and structural paths with renderer failure.

### 18.6 Measurement and verification

Measure deployed bytecode and initcode, clone creation with realistic configuration sizes, listing, native purchase, purchase plus execution, partial fills, closure, credit withdrawal, and bounded query pages. Include royalty and policy paths and boundary cases where they materially change cost.

Compare physical factory/ledger merge against a separate immutable ledger only to resolve a concrete code size or cost issue. Do not claim savings without measurements.

Run focused tests while implementing each authority or accounting change. Run the complete relevant suite once for the final candidate and repeat only to resolve changes or remaining risks. Publish exact commands, results, source revision, and known limitations.

## 19. Implementation order and release gates

### Stage 1: Freeze the common semantics

Finalize types, access policies, recovery semantics, offer identifiers, callback context, and payout interfaces. Append superseding design decisions. Produce a minimal accounting and lifecycle model before adding presentation.

Exit condition: the specification contains no ambiguous use of owner, residual, sale price, execution payment, or available capital.

### Stage 2: Implement the immutable core

Build Market ownership/factory orchestration, fixed account implementation, policies, phase boundaries, credits, and relay. Add native offers and purchase plus execution. Establish invariants before bringing in the full action catalog.

Exit condition: core authority, accounting, invalidation, recovery, and receipt tests pass with minimal test modules.

### Stage 3: Port the initial modules

Implement NFT delivery, funded bids, and reserved operations against the new interface. Replace intrinsic sale logic and mutable fee dependencies. Preserve explicit royalty and seller/buyer protections.

Exit condition: each module's creation, native ownership trading, execution, cancellation/expiry, cleanup, and typed quotes match its economic specification.

### Stage 4: Add typed discovery and complete consumers

Implement custody-derived NFT lookup, reservation scope lookup, bounded bid candidates, and a real non-NFT resource consumer. Test complete contract-only transactions.

Exit condition: the supported discovery-to-outcome paths work without an indexer or offchain order data.

### Stage 5: Wire immutable presentation and versioned deployment

Adapt the renderer, retain fallback metadata, remove mandatory Scores and administrative bootstrap, update scripts, and publish the release manifest schema. Keep optional art behavior outside the economic path.

Exit condition: the deployment graph has no accidental mutable implementation, metadata, or economic pointer affecting old commitments.

### Stage 6: Verify the final candidate

Run the final relevant suite, targeted integration simulations, code size checks, and gas measurements. Update docs and interfaces from the actual bytecode candidate. Conduct an independent review of the permanent authority and accounting boundaries before a real deployment decision.

Exit condition: source, ABI, tests, manifest, documentation, and intended deployment configuration agree. The writeup itself performs no source modification or deployment.

## 20. Verification status and sources

### Completed for this writeup

- Rechecked the repository head and pinned the baseline commit.
- Reviewed the current factory, account, token, modules, reservation helpers, payment and metadata dependencies, and relevant project documentation.
- Independently checked accounting, callback authority, discovery, and release decisions for consistency.
- In the preceding architecture pass, exercised the proposed settlement identities in an abstract executable model. This was not an EVM or Solidity test.

### Still required during implementation

- Compile the proposed contracts and freeze the final ABI.
- Run the new invariants and integration tests against actual implementation.
- Measure bytecode, initcode, and gas.
- Validate third party target integrations individually.
- Verify the release manifest against actual deployed bytecode if and when deployment is authorized.

No new security audit, gas result, or deployment validation is claimed by this document.

### Baseline source references

- [Market factory](https://github.com/ripe0x/market/blob/c10daa7db68b8c4a9fa30fb02b052ed11141e0c6/src/Market.sol)
- [Order account and current IAction interface](https://github.com/ripe0x/market/blob/c10daa7db68b8c4a9fa30fb02b052ed11141e0c6/src/Order.sol)
- [Actions ownership token](https://github.com/ripe0x/market/blob/c10daa7db68b8c4a9fa30fb02b052ed11141e0c6/src/Actions.sol)
- [Shared action authentication](https://github.com/ripe0x/market/blob/c10daa7db68b8c4a9fa30fb02b052ed11141e0c6/actions/ActionBase.sol)
- [ExchangeAction](https://github.com/ripe0x/market/blob/c10daa7db68b8c4a9fa30fb02b052ed11141e0c6/actions/ExchangeAction.sol)
- [ReservedAction](https://github.com/ripe0x/market/blob/c10daa7db68b8c4a9fa30fb02b052ed11141e0c6/actions/ReservedAction.sol)
- [Reservation helper](https://github.com/ripe0x/market/blob/c10daa7db68b8c4a9fa30fb02b052ed11141e0c6/reservations/ReservedActionTarget.sol)
- [FeeConfig](https://github.com/ripe0x/market/blob/c10daa7db68b8c4a9fa30fb02b052ed11141e0c6/actions/FeeConfig.sol)
- [Metadata source](https://github.com/ripe0x/market/blob/c10daa7db68b8c4a9fa30fb02b052ed11141e0c6/periphery/ActionsMetadata.sol)
- [Current specification](https://github.com/ripe0x/market/blob/c10daa7db68b8c4a9fa30fb02b052ed11141e0c6/docs/SPEC.md)
- [Historical owner requirements](https://github.com/ripe0x/market/blob/c10daa7db68b8c4a9fa30fb02b052ed11141e0c6/OWNER-REQUIREMENTS.md)

### Primary architectural references

- [ERC721](https://eips.ethereum.org/EIPS/eip-721): ownership and transfer interface for distinguishable positions.
- [ERC1167](https://eips.ethereum.org/EIPS/eip-1167): clones delegating to a fixed implementation.
- [ERC2981](https://eips.ethereum.org/EIPS/eip-2981): royalty information, including the distinction between information and universal enforcement.
- [OpenZeppelin access control](https://docs.openzeppelin.com/contracts/5.x/access-control): target ownership, ownership acceptance, and role administration constraints.
- [OpenZeppelin proxy upgrade pattern](https://docs.openzeppelin.com/upgrades-plugins/proxies): the authority introduced by a replaceable implementation.
- [Uniswap protocol behavior](https://developers.uniswap.org/docs/get-started/concepts/how-uniswap-works) and [protocol overview](https://developers.uniswap.org/docs/protocols/overview): immutable core deployments and separate supporting contracts spanning versions.

These references support the standards and architectural distinctions. The specific Market changes, policies, and acceptance criteria in this document are proposed design decisions.
