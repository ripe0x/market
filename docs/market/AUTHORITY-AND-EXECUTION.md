# Authority, permissionless creation and execution identity

## Implemented decisions, December 10

The owner accepted these decisions in R40 and requested implementation followed by review and validation. The canonical source now uses ERC1155 for unique positions, quantity series and historical receipts. Compatible action types remain permissionless to create. The factory's `isAccount`, `isSeries` and `isOffer` records authenticate provenance; they are populated automatically and introduce no module approval or enrollment step. [Market](../../contracts/Market.sol) implements this boundary.

OwnerOnly enforces current holder authority in the kernel. Series execution selects the holder balance and quantity explicitly. ModuleControlled permits a counterparty only under its bound module's committed fulfillment policy. A token operator obtains transfer authority without direct exercise authority. The direct actor and payer are the native caller, including a supported wallet or router; there is no universal signature delegation or independent payer parameter.

The holder, actor, payer and requested beneficiary remain distinct context fields. Existing unique modules retain their declared input-based output rules. A requested beneficiary is not proof that arbitrary module code delivered an output. The new typed profile explicitly verifies that destination and the target result. Quantity completion receipts belong to the consumed holder, independently of the output beneficiary.

The native Market account remains the stable commitment and settlement address. The implemented unique `ProfiledAction` can make the target see that account, a shared executor or an explicitly authorized supported holder wallet. Its concrete wallet does not implement series execution or ERC7579. Target capacity is scoped to a fixed `(native account, operation, actual executor)` grant, and the target also validates live execution context. New wallet ownership requires that wallet's own consent and resource authorization; the old wallet's state does not move with the token.

The example target's resource controller may issue new grants and withdraw its earned exercise payments. It cannot change, revoke or replenish an established grant. This is local resource authority; it grants no Market admission, ownership, credit or refund powers. The target holds no native Market credits or unit reserves.

ERC7513 conformance remains deliberately omitted. The rationale does not assert that the standard inherently requires central verification or arbitrary delegatecall. Current behavior is specified in [EXECUTION-PROFILES.md](EXECUTION-PROFILES.md), [QUANTITIES.md](QUANTITIES.md) and [MODULES.md](MODULES.md). Source bound evidence and release gates belong in [STATUS.md](STATUS.md).

## Historical assessment scope

The original analysis below concerns the pinned ERC721 source and preserves the reasoning that preceded approval. Its proposal and implementation-limit statements describe that point in the review, not the subsequent source summarized above.

December 10, 2026. Design reassessment for owner confirmation. Source inspected: `cd285bd99e5b248246a61783df9bbe0ff0d9ec08`. Starting review branch: `1cc895cc71f7da5fc4bea7a2577877863df7c61c`. No production changes, new execution tests or gas measurements accompany this assessment.

## Architecture recommended in the historical assessment

Keep permissionless creation of compatible action types, with no approval role, module enrollment requirement or verification status controlling admission. Preserve mechanical creation, authentication, ownership, funding and lifecycle checks.

Distinguish the holder, initiating actor, payer and beneficiary. A permission sold as holder controlled must preserve the holder's authority over its discretionary exercise. A publicly fulfillable commitment is a separate explicit policy, accepted with the position. Support both in the general protocol rather than letting the optional bid example decide all execution semantics.

Keep one immutable native Market account per unique position or quantity series as the common commitment, trading, settlement and custody boundary. Separate that stable market address from the address the external target sees. A committed module can use the action account, a shared executor, or an explicitly authorized holder wallet. Buying a permission must not automatically install arbitrary code in a wallet or grant it unrestricted wallet authority.

At that assessment stage, these conclusions refined the proposed ERC1155 design while the inspected source remained ERC721. The owner had confirmed permissionless creation and requested the reassessment; approval and implementation followed as recorded above.

## 1. Should ownership and execution be separate?

### Roles should be explicit; authority must have a source

| Role | Question answered |
| --- | --- |
| Holder | Whose permission, position or units are involved? |
| Initiating actor | Who asks for this operation and provides its inputs? |
| Payer | Whose assets pay acquisition, exercise or transaction costs? |
| Beneficiary | Who receives the output or an allocated claim? |

These identities can differ without giving strangers control of the right. A contract can hold a permission and submit a call under its own authorization policy. A holder can direct an output to another recipient. A keeper can submit an operation that the holder authorized within defined conditions.

The distinction that matters is whether the current holder controls the substantive choice to exercise, or has accepted a position whose terms allow others to settle it.

### Holder controlled permissions

An exclusive permission normally includes timing and choice, subject to its committed constraints. Receiving the resulting asset does not compensate for losing the choice of when to consume a scarce right or which permitted input to use.

For Rate, the holder should determine the new bounded value. For a one use artwork modification, the holder should determine when and how to use the available operation. For mint coupons, one holder must not consume units belonging to another.

The core should offer an enforceable holder controlled policy that a module cannot override merely by declaring another caller acceptable. This guarantee governs exercise through the native account; it does not certify arbitrary module behavior or prevent a separately authorized module from making independent target calls. The type must establish its actual target enforcement. With quantities, the policy must identify the balance being used and the authorized quantity. A global controller is insufficient for a series with several holders.

Holder authority does not require every transaction to come directly from a person's externally owned account. A smart account can hold the token and implement its own control policy. A contract can acquire a permission and exercise it atomically. These flows preserve ownership control without an offchain order payload or a protocol wide relay service.

Direct delegation by an externally owned holder is an additional supported policy if implemented. It must bind the operation, quantity, permitted beneficiary rule and any timing or payment limits. An old holder's delegation must not authorize use of a new holder's units after a transfer. The native holder execution path should work fully onchain, and optional relaying must not make signatures universally necessary. An individual module may still commit an application specific signature or attestation condition.

### Public fulfillment

A funded offer has a different promise. Its maker publishes conditions that a counterparty can satisfy without asking for a fresh decision at every fill. Cancellation remains governed by its committed cancellation policy.

A transferable funded position is also coherent: its buyer acquires the benefits and commitments of that position, including the possibility of a qualifying counterparty filling it. Ownership of that position does not necessarily convey exclusive control over settlement timing.

Ordinary offers already have a separate `fill` path. The optional `NFTBidAction` demonstrates a transferable position: the NFT seller is the actor, while the current position holder receives the NFT. This proves the usefulness of one product. It does not establish that every permission should permit independent third party execution. [C1, C2, C3]

For the broad protocol, retain explicit support for conditional public settlement. Do not silently reinterpret all owned objects as exclusive timing options, and do not advertise a publicly settleable position as if its holder alone chooses execution. Distinct public methods or account kinds can make this easier to read, but the actual authority checks and advertised policy are the enforceable distinction.

### Maintenance

Anyone can safely trigger some predetermined bookkeeping without acquiring decision authority: finalizing an already expired account or paying an already recorded beneficiary to its fixed destination. Such operations should not select new economic terms, redirect value or consume a still live exclusive permission.

### Approvals

Token transfer approval should not automatically become direct exercise approval. The standards define ownership transport, while Market defines execution. A transfer operator can nevertheless ordinarily transfer the right to itself and then exercise as holder. Separate APIs cannot make unrestricted transfer approval harmless. [S1, S2]

### Recommended boundary

Make the execution policy immutable and readable at creation. Holder controlled rights require holder authority. Conditional positions allow only the fulfillment committed in their terms. Delegates and keepers derive authority from a holder instruction or those previously accepted conditions. Permissionless module creation does not grant permission to spend someone else's rights.

This retains broader composition without imposing one optional module's economics on every action.

## 2. Should verification determine whether an action can exist or execute?

### No approval or enrollment lifecycle

The owner explicitly wants anyone to create and build on action types without centralized approval roles or registrations. The recommended developer path is:

1. Deploy a module implementing the required public interfaces.
2. Pass that module and the intended terms into ordinary action creation.
3. If the mechanical creation and activation conditions succeed, the action is usable under its committed policy.

There should be no application to an administrator, approved module list, curator signature, module registration transaction or waiting period for an action type to be admitted.

An action must satisfy the target's actual authorization, allocation and payment rules. A reserved mint allocation requires authority granted by the target; an open mint may instead permit anyone satisfying its public conditions. An escrowed asset must come from an authorized source. Those are resource conditions within the selected application. They do not give a protocol administrator authority over which developers may deploy modules.

### Preserve provenance and mechanical validation

The current factory automatically records `isAccount` or `isOffer` as it creates an instance. Those mappings are technically registries, but they establish narrow provenance: which account this factory created. There is no separate type registration or approval step. The record also authenticates setup callbacks before activation completes. [C1, C4]

Removing this authentication would not improve permissionless type creation. Keep it, while accurately describing its meaning.

| Check | What it establishes | What it does not establish |
| --- | --- | --- |
| Canonical account membership | This factory created the account | Its arbitrary module is safe or economically useful |
| Module binding and code commitment | The selected runtime matches the recorded commitment | External storage, proxy dependencies or target governance are frozen |
| Ownership and consumption authorization | The specified actor has authority over the entitlement under its policy | Every possible outcome is desirable to the holder |
| Funding, credits and phases | The kernel's accounting and call rules are satisfied | Correctness of all application logic |
| Interface support | A contract advertises an interface | A review or certification of its behavior |

ERC165 provides interface detection. The inference that detection is not a behavioral certificate follows directly from that limited mechanism. [S3] The existing module documentation already distinguishes code hashes from mutable external dependencies. [C5]

Curated catalogs, security reviews and independent attestations can help users choose modules. They should be optional inputs to clients or particular action policies. They must not be prerequisites for the global creation or execution path.

### Consequence for ERC7513

ERC7513 requires permission validation, an initially UNVERIFIED registration result, and accessibility that considers ownership and verification. Its reference adds owner managed validators, but the standard does not mandate a centralized or human verifier. [S4, R1]

An immutable automatic verification policy could satisfy meaningful structural checks without discretionary approval. The literal requirements also do not prescribe a comprehensive code audit. That alternative remains technically possible.

For this product, omit the verification admission lifecycle. The useful structural checks already belong in ordinary creation and execution. Adding a status machine and registration interface solely for compatibility does not advance the owner's goal. Do not claim that ERC7513 is intrinsically centralized or impossible to implement permissionlessly. The decision is to keep that additional model out of Market's universal requirements.

## 3. Which execution address model serves the broader goal?

### Three distinct identities

The stable market identity tells another contract what it can buy, what it owns and where it reads the commitment. The execution endpoint accepts the operation. The external target sees the address that actually calls it. These can coincide, but they are not inherently the same thing.

For account based target operations such as a reserved operation, the current route calls a module normally, and the module asks `ActionAccount.call` to invoke the target. The target sees the ActionAccount. Other calls can originate from the module itself, including the NFT bid's transfer from its seller. Storing an authenticated actor inside the account does not change a target's `msg.sender`. [C2, C3]

The ERC7513 reference instead delegates capability code into an owner controlled user proxy. A downstream target call comes from that proxy. The proxy is not automatically the person's existing EOA or smart wallet, and deploying it does not inherit another address's whitelist entries or positions. This arrangement is a reference choice. [R2, R3]

Solidity ordinary calls and delegate calls have different address, storage and caller contexts. Choosing the desired execution identity does not require choosing arbitrary third party delegate execution. A wallet can make authorized ordinary calls through its own execution interface. [S5, S6]

### Compare the useful models

| Model | What the target sees | Strong use case | Material limitation |
| --- | --- | --- | --- |
| Dedicated account execution | The stable Market account | Transferable target role, isolated escrow, accumulated income | Existing holder wallet permissions and positions do not automatically move there |
| Shared executor | The committed executor or module | Equal credits, mint quantities, common operations with explicit recipients | Holder and quantity must be enforced separately; target caller alone cannot distinguish units |
| Holder wallet execution | The supported wallet that authorized execution | Actions using existing balances, collateral, approvals or wallet identity | Buying the permission does not grant wallet authority or transfer the old holder's wallet state |
| Account for each unit | A separate account per entitlement | Individually bound assets, reservations or identity | More deployments and per account state; histories can cease to be interchangeable |

No model can transparently override a legacy target's caller rules.

### Test the examples instead of assuming an answer

**Rate authority.** If a target authorizes the action account as its setter, ownership can change while the setter address remains fixed. That is useful for integrating with address based roles. But because the fee policy is part of this system, it could alternatively query the ownership ledger and authorize the current holder directly. The Rate example does not prove that a dedicated executor is necessary.

**Income authority.** A permanent address is especially valuable when many other contracts already owe it credits or direct future payments to it. Selling the permission changes who can direct that account while preserving its outstanding claims. A shared ledger and vault could reproduce this with explicit stream accounting, but that would move more custody and liabilities into shared infrastructure.

**Whitelisted mint.** If the target authorizes the action account, that permission can travel with ownership. If the target authorizes the holder's existing wallet, the action account cannot stand in for it. If the mint delivers to msg.sender, account execution receives the NFT itself and needs an appropriate forwarding path. A nontransferable result can remain tied to that account. One hundred units do not bypass a one mint per address restriction.

**Artwork change.** A permanent editor role fits a transferable account. A requirement that the caller own the artwork may fit the holder's wallet. Equal editing allowances can fit a shared executor and quantity ledger. The label 'artwork action' alone does not decide the correct model.

**User portfolio operation.** A wallet with existing balances, allowances and collateral may be the correct execution context. Moving the operation to a fresh account can change the position being operated on. Supporting the holder wallet is therefore a substantive use case, not an incidental convenience.

**Contract consumer.** A bot or other contract can acquire a native permission and use it atomically under holder control. The module must specify output and funding destinations. Public independent exercise is not a prerequisite for onchain composition.

### Code access and scarce authority

Ask what the seller loses when the token changes hands. A dedicated account can carry an external authorization, escrowed asset or outstanding claim that the seller can no longer control. A token gating a public recipe using the user's own assets may only restrict use of that particular implementation; equivalent public logic can be implemented elsewhere.

Reusable programs can be useful products, but exclusive scarcity requires an enforceable resource, permission or dependency. Tokenizing access to public code does not by itself create that scarcity. This distinction is an architectural inference, not a claim that every useful token needs an exclusive monopoly.

## 4. The architecture I recommend

Retain the common native account for a position or series. It gives the onchain ask, purchase, commitment, protected settlement credits, lifecycle and custody one stable location. This earns its deployment and state cost, particularly under the existing requirement to avoid shared custody.

Remove the assumption that all final calls must come from that account. A bound module can use a committed shared executor, or invoke a supported wallet integration with explicit authorization. The current module callback is an ordinary call, so arbitrary compatible modules are not inherently forced to route all downstream work through `ActionAccount.call`. First party modules choose that route for operations that need the account's identity or assets.

The execution arrangement must be readable as part of the type's terms. For a holder wallet profile, the committed item is the wallet resolution and authorization rule, not necessarily one wallet address for the entire lifetime of a transferable permission.

A wallet integration must demonstrate a concrete route:

1. The holding wallet or an explicitly authorized actor starts the native exercise with bounded inputs.
2. The Market account and module authenticate the holder, selected units, operation and permitted wallet context.
3. The wallet accepts only the operation it has authorized and makes the target call using its own identity.
4. The module establishes the required result, and consumption and settlement complete atomically according to the action's failure policy.

A wallet that lacks that execution facility is unsupported by that profile. An EOA cannot become a contract wallet through an ordinary adapter call. Acquiring an entitlement does not install a wallet module or approve arbitrary wallet spending. The holder must deliberately authorize the integration.

One candidate profile uses a holder installed ERC7579 executor that authenticates the active Market operation before requesting an ordinary target call through the wallet's executeFromExecutor interface. The wallet must support the required modes and complete callback flow; installation alone does not prove compatibility. This is a proposed integration, not delivered Market support. [S6]

This integration supplies an execution environment. It does not recreate Market's ownership ledger, native asks, purchase mechanism or refund system. That is the concrete reason it can preserve native composability, unlike adding a separate quantity marketplace around a locked parent NFT.

The same approach supports a shared executor for quantity permissions while retaining a separate market account and liabilities for each series. No universal mutable adapter registry is necessary. New compatible modules can commit different execution arrangements at new addresses.

The strongest alternative is a minimal global ledger with optional per action accounts. It can reduce some deployments but moves more settlement and isolation into shared infrastructure, or creates different native market paths. Without a demonstrated cost requirement or benchmark, I favor the stable per position or per series market account for coherence. I do not claim it is mathematically necessary for every entitlement.

## 5. Implications for the next specification

Specify the immutable authorization policy, execution arrangement and funding/beneficiary rules separately from ERC1155 ownership quantity. Preserve the holder controlled route, explicit conditional fulfillment and permissionless creation. Keep the core free of arbitrary third party delegate execution and global module approval.

The proposed quantity implementation must still define per holder asks, unit consumption, claims and receipts. This address analysis does not supply those features to the current ERC721 candidate. A concrete wallet profile must likewise be implemented and reviewed before being advertised as supported.

The posted claim that each action has an address can remain accurate for the native market record. Further explanations should identify the external execution address when it differs. Whitelisting an action address applies specifically to the dedicated account execution profile.

## Sources

C1. [Market factory](https://github.com/ripe0x/market/blob/cd285bd99e5b248246a61783df9bbe0ff0d9ec08/contracts/Market.sol).

C2. [ActionAccount](https://github.com/ripe0x/market/blob/cd285bd99e5b248246a61783df9bbe0ff0d9ec08/contracts/ActionAccount.sol) and [IActionModule](https://github.com/ripe0x/market/blob/cd285bd99e5b248246a61783df9bbe0ff0d9ec08/contracts/IActionModule.sol).

C3. [OfferAccount](https://github.com/ripe0x/market/blob/cd285bd99e5b248246a61783df9bbe0ff0d9ec08/contracts/OfferAccount.sol) and [NFTBidAction](https://github.com/ripe0x/market/blob/cd285bd99e5b248246a61783df9bbe0ff0d9ec08/contracts/actions/NFTBidAction.sol).

C4. [ActionBase](https://github.com/ripe0x/market/blob/cd285bd99e5b248246a61783df9bbe0ff0d9ec08/contracts/actions/ActionBase.sol).

C5. [Module schemas and dependency limits](https://github.com/ripe0x/market/blob/1cc895cc71f7da5fc4bea7a2577877863df7c61c/docs/market/MODULES.md).

S1. [ERC721](https://eips.ethereum.org/EIPS/eip-721).

S2. [ERC1155](https://eips.ethereum.org/EIPS/eip-1155).

S3. [ERC165](https://eips.ethereum.org/EIPS/eip-165).

S4. [ERC7513](https://eips.ethereum.org/EIPS/eip-7513).

S5. [Solidity call and delegatecall semantics](https://docs.soliditylang.org/en/latest/introduction-to-smart-contracts.html#delegatecall-and-libraries).

S6. [ERC7579 execution and executor authorization](https://eips.ethereum.org/EIPS/eip-7579). This provides an example of authorized wallet execution interfaces, not a claim of Market integration or a new core adoption decision.

R1. [Reference manager](https://github.com/TsengMJ/EIP-7513_Example/blob/6e02e785aa3c5757511efd68e75db8a5d5707ce7/src/SmartManager/BaseSmartManager.sol).

R2. [Reference proxy](https://github.com/TsengMJ/EIP-7513_Example/blob/6e02e785aa3c5757511efd68e75db8a5d5707ce7/src/IntentProxy/BaseIntentProxy.sol).

R3. [Reference SmartNFT](https://github.com/TsengMJ/EIP-7513_Example/blob/6e02e785aa3c5757511efd68e75db8a5d5707ce7/src/SmartNFT/BaseSmartNFT.sol).

