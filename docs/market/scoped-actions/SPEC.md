# Market v1: scoped actions, native trading, and security qualification

**Historical design proposal.** Later implementation decisions and the current ABI are in [DECISIONS.md](DECISIONS.md), [API.md](API.md), and [SIMPLIFICATION-QUALIFICATION.md](SIMPLIFICATION-QUALIFICATION.md). This original proposal is retained for traceability, not as current deployment instructions.

**Design specification and adversarial review — 2026-12-10**

Baseline: `ripe0x/market`, `codex/market-native-fee-rights`, commit `7975940bc56bb6c048991c9a6962cb9b7ab681e8`. This is a proposal for the next implementation, not a description of deployed contracts. No repository changes or transactions were made. The associated Python checks are abstract reference models, not Solidity tests or formal verification.

## 1. Decision

Market creates, owns and trades actions. An action is the right to invoke one immutable, narrowly specified operation from its own stable address. Supply is an issuance property, not a separate account type. Every native order trades a specific existing Market action ID. No arbitrary external NFT bids, collection bids, separate offer accounts, privileged execution modules, global executor, or generalized intent interpreter are needed.

Aim for three conceptual components:

* **Market:** immutable factory, ERC1155 ledger, action lifecycle authorization, asks, bids and native settlement orchestration.
* **Action:** one isolated address for one committed invocation and its declared ETH reserve. Only Market can invoke its narrow internal execution and refund entry points, with the authenticated execution context and exact budget.
* **Payments:** a small immutable vault for already allocated ETH credits, with beneficiary-controlled withdrawal and credit reassignment. Unspent action backing and active bid escrow never enter this vault.

Optional **Policy** contracts provide bounded read-only checks and sale economics. Policies have no execution privilege. An external **target** defines the meaning and external authority of the committed invocation. A small fee application and ordinary issuance helpers can exist outside the core. No component is upgradeable or administrator-controlled. A replacement generation receives new addresses, and consumers must explicitly adopt it.

Implementation may physically divide the ledger, trading book or execution code to satisfy EVM bytecode and gas bounds. Do not turn that division into multiple user-facing primitives. Prefer internal shared libraries and fixed code bindings over privileged delegatecall or generic transfer endpoints. If the simplest implementation does not fit, qualify a smaller split; do not add a proxy administrator.

## 2. Non-negotiable threat model

Assume every issuer, holder, bidder, beneficiary, token receiver, third-party target and optional policy can be malicious, can compose transactions, can reenter different accounts, and can deliberately revert. Assume contracts can receive unsolicited ETH and tokens, proxies can change behavior without a runtime hash change, and an external grant can be revoked unless the target enforces irrevocability. Treat a listed action, metadata, selector, address and successful call as insufficient evidence of useful external authority.

Market guarantees only:

1. Canonical provenance and immutable action terms.
2. Ownership and quantity authorization for native execution and transfer.
3. Exact direct invocation bytes, destination, value, and permitted execution frequency; no runtime arbitrary target/calldata and no delegatecall as an execution feature.
4. Segregation of backing, active bids and settled credits; exact protected liabilities and authorized release.
5. Atomic native trade and exercise, with complete rollback on a rejected required step.
6. No action, target, policy or external receiver can use its canonical origin to access another party's assets or privileges.

Market does **not** guarantee that an arbitrary external contract implements its advertised ABI, honestly reports state, retains permission, has immutable behavior, or produces only the intended business effect. A target can have its own authority or forward calls from its own address. A deliberately permissive committed operation (e.g. an approval) is not a narrowly scoped NFT delivery. Consumers must examine terms and trust the particular external contract and policy they rely on. No verification badge or `isActive` flag certifies arbitrary target behavior.

The design must eliminate the mechanism behind the ApeSTR/TokenWorks incidents, not merely reject their known calldata patterns. Do not allow privileged accounts to accept open calls and then attempt to infer safety from balance deltas or success flags. A policy's postcondition is an additional check, never a substitute for restricting the invocation and authority in advance.

## 3. Action specification

Illustrative fields, not a final ABI. Store them once in immutable clone arguments or immutable source-bound configuration. An issuer is the actual factory caller. An issuance helper is an issuer if it calls the factory; do not spoof the original user's identity.

| Field | Meaning |
| --- | --- |
| target | One already deployed contract address; fixed for the entire lifetime. |
| targetCodehash | Recorded at creation; enforce unchanged runtime before trade/exercise. This does not freeze proxy dependencies or storage. |
| selector | Exactly four committed bytes. No user-selected selector during exercise. |
| words | Bounded ordered list of fixed or derived 32-byte words, described below. |
| initialSupply | Positive fixed ERC1155 supply; no replenishment. ID can remain `uint160(actionAddress)`. |
| consumable | Successful exercise burns exactly the exercised units; otherwise units remain. |
| maxUnitsPerExecution | Positive immutable cap, default one. Must not exceed initial supply. |
| deadline | Zero for perpetual or a future exclusive deadline. |
| cancelable | Whether holders may surrender live units. Expired units may be claimed regardless. |
| backingPerUnit | Native ETH reserved per outstanding unit. Exact issuance funding. |
| backingSpentPerUnit | Committed portion of a consumed unit's reserve used in execution. Zero for reusable rights. |
| executionValuePerUnit | Exact ETH value sent to the target for each exercised unit. |
| refundRecipient | Holder at burn, or a fixed beneficiary selected at issuance. No last-holder access to pooled surplus. |
| surplusRecipient | Fixed nonzero recipient, normally issuer, for unsolicited ETH above declared backing. No claim on reserves. |
| policy | Optional immutable read-only policy and immutable bounded configuration. |
| gasLimit | Bounded target-call gas allowance, provisional limits subject to measurement. |

Creation validates `supply > 0`, a live target, coherent deadlines, canonical word encodings and counts, valid beneficiaries, configured code identity, no arithmetic overflow for maximum obligations, `backingSpentPerUnit <= min(backingPerUnit, executionValuePerUnit)`, zero backing spend for reusable rights, and a deadline or cancellation if a positive reserve is refundable. Creation accepts exactly `supply * backingPerUnit`. Validate clone initialization and canonical provenance before minting; token acceptance failure rolls back issuance. No arbitrary setup transactions are executed from the Action. No issuer override after creation. Reject self ownership and protocol sink addresses for native tokens to avoid trapped units.

### 3.1 Minimal invocation construction

The kernel constructs the invocation from `selector` followed by the committed static word template. Initial word sources:

* `FIXED`: literal 32-byte value fixed by issuer.
* `SELF`: the action's address, canonically padded.
* `HOLDER`: authenticated current exercising holder, canonically padded. Keep only if required by reference integration.
* `BENEFICIARY`: authenticated recipient chosen by the exercising holder.
* `UNITS`: exact quantity approved by the ledger.
* `NUMBER`: at most one holder-supplied unsigned integer, constrained by immutable inclusive min/max.

Cap the template at a small number of words (start with eight for prototype), require the exact input count, reject unused nonzero choices and malformed template fields, and check canonical ABI padding for derived addresses. No arbitrary bytes from the holder; no arbitrary offsets, byte replacement, calldata suffixes, nested call objects, user-supplied selector, multi-call interpreter, delegatecall, arbitrary value, or module-selected target. Prefer exact fixed invocations if no substitution is needed. Do not implement a dynamic ABI encoder in v1. An existing dynamic-ABI or complex application can expose an ordinary target wrapper with a fixed small signature and its own explicitly granted authority.

The term 'static word template' describes the **bytes Market produces**, not a proof that target bytecode treats them as Solidity static types. A selector alone cannot prove the ABI or prevent an external contract interpreting the bytes as offsets or a forwarding instruction. A target that intentionally forwards calls or owns other authority requires its own trust analysis. Canonical backed-NFT validation must authenticate the precise transfer template, target and custody, not merely an issuer-supplied name or owner read.

Use one ordinary EVM CALL to the committed target per exercise. It is an internal implementation detail, not a public generic call endpoint. Only the exact trusted Market invocation entry point may invoke Action; it must not be a generic factory proxy. The Market itself must not make arbitrary calls as Market. An Action has no method permitting third parties to make it issue arbitrary calls during setup, use or release. Reject invocation into the Action's own lifecycle internals; no privilege is granted to any target merely because it is a Market-created address. No action can impersonate the holder's EOA or another Action.

Bound target return data; do not use an unrestricted Solidity `bytes memory` copy of hostile returndata. Reserve gas for required postcondition and final accounting; fail atomically if the cap, execution, or verification fails. Finalize actual caps (template length, config length, target call gas, return bytes, policy gas) by code-size, gas, failure and representative quantity measurements. They are not yet approved release constants.

### 3.2 Authority and lifecycle

V1 owner/holder-only execution: actual actor must own at least the exercised quantity. In a direct invocation, holder, actor and payer are the actual caller; output beneficiary is a separate authenticated choice. ERC1155 operator approval allows only transfers, not exercise, cancellation, listing, credit withdrawals or bid cancellation. Remove public module-controlled execution; a later bounty application can be a target with its own authority/conditions, or a separate noncore system. Do not put ERC4337, shared executors or delegated holder-wallet calls into the kernel. A smart wallet or integrating contract can participate as the holder under its own authorization model.

Live = existing canonical action, `liveSupply > 0`, and deadline not reached. Busy is a separate transient per-ID guard. Expiry needs no loop or global finalization; the exclusive deadline disables trade and exercise immediately. Expired units remain transferable claims until burned. Cancel burns only the caller's chosen units while live if permitted. Claim burns the caller's expired units. Neither requires target or policy to work. Unit burns never replenish. A receipt is not a live unit and cannot restore authority.

Use one canonical ERC1155 live supply ledger; do not duplicate outstanding supply without a measured reason. Keep a per-action use sequence if needed for receipt uniqueness. Distinguish consumed vs surrendered units via events/counters only where needed for a concrete target reconciliation. No generic terminal lifecycle enum required if live supply and deadline suffice. A state such as issuance/busy still must be enforced through the real transition guard; avoid equating zero pre-mint supply with a completed action during creation.

### 3.3 Exact ETH budget and exits

Define for quantity q:

```
reserveBefore = liveSupply * backingPerUnit
reserveReleased = consumable ? q * backingPerUnit : 0
reserveSpent = q * backingSpentPerUnit
callerValue = q * (executionValuePerUnit - backingSpentPerUnit)
targetValue = q * executionValuePerUnit
reserveRefund = reserveReleased - reserveSpent
reserveAfter = reserveBefore - reserveReleased
```

Require exact caller value; no free account balance is execution capital. Burn consumable units before the external invocation and hold the per-ID guard through final verification. Forward exactly targetValue; allocate reserveRefund to the immutable refund rule through Payments. Revert atomically if the target or required postcondition fails. Reusable units burn/release no reserve. No arithmetic uses incidental ETH balance to infer the amount of execution spending. At idle, Action balance >= liveSupply * backingPerUnit, and surplus is the difference. Exact direct execution payment and reserve math keep purchase proceeds, bid escrow, unrelated donations and other holders' reserves outside the invocation budget.

Cancel or claim burns q units and sends exactly q * backingPerUnit into Payments for the holder or fixed recipient chosen at issuance. A fixed recipient may get collateral back on failure/surrender; a holder is not implicitly promised their purchase price. Separate ETH recovery from external target cleanup. Target capacity can be reconciled permissionlessly by the target against authoritative live supply/deadline; no target callback is needed for ETH exit. A target may choose whether an expired resource can be reused. Never add a generic cleanup call merely to recover a broken target.

For unsolicited ETH, consider one fixed-destination `sweepSurplus` (only idle; funds above declared backing; credit only immutable surplus recipient). No holder-controlled residual sweep or arbitrary rescue. Explicitly distinguish reserve from surplus in reads. Direct ETH deposits/refunds are not an execution funding source; reject ordinary deposits where not needed, but forced ETH cannot be prevented. Unexpected target refunds to the Action are surplus, so canonical targets should honor exact cost or refund directly to the beneficiary under their own rules. A forced ERC721/ERC20 transfer is not generally recoverable. Prefer rejecting unsolicited safe token receipts; never promise universal recovery. Avoid holding unrelated assets or approval grants in Action accounts.

The existing 'holder at close gets arbitrary unallocated capital' product is deliberately narrowed to declared reserve and committed credit entitlements. If later needed, use explicit refundable backing or a credit entitlement; no unrestricted free-capital spending. This is an intentional change to prior recovery semantics.

### 3.4 Receipts

For every successful consumable exercise, record permanent historical information (action, ordinal, holder, quantity, beneficiary and result hash as useful). A receipt is optional and claimed in a separate transaction to a chosen receiver by the recorded holder. Do not mint it during execution. No receipt for cancellation or expiry; reusable execution records can be events, no collectible required. Use a collision-free ID domain distinct from action-address IDs. Claim once; mark before external receipt hook, reverting on rejection. Receipt transfer never conveys authority, backing or prior payments. Preserve the approved address-based art seed for unique actions if feasible; burning live units and a distinct receipt ID changes token identity and must be accepted. Retain ERC1155 standard transferability of receipts; v1 native bids and asks concern live actions only. Native receipt trading can follow later if needed; external standard transfer/trading remains possible. Explicitly confirm this scope before implementation.

## 4. Native trade model

Market trades existing live native IDs only. No asset-specific execution, no external collection bid, no generic fulfillment predicate, no ordinary offer account. Orders are data records, not deployed accounts or NFTs. Fixed ETH unit price, partial fills, no schedules, no min-fill beyond one unit. No order deadline by default: cancellation by its owner, action expiry stops fills. No order on a nonexistent, expired or exhausted action. User-supplied transaction deadline is useful for buys/sells, not standing order expiry. No expiry cleanup can hold up best-price lookup.

Each `(actionId, seller)` has at most one native ask, and each `(actionId, bidder)` at most one funded bid. A bid can target any positive amount up to live supply at posting; after other burns its remaining quantity may exceed live supply, but only extant units can be filled. Positive bid price; free asks allowed. One immutable order ID or monotonic revision per replacement; exact checked terms protect against stale orders. Existing bidder can cancel then post a new order. Do not replace other bidders' orders. No need for offchain signatures, routing or external data to find candidates.

For each action, maintain indexed max heap for bids and min heap for asks, or a common priority-book implementation with direction-specific comparison. Root gives best gross unit price in O(1); arbitrary deletion/insert O(log n); partial fill without price change leaves key unchanged. Stable deterministic tie-break by monotonically increasing sequence. Track heap position and order record, check consistency after swap/pop. A best read returns a record, not a promise of execution. Expose `bidOf(id,bidder)`, `askOf(id,seller)`, `bestBid(id)`, `bestAsk(id)`, and bounded pages of order IDs (heap order is not full price order). Revision-protect pagination if necessary; callers can read and compare known IDs without traversing a global registry. Never scan all orders in a state-changing transaction. Never mutate an unrelated bidder's balance or order when a bidder posts/cancels. Consider a no-scan bounded top-k query later, not required for v1.

If measured bytecode/gas makes two heaps excessive, retain indexed bid heap and use bounded seller enumeration for multi-unit asks; do not sacrifice independent bids or claim best ask if no index. Test before making that tradeoff. Contract-first native order reads are essential. No duplicate module-specific discovery indices for owned units.

### 4.1 Asks

Only actual holder sets/cancels own ask. Store quantity <= balance, fixed unit price, minimum net proceeds per unit, revision. Every outgoing ordinary transfer invalidates that holder's ask; incoming units do not alter it. Native purchase partially fills its exact ask, reducing quantity, updating revision, removing on exhaustion. Native sell against a bid and execution/surrender invalidates any affected holder ask (could instead reduce if exact desired behavior is specified; do not leave overstated asks). Handle duplicate IDs and zero amounts in ERC1155 batches consistently; standard balances/events update before hooks, and invalidation must be idempotent. A same-ID acquisition lock prevents callback from moving units that are about to be executed. Ordinary direct ERC1155 transfers can forward after coherent state has been recorded; no implicit exercise privileges from transfer approval.

### 4.2 Bids

At posting, take exact ETH = price * remaining quantity. Escrow in the exchange component, outside Action and Payments. Price is gross. `cancelBid` authenticates bidder, removes only its order, moves exact remaining escrow into its Payments credit. Cancel always available even after action expiry or exhaustion. Partial fill subtracts gross from remaining escrow; if exhausted remove the exact order. All existing lower bids remain live regardless of a higher bidder posting and withdrawing.

The bidder itself receives the purchased units. Do not add an independent recipient field to the v1 order; a smart-contract bidder must be able to receive ERC1155. A malicious or incompatible bidder can reject ERC1155 acceptance even if fully funded. It cannot seize lower bids or assets; rejection rolls back. Do not claim `bestBid` means best fillable. Seller can accept a named alternative bid, and bounded reads expose candidates. Do not forcibly invalidate a bid after a failed receiver callback or blacklist receiver contracts, because state can change and valid smart wallets must work. Deferred token delivery escrow would add custody and authority complexity; defer it unless a demonstrated liveness requirement justifies it. The cost of forcing a high root is temporary escrow plus transaction gas; it may be griefing, not fund loss. This residual limitation requires explicit acceptance.

A bid buys the immutable permission with its current live backing conditions, not a snapshot of mutable target state, token balance or future income. Income may be collected by the current holder before a standing bid fills. Arbitrary conditional orders would reintroduce complex indices and predicates; omit in v1. Show this risk clearly, and use atomic direct acquisition with explicit external pre/postchecks when current state matters. If a state-sensitive standing bid is essential, separately design a revision-scoped book or explicit conditions with no false best-executable guarantee; do not silently treat unconditional bids as state-protected. This is a product tradeoff requiring owner confirmation.

### 4.3 Settlement and permissions

`buy(id,seller,q,expectedAsk,maxGross,...)` takes exact gross price, authenticates order and live state/backing, transfers q units to actual buyer, and sends gross proceeds in exact ETH into Payments credit allocation. `sell(id,bidId,q,expectedBid,minNet,...)` authenticates actual seller, uses that bid's exact escrow, transfers q units to the actual funded bidder, and credits proceeds. No blanket approvals for native trading; privileged ledger movements are exact internal transitions in the immutable Market, not an externally callable transfer-for-anyone endpoint. For `buyAndExecute`, buyer must actually receive units, `qUse <= available buyer balance` and explicitly selected quantity; allow qUse <= qPurchased in initial convenience API so prior holdings cannot be inadvertently consumed. Gross purchase and exact execution value are separately supplied. Hold same-ID guard across ledger mutation, receiver acceptance, target call, required postcondition and final settlement. Failure anywhere rolls back ownership, order mutation, escrow/credits, reserve accounting and target effects.

`quoteBuy`/`quoteSell` distinguish raw order available, backing checks, gross, deductions, net. Callers set price and minimum proceeds and can bind expected order revision. Policy-calculated payouts can depend on mutable state; where exact allocations matter provide a checked quote/payout hash or application postcondition. No hidden fee or assumption that highest gross = highest net. Check price/quantity products, rounding and all payout sums, prevent zero/self/protocol sink recipients when they would strand funds. Zero payouts skip credit allocation. No external beneficiary callbacks in settlement. Recheck required backing after the receiver hook for a standalone acquisition so a callback cannot make the same transaction knowingly finish unbacked. For combined exercise, check readiness immediately before invocation and the required postcondition afterward, rather than requiring consumed backing to remain. A later revocation by the target is still external risk. ERC1155 token receiver callbacks are required and can fail; financial credits avoid separate payout receiver failure. Consistent balance/ask/escrow updates before hooks, same-ID guard held; cross-ID composition permitted only with isolated liabilities and no shared transient budget. No arbitrary transfer approval from Actions to Market needed.

Recommended public terms: `create`, `execute`, `cancel`, `claim`, `ask`, `bid`, `cancelAsk`, `cancelBid`, `buy`, `sell`, `buyAndExecute`, `askOf`, `bidOf`, `bestAsk`, `bestBid`, `quoteBuy`, `quoteSell`, `creditOf`, `withdraw`. Distinguish `cancel` (surrender units) from canceling a market order. Use `Action`, `Market`, `Payments`, `Policy`; remove Series, Offer, ReservedAction, Function and Call as separate product names. Exact API to be finalized with implementation.

## 5. Payment segregation

Payments is one small immutable contract with `creditOf(beneficiary)`, exact-value `depositFor` or bounded batch allocation, beneficiary-only `withdraw(to,amount)` and `moveCredit(to,amount)` / `moveAllCredit(to)` (choose only necessary variants). Anybody may deposit their own ETH; no external method can credit an amount without actually receiving it. Depositing credits is not a callback to beneficiaries. Only the credited address can authorize withdrawal or reassignment; no permissionless 'release to beneficiary' path that would move Income credits into the action unexpectedly. Zero or self sink addresses are rejected; credit reassignments are internal exact debits and credits. Withdrawing decreases liability before sending ETH, revert restores credit; reentrancy cannot spend already debited balances. No generic spender approval, arbitrary execution, admin, upgrade, fee switch, or access to backing/escrow. Avoid source-specific credit ledgers, preserve transaction events for attribution.

Three separate conservation laws at idle:

```
Market ETH balance >= sum(live bid price * remaining quantity)
Action[id] ETH balance >= liveSupply[id] * backingPerUnit[id]
Payments ETH balance >= sum(creditOf[beneficiary])
```

Forced surplus never becomes someone else's credit. No shared balance shortfall can be cured by taking unrelated reserves. Every credit increment comes from equal new value or a debit of another existing credit; only credit owner authorizes debit. During settlement use exact in-flight quantities and no arbitrary target calls from custody components. Native action reserve and bid escrow stay isolated; a Payments bug would threaten allocated credits across beneficiaries, which is a real additional shared-custody risk relative to existing isolated ledgers. Keep vault tiny; measure and independently audit it. If vault cannot be secured, retain local credits as fallback, without claiming aggregate Income discovery is solved.

## 6. Read-only policy and discovery

No policy gets any `call`, `delegatecall`, privileged transfer or mutating callback. Use STATICCALL with bounded gas/returndata and strict return shape, code identity checks. Optional policy config immutable. A simple interface can cover `backed` (live backing check for native sale), `ready` (advisory execution-context check), `verify` (required postcondition), and `payouts` (native sale deductions). Do not require policies or promise universal verification; use one small interface or independent optional methods only if measurements demonstrate it is simpler. Required policy failure must revert/mark unavailable, not fall back to success/zero royalty. The policy cannot alter the actual target, calldata, quantity or value. Do not permit a custom policy to invent privileged access to Market. It can be dishonest about an action or make that action untradeable; users must choose known policies and understand fixed terms. It cannot take assets from unrelated actions merely because it is a policy.

Distinguish lifecycle `active`, raw order availability, backing `verified by specified policy` (or `unknown`), and readiness for specific exercise; a generic no-policy action is an unconditional committed invocation, not a certified capability. Postcondition verifies a chosen observable fact and cannot establish absence of all side effects. Require source-level scrutiny of target semantics for meaningful guarantees. Pin target runtime and policy code, explicitly explain proxies, dynamic dependencies and EIP-7702 delegation limitations. Do not use registry membership to certify external authorization.

Subject discovery: native action ID/address directly resolves spec, balance, asks and bids. For external NFT already in escrow, `ownerOf(tokenId)` identifies a candidate action; validate canonical provenance, exact transfer template and policy, custody, active state and ask. Custody alone does not prove deliverability. Cooperating targets expose authoritative mapping from resource/operation key to the reserved action(s); no global subject registry. Contracts with no such lookup can expose an action address themselves or use an optional target-side adapter. A generic Market cannot infer which external operation is relevant by scanning arbitrary calldata. Do not claim full subject discovery for every imaginable external target.

## 7. Reference flows without privileged modules

### A. ERC721 delivery

Issuer creates one consumable action, no deadline/cancellation, exact zero execution value, target collection and template `transferFrom(SELF, BENEFICIARY, FIXED(tokenId))`. Establish actual custody by transferring the exact NFT to the action. Use ordinary `transferFrom`, or a narrow issuance helper with token-specific approval and known issuer; no blanket approval or open setup execution. A create-then-fund-then-list route is simplest. List only after canonical read-only policy verifies template and `ownerOf(tokenId) == action`. The policy also verifies post-exercise `ownerOf(tokenId) == beneficiary`. Buyer discovers from NFT custody, acquires action, optionally exercises atomically. Holder who wants NFT back cancels ask then exercises to self; no extra cancel/release function. If target is broken or revokes transfer, external asset may be stranded; no generic rescue. A trusted conventional NFT contract is necessary for guarantees. Direct ERC721 receiver safety is recipient's responsibility; use ERC721 safeTransferFrom static 3-arg overload only if desired and measure callback implications. The Action need not hold arbitrary tokens or implement unrestricted receiver hooks.

Issuance atomicity: do not introduce arbitrary `onActivate`. A narrow, unprivileged helper may deploy and fund in one transaction then deliver native rights to the actual intended owner, with explicit authentication and no implicit issuer impersonation. Predictable addresses using namespace `(issuer,salt,terms)` may simplify granting/funding, but prefunding creates stranded-asset risk if deployment fails; make it optional, prefer atomic creator/target transactions. EOA may perform separate grant/deposit/list calls. Any convenience `createAndList` must authenticate the initial seller and verify backing when policy requires it. Do not allow listing a third party's newly minted rights without consent.

### B. Reserved mint

Target grants 100 unit mints to action address under its own rules; target must prevent double allocation, ensure target-side capacity remains available for outstanding units, and bind reservation to the correct account. Action supply 100, consumable, template `mintReserved(UNITS,BENEFICIARY)`, value 0.1 ETH/unit, backing 0.1, backingSpent 0.1, deadline, cancelable/claimable. Fund exactly 10 ETH. Alice buys 10 at 0.2 ETH, then Bob buys 4 of Alice's units at 0.3. Alice uses 3; exact 0.3 goes to mint target, 97 units remain backed by 9.7 ETH, 3.2 ETH settled sale proceeds separate. Target reconciles surrendered units/expiry permissionlessly against authenticated supply and use records. Failed mint restores units, backing, target state and purchase if combined. A target wrapper can read execution context for holder-dependent application logic but must not have Market account execution privileges.

### C. Artwork license or parameter right

Target grants a specific immutable or explicitly revocable operation to account. Reusable supply 100 (license) or 1 (exclusive parameter). Template binds artwork/resource key, `NUMBER` within intended range (if needed), `HOLDER` and/or `BENEFICIARY` as required. Limit to one unit per invocation if license represents access rather than amount. Target enforces actual scope and grant. No quantity-specific module. Revocation cannot be prevented by Market; make it inspectable and don't claim irrevocable backing without target proof. Retired/expired target mapping must be releasable according to target policy.

### D. Income and Rate

Income: supply one, reusable, perpetual, no cancellation; target Payments, template `moveAllCredit(BENEFICIARY)` (zero value). Payments sees the Income action's stable address as the credit owner. Fee recipients assign credits to this fixed account. New owner controls pending and future credits, prior allocated credits remain in prior beneficiaries' own balances. No arbitrary account source enumeration, no special Income module, no external ETH withdrawal during exercise. Any min-amount requirement can be a trusted read-only verification or a narrow Payments `moveAllCredit(to,minAmount)` using a bounded number; do not overcomplicate before a concrete requirement.

Rate: supply one, reusable, perpetual, no cancellation; target a tiny FeePolicy application `setRate(NUMBER)` where both template and FeePolicy enforce 0..100 bps. FeePolicy recognizes only the bound Rate account. No upgrade/admin or ability to change existing fee recipient/cap. Deployment must bind the two canonical actions atomically or with a one-time disabled bootstrap and explicit identity checks; avoid circular address construction. Either deterministic predicted addresses or a one-time bind by a narrowly constrained bootstrap creator, no residual role after bind. Test premature binding, repeat binding, wrong account, ownership transfer and actual multisig/wallet use. FeePolicy is application logic, not an execution module.

Core remains fee-free. For the optional canonical NFT policy, snapshot exact accepted fee rate and fixed Income address at issuance; require creator consent and validate against FeePolicy during creation via bounded read. Existing fee terms remain fixed. ERC2981 royalty calculation may remain a small read-only NFT-specific economic/verification policy; strict bounded reads, fee cap and seller minimum, no fee on general rights unless voluntarily configured. Required royalty failure is explicit; do not silently pay zero. Native sale only; external ERC1155 transfers do not necessarily pay native fees. Policy does not alter ownership/asset movement. This is a necessary NFT-aware *read policy* only if preserving canonical NFT economics; no NFT execution/bid module. If removing those economics is desired, make it an explicit product decision, not security cleanup.

### E. Conditional collateral

For a consumable supply-one right with 1.5 ETH declared backing and 1 ETH committed execution contribution, fixed refund recipient is issuer. An appropriate external target implements the exact condition and recipient payment under its own authority. Upon success, 1 ETH sent to target and 0.5 ETH reserve refund allocated to issuer; failure does nothing; cancel/expiry refunds 1.5 ETH to issuer. Holder cannot take fixed collateral merely by canceling. Purchase price always distinct. A target that simply credits Payments without checking the promised condition is not a conditional claim. This tests why explicit reserve and fixed refund destination matter.

## 8. Adversarial passes and design reductions

### Pass 1 — architecture comparison

Rejected: original three kernels and seven modules; duplicate lifecycle and privileged module call endpoints. Rejected: one generic privileged executor with argument restrictions only in a first-party module; the kernel remains unable to enforce scope for a buggy/custom module. Rejected: one general-purpose account controlled by token; full account authority is not the narrow permission being sold. Rejected: exact-calldata-only core as sole path; cannot deliver ordinary ERC721 to a new beneficiary or support quantity and bounded fee changes without another wrapper. Chosen: one native bounded static-word invocation plus target-side logic. If implementation of the tiny template is too large or fragile, fall back to exact fixed calls and cooperating target wrappers; do not reopen arbitrary calldata. Reject unrelated new execution standards and wallet profiles in v1.

### Pass 2 — security red team

| Attack or failure | Required response / residual risk |
| --- | --- |
| Attempt to substitute target, selector, NFT ID, beneficiary source, quantity, value or extra calldata | Kernel reconstructs exact bytes from immutable template and authenticated context; invalid input reverts. |
| Malicious target internally invokes other contracts | Target acts as itself; cannot assume Action or Market identity. External authority and approvals it already has remain external trust; no universal semantic guarantee. |
| Target masquerades as ERC721 or returns false ownership | Trusted policy and target identity are necessary; canonical consumer checks exact collection and transfer. Market does not certify arbitrary targets. |
| Proxy implementation changes while codehash remains same | Runtime pin insufficient; disclose and require accepted external trust. Demonstrate failure cases, not fake verification. |
| Module/policy tries to move assets or alter selector | No privileged module endpoint; STATICCALL cannot mutate. Bad policy can misrepresent/deny its own action; cannot directly withdraw unrelated assets. |
| Reenter same action during receiver hook or target call | Guard all same-ID mutating paths including buy, sell, execute, transfers, cancel/claim and order mutations; atomic revert. |
| Reenter different action and reuse budget or consume unrelated escrow | Exact separate reserve and order accounting, no shared in-flight actor/budget; only legitimate authority of new caller can act. |
| Issue an action targeting Market/Payments | Invocation is from that Action identity, which has no privileged blanket access; restricted Market entry points authenticate exact caller/transition. No provenance-based admin privilege. |
| Target or policy returns huge bytes/reverts/OOG | Bounded reads/returndata, no unbounded copying, revert whole operation; no unrelated asset effects. |
| Buy and execute uses seller proceeds as funding | Settlement sent to Payments; only exact committed execution contribution/caller value can fund call. |
| Cancel fixed-beneficiary collateral after purchase | Refund destination immutable; buyer gets only declared holder claims. |
| Force ETH into account or Market | Extra balance is not liability or execution budget. Only fixed surplus rule, never bid/credit spending. |
| Dead target, cancellation or expiry | Native ETH claim needs no target/policy callback. External assets may remain locked if target fails; clear warning. |
| Outbid then cancel | Other bids remain unchanged; heap restores next priority. |
| Place unfillable highest bid | Raw root is funded, not necessarily fillable. Named lower bid acceptance; rejected receiver rollback; no automatic deletion of unrelated bids. |
| Partial fills, equal-price orders, arbitrary heap removal, stale order IDs | Indexed heap invariants; strict revision and quantity checks; deterministic tie order. |
| Bid stays live as action loses all units or expires | No settlement possible, bidder cancellation available without loops or target calls. |
| Drain current Income balance before selling to standing bid | Bid purchases permission at live state; no balance guarantee. Explicit risk, use atomic check for state-sensitive purchases. Do not claim protection unless conditional bid design added. |
| Royalty returns malformed/unavailable result or net below min | Bounded static read, fail closed; other actions/orders unaffected, cancellation available. |
| Receipt receiver rejects | Exercise already settled; separate claim retries. No native rights/backing attached to receipt. |
| Bidder/seller ETH receiver reverts | Credits do not call beneficiaries. Withdraw to alternate address, failed withdrawal restores liability. |
| Reentrant withdrawal or cross-credit move | Debit first, use actual credit owner, invariant conservation. Shared vault risk remains and requires isolated audit. |
| Initial grant or deposit not established | Unlisted or unbacked state visible; required canonical policy blocks sale/exercise if backing absent. No claimed automatic target authority. |
| Unsolicited token transfer or Action as sink | Reject unsolicited safe receipt where practical; forced transfers possible; no generic arbitrary rescue. |
| Batch duplicate IDs, zero quantity, self transfer | Canonical ledger conservation, idempotent ask invalidation, busy checks before receiver callback; ERC1155 compatibility tested. |

### Pass 3 — economic and integration check

Validate each use case with the same kernel, no NFT-specific or fee-specific mutating module. Keep fee/royalty computation in read-only policy, because that economic semantics really is NFT-specific. Keep optional target-side adapters only where legacy authority model requires them. The quantity reserve and exact target value model supports prepaid rights, reusable access and fixed-beneficiary collateral without general free-capital spending. Trading only Market actions removes external NFT bid settlement, collection criteria, per-offer accounts, schedules and candidate pruning. Indexed books retain independent commitments and bounded operations; do not add complex order matching or conditional bids until demonstrated need. Optional historical receipts no longer affect economic settlement.

### Pass 4 — boundary check and open decisions

Two hard limits cannot be eliminated by code: an external target can lie or change behavior, and an ERC1155 buyer can refuse receipt. Both need transparent interfaces and bounded local failure. Shared external target capacity is also outside the native reserve invariant: a target must allocate grants per action and prevent overbooking. Market cannot prove that two independently valid-looking actions do not rely on the same external asset. A shared Payments vault increases correlated custody risk and needs independent review. Standing bids purchase current rights rather than historical external state. External asset recovery must be designed in the target/committed operation; native ETH refunds alone are guaranteed by the kernel. No claim of absolute safety or guaranteed best fillable order. The cleanest release is a bounded scope with explicit acceptance rather than a universal verifier or a special case for every risk.

## 9. Actual reference-model validation

See `validate_model.py` and `validation.log`. Run `python validate_model.py` with Python 3 and no dependencies. Fixed seeds, reproducible checks:

* Small exhaustive bid/credit state exploration to depth 7: 4,848 states, 17,179 transitions.
* Indexed bid heap against independently sorted map: 100,000 attempted operations, checking top, position map, escrow, credit conservation and unchanged unrelated orders.
* Rights reserve model: 200,000 attempted operations across initial supplies 1, 2 and 100, reusable/consumable, holder/fixed refunds, exact caller values, transfers, surrender, surplus and withdrawals; 27,424 rejected uses left model state unchanged.
* Static word construction: 10,000 generated NFT invocations and 3 invalid bounded number cases rejected.
* Separate vault, escrow and backing model: 100,000 attempted operations including transfer of Income control and conservation across buckets.

These demonstrate consistency of selected arithmetic, indexing and template requirements under abstract transitions. They deliberately assume failed operations are atomic no-ops and do not emulate EVM behavior, external permissions, actual ERC1155 hooks, storage layouts, code size, gas, or Solidity implementation. The tests cannot establish that the eventual protocol is secure. Foundry and solc are unavailable in this session. No fresh compilation or EVM test run occurred. Existing repository evidence is for the original implementation, not this replacement.

## 10. Implementation order and hard release gates

Implement in a new branch from the pinned source. Keep historical contracts, approved artwork and prior deployed versions intact; do not treat old tests for deleted mechanics as requirements, but carry forward security and economic outcomes. No deploy, signing, asset movement or merge without separate authorization.

**Gate A — decision freeze and threat model.** Owner explicitly accepts scope (only live native IDs; no collection or external NFT bids; independent fixed bids; raw best not best fillable; unconditional current-state standing bids; owner-only execution; uniform optional receipts; exact funding and fixed surplus rules; no general asset rescue; read-only policy and fee semantics; any legacy behaviors intentionally retired). Write invariant and API spec before implementation. Document how action provenance and target authority differ. Decide exact approval and wallet requirements; preserve ordinary contract composability.

**Gate B — smallest implementation first.** Prototype a unified Action and canonical ERC1155 ledger; exact fixed template then derived words only as proven necessary. No privileged arbitrary calls even in activation/cleanup. Implement exact reserve/cancel/claim accounting and separate receipt claims. Build tiny Payments, independently review its custody surface. Add native order records + indexed bid/ask heaps, no automatic matching. Preserve artwork with bounded metadata separate from settlement. Compare runtime and creation code, exact gas under current Ethereum rules. Current Market was 24,047 runtime bytes; original unique and series kernels were 16,628 and 17,906 bytes, so a new combined design must be measured. Never assume size savings without compilation. If needed split fixed code with strictly authenticated interfaces; no generic proxy/exchange privilege.

**Gate C — reference integrations.** Prove an independent external contract starts from a known target/subject, reads exact committed terms and book, buys and exercises atomically and verifies outcome. Demonstrate canonical NFT (real supported collection fork), reserved mint with supply one and many, artwork reusable, conditional collateral, both fee rights using same executor, and an unfamiliar target written independently from only the API spec. No new privileged module to make a demo pass. Check live backing and separate readiness. Verify target cleanup without blocking refunds. Measure EOA and smart wallet creation, approval, listing, purchase and receipt behavior.

**Gate D — independent adversarial tests.** Recreate local synthetic analogues of the arbitrary-execution failure class, including attempts to use callback paths and existing approvals to cause effects beyond committed operation. Do not use live target funds. Negative tests for every row in section 8; fuzz malformed template/config/call/return data; callback reentry at every boundary; batch duplicates/zero transfers; unsolicited ETH/tokens; same and cross-action reentrancy; hostile fee policy; stale orders; equal prices; partial fill then cancel; arbitrary heap removal; thousands of funded orders; rejecting bid receiver; stale/expired/unusable target; canceled/expired reserves without target; vault withdrawal reentrancy and unauthorized credit move; fee bootstrap; receipt rejection/retry and metadata isolation. Invariant handler models for supply, order book, escrow, Payments, reserves, actor authority, and cross-account conservation, with independent reference math; exhaustive small cases and high-depth randomized campaigns. Use static analysis plus source/manual audit and focused formal checks for key authorization, accounting and lifecycle invariants. Run independent economic review separately from implementation review. Do not describe the design as secured by an AI review alone.

**Gate E — freeze and qualify actual artifacts.** Fresh full build with pinned compiler/toolchains/deps; exact runtime bindings, EIP-170 runtime and EIP-3860 initcode limits, realistic EIP-7825 transaction gas and worst-case book updates/receiver/gas budgets. Re-run unit, fuzz, invariant, fork and deployment lifecycle suites; check outputs and artifact provenance on exact source tree. Signed private-chain rehearsal with disposable wallets, then separately authorized public testnet rehearsal and readback with real role wallet configuration. Confirm fees, Income/Rate account binding, no residual bootstrap privileges, all public APIs and recipient compatibility, exact bytecode, independent qualified human smart-contract security assessment, no unresolved critical/high findings. Document residual risks and owner acceptance. No production deployment until these pass. Any material change after qualification invalidates the affected evidence and requires a fresh review and rerun. A failed gate must result in a narrower design or explicit no-go, never a silent downgrade of the guarantee.

Success criterion: one third-party developer who has not worked on Market can issue, discover, acquire, exercise and verify an unfamiliar authorized operation without custom Market execution code. The protocol's own Income and Rate demonstrate the same mechanism. The system contains no open execution endpoint, no separate quantity or offer account, no external NFT bid logic, and no special privileged NFT or fee module. A new use case earns additional code only when it cannot be expressed safely with the constrained primitive and ordinary target logic.

## 11. Sources

Pinned repository source and prior test expectations:

- [Market factory and ledger](https://github.com/ripe0x/market/blob/7975940bc56bb6c048991c9a6962cb9b7ab681e8/contracts/Market.sol)
- [Original privileged module call and execution](https://github.com/ripe0x/market/blob/7975940bc56bb6c048991c9a6962cb9b7ab681e8/contracts/ActionAccount.sol#L399-L419)
- [Original quantity reserve and refund model](https://github.com/ripe0x/market/blob/7975940bc56bb6c048991c9a6962cb9b7ab681e8/contracts/SeriesAccount.sol#L601-L686)
- [Original NFT delivery and custody verification](https://github.com/ripe0x/market/blob/7975940bc56bb6c048991c9a6962cb9b7ab681e8/contracts/actions/NFTDeliveryAction.sol)
- [Original bid indexing](https://github.com/ripe0x/market/blob/7975940bc56bb6c048991c9a6962cb9b7ab681e8/contracts/offers/NFTBidOffer.sol#L211-L254)
- [Original Income source collection](https://github.com/ripe0x/market/blob/7975940bc56bb6c048991c9a6962cb9b7ab681e8/contracts/actions/NFTFeeRights.sol#L166-L197)
- [Core collateral and atomic rollback tests](https://github.com/ripe0x/market/blob/7975940bc56bb6c048991c9a6962cb9b7ab681e8/test/market/Core.t.sol)
- [Quantity tests](https://github.com/ripe0x/market/blob/7975940bc56bb6c048991c9a6962cb9b7ab681e8/test/market/SeriesCore.t.sol)
- [Existing verification bundle](https://github.com/ripe0x/market/blob/7975940bc56bb6c048991c9a6962cb9b7ab681e8/docs/market/verification/v1/README.md) — existing implementation only.
- [Owner requirements](https://github.com/ripe0x/market/blob/7975940bc56bb6c048991c9a6962cb9b7ab681e8/OWNER-REQUIREMENTS.md) — confirm superseding changes explicitly.

External security and standards references:

- [Solidity security considerations: authorized proxies](https://docs.solidity.org/en/latest/security-considerations.html#authorized-proxies)
- [ERC1155 safe transfer rules](https://eips.ethereum.org/EIPS/eip-1155)
- [ApeSTR incident report, October 27, 2026](https://0xposed.io/radar/apestr-buytargetnft-calldata-flaw-21-bayc-stuck-14k-attacker-profit)
- [TokenWorks December 5, 2026 incident summary](https://defillama.com/protocol/tokenworks?events=false&incentives=true&tvl=false)
- [Independent NFTStrategy incident trace summary](https://onchainattack.org/document/examples/2026-12-nftstrategy-buytargetnft-arbitrary-call-seaport-self-listing-chimpers/)

The incident reports were used for architectural failure-class analysis, not for a complete independently reproduced exploit trace. No attack on live contracts was attempted.