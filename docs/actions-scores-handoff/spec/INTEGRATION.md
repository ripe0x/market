# Contract and application integration

## Work against the actual repository

Begin by locating the action identity, factory or registry, NFT ownership and authorization, execution and consumption transaction, token URI generation, renderer references, account validation, deployment configuration and frontend. List the concrete files and methods involved. Adapt to those interfaces rather than creating a parallel demonstration protocol.

Preserve existing economics, asset custody, transfer permissions and execution semantics. This handoff approves the artwork and the previously agreed Actions and Scores product. It does not authorize unrelated fees, new administrative powers, broad renderer customization or a migration of already deployed token artwork.

## Responsibilities

| Component | Responsibility |
| --- | --- |
| Shared renderer | Deterministic canonical SVG for any raw address |
| Actions NFT | Executable rights, ownership, existing lifecycle and action metadata |
| Trusted action identity source | Recognize and reserve Actions from ordinary Score claims |
| Execution entitlement | Record the correct archive beneficiary on successful consumption |
| Scores NFT | Permanent address portrait, unique initial claim and ordinary transfers |
| Existing application | Preview, permitted claims, ownership, transaction feedback and exports |

An Action's authority continues to live in the Action token. A Score conveys ownership of the portrait. Transferring a Score cannot transfer, execute or revive an Action.

## Shared renderer and metadata

Use one immutable implementation of the approved renderer for new Actions and Scores. The production rendering input is the subject address, and the production treatment is canonical. Keep the implementation's version and code identity explicit in the deployment report. Prefer the repository's existing descriptor interface, with a narrow adapter if necessary.

A renderer function accepting an address and treatment enum is a suitable internal interface. The suggested enum order is canonical 0, neutral 1, black on white 2 and white on black 3. A production metadata adapter always selects canonical. An existing interface can use different argument shapes if its output remains byte identical.

Pure rendering with bounded memory is preferred. If code size requires linked libraries or immutable onchain data contracts, document their addresses, bytecode hashes and immutability. Do not introduce offchain calls, external image hosting, owner controlled drawing parameters or a dependency on block time in the image.

Fit the SVG into the existing metadata pipeline. A conventional self contained result is JSON encoded as `data:application/json;base64,` with an `image` field containing `data:image/svg+xml;base64,` followed by the exact SVG bytes. Decode both layers in tests. Reuse the project's established encoding and escaping helpers.

Retain meaningful action data such as kind and state in JSON metadata. The SVG stays unchanged across holder transfers and state changes. Use the established metadata refresh mechanism for explicit state transitions; a timestamp passing cannot emit an event by itself. Do not add a keeper just to refresh artwork. Preserve the protocol's existing behavior for nonexistent and burned Action token URIs.

Scores metadata should identify the subject, renderer version and provenance as a wallet claim or Action archive. Archive provenance may include the originating Action and original beneficiary. Current ownership is already supplied by ERC721. Do not add an external music page or animation dependency to production metadata merely because the prototype supports playback.

## Permanent Scores collection

For a Score, `tokenId = uint256(uint160(subject))`. There is one Score per subject in the deployed collection. Keep the subject fixed after minting. Reject zero address minting while retaining zero address rendering as a valid renderer fixture. Reject out of range token IDs rather than silently truncating arbitrary integers into addresses. Preserve the project's normal ERC721 existence checks.

The first release has no Score burn function and no newly introduced mint fee. Reuse approved project economics if the target repository already defines them for this feature. Transfers use ordinary ERC721 semantics and never change the artwork.

## Wallet claims

1. A direct claim derives the subject from the authenticated caller and lets that subject choose the recipient. A deployed contract wallet may call directly on its own behalf. Do not use `tx.origin`.
2. A signed claim authorizes a particular subject, recipient, nonce and deadline within a domain bound to the destination collection and chain. Reuse the repository's current typed data and signature validation facilities. EOA recovery must reject malformed or invalid signatures and the zero signer. Deployed contract wallets must be supported through appropriate ERC1271 validation at claim time.
3. Relayers can submit a valid signed claim but cannot substitute the recipient. Validate the intended recipient is nonzero. Consume the claim atomically with minting and safe receiver handling.
4. Keep wallet claim authorization distinct from archive claim authorization. Use separate typed messages or an equally explicit purpose domain. Scope nonce accounting to the signer and claim purpose. Nonce advancement must roll back if a safe mint fails.
5. Recognized Action subjects are excluded from all ordinary wallet claim paths, including direct calls and valid contract signatures.

A preview may render any address without a wallet connection. Minting requires the corresponding authority. An arbitrary contract without a callable authorization path may be previewed even when no ordinary claim can be made. Support the account types already supported by the target repository. Do not build a counterfactual account deployment framework solely for this feature.

## Permanent Action reservations

Use the real trusted action factory or canonical registry to distinguish Actions from ordinary subjects. Code size or `code.length` cannot provide that distinction because contract wallets are valid subjects.

The reservation must be effective before any action constructor, initializer, receiver callback or other external interaction can exercise a Score claim. For a minimal proxy factory, recording the new address before initialization may satisfy this invariant. For a constructor capable of external calls, reservation or authoritative recognition must precede those calls. Inspect the actual ordering and prove it in a regression test.

Only the trusted creation path can establish an Action reservation. Public callers must not be able to reserve arbitrary wallets and prevent their claims. Existing recognized Actions remain excluded when Scores launches. Canceled, expired or consumed Action addresses never become ordinary wallet claim subjects.

If the repository lacks an authoritative way to recognize existing Actions, finish the renderer and safe independent integration first. Report that exact missing identity invariant. Do not invent a permissive classification rule, skip wallet support or add an unapproved registry administrator to hide the gap.

## Execution archive

Successful execution creates an optional permanent archive entitlement for the rightful holder whose Action was consumed. The beneficiary must agree with the ownership used to authorize that consumption. An approved operator, relayer, transaction sender or recipient of the underlying NFT is not automatically the beneficiary.

Capture ownership at the correct point in the real execution transaction. Ensure callbacks cannot transfer the Action after authorization and redirect the resulting archive entitlement. Reuse the protocol's locking or consumption ordering when available. A revert rolls back asset movement, burning and entitlement together.

Record entitlement only for successful execution. Cancellation, expiration and unrelated burn paths create no execution archive. Do not infer success from a burn event alone.

The preferred implementation stores the entitlement in the existing Actions execution state and exposes a narrow read interface to Scores. It does not call an external Scores mint during execution. The execution and burn path must remain independent of whether the companion collection is deployed, whether a Score has been claimed, or whether a chosen archive recipient accepts NFTs.

## Archive claim

The recorded beneficiary can later claim the permanent Score of the action address and choose its recipient. A relayed archive claim must be authorized by that beneficiary, using an archive specific message bound to the action subject, beneficiary, recipient, nonce, deadline, chain and Scores contract. A signature from the consumed action contract is insufficient.

Use the same Score identity and uniqueness rule as wallet portraits. With no Score burn function, existing mint status can establish that the archive has already been claimed. A separate consumed flag is needed only if the actual repository has another concrete requirement. A rejected safe receiver or any reverted claim leaves the entitlement usable. Protect claim paths against reentrant duplicate mints.

For Actions using this approved renderer, the archived Score reproduces the same canonical action address image. The executed Action remains burned. No executable rights are copied into the Score.

If the actual repository already has legacy artwork or executed Actions, inventory that history. Do not silently migrate images, invent historical archive beneficiaries or add per token renderer selection. Complete the new release integration and report any concrete legacy archive compatibility decision. Existing recognized action subjects still remain reserved from ordinary wallet claims.

## Frontend completion

Adapt the approved explorer to the existing application and wallet stack. Keep the visual generator pinned and do not add controls that silently alter production metadata.

| Flow | Required behavior |
| --- | --- |
| Preview | Any valid address, no wallet connection required |
| Wallet portrait | Identify the connected subject, show preview and claim availability, choose recipient where supported |
| Existing portrait | Display token identity and current owner; do not offer another mint |
| Action archive | Show eligibility after confirmed successful execution and offer a separate claim |
| Transaction states | Clear awaiting signature, pending, confirmed, rejected, reverted and wrong network states |
| Playback | User initiated interpretation of the approved visible score |
| Image tools | Native SVG import and recovery, SVG export, PNG 1600 by 2240, all four explorer treatments |
| GIF tools | 100 outputs, 1600 by 2240, 200 milliseconds per frame, infinite repeat, progress and cancellation |

Refresh eligibility and ownership after confirmation. Handle a competing already completed claim without showing a false success. Never infer mint authority from an address merely being visible in the input field.

## Deployment preparation

Use the repository's compiler version, optimizer settings, target EVM and deployment tooling unless a concrete compatibility issue requires a documented change. Supply constructor arguments, shared renderer references, expected code hashes, chain configuration, verification steps and an integration smoke test. Keep secrets out of the handoff, scripts and commits.

Complete local deployments and transaction tests. Prepare target chain scripts without broadcasting outside established authorization. Determine whether any existing descriptor update would change already deployed tokens; make that consequence explicit and preserve their established artwork unless a migration is authorized.
