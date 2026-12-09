# Provisional independent economic and architectural model

Recorded on 2026 December 9 before reading tests, architecture documentation, release evidence, previous findings, status, decisions, history, remediation records, or another reviewer's output. This file is a source derived model, not the final assessment. It will remain unchanged after its first hash is recorded.

## Identity and reading boundary

The isolated checkout is `/workspace/scratch/246ae0077e80/market-independent-review-20261209/economics`. Its HEAD is `0a33221f986c96d1e70847baf6399226d17fecc5`; its root tree is `d3d72324501779c24397284e60a0421d9c682c87`. The implementation commit `58a03e808a9b6e256af3f72f6f89f3083e8f51d1` resolves to tree `b8764717da16c512148ad2c7a73b45b131d181b7`. Initial `git status --short` was empty. The full commit difference names only README, documentation, and verification records. No production, script, test, configuration, or dependency pointer differs.

Actual dependency HEADs, read with `git -C ... rev-parse HEAD`, are OpenZeppelin `cab19933c33c2ad1d4c7a84864a3601dddfd16f3` and forge std `f3dae6e6ee381f25eb6a246f7da9b85c91a68219`. Both dependency working trees were clean. The Foundry configuration selects Solidity 0.8.30, Prague, optimizer 200, via IR, and fixed remappings.

Before this model I read all production files in `contracts/`, both `examples/market/` contracts, all three Solidity files in `script/market/`, `periphery/RepriseRenderer.sol`, and the optional `scores/ScoreRenderer.sol`. I read the repository and OpenZeppelin `CLAUDE.md` instructions and the principal imported clone, ERC721 ledger, receiver, context, ERC165, and CREATE2 library implementations. Remaining imported utility and interface details, the Python reproducibility recipe, and ordinary local evidence are still to be examined. File names, including deferred document names in `git diff`, were visible, but deferred file contents were not opened.

## Components and authority

`Market` owns canonical membership and an ERC721 ledger whose token number is the account address. It creates a fixed implementation and relay, deploys clones with immutable arguments, registers a clone, activates its module, mints without a receiver callback, optionally lists, then enables activity. The order authenticates activation callbacks while preventing an incomplete token from being traded. The ledger hooks every transfer to invalidate the previous ask and increase ownership revision. It owns the exact native acquisition transfer and terminal burn transitions.

`ActionAccount` owns lifecycle, call phases, the immutable action commitment, assets, the native ask, ETH credit liabilities, and terminal entitlements. The clone has no owner selected arbitrary execution method. The chosen module can use the account's `call` during activation, execution, and release, but release carries no ETH. The module can allocate credits only during execution. This is strong authority over the account's unallocated assets, not a sandbox for an untrusted module. The immutable module runtime hash checks direct code identity, not the state or dependencies that code reads.

`ActionBase` binds each first party module to one Market. Its authentication checks membership, module binding, phase, state, actor, value, config, activation terms, and input commitment. A transient guard is keyed per account, allowing unrelated accounts to use the same module concurrently. The kernel and module each validate a different trust boundary; some checks intentionally repeat facts.

The target, not the Market registry, owns resource authorization. Reservation consent has two principals: the resource owner authorizes an operator, and the eventual executor approves one exact request. `ReservedActionTarget` stores one reservation per executor for its lifetime and one live reservation per scope. The optional scope pointer is discovery assistance, not itself proof of a usable opportunity.

Presentation is a fixed adapter plus pure address artwork. The artwork mapping version is independent of the economic protocol version. Market calls presentation with bounded gas and returned bytes, then uses structural fallback metadata. Presentation does not authorize economic state changes.

## Participant rights

1. The issuer is always the factory caller, including a caller that gifts initial ownership. First party delivery activation can move only the issuer's named NFT, and reservation activation requests only the issuer's committed operation.
2. The controller is the current token owner only while lifecycle and deadline allow activity. ERC721 approval gives ordinary transfer authority; it does not directly confer native listing, cancellation, owner execution, or withdrawal authority.
3. The actor is the caller of activation, acquisition, execution, or release in that phase. A bid actor is an NFT seller, usually distinct from the controller. A ModuleControlled reserved operation can have an actor who never acquires the token.
4. The seller receives the current ask's base net proceeds. Mandatory module payouts and buyer overpayment become separate credits. A credit beneficiary retains its claim through ownership transfers, completion, cancellation, and expiry.
5. The closing holder is the token owner recorded at terminal transition. First party asset cleanup belongs to that frozen holder. Generic ETH recovery is either that holder or an immutable fixed beneficiary. Later receipt transfers move neither right.
6. Completed tokens are transferable receipts without live execution authority. Canceled and finalized expired tokens are burned. An elapsed deadline stops activity and transfer even before explicit expiry finalization. Cleanup and ETH recovery require a terminal state, so an elapsed but unfinalized account needs finalization first.

## Value and liability model

Let `B` be account ETH balance, `C` be total recorded credits, `R` be the transient reserved purchase budget, and `U` be available capital. The intended identity is `B = C + R + U`, with all terms nonnegative. Credits must never be spendable operation capital. During a native acquisition, the whole `msg.value` is reserved before external reads, then only the designated execution budget may leave that reservation.

For a purchase, let `P` be ask price, `V` be submitted value, `E` be designated execution value, `D` be mandatory payout total, `S = P - D` be seller proceeds, and `F = V - P - E` be refund credit. Successful admission requires `V >= P + E`, a matching complete offer hash, the maximum purchase price, buyer validity, valid current ownership and offer revisions, and `S >= minSellerProceeds`. The new credit liability is `D + S + F = V - E`. In plain `buy`, `E = 0`, so preexisting available capital is unchanged. In combined purchase and execution, exactly `E` becomes new capital before the callback. Earlier credits remain protected.

Creation funding and unsolicited ETH enter unallocated capital, unless the activation module spends creation capital through its call authority. Core does not promise a creation refund. Direct execution supplied value also enters capital; modules define its exact use. A generic successful callback can retain donations, refunds, or unused value in capital. Recording a credit decreases capital and increases the beneficiary liability equally. Withdrawing a credit decreases balance and total credits equally. Terminal capital recovery must leave every recorded credit untouched.

First party NFT economics use `fee = floor(price * feeBps / 10000)`, where `feeBps <= 100`. The current royalty is queried through strict bounded ERC165 and ERC2981 reads, then capped at `price - fee`. Seller proceeds are the exact remainder. These are floors and caps, not percentages of seller net proceeds. Royalty changes can invalidate an old economic quote while the ask's seller protections still constrain actual settlement.

## Module models

Delivery escrows one issuer NFT on activation and verifies reported ownership after transfer. Native account sale charges fixed module fees and current collection royalties. Delivery execution accepts zero ETH, requires the controller, transfers the NFT to a chosen destination without a receiver callback, and verifies ownership there. Terminal cleanup can return only the named NFT to the closing holder or a destination that holder selects. The module does not recover unrelated donated tokens. Its same Market live capability restriction permits only completed receipts from that particular Market as NFT backing.

The bid is a funded, possibly partial, purchase position. Activation can be unfunded. Sellers approve the module and later provide an eligible token and minimum proceeds. The module uses a clamped linear price schedule, checks start time, remaining count, actual seller ownership, available capital, and deductions. It allocates the full gross price to credits, transfers the NFT to the current controller, verifies the reported recipient, and decrements capacity atomically. `maxExecutions` counts fills, not unique token IDs. A zero duration schedule uses end price at and after its start. Candidate arrays may include future, underfunded, or stale terminal positions until cleanup. Pagination revisions protect membership continuity, not economic state continuity.

Reserved operations have a purchase price for ownership and a separate exercise price. At activation the account consents to the exact issuer, module, operation hash, deadline, and target value; the module reserves as the authorized issuer operator. Execution takes exactly the exercise price, forwards the exact target value, verifies that the same reservation is consumed, and credits the remainder. OwnerOnly pays the immutable issuer; ModuleControlled pays the controller at exercise. Target refunds are extra unallocated capital, not deducted from the committed exercise price. The postcondition proves target reported reservation consumption, not arbitrary business success. Cleanup calls the committed target's release function after core closure.

The switchboard enforces the target semantics concretely. Reservation rights survive a resource ownership change, and approved reservations cannot be revoked by merely revoking operator approval. The independent consumer checks canonical membership, its fixed reservation module, OwnerOnly mode, target, exact desired operation, current quote, exact total payment, purchase price bound, and buyer deadline; then it atomically acquires, executes, and checks both completion and desired resource state. It keeps the completed receipt and records the initiating caller for residual ETH recovery.

## Provisional invariants and concerns to test against documentation

1. Native sale and execution must preserve `B >= C + R`; transferred ownership must never reassign earlier credits. No discrepancy is apparent from source arithmetic at this stage.
2. Frozen recovery and cleanup rights must survive receipt transfer. Completion must not make a historical receipt appear exercisable.
3. Generic module admission and target codehash checks are commitments to bindings, not semantic certification. A proxy, mutable royalty system, or dishonest ownership or reservation getter remains an external assumption.
4. Native quotes must not be read as guaranteed future fillability. Economic callers still need exact operation checks, seller minimums, current backing, start time, capacity, approval, and capital where relevant.
5. The same Market restrictions on live action backing and bidding are intentionally local by address in source. I will check whether documentation claims broader protection across future Market deployments. Cross generation wrapping is a composability concern, not yet a confirmed defect.
6. Core closure and asset cleanup are separate. Cancellation can leave a reservation occupying its resource until release; perpetual reservations can occupy a scope indefinitely. I will assess whether current documentation and examples make the liveness obligation clear.
7. The deployment script accepts a syntactically valid source revision string without independently deriving that revision. Runtime binding checks are valuable but are not complete source provenance. Release records must separately justify the source and compiler identity.
8. Bounded external read budgets may reject otherwise valid but expensive NFT or target implementations. Raw returned reservation bytes include the target's ABI encoding. Naming and documentation should keep these boundaries explicit.

## Validation plan and limits

I will next read current tests and technical documentation, inspect the release evidence recipe and static records, and refine these source derived expectations. A separate independent validation lane will perform the clean full build and detailed compiler evidence comparison. I will not claim that coordinated execution as my own. No deployment script, live RPC, fork, signing, broadcast, exploit reproduction, or source modification is authorized for this lane. Any selected local tests will be ordinary preexisting correctness checks whose source is inspected first.
