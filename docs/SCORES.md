# Scores

Every Ethereum address has a score: a static image that encodes its 20 bytes, and a piece of music read from that image. `ScoreRenderer` draws it onchain for any address. Actions shows the score of each order's address as its token image. Scores is a separate permanent ERC721 that mints the one canonical collectible of an address. An executed order's final holder may mint that order's score as its archive.

Nothing here is deployed. Decision record: DECISIONS D518. Test record: STATUS.

## Files

| Path | What |
| --- | --- |
| `scores/ScoreRenderer.sol` | Stateless, ownerless renderer: `svg(address)` (neutral, the token image), `svg(address, treatment)` (0 neutral, 1 black on white, 2 white on black), `rows(address)` |
| `scores/Scores.sol` | The Scores ERC721: `claim`, `claimWithSignature`, `claimExecutedAction`, `archiveClaimant`, `svg`, `tokenURI` |
| `periphery/ActionsRenderer.sol` | Actions metadata from the order alone (D519); its image is `ScoreRenderer.svg(order)` |
| `scores/reference/` | The approved Python reference (`score.py`, `render.py`, `validate_exports.py`), its corpus and design notes, and `check_contract_previews.py` |
| `scores/web/` | Explorer (`index.html`, `app.mjs`, `chain.mjs`), shared modules `score.mjs` (art), `music.mjs` (notation), `midi.mjs`, `player.mjs`, `gif.mjs`, and tests |
| `scores/previews/` | `index.html` contact sheet and `contract/`, the SVGs and tokenURIs returned by the contracts |
| `test/fixtures/scores/vectors.json` | The handoff's 605-address SHA-256 fixtures, unchanged |
| `script/ScorePreviews.s.sol` | Writes `scores/previews/contract/` from real contract calls; no broadcast |
| `script/ScoresDemo.s.sol` | Local Anvil only: a listing bought and claimed, so the explorer has an archive to claim |

## The artwork

The art is the approved refined score. `scores/reference/render.py` is normative; `ScoreRenderer` copies its tables and serialization. Canvas 300 × 420, field transform `translate(30 48) scale(0.9375 1.04)`, neutral ground `#dedede`, sustained ink `#2b2b2b`, brief ink `#999999`. Ten logical rows of 64 lanes; no text, fonts, scripts or external resources. The image depends only on the 20 address bytes: never on the token id's owner, the order's action, price, state or chain.

`ScoreRenderer` output equals the reference byte for byte for all 605 fixture addresses in all three treatments (SHA-256 of the raw UTF-8 SVG). The reference had already decoded each fixture back to its address from the visible paths alone, so the contract's output carries all 160 bits.

## Architecture decisions

### One immutable renderer, called by both collections

`ScoreRenderer` is a deployed contract with no storage, owner or upgrade path. `ActionsRenderer` and `Scores` each hold it as an immutable. One deployed copy means one canonical drawing; a library inlined twice would be two copies to keep identical. The cost is one external call per `tokenURI`, small next to the 1.3 to 2.2 million gas the drawing takes.

The core is unchanged: `Market`, `Order` and `Actions` bytecode is identical to `main` (sizes 1,967 / 6,960 / 9,234 bytes). Actions reaches the art through its existing metadata pipeline: `Actions → ActionsMetadata → ActionsRenderer → ScoreRenderer`. Actions' built-in fallback (`defaultURI`) still has no image.

**Limit:** `ActionsMetadata` is the owner's replaceable pointer (D515) until its admin calls `freeze()`. Until then the admin could point Actions at a different renderer. Scores has no such pointer: its art is fixed at deployment.

### Scores: one token per address, no admin

Token id is `uint160(subject)`. No burn, pause, fee, royalty, owner or mutable state beyond ERC721 ownership. Transfers are ordinary ERC721 transfers and never change the subject. Ownership gives no rights over the subject address, its assets or any order. Out-of-range ids (above `2^160 - 1`) can never be minted, so `ownerOf` and `tokenURI` revert for them as for any unminted id.

Metadata: name `Score 0x…` (checksummed), description, image `ScoreRenderer.svg(subject)`, traits `subject` and `origin` (`Address` or `Executed action`). Origin is derived from `Market.isOrder(subject)`, so it costs no storage.

### Who may mint which score

| Subject | Path | Who | Recipient |
| --- | --- | --- | --- |
| Ordinary address | `claim(to)` | The subject itself (`msg.sender`) | Any `to` |
| Ordinary address | `claimWithSignature(subject, recipient, deadline, sig)` | Anyone carrying the subject's EIP-712 `Claim(subject, recipient, deadline)` signature | The signed `recipient` |
| Order of the bound Market | `claimExecutedAction(order, to)` | The order's `residual()`, once `state() == Completed` | Any `to` |
| Zero address | none | nobody | none |

- **Signatures:** EIP-712 domain `Scores`, version `1`, chain id and contract address. The subject's ECDSA signature is accepted. For a subject with code, an ERC-1271 answer is also accepted. Code length only decides whether to ask ERC-1271; it never grants anything on its own, and an EIP-7702 account can sign either way. `tx.origin` is never used.
- **One-time use** comes from the canonical token itself: a subject's score mints once, so every signature for it is spent by the first successful claim. No nonce storage is needed.
- **Revocation:** a signer who changes their mind before use can only mint first themselves or wait out the deadline. The explorer signs with a 7-day deadline.
- **Minting:** all paths use `_safeMint`. State is written before the receiver hook, and every path re-checks token existence, so re-entering through `onERC721Received` or ERC-1271 cannot mint twice (tested).

### Archival claims need no new record (D517 already keeps one)

The handoff assumed execution burns the Action. Since D517 it does not: an executed order keeps its Actions token as a transferable record. `Order._end` already writes `endOwner` (read through `residual()`), the owner of the order's Actions token at the moment execution completes, and `state` becomes `Completed` permanently in the same step. Both are written atomically with a successful execution and are rolled back with a failed one. That is exactly the entitlement the brief asks for, so `Scores` reads it and nothing in execution changes:

- **Entitled:** the holder at completion. That is the buyer's chosen recipient for a listing bought with `BuyAndClaim` (D517 moves the record to the buyer before completion), the bid's current owner for a bid, and the owner for a reserved action. Who submitted or paid for the execution is irrelevant.
- **Not entitled:** a later holder of the kept Actions token, a delegated executor, the original issuer after a transfer, and any canceled, expired or partly executed order.
- **Order as residual:** when the residual is itself an order, only that order's action can claim through `Order.call` (tested with a router action). Shipped actions never do, so such an archive stays unclaimed.
- **No dependency:** `Scores` reads `Market.isOrder`, `Order.state` and `Order.residual`. Market, Order and Actions never call Scores. Execution gas is unchanged.

### Namespace: why ordinary claims can never take an Action's score

- **Existing orders**, whether live, canceled, expired or executed, are refused on both ordinary paths by `Market.isOrder`. Registry membership is permanent.
- **An order calling `claim()` for itself** through a custom action and `Order.call` is refused the same way (tested).
- **Orders cannot sign.** They have no ERC-1271 function and no key.
- **Future orders:** `Market.create` deploys each order with plain CREATE at `keccak(rlp(Market, nonce))`. Before creation that address has no code and nobody holds its key. Claiming it early needs a private key for a specific future address (2^160 work) or code at it, which only Market can place. The test `test_futureOrderAddress_cannotBePreempted` checks the next address.
- **Address reuse:** Market cannot deploy twice at one nonce, and orders never self-destruct (no `SELFDESTRUCT` in `Order`), so one address is never two orders.
- **One Market only:** a different Market deployment, such as an older Sepolia release or a future mainnet release, is not reserved. Its orders are ordinary addresses to this Scores. Such an order could mint its own score through a custom action, and then its own archival path would find the score taken. Ship a new Market release together with a new Scores, or accept this for orders of other releases.

### Fees and economics

Every mint is free apart from gas. There is no treasury, fee, pricing or withdrawal role. A fixed ordinary-mint fee is possible, but it would need a recipient, a way to change or withdraw it, and a decision on whether archives pay. It was not added. The executed Actions record (D517) and the archival Score are two tokens with the same image. They can be held and traded separately.

### Chains

Scores binds one Market by immutable. Uniqueness and provenance are per chain: the same address renders the same everywhere, but a Sepolia mint means nothing on mainnet. There is no bridging.

## Music: Scores notation v1 (`scores/web/music.mjs`)

**The score is read as a piano roll turned on its side: time runs down the field, pitch runs left to right.** The function is pure. It reads only the geometry, `rows(address)` and `toneRows(rows)`, so the same address gives the same ordered events whatever the print treatment, owner, chain or token. Version string: `scores-notation/1`. Any change to these rules is a new version.

| Element | Rule |
| --- | --- |
| Time | 300 logical units; 12 units are one beat, so 25 beats in all. Row heights (18 to 48 units) are the durations. |
| Voices | The 8 groups, left to right, are 8 voices, low to high. Voice 0 opens with the fixed anchor. |
| Harmony | A measures sound the home field D E F A C; B measures sound its answer D F G A B♭. The fields share D, F and A. A B A B A is heard as statement, answer, return. B is the visual phrase shifted one group, so its motif passes to the neighbouring voice: imitation. |
| Pitch | Each voice sits two field steps above the one to its left (held notes D2 to about G5). Where the voice's occupied lanes sit in its 8 lanes (their mean) adds 0, 1 or 2 steps: a mark further right sounds higher. |
| Two layers | Dark (sustained) lanes form each voice's held layer. Light (brief) lanes form a short layer one octave (5 field steps) above. |
| Notes | Rows top to bottom: a run of rows where a layer keeps the same lanes and pitch is one note. When the pitch is a common tone, the note ties across the barline. An empty layer is a rest; changed lanes re-articulate. |
| Articulation | Held notes sound their full length. Brief notes sound half of it, at least 3 units. |
| Dynamics | Velocity is 36 + 9 per occupied lane, minus 14 for brief notes, plus 6 on each measure's first row. Broad ribbons are loud; open motifs and interruptions are quiet. |
| Density | A note exactly doubled for its whole length at the same pitch is dropped (unison merge). Where more than 10 notes would sound, the quietest brief notes starting there are dropped. The held layer is at most 8 notes by construction. |
| Order | By start, then pitch, then voice. |

Across the 605 fixtures a score has 23 to 77 events, 20% of them brief, and never more than 10 notes sounding at once.

Example, the first 12 events of `0x5fa643273120aeba3445ef690db6222fde97a7c2` (70 events, 10 at most at once). The full sequence is `scores/web/test/golden-notation.json`, which a test holds fixed.

| start | duration | sounding | voice | pitch | velocity | layer | phrase |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 0 | 60 | 60 | 0 | 40 | 78 | held | A |
| 0 | 204 | 204 | 1 | 45 | 69 | held | A |
| 0 | 60 | 60 | 2 | 48 | 69 | held | A |
| 0 | 30 | 15 | 0 | 53 | 37 | brief | A |
| 0 | 30 | 30 | 3 | 53 | 60 | held | A |
| 0 | 30 | 15 | 1 | 57 | 46 | brief | A |
| 0 | 60 | 60 | 4 | 60 | 87 | held | A |
| 0 | 60 | 60 | 5 | 64 | 69 | held | A |
| 0 | 30 | 30 | 6 | 65 | 69 | held | A |
| 0 | 30 | 30 | 7 | 74 | 51 | held | A |
| 30 | 30 | 30 | 3 | 53 | 63 | held | A |
| 30 | 30 | 30 | 6 | 65 | 72 | held | A |

Voice 1 holds A2 for 204 units: A is a common tone of both fields, so it ties through two barlines.

**Performance settings** change only how the notation sounds, never the notation itself: tempo (default 60 BPM, 25 seconds), timbre (Glass, Reed, Sine) and MIDI program.

- **Player** (`player.mjs`): Web Audio. It starts only from a click and draws a playhead synchronized to `AudioContext.currentTime`. `stop()` closes its own `AudioContext`, so nothing outlives playback.
- **MIDI** (`midi.mjs`): format 1, 480 ticks per beat, 40 ticks per unit. Track 0 holds tempo, address and version; tracks 1 to 8 hold voices 0 to 7 on channels 0 to 7. It is built from the same event list as the player.

## Explorer (`scores/web/`)

A static page; serve the folder with any static server and open `index.html`.

- **No wallet or network needed** to view, listen, export (SVG in any treatment, PNG up to 3200 wide, MIDI, notation JSON) or make GIFs.
- **Chain features** load viem 2.21.54 from esm.sh on first use: status, ENS (resolved on mainnet), the collection grid and claims.
- **Settings** come from query parameters: `?chain=1&rpc=…&scores=0x…&fromBlock=…&ensRpc=…`. The default is mainnet through Tenderly's public gateway, with no Scores address.
- **Status panel:** subject, ENS name, kind (address, or Market order and its state), Score owner, archive claimant. It offers only the actions that would succeed: claim your own score, sign a claim for a recipient, submit someone's signed claim, or claim an archive.
- **Before the wallet opens**, every transaction is simulated, and reverts are explained in words. Nothing is sent without a click.
- **Wallet:** the browser wallet; wrong networks are asked to switch. On a local Anvil chain (31337) without one, the explorer uses an unlocked test account: the first, or the one `&account=` names (index or address). For an order address it also shows the order's Actions token card.
- **Collection grid:** read from `Transfer` events out of the zero address. No indexer is involved, and eligibility always comes from contract reads.
- **Loop:** 12 to 400 fresh random addresses, play and pause, frame duration in steps of 10 ms. GIF export at 600 to 2400 wide (up to 3360 high), default 96 frames, 200 ms, 1600 × 2240, infinite loop. It encodes one frame at a time with a progress bar and can be canceled between frames. GIF and PNG stay offchain.

## Verification

| Check | Command | Result |
| --- | --- | --- |
| Reference kit | `python scores/reference/score.py scores/reference/corpus.json`; handoff `node tools/check_browser.mjs` | 214 cases recovered; 1,815 JS parity checks |
| Solidity parity | `forge test --match-path test/ScoreRenderer.t.sol` | 605 × 3 SHA-256 and byte lengths equal the fixtures; 1,000-run fuzz renders any address, rows tile 0 to 300 |
| Contract previews | `forge script script/ScorePreviews.s.sol` and `--sig "random()"`, then `python3 scores/reference/check_contract_previews.py scores/previews/contract` | 454 contract SVGs (18 addresses × 3 treatments plus 400 random) equal the reference and decode back to their addresses |
| Scores | `forge test --match-path test/Scores.t.sol` | 21 passed: self and recipient claims, duplicate, zero recipient, stranger, signatures (relayer, replay, recipient, subject, deadline, wrong signer, junk, expiry, chain, other contract), zero subject, ERC-1271 wallet, EIP-7702 ECDSA, live and canceled orders refused, future order address, archive to the buyer not the seller or payer, bid transferred before execution with a delegated executor, partly executed, canceled, expired and failed executions, fake order, plain address, reentrant receiver, order as residual, tokenURI and cross-collection image equality, unminted and out-of-range ids |
| Actions metadata | `forge test --match-path test/Metadata.t.sol` | 16 passed; the image is the order address's score, unchanged by sale, execution and transfer |
| Web modules | `node --test scores/web/test/*.test.mjs` | 10 passed: JS parity 1,815; contract parity 454; notation determinism, bounds and order for 605 fixtures; golden example; field per phrase; MIDI parse, pairing and timing; GIF frames, delay, loop, size and decoded pixel parity; validation; cancel |
| Browser | Explorer served locally, driven in a browser | Render, playback start with a synchronized playhead, stop closes the AudioContext, ENS resolves `vitalik.eth` and explains an unknown name and invalid input, SVG, PNG 1600 × 2240, MIDI, notation and a 12-frame 600 × 840 GIF downloaded, no console errors |
| Gas | `forge test --match-path test/ScoresGas.t.sol -vv` | See STATUS |

**Not verified:**
- Claim transactions against a public deployment. On a local mainnet fork (Anvil, chain id 31337) `Deploy.s.sol` and `ScoresDemo.s.sol` were broadcast and the explorer's archive claim and own-address claim succeeded; the signed claim was not driven in the browser. On a mainnet fork, Anvil's default test accounts carry mainnet EIP-7702 delegation code (a sweeper whose `onERC721Received` makes OpenZeppelin's receiver check revert); clear it with `anvil_setCode <account> 0x` before testing.
- Rendering on a real marketplace.
- `prefers-reduced-motion` handling of the loop.
- Audio quality on real speakers.

## Deployment (not executed)

`script/Deploy.s.sol` now also deploys `ScoreRenderer` (no arguments) and `Scores(market, scoreRenderer)`. `ActionsRenderer` takes `(actions, scoreRenderer)` (D519). All go through the CREATE2 deployer with the same salt. Steps, following the global chain-operations rules and only with the owner's approval:

1. Dry run from the signer: `forge script script/Deploy.s.sol --rpc-url https://mainnet.gateway.tenderly.co --account ripe0x`. Check the planned addresses and that Market, Order and Actions are unchanged.
2. Broadcast in order: ScoreRenderer, then Scores, then ActionsRenderer. Then `ActionsMetadata.setRenderer(actionsRenderer)` and `Actions.refreshMetadata()` (the script does both when the signer is the metadata admin).
3. Read back:
   - `Scores.market()` and `Scores.renderer()`;
   - `ActionsRenderer.score()`;
   - `ScoreRenderer.svg(a)` for two fixture addresses against `vectors.json`;
   - `Scores.eip712Domain()`.
4. Decide whether to `freeze()` ActionsMetadata to make the Actions art final.
5. Point the explorer at the deployment: `?chain=1&scores=<Scores>&fromBlock=<deploy block>`.

On an existing Sepolia deployment, Market, Order and Actions bytecode is unchanged. The same run adds only ScoreRenderer, Scores and the new ActionsRenderer and repoints metadata; no new core release is needed.
