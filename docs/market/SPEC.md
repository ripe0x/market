# Market design specification

## Status and scope

Date: December 10, 2026.

This specification describes the first canonical Market release, `1.0.0`. The implementation lives under `contracts/`, with current examples, tests and scripts under their `market/` paths. It includes the approved audit corrections, canonical naming decision, separation of action rights from ordinary funded offers, native NFT income and rate permissions, and the approved native ERC1155 ownership and execution redesign. [STATUS.md](STATUS.md) records actual execution evidence for named snapshots; this specification defines the required behavior. Earlier review does not establish coverage for later source changes.

Sections describing a single controller, whole position acquisition and frozen closing holder apply specifically to unique `ActionAccount` positions. [QUANTITIES.md](QUANTITIES.md) is the normative quantity supplement, including the common native acquisition interface, per holder orders, unit claims, supply and use receipts. [EXECUTION-PROFILES.md](EXECUTION-PROFILES.md) specifies the concrete execution environments. Ordinary `OfferAccount` semantics are specified in [Rights and funded offers](OFFERS.md), which is part of this specification. All account kinds share protected beneficiary credits, immutable commitments and independently authenticated modules. An ordinary offer has no live ownership NFT.

The architecture originated in an earlier development review. [HISTORY.md](HISTORY.md) preserves those source snapshots, proposed layouts and deployment records. They do not define the addresses or ABI of this canonical release.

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
17. [Canonical source layout](#17-canonical-source-layout)
18. [Invariants and acceptance tests](#18-invariants-and-acceptance-tests)
19. [Release gates](#19-release-gates)
20. [Verification and design history](#20-verification-and-design-history)

## 1. Decisions and release boundaries

| ID | Decision |
| --- | --- |
| D01 | Keep an isolated account for each action and an ERC1155 unique unit or quantity balance representing its ownership. The underlying operation does not have to concern an NFT. |
| D02 | The factory, canonical membership registry and ERC1155 ledger share one immutable `Market` contract. The unique, ordinary offer and series account implementations are separate and fixed. Current sizes and local gas measurements are recorded in [MEASUREMENTS.md](MEASUREMENTS.md). |
| D03 | Keep fixed-price ETH ownership asks in the account kernels. A unique account has one ask and a series has one per seller. An ordinary offer has committed fill conditions. |
| D04 | Provide native purchase and native purchase plus execution. Both acquire ownership for the authenticated caller. |
| D05 | Commit execution access, holder cancellation, and ETH recovery policies at creation. Require the module to validate those policies during activation. |
| D06 | Protect seller payments, module payouts, and buyer refunds as credits. Reserve incoming purchase funds before external policy evaluation. |
| D07 | Route general ETH withdrawals through an immutable, stateless payout relay. Intentional operation calls continue to originate from the action account. |
| D08 | Authenticate complete callback context, including activation configuration and execution or cleanup input. Keep module call phases separate from privileged core transitions. |
| D09 | Keep creation and activation atomic. Permit authenticated module setup calls, without introducing a universal pending setup lifecycle. |
| D10 | Use separate NFT delivery, funded NFT bid and reserved operation modules. |
| D11 | Require useful typed reads and discovery for every shipped module. Reuse authoritative custody or reservation pointers where possible. |
| D12 | Provide bounded bid candidate queries where multiple bids share a subject. Do not maintain a universal best bid or global action search engine. |
| D13 | Preserve full caller identity through acquisition, execution, refunds, and module authorization. Routers do not receive implicit authority to impersonate another issuer or buyer. |
| D14 | A completed unique right keeps its token as a historical receipt. Canceling or finalizing expiry burns it. Ordinary offers and consumable series issue separate receipts under their own rules. Freeze recovery entitlements independently of receipt ownership. |
| D15 | Keep artwork outside authority and accounting. Remove mutable metadata indirection from the default deployment where a stateless renderer solves the dependency cycle. |
| D16 | Keep the core free of protocol fees, administrators, upgrade pointers, global execution locks, and shared custody. |
| D17 | Ship module changes as new addresses. Ship common core changes as a new Market, account implementation, and collection. |
| D18 | Treat migration as voluntary replacement under the old action's permitted exits. Do not add a universal holder controlled asset sweep or migration override. |
| D19 | Use a separate maker-controlled offer account for ordinary funded conditions. The actual factory caller is its immutable maker; the resolved delivery recipient is fixed. |
| D20 | Allow the maker of a completed ordinary offer to claim one optional collectible receipt to a chosen recipient. Receipt transfers do not change capital, cancellation authority or beneficiary credits. |
| D21 | Deploy `NFTBidOffer` as the default funded NFT bid module. Keep `NFTBidAction` available for the explicit transferable position use case. |
| D22 | Represent assigned NFT income and bounded future fee setting as two ordinary, perpetual `OwnerOnly` Market rights. Keep their module, canonical accounts, rate ceiling and authority rules fixed. |
| D23 | Require exact fee consent at NFT account activation and preserve the accepted rate and recipient for the account's entire lifetime. A Rate right exercise changes only the default for future activations. |

### Initial scope

The first release includes unique and quantity ownership, native partial fills and unit claims, aggregate reserved mint and reusable license examples, concrete account/shared/wallet execution profiles, ETH settlement for native ownership purchases, separate NFT delivery and ordinary funded bid modules, a reserved operation module, native NFT income and rate rights, typed discovery, and a concrete non-NFT consumer example. The transferable bid position module is optional. Test fixtures also exercise fixed beneficiary collateral recovery and interface-only offer composition.

The general action model can support other assets and operations through modules. That does not require a generic core ledger for every token standard or settlement currency.

The following are outside this release: native auctions, native price curves, ERC20 ownership purchase settlement, global enumeration of every action or income source, automatic best offer selection, arbitrary account upgrades, generic custody graphs, universal migration, a core protocol fee switch, general governance, or a required protocol token.

The funded bid module's price schedule governs its NFT acquisition operation. Native ownership asks remain fixed.

## 2. Terms and identities

| Term | Definition |
| --- | --- |
| Market | One immutable core generation and its canonical ownership collection. |
| Action account | An isolated fixed implementation clone containing one action's commitments, backing, credits, lifecycle, and native offer. The account holds the action independently of its current token owner. |
| Ordinary offer | An isolated fixed implementation clone containing funded conditions, fixed maker and recipient, credits and lifecycle. It has no live ownership token. |
| Maker | The actual caller of `Market.createOffer`, permanently entitled to offer cancellation and terminal unallocated ETH. |
| Offer recipient | The immutable destination for delivery under the chosen offer module. It may differ from the maker. |
| Module | The fixed implementation defining an action's particular operation, validation, economics, and cleanup. |
| Issuer | The authenticated caller of `Market.create`. It is permanently recorded. A router calling the factory is the issuer unless a separate explicit authorization design says otherwise. |
| Token owner | The holder of a unique ERC1155 unit, including the holder of a completed receipt or an expired token that has not yet been finalized. |
| Controller | The current owner while the action is active and unexpired. Returns zero once expired or terminal. |
| Actor | Authenticated activation, acquisition, execution or release actor, passed through internal dispatch. Withdrawal, direct cancellation and expiry finalization do not set this context. |
| Closing holder | The token owner captured when the action enters a terminal state. It never changes afterward. |
| ETH recovery beneficiary | The party entitled to unallocated ETH after closure under the action's immutable recovery policy. |
| Credit beneficiary | The party to whom a recorded ETH credit is owed. Credits are independent of ownership and recovery policy. |
| Income right | The perpetual permission to collect credits assigned to the canonical income account and allocate its available capital. |
| Rate right | The perpetual permission to set the NFT fee default offered to new accounts, within an immutable 100 bps ceiling. |
| Accepted NFT fee | The rate and recipient saved in an account's activation terms after exact creator consent; every fee charged by that account uses this tuple. |
| Acquisition price | The gross amount paid to acquire ownership of the action. |
| Execution value | The explicitly designated ETH supplied for the underlying operation. |
| Execution capital | ETH available to module execution after protected credits and any in-flight reserved budget are excluded. |
| Target | The contract enforcing or performing the underlying operation. |
| Scope | A module or target specific identifier for a resource and operation. The core does not impose an NFT or universal asset schema. |

Avoid a single ambiguous `owner` or `residual` getter for all these roles. An implementation can retain compatibility aliases when useful, but the canonical interfaces and documentation must distinguish control, token ownership, cleanup, and ETH recovery.

## 3. Contract architecture

### 3.1 Market

`Market` combines factory, provenance registry and ERC1155 ownership ledger.

Responsibilities:

- Deploy three fixed account implementations through exact code hash checked stateless deployers; bind the payout relay, structural metadata helper and optional artwork renderer.
- Create accounts with immutable commitments, forwarding the designated creation value.
- Register disjoint right or offer membership before activation callbacks so modules can authenticate the account kind.
- Orchestrate atomic activation, mint a right internally after activation, and mint an ordinary offer receipt when the maker claims it after completion.
- Maintain ERC1155 ownership, balances, approvals, and transfers.
- Perform narrowly authenticated native purchase ownership changes and terminal token handling.
- Expose canonical account lookup from token ID.

Unique, series and ordinary offer IDs are `uint256(uint160(account))`. Separate use receipt IDs occupy the range above `type(uint160).max` and resolve to their source series. Unknown IDs are rejected. A series has no single owner getter.

The ledger stores ERC1155 ownership across mint, transfer, burn and completed receipt paths.

The factory mints internally for the account it just created. There is no public mint endpoint or separate ownership ledger in the release graph.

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

Modules authenticate accounts against an accepted immutable Market and their own binding. Operation state such as fill counts is keyed by account. They implement operation specific behavior, typed views, and their native ownership sale policy. `NFTFeeRights` additionally maintains the bounded default for future NFT activations, controlled only through its fixed Rate account. Trading modules bind that policy and its income recipient at construction and snapshot accepted fee terms for each new account.

Canonical Market membership proves that an account uses that core's rules. It does not certify that an arbitrary module is useful, immutable in all dependencies, or economically sound. Consumers explicitly choose the modules they support.

### 3.4 PayoutRelay

The relay forwards exactly `msg.value` to the requested recipient with empty calldata and reverts on failure. It has no administrator, credit ledger, configurable implementation, arbitrary calldata forwarding, or spending authority over other funds.

The relay must never forward its entire balance. Unrelated or forced ETH is not part of the current payment. The account remains the holder of all credit accounting and beneficiary authorization.

### 3.5 Periphery

Readers, renderers, previews, and specialized consumers are optional. Core ownership, execution, cancellation, and withdrawals must work without a functioning website, indexer, renderer, or convenience router.

## 4. Creation and atomic activation

### 4.1 Creation commitments

The canonical creation types are declared in [MarketTypes.sol](../../contracts/MarketTypes.sol). Their field order below matches the current compiled definitions.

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
- A fixed ETH recovery beneficiary must be nonzero and cannot be the new account itself or the canonical payout relay.
- Holder recovery must use a canonical empty fixed beneficiary field.
- The initial token owner must be nonzero after resolving the issuer default and cannot be the account itself or the canonical payout relay.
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

Failure anywhere reverts deployment, membership, external setup, and minting in the same transaction. Activation callbacks can observe membership, commitments and the current setup phase. No unfinished issuance persists between successful transactions.

An optional creation convenience can include an initial native ask. It must use the same offer rules as later listing. For the first release, an issuer may create an initial ask only when it is also the initial controller. Creating a gift for another owner must not silently authorize selling that owner's new position. Otherwise, create the action unlisted and let its controller list it.

### 4.3 Setup authority

Activation calls are restricted to the immutable bound module and the authenticated activation context. Shared module approvals can move only the issuer's configured assets into its account or establish the authorized target reservation.

Authenticated activation validates complete configuration and callback context before using the account setup call path.

Prefunding or unsolicited tokens at a prospective account address must not alone block issuance. Do not require that an address have no prior balance or unrelated holdings. Do not depend on granting authority to the factory's next predicted CREATE address. Establish authority against an already deployed authenticated account or adapter.

Membership during activation is a provenance fact, not a claim that the action is already active, owned, backed, or tradable.

## 5. Lifecycle, phases, and authority

### 5.1 Persistent lifecycle

The persistent states are `None`, `Active`, `Completed`, `Canceled`, and `Expired`.

Terminal states never return to active. A finite deadline becomes effective at `block.timestamp >= deadline`, even if no one finalizes expiry.

`isActive()` means persistent state is Active and the deadline has not passed. It must not include the current transient phase. An executing action remains active until completion, so a target can correctly inspect it during execution.

Offer availability separately requires an idle account. Neither `isActive()` nor a quote guarantees successful execution for arbitrary input or future external state.

### 5.2 Phase boundaries

Exact enum names are an implementation detail. The following authority separation is mandatory.

| Phase | Module may request account calls | Module may allocate execution credits | Privileged core ownership operation |
| --- | --- | --- | --- |
| Idle | No | No | ERC1155 transfer under lifecycle rules |
| Activating | Yes, using authenticated setup context | No in the initial core | None |
| Acquiring | No | No | Only the exact pending native purchase movement |
| Executing | Yes, within available capital | Yes | None |
| Releasing | Yes, with zero ETH value | No | None |
| Withdrawing | No | No | None |
| Finalizing | No | No | Exact creation, completion marking, or terminal burn |

Public account entrypoints for ask changes, acquisition, execution, cancellation, expiry finalization, cleanup and ETH withdrawals require Idle. Specifically authenticated callbacks and core transitions use their assigned phases. Structural views and passive ETH or token receiver hooks remain usable during activation, execution, and withdrawal so backing receipt and target refunds can succeed. ERC1155 operator approval changes and metadata refresh do not impose the account's Idle gate. Passive hooks must not initiate another operation or confer lifecycle authority. Combined purchase and execution must never expose an idle interval between its stages.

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

ERC1155 operator approval is collection wide transfer authority. It does not independently authorize execution, ask changes, cancellation, or collateral withdrawal. An operator can still exercise its standard transfer authority, which may change who owns the action.

### 5.4 Terminal transition

The kernel must capture the token owner as closing holder, resolve the ETH recovery beneficiary, invalidate the offer, and enter the terminal state under a core only finalization phase.

Completion preserves the token as a receipt. Cancellation and finalized expiry burn it. The account's structural records and credits remain readable after any burn.

A module returning `complete == false` leaves the action active, subject to deadline and remaining module conditions. Successful partial execution still invalidates the old offer.

Cancellation and expiry finalization must not depend on a successful module cleanup callback. Cleanup is separately callable, so a failing external target does not prevent the core from recording closure. This does not guarantee that every external asset can be recovered from a broken target.

## 6. Ownership and historical receipts

All ownership changes use one bookkeeping path: initial mint, ordinary transfer, safe transfer, native purchase, self transfer, and terminal burn.

Every relevant change updates ownership epoch and offer revision and invalidates the previous ask. This must happen before a safe transfer recipient callback can run. Do not retain a privileged movement path that bypasses the normal ownership bookkeeping.

Live transfers require an idle, active, unexpired action. Self ownership by the account and ownership by the canonical payout relay are prohibited. The shared ledger update path rejects both destinations on issuance and every transfer route, including completed receipts. A self transfer by the current holder may follow ERC1155 behavior, but it must still invalidate the offer.

Native purchase uses an ERC1155 safe transfer to the authenticated caller, including the required contract receiver check. The account remains in Acquiring throughout that hook, with credits and ownership bookkeeping already applied; rejection rolls back the entire transaction.

Do not preserve blanket prohibitions against all other Market accounts as recipients. Factory membership does not describe a recipient's asset management capability. An account or application that receives a child action must have a module capable of managing it; unsupported or unsolicited holdings do not gain a universal recovery guarantee.

Completed receipts can transfer while the account is idle, independently of the old execution deadline. Receipt transfers must not change closing holder, ETH recovery beneficiary, credited balances, or asset cleanup authority. Completed receipts have no native live action ask.

Core views must distinguish:

- `controller()`: live authority, zero when expired or terminal.
- `tokenOwner()`: current token holder when a token exists, zero after burn.
- `closingHolder()`: immutable historical holder recorded at closure.
- `resolvedEthRecoveryBeneficiary()`: immutable destination of unallocated ETH after closure, unset before closure.

Market's custom `ownerOf` convenience reverts with NotToken without a unique unit or receipt and with NotUnique for a series. This does not advertise ERC721 conformance. Account inspection must not inherit that revert when a zero or terminal status is sufficient.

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

- Any positive quantity ownership transfer, including a self transfer. Zero amount ERC1155 transfers do not invalidate an order.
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

These purchase entry points are implemented in [ActionAccount.sol](../../contracts/ActionAccount.sol), with `BuyLimits` declared in [MarketTypes.sol](../../contracts/MarketTypes.sol). The signatures and tuple field order shown here are the current canonical API.

`maxPrice` bounds the gross acquisition price. `validUntil` is a buyer selected transaction deadline; zero disables the extra buyer deadline. A finite value is valid through that timestamp and invalid afterward. The account deadline remains exclusive and independently enforced. A buyer needing a minimum remaining action lifetime can choose a corresponding transaction deadline.

Ownership always goes to the caller. There is no unauthenticated buy on behalf of another actor in the initial core. Gifts can use ERC1155 safe transfers. The new executeTo and common buyUnitsAndExecute surfaces carry a requested beneficiary in authenticated context. Each module enforces its declared output policy; the existing unique module input formats retain their explicit recipient semantics.

### 7.4 Acquisition flow

Before the first external call, capture the caller, seller, expected offer, price, current revisions, buyer freshness limit, and optional execution input hash. Enter the acquisition guard and reserve all incoming ETH.

Validate the local offer and limits. Obtain one bounded native sale policy result from the bound module using authenticated account state and explicit seller, buyer, price, and seller terms. Validate that result and allocate all acquisition payments and any overpayment refund as credits.

Consume the offer and perform the exact pending core ownership transfer to the caller. Preserve one continuous guard.

For plain purchase, finish with all incoming acquisition funds allocated and no reserved budget remaining.

For purchase plus execution, release only the designated execution budget, install authenticated execution context for the original caller, and invoke the normal internal execution dispatcher. Do not call `this.execute()` or use `tx.origin`.

If execution fails, purchase, credits, refund, ownership, offer consumption, module effects, and target effects revert together.

### 7.5 Native sale policy

Make native sale settlement an explicit method of the bound module interface. `ActionBase` can implement a clear empty payout default. A revert, malformed answer, or unsupported policy implementation must never be treated as that empty default.

The policy returns a bounded list of beneficiary and amount pairs. The fixed protocol limit is eight total payout entries, including zero entries, under the bounded sale policy call. Zero amounts may be ignored but still count toward that bound. The policy can use a beneficiary splitter if a supported action requires more distribution destinations.

Requirements:

- Sum of deductions cannot exceed price.
- Nonzero payouts cannot name zero, the paying action account itself or its canonical payout relay.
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

Reject nonzero credits to zero, the paying account itself or its canonical payout relay. A liability owed to the account itself can otherwise be released back into the same balance and become execution capital without an independent creditor's decision. The relay has no authority to claim or redirect a liability and rejects payments to itself. Fixed ETH recovery, positive accepted NFT fee terms and ownership destinations also reject that relay. Excluding it from ownership prevents HolderAtClose from resolving recovery to that unusable beneficiary. Zero amount entries create no liability. Credits to other Market accounts remain allowed.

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

Shared types are declared in [MarketTypes.sol](../../contracts/MarketTypes.sol), and the module callback interface is declared in [IActionModule.sol](../../contracts/IActionModule.sol). The following excerpt reproduces the current callback signatures:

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

`Payout` is the shared tuple `(address beneficiary, uint256 amount)`, with the amount expressed in wei. Native purchase limits use the `BuyLimits` tuple above. These declarations belong to the canonical `1.0.0` ABI. Any breaking change follows the explicit version and adoption rules in [section 15](#15-immutability-versions-and-migration).

Before activation, execution, module cleanup, or authority relevant native sale policy evaluation, the account kernel must compare the module's current runtime code hash with its recorded commitment. A mismatch fails that module dependent operation. Structural reads, permitted cancellation, expiry finalization, and ETH withdrawals remain independent of module callbacks. This check does not freeze proxy implementation storage or other external dependencies.

Authority bearing callbacks must authenticate canonical membership against the expected Market, bound module identity, phase, actor, supplied value where applicable, immutable configuration, established activation terms, and the exact operation input.

Use readable phase specific context or a context commitment that includes input hash and all authority bearing fields. Activation context includes issuer, initial owner, designated creation value, and kernel policies. Execution and release context include the original actor and exact input hash.

First party module callback handling must prevent reentry into another authority bearing callback for the same account while its callback is active. Key this guard by the authenticated calling account, never an unchecked supplied account parameter, and apply it across activation, execution, and release. Clear it on successful return; a revert restores it on failure. Different accounts must remain able to compose through the same module. Complete context matching does not by itself establish single entry.

Read only previews authenticate the candidate's provenance and binding, but they do not require an execution phase or confer authority. They may return explicit unavailable results or revert under their documented interface.

The core's module call API permits:

- Setup calls during Activating.
- Authorized value bearing calls during Executing, within available capital.
- Zero value cleanup calls during Releasing.

Only execution may allocate ordinary module credits. Modules have no privileged ownership transfer endpoint.

Each first party module must verify its actual economic outcome through authoritative state where available. An emitted event, successful low level call, or untrusted return value alone is insufficient proof of delivery or reservation consumption.

## 10. Initial action modules and economics

### 10.1 Explicit initial economic policy

The following economic terms describe the default modules and the separately available transferable bid position. The default deployment selects `NFTBidOffer` for funded NFT bids.

| Module and operation | Acquisition economics | Execution economics |
| --- | --- | --- |
| NFTDeliveryAction | NFT trading module fee plus underlying NFT royalty under seller limits | Zero execution payment and no second delivery charge |
| NFTBidOffer fill | No live ownership acquisition | Funded NFT purchase price, module fee, royalty and minimum seller proceeds; fixed delivery recipient |
| NFTBidAction ownership resale | No ownership sale fee or underlying NFT royalty by default | Separate from the bid's eventual fills |
| NFTBidAction fill | Does not acquire the bid position | Funded NFT purchase price, module fee, royalty, and minimum seller proceeds |
| ReservedAction ownership resale | No ownership sale charge by default | Separate committed exercise price |
| ReservedAction exercise | Does not add an acquisition charge | Exact exercise price, exact target call value, remainder credited under the module's declared payee rule |
| NFTFeeRights income permission | No ownership sale charge | Zero supplied ETH; collect assigned credits from bounded sources and credit available capital to a selected beneficiary |
| NFTFeeRights rate permission | No ownership sale charge | Zero supplied ETH; set the default for future NFT activations within zero through 100 bps |

The canonical NFT fee policy starts with a 100 basis point default and has an immutable 100 bps ceiling. Every trading module permanently binds the `INFTFeePolicy` address and its income recipient in its constructor. The canonical policy's Rate NFT holder may select a future default from zero through 100 bps. A creator supplies `expectedFeeBps` in module config, and activation requires an exact match. It snapshots `abi.encode(uint16 feeBps, address feeRecipient)` once before NFT custody calls. A changed rate, even a lower one, causes activation to revert until the creator explicitly accepts it.

Every existing account uses its accepted activation terms for all subsequent fee quotes, partial fills and delivery ownership resales, independently of the policy's later default or availability. Funding, ownership transfers and changes in the default do not replace the tuple. `feeBps()` on a trading module reports the current default for new accounts; `viewOf(account)` reports that account's accepted terms. Changing module logic, policy binding, income destination or the ceiling requires a new deployment and explicit adoption.

The core remains fee free. The Income and Rate permissions are defined by an ordinary immutable module, with no core fee switch or upgrade authority. Resale of a bid position, reserved position or fee right has no module deduction. Users remain free to choose other modules and policies on the same core. No trading volume or future income is promised, and the Rate holder may set future fees to zero.

### 10.2 NFTDeliveryAction

This module represents unconditional delivery of one escrowed NFT to its controller's chosen recipient.

Required policies: OwnerOnly execution, holder cancellation enabled, HolderAtClose ETH recovery. Non-ETH cleanup returns the configured NFT to the frozen closing holder or a destination that holder authorizes.

Activation must authenticate the issuer, validate the configuration, escrow only the configured issuer asset using the module approval, and verify custody with the NFT's ownership state. Prefunding alone does not authorize taking somebody else's NFT.

Execution requires zero supplied ETH. It transfers the configured NFT to the explicit valid recipient, verifies resulting ownership, and completes. A recipient equal to the paying/delivering account cannot count as delivery. Direct output to another contract is allowed under documented recipient semantics; factory membership alone is not a rejection rule.

Use a documented transfer method consistently and verify custody afterward. Native completed ERC1155 receipts use safeTransferFrom with quantity one and the required receiver check. For the initial module, preserve callback free `transferFrom` delivery and make the caller responsible for choosing a recipient capable of managing the asset. A separate safe delivery adapter can be added when required.

Native ownership sale policy first requires a bounded ownership query confirming custody of the configured NFT. It then applies the fixed NFT trading fee and the underlying NFT's ERC2981 royalty. Query and validate support and results. Preserve the existing cap at price minus module fee, then apply the seller's royalty limit and minimum base proceeds. A failed required lookup or invalid nonzero recipient cannot silently become zero royalty. Standalone purchase checks present custody; acquisition and execution together additionally require successful delivery.

Do not recursively unwrap other action accounts to infer royalties. The first party delivery module is not a universal wrapper for live capabilities. Reject this generation's active or expired but unfinalized action tokens as delivery backing; native ownership asks already serve those positions. Completed receipts may be handled as ordinary collectible tokens because they carry no live authority. Other generations or assets with unusual lifecycle behavior require explicit integration semantics rather than a promise of universal recovery.

NFT delivery exposes its operation, typed discovery, cleanup and required native sale policy. Ownership asks, acquisition accounting and privileged ownership transitions belong to the core.

### 10.3 Optional NFTBidAction position

This optional module represents transferable control of a funded bid position that purchases eligible NFTs for the current controller. The ordinary `NFTBidOffer` module instead binds a fixed maker and recipient and has no live NFT; its complete semantics are in [OFFERS.md](OFFERS.md).

Required policies: ModuleControlled execution, holder cancellation enabled, HolderAtClose ETH recovery. Execution requires zero supplied ETH; payment comes from available capital.

Keep validated token specific or collection wide criteria, a committed price schedule, maximum fills, and observable remaining capacity. State is keyed by account. A future change in ownership changes the purchase beneficiary, not the committed token criteria or schedule.

On fill, authenticate the original actor, validate token eligibility, funding, deadline, and remaining fills, and compute the current gross price and deductions. Apply the same strict ERC2981 support/result validation and price-minus-fee royalty cap used for NFT delivery sales. A failed required lookup or invalid nonzero receiver must fail the fill rather than erase the royalty. Enforce the seller's minimum proceeds and the core's zero/self-beneficiary credit rules. Move only the actor's chosen eligible NFT using the module's approval, verify delivery to the current controller, and allocate seller, royalty, and module fee credits. Advance fill count before any path that could reuse the same capacity, with full transaction rollback on failure.

Complete after the final permitted fill. Partial fills invalidate a native ownership ask. Replenishing capital does not.

Reject both specific token and collection bids on the bound Market's ownership collection, including completed receipts. Generic NFT criteria do not describe a live action's remaining capital, capacity or external permissions. Native ownership asks continue to serve live positions. Any later capability bid must define the economic conditions it accepts. Other generations are external collections and receive no implicit capability validation. The bid configuration includes exact `expectedFeeBps` consent and contains no minimum action lifetime field; its encoding is identified by `market.nft-bid.config.fee-terms.1`.

Native ownership resale of the bid position uses the empty payout policy by default. It does not apply a royalty for an NFT that has not yet been purchased. An ownership quote does not certify available capital, remaining fills or immediate fillability. Underfunded or future bids can remain valid positions. A consumer purchasing for particular funding or capacity conditions checks those conditions atomically with acquisition.

Add the bounded candidate index described in section 12.

### 10.4 ReservedAction

This module represents a target enforced reservation for a committed operation.

Preserve target, operation, exercise price, target value, deadline, and runtime code commitment. Move the owner only choice into the core execution access policy instead of maintaining two potentially conflicting flags.

For the initial module, require holder cancellation enabled and HolderAtClose ETH recovery. No initial ETH funding is required for its normal exact payment flow; unrelated ETH remains subject to the declared recovery policy.

Activation must authenticate the issuer's authority and obtain the executor's consent before requesting the target reservation. The module calls the consent target through the authenticated account to approve the exact issuer, module as operator, operation hash, deadline and target value. The target consumes that approval when granting the matching resource-authorized reservation. The module then verifies recorded executor, operation hash, deadline, target value and reserved state. A successful reserve call by itself is not proof. Pending consent can be replaced or cleared by its executor; granted reservations retain their original lifetime and cannot be overwritten.

Native ownership quote and settlement require the target's committed runtime code hash and a bounded readable grant in Reserved state with matching operation hash, deadline and target value. The policy returns no deductions. These checks establish currently recorded backing without promising future target availability or an arbitrary business outcome. Consumers needing a particular outcome can check it after atomic acquisition and execution.

Execution requires exact supplied value equal to the committed exercise price. It forwards targetValue, calls the precise target entry point, and verifies consumption. Preserve the current documented payee rule: OwnerOnly execution credits the remainder to the issuer; ModuleControlled execution credits it to the current controller. Expose this rule explicitly in typed views. Additional beneficiary arrangements belong in a separately specified module version.

Target input may remain dynamic where the target's operation contract validates it. The module must call the committed method with the committed operation; it does not provide an arbitrary target/calldata escape path.

The returned execution result is raw call returndata. Consumers decode the ABI encoded `bytes` wrapper before interpreting the target's inner result.

Terminal cleanup calls the target's idempotent release operation and requires a readable state other than Reserved. `ReservationCleanup(account, target, state)` reports the observed result, including cleanup after consumption or a prior release. It does not claim a new release transition on every invocation or infer a token or ETH recipient from a universal residual address.

The reference switchboard admits only the canonical 64 byte encoding of its resource and desired boolean setting, with zero target value. Unsupported encoding or payment terms fail before the grant is recorded. A positive action execution price remains valid and is credited in full to the mode's designated payee. The generic target helper passes the proposed value to its resource authorization hook so other targets can validate their own payable operation terms. The switchboard grant survives resource ownership or operator approval changes; resource transfer applications must account for this existing entitlement.

### 10.5 Conditional collateral test module

Include a small test module proving that owning an action does not grant unconditional withdrawal of its backing.

An issuer commits collateral with FixedBeneficiary ETH recovery, a holder may acquire and transfer the action, and only satisfying its exercise condition grants the specified result. Cancellation or expiry returns unused collateral to the committed beneficiary. Existing payment credits remain independent.

This is a verification fixture for the generic architecture. It does not require shipping a new financial product in the initial production deployment.

### 10.6 NFTFeeRights

`NFTFeeRights(IMarket market, uint16 initialFeeBps, address incomeOwner, address rateOwner)` fixes the Market and initial owners. Its permissionless `initialize()` issues exactly two ordinary accounts atomically to those owners. Activation requires self issuance during the expected phase, canonical provenance, the exact role, fixed owner and complete lifecycle policy. Additional externally created accounts cannot obtain either authority. `currentFee()` remains unavailable until both accounts have been initialized.

The two config encodings are `abi.encode(Role.Income)` and `abi.encode(Role.Rate)`, enum values zero and one, under schema `market.nft-fee-rights.config.1`. Their activation terms encode the role and maximum rate. Both use `OwnerOnly`, deadline zero, cancellation disabled, zero activation funding and `HolderAtClose` with a zero fixed beneficiary. Every valid execution returns `complete == false`. There is no terminal release or administrator reassignment.

The Income role takes `abi.encode(address recipient, uint256 minimumAmount, address[] sources)` with zero supplied ETH. It accepts at most 32 entries that are canonical action or offer accounts from this Market, excluding itself. Through the authenticated income account it calls only `withdrawCredit(incomeAccount)` on each source, receiving only credits already assigned to that account. It then requires available capital to meet the minimum and allocates all of it as a protected beneficiary credit. Zero, the income account and the canonical relay are invalid beneficiaries. An empty source list can allocate capital already received; duplicate sources are harmless after their first withdrawal. All effects revert if any source or the minimum check fails. The beneficiary later uses the ordinary credit withdrawal API.

Pending credits assigned to the income account, capital already received but not allocated, and future assigned fees remain attached to its NFT across ownership transfers. Credits already allocated to a beneficiary remain that beneficiary's property, including the prior holder's native sale proceeds and any acquisition refund. Those liabilities never become claimable income. There is no universal source registry or aggregate income guarantee; claims name a bounded set of sources.

The Rate role takes `abi.encode(uint16 newFeeBps)` with zero supplied ETH and changes only the future default within zero through 100 bps. It cannot change an existing account's activation terms, the income destination, the ceiling, module code or policy bindings. Income and Rate can have different owners, so an income purchaser accepts the separate rate authority and the possibility of a zero future default.

Both roles use ordinary native asks, transfer rules and `buyAndExecute`. Their inherited native sale policy has no deductions. Successful execution invalidates the previous ask, even though the permission remains active. A buyer may atomically acquire and collect with a minimum amount, or acquire and set a new future default. Their holder has no generic account call, token approval, asset rescue or universal migration path. The complete integration reference is [FEE_RIGHTS.md](FEE_RIGHTS.md).

## 11. Readable commitments and typed views

Core structural reads must remain available without executing arbitrary module or renderer code.

Expose equivalent views for Market identity, account implementation identity, issuer, module, module runtime code hash, configuration, activation terms, commitment hash, token ID, state, phase, deadline, active status, controller, token owner, closing holder, execution access, holder cancellation, ETH recovery policy, resolved beneficiary, available capital, total credits, individual credit, offer, ownership epoch, and offer revision.

The commitment hash must be domain separated by chain and core generation and cover the complete fixed terms. It must not imply that mutable target state, current price, ownership, or remaining balances are immutable. Full readable data must accompany hashes; hashes alone are insufficient for onchain consumers to reconstruct an action.

Typed module views must expose meaningful operation facts:

| Module | Required typed information |
| --- | --- |
| NFT delivery | Collection, token ID, custody, delivery restrictions, fee terms, royalty policy, and ownership quote |
| NFT bid | Collection, token criteria, price schedule, remaining fills, available capital, eligibility, gross price, deductions, and net seller proceeds |
| Reservation | Target, committed operation, reservation state, exercise price, target value, deadline, access mode, payee rule and target code match |
| NFT fee rights | Fixed income and rate accounts, initial owners, initialized flag, current future default, immutable ceiling and source limit, plus each account's committed role and native ask |

Reservation scope discovery starts with the target resource. The target derives its scope, and `accountForScope(target, scope)` validates the current executor. `ReservationView` does not expose a reverse scope lookup.

Separate an ownership purchase quote from an execution quote. Display the acquisition price, execution value, and deductions as distinct amounts.

A structural read must not fail merely because the action is terminal, its token was burned, a royalty query is unavailable, or a renderer is broken. Ownership and typed economic queries retain their own documented errors.

Interface identifiers describe decodable interfaces, not trustworthy economic behavior. A consumer must authenticate accepted core and module identities.

### External token compatibility

Implement ERC1155, ERC165 and ERC1155 metadata URI behavior in the merged ledger. Do not advertise ERC721 or ERC4906. Dynamic metadata uses the fixed helper and custom refresh notifications. Keep royalty advertisement as a separate module read interface, with an explicit zero-royalty implementation in ActionBase. NFT delivery advertises its declared underlying royalty; the bid, reservation and fee rights modules advertise zero for their ownership tokens. A completed receipt advertises zero.

Market's ERC2981 adapter validates and bounds the answer, caps it at the requested price, and fails explicitly when a required answer is unavailable or malformed. A failed module query does not become a zero royalty answer. Native settlement uses its own mandatory payout policy, which also includes module fees and seller constraints. Royalty advertisement alone does not enforce payment in an outside venue.

Modules that omit the compatibility read interface do not acquire a fabricated zero-royalty answer. Their native action path may remain usable, while consumers requiring that compatibility quote must report it unavailable. First party modules implement the explicit default or their supported royalty policy.

## 12. Onchain discovery

### 12.1 General requirement

Every shipped module must expose a useful lookup for the way a consumer identifies its opportunity. Discovery is a contract callable interface. Offchain event indexing may improve a website, but it is not a substitute for the promised onchain path.

Do not put a generic NFT asset registry into the core. The core records membership; modules and targets provide subject specific discovery.

Current coverage includes subject lookups for escrowed NFT delivery, bid candidates, scoped reservations and reusable artwork licenses. Reserved minting exposes a reservation for a known series, and profiled execution exposes its arrangement for a known action account. A quantity series exposes `offer(seller)` and `quoteUnits(seller, amount, buyer)`, so a contract must supply the seller. Factory and ask events can supply these keys to an offchain index. Contract-callable lookup for the missing subjects and sellers remains open under D11. See the [owner review](reviews/2026-12-10-erc1155/owner-review.md#composability-decision).


### 12.2 NFT delivery lookup

Provide an equivalent of `accountForToken(collection, tokenId)`.

Read the NFT's owner as a candidate account, then authenticate it against the module's immutable accepted Market and expected module. Compare its committed collection and ID, confirm custody, and check active lifecycle.

Return a live entitlement independently of whether it has an ownership ask. A companion query can include the offer. Distinguish no matching entitlement, unlisted entitlement, listed entitlement, and unsupported or failed underlying query.

Avoid duplicate current-account storage for ordinary escrowed ERC721s. Native resale leaves the NFT in the same account, so its ownership pointer already locates custody.

Do not accept an arbitrary account's self-reported `market()` as a trust anchor and then trust that unknown market's membership response.

### 12.3 Reserved operation lookup

The target owns the authoritative scope mapping. Scope discovery is defined by the separate [IReservedActionDiscovery](../../contracts/reservations/IReservedActionDiscovery.sol) interface.

First party targets must expose the relevant resource-to-scope derivation and scope-to-executor lookup. The consumer authenticates the executor and verifies operation, target, deadline, required value, reservation state, action lifecycle, and native ask. The common reservation view exposes the committed operation and grant facts; it does not derive or return an arbitrary target's scope.

A nonzero scope pointer is not proof of a live reservation. Existing stale pointers after expiry must be handled explicitly. Releasing an old reservation must not clear a newer reservation occupying that scope.

### 12.4 Bid candidate lookup

The bid module maintains a candidate index populated during authenticated activation. Keys derive from validated configuration. Token specific and collection wide scopes are distinct and discoverable separately.

Expose a bounded page and continuation cursor. Bound entries examined, not only live results returned. A call must not scan unbounded history to fill its output page.

Support removal or pruning of irrevocably terminal and expired candidates. Do not permanently remove temporarily underfunded bids or bids whose price window has not begun.

`NFTBidAction` stores current members in an array for each scope, with no sorting by price. `candidates(scope, cursor, expectedRevision, limit)` accepts limits from 1 through 64. Begin with cursor zero and expected revision zero, then continue with the returned cursor and revision. Each insertion or removal advances the scope revision; removal moves the last entry into the removed slot before shortening the array. A continuation with an old revision returns `stale == true` and no entries, requiring a restart. `nextCursor == 0` marks the end. Funding and price changes do not change membership revisions, and pages across transactions do not establish a consistent historical snapshot.

Every candidate requires current checks of funding, deadline, capacity, schedule, token eligibility, and actual net proceeds. Returning a candidate is not a fillability guarantee.

Do not maintain a global best pointer. Consumers may choose the best acceptable candidate among the bounded set they examined. A true single-current-bid market requires separate replacement and collateral rules and is outside this generic bid module.

### 12.5 Cross-version discovery

A target scope may point to an executor from any generation. A consumer accepts only the core and module versions it supports. Unknown versions return unsupported instead of inheriting trust from a mutable latest-version directory.

Public discovery claims must remain precise: supported resource lookups and bounded candidate enumeration are provided; cheap global search, complete enumeration of arbitrary third party semantics, and universally optimal pricing are not.

### 12.6 Fee permission lookup

An accepted `NFTFeeRights` address provides fixed `incomeAccount()` and `rateAccount()` lookups after initialization. A consumer authenticates the returned account's Market membership, module, issuer, role config and lifecycle policy, then reads its current holder and native ask. Interface support alone does not authenticate an arbitrary policy address. The fixed permission lookup does not enumerate every source owing income; source credits remain individually readable through `creditOf(incomeAccount)`.

## 13. Cleanup and withdrawals

### 13.1 Separate ETH and asset entitlements

The account entrypoint `release(input)` passes the authenticated actor and input to the bound module, which enforces its committed cleanup entitlement.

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

After terminal transition, expose beneficiary controlled withdrawal of a specified amount to a chosen recipient. Permit a third party to trigger payment only to the resolved beneficiary itself. The resolved beneficiary may be an ordinary wallet, a compatible contract or another action account.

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

Ordinary state changes remain possible under those fixed rules: ownership transfers, ask changes, execution, funding, credit withdrawal, closure, and an authorized Rate right exercise that selects a bounded default for future NFT activations. Existing fee commitments remain unchanged.

### 15.2 New modules

New operation types, integrations, and module logic changes deploy at new addresses. A compatible module may use the existing core and collection. Existing accounts never switch to it automatically.

First party modules use immutable implementations and committed account economics. The canonical NFT fee policy has one explicitly bounded mutable default, exercised by its Rate account and accepted separately by each new account. Existing account terms never follow that changing default. A permissionless third party module may have other external assumptions; the core's provenance does not certify otherwise. Typed views and documentation must make supported dependency rules explicit.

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

Publish chain ID, source revision, compiler and settings, Market/collection address, both account implementations, relay, default first party modules, renderer, runtime code hashes, interface and schema versions, and any mutable external assumptions. Include the fee policy, its fixed Income and Rate accounts, initial owners, initial default and ceiling, initialized state, and each trading module's policy and recipient binding. Include bytecode/source verification references and distinguish required contracts from optional modules and periphery.

A release's stateful bindings must never be repointed in a way that silently changes an older release. Pure libraries and stateless renderers may be shared when their behavior and interface are fixed.

## 16. Metadata, artwork, and optional Scores

Keep canonical structural metadata available from core commitments and state. Economic operations and structural reads must not depend on a renderer.

The stateless canonical renderer accepts an account and does not need the Market address in its constructor. It is deployed first and pinned in Market. The canonical deployment has no mutable metadata source connecting the renderer to the ownership collection.

Retain a built-in fallback. Bound external rendering gas and return-data handling; an unrestricted high-level copy of arbitrary renderer output is not a complete failure boundary. Optional module-provided artwork must remain subordinate to canonical identity and state and must have no economic authority.

Keep the completed right's original ownership token as its single receipt. The maker of a completed ordinary offer can claim one optional receipt to a chosen recipient. Consumable series invocations create separate receipts without changing remaining units; series exhaustion also includes claimed or canceled units. Both normal and fallback descriptions must identify the receipt's historical status and explain that receipt ownership grants no live execution authority, previously allocated credits or recovery rights. Describe unfinalized right expiry as unavailable for execution and transfer. Exclude Scores from the required deployment and lifecycle.

If an optional Scores archive is added later, its entitlement must be based on the completion holder or another explicitly committed art beneficiary. The historical Scores contract's residual-based archive entitlement cannot be reused with independently configurable ETH recovery. Receipt ownership and collateral recovery are different rights.

Keep the approved visual system and renderer reference material intact. This architecture work does not require redesigning the artwork or editing its approved source handoff.

## 17. Canonical source layout

The deployed release uses the following source graph. Historical root source paths remain available for old tests and records and are excluded from this deployment graph.

| Path | Responsibility |
| --- | --- |
| `contracts/Market.sol` | Immutable factory, canonical membership and ERC1155 ownership ledger |
| `contracts/ActionAccount.sol` | Fixed isolated account implementation, commitments, lifecycle, native offers, settlement, credits and recovery |
| `contracts/OfferAccount.sol` | Fixed maker and recipient, authenticated fills, protected credits and maker recovery |
| `contracts/PayoutRelay.sol` | Exact stateless ETH forwarding |
| `contracts/IMarket.sol`, `contracts/IActionModule.sol`, `contracts/MarketTypes.sol` | Core interface, module callbacks and common types |
| `contracts/BoundedCall.sol`, `contracts/ActionMetadata.sol` | Bounded reads and shared lifecycle metadata |
| `contracts/actions/` | Authenticated right module base, NFT delivery, optional transferable bids, reserved operations and native NFT income and rate permissions |
| `contracts/offers/`, `contracts/IOfferModule.sol`, `contracts/IOfferMarket.sol` | Ordinary offer modules and distinct authenticated callback interfaces |
| `contracts/interfaces/`, `contracts/nft/` | Public integration, fee policy and structural interfaces; shared validation of accepted NFT economics |
| `contracts/reservations/` | Reservation execution, exact executor consent, target bookkeeping and optional scope discovery |
| `contracts/metadata/` | Immutable metadata adapter and address artwork interface |
| `periphery/RepriseRenderer.sol` | Shared pure Reprise artwork dependency |
| `examples/market/` | Non-NFT resource and independent discovery, acquisition and exercise consumer |
| `script/market/` | Source-qualified deployment, lifecycle and measurement scripts |
| `test/market/` | Current kernel, module, consent, integration, metadata and invariant tests |
| `docs/market/` | Current architecture, module, deployment, verification and review references |

Contract names also exist in retained historical code. Build and inspection tools must select the complete source and contract, such as `contracts/Market.sol:Market`. This release identifies itself as `1.0.0`; the current schema names are listed in [MODULES.md](MODULES.md).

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
| I16 | Ordinary offer maker and recipient never change; its free terminal ETH remains the maker's regardless of receipt ownership. |
| I17 | Ordinary offers have no live NFT. Only completion enables a maker-only receipt claim. At most one receipt can mint. |
| I18 | Right and offer provenance are disjoint. First party callbacks authenticate the appropriate account kind and full callback context. |
| I19 | Every NFT account's rate and recipient are fixed at activation after exact rate consent; later policy changes cannot alter its quotes, partial fills or delivery resale fees. |
| I20 | Only the current controller of the exact canonical Rate account can change the future default, within zero through 100 bps. No role can replace policy, recipient or ceiling. |
| I21 | Income collection can withdraw only credits assigned to the fixed income account and allocate only available capital. Previously allocated credits, native sale proceeds and acquisition refunds remain protected. |

### 18.2 Creation and authority cases

- Failed activation reverts registration, backing movements, and minting.
- Successful activation with a non-issuer initial owner creates exactly one token and the correct controller.
- Initial issuance and every transfer path reject the canonical payout relay as owner while permitting supported contract owners.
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
- Reservation ownership quotes and purchases require matching current grant terms, Reserved state and the committed target code.
- NFT activation requires exact rate consent, and rate changes preserve all existing account quotes, partial fills and delivery ownership resale terms.
- The fixed Income and Rate accounts can be sold and exercised through the ordinary native account paths without altering another beneficiary's credits.
- Bounded income collection preserves existing credits and native sale proceeds, validates canonical source accounts and restores all source withdrawals when its minimum is unmet.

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
- Reservation cleanup events report the observed final state, including repeated release and cleanup after consumption.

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
10. **Native fee rights:** initialize the fixed permissions, accrue real module fees, acquire and collect with a minimum, transfer the Rate permission and update the future default, then confirm old account fees and protected beneficiary credits remain unchanged.

### 18.6 Measurement and verification

Measure deployed bytecode and initcode, clone creation with realistic configuration sizes, listing, native purchase, purchase plus execution, partial fills, closure, credit withdrawal, and bounded query pages. Include royalty and policy paths and boundary cases where they materially change cost.

Compare physical factory/ledger merge against a separate immutable ledger only to resolve a concrete code size or cost issue. Do not claim savings without measurements.

Run focused tests while implementing each authority or accounting change. Run the complete relevant suite once for the final candidate and repeat only to resolve changes or remaining risks. Publish exact commands, results, source revision, and known limitations.

## 19. Release gates

The implementation and its accepted audit corrections must satisfy the invariants above. A release candidate needs a clean complete build using the pinned compiler and dependencies, the full applicable local test suite, focused integration and metadata checks, production code and initcode sizes, and current operation measurements.

Freeze source before generating a deployment manifest. Record the exact source commit, compiler input, ABI and schemas, constructor configuration, expected addresses and runtime hashes. Confirm that the simulation and build agree. Subsequent evidence-only commits may complete the review snapshot without changing compiled inputs.

Independent review must assess the frozen snapshot and close material findings. Passing tests or source review do not certify the system. Public deployment and production cutover require their separate authorized release decision, approved signer, source verification and onchain readbacks.

## 20. Verification and design history

[STATUS.md](STATUS.md) records observed checks and current limitations. [MEASUREMENTS.md](MEASUREMENTS.md) records current sizes and gas, and [DEPLOYMENT.md](DEPLOYMENT.md) describes the release manifest and readbacks. [AUDIT-REMEDIATION.md](AUDIT-REMEDIATION.md) maps the supplied independent reports to implementation changes.

[HISTORY.md](HISTORY.md) preserves the earlier architecture handoff, development snapshots and original artwork references. Historical approval, test and deployment records remain specific to their source revisions. They do not supply verification for changed bytecode.
