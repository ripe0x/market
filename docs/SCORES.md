> Historical reference: this document describes the earlier implementation. The canonical Market release and its current verification are documented in [docs/market](market/README.md). Addresses and verification records below retain their original scope.

# Scores

Every Ethereum address has a score: a static image that encodes its 20 bytes, and a piece of music read from that image. `ScoreRenderer` draws it onchain for any address. Actions shows the score of each order's address as its token image. Scores is a separate permanent ERC721 that mints the one canonical collectible of an address. An executed order's final holder may mint that order's score as its archive.

Nothing here is deployed. Decision records: DECISIONS D518, D519, D520. Test record: STATUS. The approved artwork handoff, with its normative reference, specifications and oracle, is `docs/actions-scores-handoff/` (start at its `START_HERE.md`).

## Files

| Path | What |
| --- | --- |
| `scores/ScoreRenderer.sol` | Stateless, ownerless renderer `shared-phrases-0.1.0`: `svg(address)` (canonical, the token image), `svg(address, treatment)` (0 canonical, 1 neutral, 2 black on white, 3 white on black), `VERSION()` |
| `scores/Scores.sol` | The Scores ERC721: `claim`, `claimWithSignature`, `claimExecutedAction`, `claimExecutedActionWithSignature`, `cancelNonce`, `nonces`, `archiveClaimant`, `svg`, `tokenURI` |
| `periphery/ActionsRenderer.sol` | Actions metadata from the order alone (D519); its image is `ScoreRenderer.svg(order)` |
| `docs/actions-scores-handoff/` | The approved handoff, unchanged except that `fixtures/golden.jsonl` (18 MB) and the example PNGs and GIF are left out |
| `test/fixtures/scores/shared-phrases.bin`, `derive.cjs` | SHA-256 and length of every expected SVG in `golden.jsonl` (986 addresses, four treatments) and its anchor, bridge and 40 rests, derived by `node test/fixtures/scores/derive.cjs <golden.jsonl>` |
| `scores/web/` | Explorer and its tests |
| `scores/previews/` | `contract/`, what the contracts returned (`script/ScorePreviews.s.sol`), and `index.html`, its contact sheet (`node scores/previews/build.cjs`) |
| `script/ScoresDemo.s.sol` | Local Anvil only: a listing bought and claimed, so the explorer has an archive to claim |

## The artwork

The art is the approved `shared-phrases-0.1.0`. `docs/actions-scores-handoff/reference/phrase-engine.js`, with its frozen `score-engine.js`, is normative; `spec/ARTWORK.md` and `spec/NUMERIC_PORT.md` describe it. Canvas 300 × 420, field transform `translate(30 48) scale(0.9375 1.04)`, ground `#dedede`, sustained ink `#2b2b2b`, brief ink `#999999`. Ten score rows of 64 lanes in five measures A B A B A; one rest window per voice and measure; every lane a separate 3.2-wide mark; a canonical accent ink (`#ba4938`, `#3756a4` or `#947025`) on the last A measure of one voice when byte 7 is under 26. No text, fonts, scripts or external resources. The image depends only on the 20 address bytes: never on the token id's owner, the order's action, price, state or chain.

How the contract draws it: the ten rows come from the frozen trace. Anchor and bridge come from voice areas; rest lengths and starts are integer arithmetic with the two binary64 corrections of `reference/corrections.json`. Each lane's occupied runs are toned by their full original length, lose the voice's rest windows, and split at the last A measure in the accent voice (in every treatment, as the reference does). Marks go into one buffer per fill, and paths are written in first-encountered fill order. There is no 64 × 300 grid. Bound: at most 5 runs per lane, 5 rest splits, 8 accent splits, so 648 marks of at most 24 bytes and an SVG of at most 15,828 bytes. The buffers are sized to that bound plus 32 bytes of slack for the one-word store per mark (the only assembly besides shrinking each buffer to its written length).

`ScoreRenderer` output equals the reference byte for byte for all 986 fixture addresses in all four treatments (SHA-256 and length of the raw UTF-8 SVG), and its anchor, bridge and 40 rest windows equal the reference's for every one of them, including the 13 numeric regression addresses.

## Architecture decisions

### One immutable renderer, called by both collections

`ScoreRenderer` is a deployed contract with no storage, owner or upgrade path. `ActionsRenderer` and `Scores` each hold it as an immutable. One deployed copy means one canonical drawing; a library inlined twice would be two copies to keep identical. The cost is one external call per `tokenURI`, small next to the 1.3 to 2.2 million gas the drawing takes.

The core is unchanged: `Market`, `Order` and `Actions` bytecode is identical to `main` (sizes 1,967 / 6,960 / 9,234 bytes). Actions reaches the art through its existing metadata pipeline: `Actions → ActionsMetadata → ActionsRenderer → ScoreRenderer`. Actions' built-in fallback (`defaultURI`) still has no image.

**Limit:** `ActionsMetadata` is the owner's replaceable pointer (D515) until its admin calls `freeze()`. Until then the admin could point Actions at a different renderer. Scores has no such pointer: its art is fixed at deployment.

### Scores: one token per address, no admin

Token id is `uint160(subject)`. No burn, pause, fee, royalty, owner or mutable state beyond ERC721 ownership. Transfers are ordinary ERC721 transfers and never change the subject. Ownership gives no rights over the subject address, its assets or any order. Out-of-range ids (above `2^160 - 1`) can never be minted, so `ownerOf` and `tokenURI` revert for them as for any unminted id.

Metadata: name `Score 0x…` (checksummed), description, image `ScoreRenderer.svg(subject)`, traits `subject`, `renderer` (`shared-phrases-0.1.0`), `origin` (`Wallet claim` or `Action archive`) and, for an archive, `beneficiary`. Origin and beneficiary are derived from `Market.isOrder(subject)` and the order's fixed `residual()`, so they cost no storage.

### Who may mint which score

| Subject | Path | Who | Recipient |
| --- | --- | --- | --- |
| Ordinary address | `claim(to)` | The subject itself (`msg.sender`) | Any `to` |
| Ordinary address | `claimWithSignature(subject, recipient, nonce, deadline, sig)` | Anyone carrying the subject's EIP-712 `Claim(subject, recipient, nonce, deadline)` signature | The signed `recipient` |
| Order of the bound Market | `claimExecutedAction(order, to)` | The order's beneficiary, its `residual()`, once `state() == Completed` | Any `to` |
| Order of the bound Market | `claimExecutedActionWithSignature(order, recipient, nonce, deadline, sig)` | Anyone carrying the beneficiary's `ArchiveClaim(action, beneficiary, recipient, nonce, deadline)` signature | The signed `recipient` |
| Zero address | none | nobody | none |

- **Signatures:** EIP-712 domain `Scores`, version `1`, chain id and contract address. The signer's ECDSA signature is accepted. For a signer with code, an ERC-1271 answer is also accepted, checked at claim time. Code length only decides whether to ask ERC-1271; it never grants anything on its own, and an EIP-7702 account can sign either way. `tx.origin` is never used. A signature from the order itself never works: orders have no key and no ERC-1271.
- **Nonces:** `nonces(signer, purpose)`, purpose 0 for wallet claims and 1 for archive claims, so the two never share a sequence or a message type. A claim must sign the current nonce, which advances with the mint in the same call; a rejected receiver reverts both. `cancelNonce(purpose)` revokes every outstanding signature of that purpose.
- **Order of checks:** the ordinary paths refuse the zero address and every order of `market` before reading any signature.
- **Minting:** all paths use `_safeMint`. State is written before the receiver hook, and every path re-checks token existence, so re-entering through `onERC721Received` or ERC-1271 cannot mint twice (tested). A rejected receiver reverts the claim and leaves the score, the archive entitlement and the nonce available (tested).

### Archival claims need no new record (D517 already keeps one)

The handoff assumed execution burns the Action. Since D517 it does not: an executed order keeps its Actions token as a transferable record. `Order._end` already writes `endOwner` (read through `residual()`), the owner of the order's Actions token at the moment execution completes, and `state` becomes `Completed` permanently in the same step. Both are written atomically with a successful execution and are rolled back with a failed one. That is exactly the entitlement the brief asks for, so `Scores` reads it and nothing in execution changes:

- **Entitled:** the holder at completion. That is the buyer's chosen recipient for a listing bought with `BuyAndClaim` (D517 moves the record to the buyer before completion), the bid's current owner for a bid, and the owner for a reserved action. Who submitted or paid for the execution is irrelevant.
- **Not entitled:** a later holder of the kept Actions token, a delegated executor, the original issuer after a transfer, and any canceled, expired or partly executed order.
- **Order as residual:** when the residual is itself an order, only that order's action can claim through `Order.call` (tested with a router action). Shipped actions never do, so such an archive stays unclaimed.
- **No dependency:** `Scores` reads `Market.isOrder`, `Order.state` and `Order.residual`. Market, Order and Actions never call Scores. Execution gas is unchanged.

### Namespace: why ordinary claims can never take an Action's score

- **Existing orders**, whether live, canceled, expired or executed, are refused on both ordinary paths by `Market.isOrder`. Registry membership is permanent.
- **An order calling `claim()` for itself** through a custom action and `Order.call` is refused the same way (tested).
- **Orders cannot sign.** They have no ERC-1271 function and no key, and the reservation is checked before any signature.
- **During activation:** `Market.create` sets `isOrder` before it calls `activate`, the only point where an action runs code for a new order, and an order cannot make calls while activating. A probe action that tries to claim its order's score from its activation callback is refused (tested).
- **Future orders:** `Market.create` deploys each order with plain CREATE at `keccak(rlp(Market, nonce))`. Before creation that address has no code and nobody holds its key. Claiming it early needs a private key for a specific future address (2^160 work) or code at it, which only Market can place. The test `test_futureOrderAddress_cannotBePreempted` checks the next address.
- **Address reuse:** Market cannot deploy twice at one nonce, and orders never self-destruct (no `SELFDESTRUCT` in `Order`), so one address is never two orders.
- **One Market only:** a different Market deployment, such as an older Sepolia release or a future mainnet release, is not reserved. Its orders are ordinary addresses to this Scores. Such an order could mint its own score through a custom action, and then its own archival path would find the score taken. Ship a new Market release together with a new Scores, or accept this for orders of other releases.

### Fees and economics

Every mint is free apart from gas. There is no treasury, fee, pricing or withdrawal role. A fixed ordinary-mint fee is possible, but it would need a recipient, a way to change or withdraw it, and a decision on whether archives pay. It was not added. The executed Actions record (D517) and the archival Score are two tokens with the same image. They can be held and traded separately.

### Chains

Scores binds one Market by immutable. Uniqueness and provenance are per chain: the same address renders the same everywhere, but a Sepolia mint means nothing on mainnet. There is no bridging.

## Music

Playback is the approved event mapping, `ActionsPhrases.events(address)` in the vendored `scores/web/phrase-engine.js`. It reads the same score rows and rest windows as the image, so pauses in the sound are the visible rests. Tempo is 66 to 84 BPM, fixed by byte 18. It is offchain only; the token image carries no audio or script. Playback starts only from a click, and stopping closes its `AudioContext`. The old `scores-notation/1` mapping, its MIDI export, notation JSON and tempo control are removed with the old art.

## Explorer (`scores/web/`)

A static page; serve the folder with any static server and open `index.html`.

- **Vendored reference:** `phrase-engine.js`, `score-engine.js` and `score-gif.js` are byte-identical copies of the handoff's `reference/`; a test checks their SHA-256 against `RELEASE.json`. `app.mjs`, `chain.mjs`, `image.mjs` (PNG), `gif.mjs` and `player.mjs` use them.
- **No wallet or network needed** to view any address in all four treatments, listen, export SVG, PNG (1600 × 2240 by default) or GIF, or import an SVG.
- **SVG import:** a native exported SVG is recovered to its address and treatment with the reference's `recoverSVG`; anything else is refused in words. Without an accent, canonical and neutral are the same bytes, so recovery may name canonical for a neutral export.
- **GIF:** 100 addresses by default (the reference corpus or the loop's set), 1600 × 2240, 200 ms per frame, infinite repeat. It encodes one frame at a time from `raster()`, with a progress bar and cancel between frames.
- **Chain features** load viem 2.21.54 from esm.sh on first use. Settings come from query parameters: `?chain=1&rpc=…&scores=0x…&fromBlock=…&ensRpc=…`.
- **Status panel:** subject, ENS name, kind (address, or Market order and its state), Score owner, archive beneficiary, the order's Actions token card. It offers only the actions the reads say would succeed: claim your own score, sign a claim for a recipient, submit someone's signed claim, claim or sign an archive, see your nonces and revoke your signatures per purpose.
- **Transactions:** every write is simulated before the wallet opens. The states shown are awaiting signature, pending, confirmed, rejected by the wallet, reverted (reason in words) and wrong network (offers a switch). Ownership is re-read after every write, so a claim completed elsewhere first is reported as such, never as success.
- **Local Anvil (31337):** without a browser wallet, the explorer uses an unlocked account: the first, or the one `&account=` names.
- **Collection grid:** read from `Transfer` events out of the zero address on page load.

## Verification

| Check | Command | Result |
| --- | --- | --- |
| Handoff package | in the original package folder: `node tools/verify-integrity.cjs`, `node tools/verify-reference.cjs`, `node tools/audit-numerics.cjs` | All PASS: 64 pinned files; reference outputs; 4,718,592 length and 310,013 start cases with 0 compatibility disagreements. `golden.jsonl` SHA-256 `d2c756cf…4db9` |
| Solidity parity | `forge test --match-path test/ScoreRenderer.t.sol` | 28 passed: 986 addresses × 4 treatments equal by SHA-256 and length; anchor, bridge and all 40 rest windows equal for all 986; the 13 numeric regressions are in the corpus; context independence; 1,000-run fuzz within 648 marks, 15,828 bytes, at most three paths |
| Contract outputs | `forge script script/ScorePreviews.s.sol` and `--sig "random()"`, then `node --test scores/web/test/contract-parity.test.mjs` | 448 contract SVGs (12 fixed addresses × 4 and 400 random across the four treatments) equal `render()` and recover their address |
| Scores | `forge test --match-path test/Scores.t.sol` | 29 passed (list in STATUS) |
| Actions metadata | `forge test --match-path test/Metadata.t.sol` | 10 passed |
| Web modules | `node --test scores/web/test/*.test.mjs` | 11 passed (list in STATUS) |
| Browser | Explorer on the :8545 rehearsal | See STATUS |
| Gas and sizes | `forge test --match-path test/ScoresGas.t.sol -vv`, `forge build --sizes` | See STATUS |

**Not verified:** a public deployment; marketplace ingestion of the SVG; the signed-claim flows in a real browser wallet (the local Anvil runs with impersonated accounts, which cannot sign); wallet rejection and wrong-network states in a browser; audio quality on real speakers.

**D525:** a neutral Reprise image for Actions tokens is prepared (`periphery/RepriseRenderer.sol`, `reprise/MAPPING.md`). If the owner switches to it, Actions tokens show Reprise while Scores keep this score art.

## Deployment (not executed on any public chain)

`script/Deploy.s.sol` deploys `ScoreRenderer` (no arguments), `Scores(market, scoreRenderer)` and `ActionsRenderer(actions, scoreRenderer)` through the CREATE2 deployer with the shared salt, after the core. Planned addresses from the dry run (same on every chain, given the same bytecode): ScoreRenderer `0xEed8BC155D56a1E78ABACfd7c4c86100996D8dD2`, Scores `0xB269B2563c14F24bEc4cb18d9914378563baEf36`, ActionsRenderer `0x0B3cF7dDc55c868BC3aa4e1dDd825E09D15f6b40`; Market stays `0x386f2362135191404232Dc871f81feEDa4ee2D4D`. The script logs `VERSION()` and the three runtime code hashes for readback.

`run` never repoints Actions metadata. `useScoreArt()` does, signed by the metadata admin: it calls `ActionsMetadata.setRenderer(actionsRenderer)` and `Actions.refreshMetadata()`, which **changes the image of every existing Actions token of that deployment**. Sepolia's current Actions tokens show D515 cards; running it there replaces them. That needs the owner's decision per chain.

Steps, following the global chain-operations rules and only with the owner's approval:

1. Dry run from the signer: `forge script script/Deploy.s.sol --rpc-url https://mainnet.gateway.tenderly.co --account ripe0x`. Check the planned addresses, that Market, Order and Actions are unchanged, and the logged version and code hashes.
2. Broadcast the same command with `--broadcast --verify`. Read back:
   - `Scores.market()`, `Scores.renderer()`, `ActionsRenderer.score()`, `ScoreRenderer.VERSION()`;
   - `ScoreRenderer.svg(a)` for two fixture addresses against `node docs/actions-scores-handoff/tools/oracle.cjs <a> canonical svg`;
   - `Scores.eip712Domain()`.
3. Only if the owner decides to: `forge script script/Deploy.s.sol --sig "useScoreArt()" --rpc-url <rpc> --account ripe0x --broadcast`, then read `ActionsMetadata.renderer()` and one Actions `tokenURI`.
4. Decide whether to `freeze()` ActionsMetadata to make the Actions art final.
5. Point the explorer at the deployment: `?chain=<id>&scores=<Scores>&fromBlock=<deploy block>`.

Local rehearsal: on the :8545 Anvil (mainnet fork, chain id 31337) the same `run` and `useScoreArt` were broadcast with impersonated senders, then `ScoresDemo`; see STATUS.
