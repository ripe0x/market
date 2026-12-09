# Status

## Canonical Market release, 2026-12-09

Current source and verification for Market `1.0.0` are recorded in [market/STATUS.md](market/STATUS.md). The canonical contracts are in `contracts/`. This release has not been publicly deployed. The entries below remain the historical verification record for earlier implementations.

## Neutral Reprise renderer (D525), 2026-12-08

Original PR #30 verification on branch `claude/mystifying-mirzakhani-a547ff`, commit `045d318ca3280d828008d2c676b0738c9619f150`; not deployed on any chain. These are that PR's recorded results. Current Market integration measurements and verification are in [market/STATUS.md](market/STATUS.md). Details and distribution tables are in `reprise/MAPPING.md`.

| Check | Command | Result |
| --- | --- | --- |
| Batched pass | `forge test --match-path "test/{RepriseRenderer,Metadata,ActionsToken,ActionsTokenSales,ScoreRenderer,Smoke}.t.sol"` | forge exit 0; 98 passed, 6 suites. `RepriseRenderer.t.sol`: 1,202 fixture addresses equal `reference_v1.py` by SHA-256 and length; ZERO and MAX; 1,000-run fuzz (fixed head, three fills, geometry only, within 21,504 bytes); caller, block, time, chain and fee independence; and every `MetadataTest` test rerun with the Reprise card, plus: only the image changes; same order address under a different issuer and action gives the same image; image stable across transfer, execution, expiry and callers; non-orders and canceled orders revert |
| Mainnet fork | `forge test --match-path test/fork/RepriseMainnet.t.sol -vv` | 2 passed at block 26,585,426: the script's CREATE2 addresses equal the live ActionsMetadata, Market, Actions, ExchangeAction and card; both deploys through the CREATE2 deployer (4.15M and 0.68M gas); admin repoint; a new funded bid's `tokenURI` image equals `svg(order)` and the rest of the JSON equals the live card's |
| Offchain parity and visual | `forge script script/ReprisePreviews.s.sol …`, `python3 -I reprise/tools/compare.py` | 1,202 of 1,202 contract SVGs byte-identical to `reference_v1.py`; 202 of 202 raster-identical; 0 of 200 equal to the supplied Python fixtures (different mapping, expected) |
| Numerics | `python3 -I reprise/tools/numeric_check.py` | All reachable rounding (2,145), partition (3,726,396) and development (773,908) cases equal the Python float results |
| Sizes and gas | `forge inspect RepriseRenderer deployedBytecode`, profiling over the fixtures | Runtime 18,860 bytes; `svg()` mean 1.35M, worst 3.24M gas; `Actions.tokenURI` 2.0M on a mainnet fork |
| Deploy dry run | `forge script script/Deploy.s.sol --sig "neutralArt()" --rpc-url https://mainnet.gateway.tenderly.co --sender 0xCB43…17F9` | 2 transactions planned, 6,583,541 gas; no broadcast |

Not verified: a public deployment; marketplace ingestion of the new image; RPC `eth_call` caps beyond the fork run; the switch of the live renderer (owner's decision).

## Mainnet deployment, 2026-12-07

Deployed from `main` `f5ccdcd` at the Sepolia addresses, blocks 26,583,073 to 26,583,182: nine creations and the renderer step, all succeeded, read back as in `DEPLOYMENT.md`. The owner approved RELEASE.md's outcomes, accepted launching without a human audit and skipped the canary, so the canary column stays empty. All eleven contracts verified on Etherscan on 2026-12-08 (exact match). The client manifest lists all eleven; no mainnet indexer.

## Sepolia release and real-transaction lifecycle (D518 to D524), 2026-12-07

Deployed from `main` `f5ccdcd` to Sepolia, blocks 12,291,943 to 12,291,950; all seven receipts succeeded and the readback matched (addresses and details in `DEPLOYMENT.md`). Then `script/SepoliaLifecycle.s.sol` ran 61 real transactions from the owner's signer, blocks 12,292,077 to 12,292,800, all status 1: renderer set, sale with royalty and overpay, bid with top-up filled twice, Actions token resale then claim, ask then buy then claim, reserved Artwork change with credit withdrawal, cancel and release, Scores claims, expiry finalize and release, and a nested release whose forwarded 0.001 ETH reached the outer order's owner (D524). Per-step readback is in `DEPLOYMENT.md`.

Not covered: Etherscan verification of the new contracts; client manifests, indexer and web against these addresses; a real wallet extension; the bid, resale and reserved steps were checked by the script's own `require`s and receipts, not by a separate readback. Not deployed on mainnet.

## D523 retest (D524), 2026-12-07

Report: `docs/audits/2026-12-full-audit-B-retest-2.md` (Codex, agent-run, about 30 minutes, against `3ac91f0`, not a human audit), with its tests (`test/audit-b3/`) cherry-picked. No new security finding in its tested domain. E-D523-1 (a later buyer of a wrapper order's Actions token gets ETH forwarded into it) is accepted as the ownership rule (D524), not fixed; D523's "E-D522-1 fixed" below is withdrawn. T-D523-2 (wording) fixed in `ACTIONS.md` and the `Actions._update` comment. T-D523-1 (removed views `ownerExecutes`, `scopeOfReservation`) kept removed; the client ABI and `/docs` still list them.

| Check | Command | Result |
| --- | --- | --- |
| Retest and D523 tests | `forge test --match-path 'test/{D522,D523,audit-b3/*}.t.sol'` | forge exit 0; 26 passed, 6 suites. The three E-D523-1 tests now assert the accepted D524 outcome (buyer +1 ETH; 100 ETH at a 1 wei price). Whole suite not rerun: only a comment in `Actions.sol` changed in deployable code, which changes its metadata hash and so the deploy addresses, not its behavior. |

## Audit B follow-up fixes (D523), 2026-12-07

Branch `claude/scores`, not deployed on any public chain. Report: `docs/audits/2026-12-full-audit-B-retest.md` (Codex, agent-run, about 20 minutes, against `a9791be`, not a human audit), with its tests cherry-picked. Fixed: S-D522-1, S-D522-2 and the T-D522-1 wording. E-D522-1 was claimed fixed here; the next retest showed it is not (see D524). Reasons in D523. D522's "Fixed: S-B1, E-B5" held only for configured nested sales; with D523 that is the only way an order holds an Actions token.

| Check | Command | Result |
| --- | --- | --- |
| D523 tests | `forge test --match-path 'test/{D522,D523}.t.sol'` | 13 passed: creation owned by another order refused (NFT stays with the seller); `transferFrom` and `safeTransferFrom` into an order refused; a cycle cannot form; a buyer who paid 1 ETH (seller 0.99) cannot move the claim into an order and claims its NFT; an action cannot move its order's Actions token into an order; a nested sale still escrows, sells for 2 ETH (seller 1.98) and the buyer claims |
| Audit B retest tests | `forge test --match-path 'test/audit-b2/*.t.sol'` | 12 passed, 16 failed with `InvalidTransfer` in setup. Rewritten: 8 now assert the refused step (unrelated owner, plain and safe transfer, buy then transfer, cycle, two live-sale forwards, a collection-callback forward); 8 forwarding and credit mechanics rebuilt on activation escrow by a real test action with the same ETH amounts. Two prove E-D522-1 unreachable: after the inner order ends and 100 ETH (or 2 ETH) is forwarded, the outer sale reverts `ActionNotLive`. Then 28 of 28 |
| Scores | in the run below | `test_archive_orderAsResidual_canClaimThroughItsAction` now has the router escrow the inner order's Actions token at activation |
| Whole suite | `CANDIDATE_RUN=1 forge test` from an empty cache and output | forge exit 0; 434 passed, 0 failed, 59 suites, including the three mainnet fork suites (13) |
| Gas | `forge test --match-path test/Gas.t.sol --isolate` | creation +2,865 (list 342,409; bid create 310,291); sale execute +886 (257,122); buy without claim +886; bid execute and claim unchanged |
| Sizes | `forge build --sizes` | Actions 10,552 (+863); Order 7,207; ExchangeAction 16,753; Market 1,967 |

Not run or unverified: deploy dry run (addresses changed); independent retest of D523; Sepolia redeploy; client: the `/docs` site, indexer and stored ABI do not yet describe D522 or D523.

## Source comment and dead-code cleanup, ported, 2026-12-07

Branch `claude/scores`, not deployed. Ports `claude/relaxed-torvalds-f8a1f6` (`9c6eac9`, `2f94839`, `9b44952`, cut from `main` `a85abb4` before D518) onto D522. Requested by the owner on 2026-12-07: comments in deployable sources describe only what is onchain. Not a security review.

Changed: decision ids gone from source comments; `ExchangeAction`'s header is one Sale, one Asking price, one Sale input and one Bid description, plus the D521 royalty rules and the D522 rule that no NFT goes to a Market order; the rules of every `Order` entry point, `Actions.orderOf`, `isLive` and `mint` (now naming the self-owner refusal), `ExchangeAction.onActivate` and `priceAt`, `ReservedActionTarget.scopeExecutor` and `Artwork.withdraw` are stated. Code: views nothing calls removed (`ownerExecutes` on `ExchangeAction` and `ReservedAction`, `ReservedActionTarget.scopeOfReservation`; the client derives `ownerExecutes` from the config); unused `ExchangeAction.Unsupported` removed; `NothingToRelease` moved from `ActionBase` to `ExchangeAction`, its only user; `Order.finalizeExpiry` drops a `deadline() == 0` check `isExpired()` already makes. Conflicts resolved to D521 and D522 behavior: the branch's `royaltyInfo` ("an answer above the price gives no royalty") and `onRelease` ("a burned held token reverts") comments predated D521 and were rewritten; its `ActionsRenderer` and `Deploy` comment edits targeted code D519 and D520 replaced and were dropped.

| Check | Command | Result |
| --- | --- | --- |
| Core, actions, Scores, audits A and B, review | `forge test --match-path 'test/*.t.sol' --no-match-path test/Gas.t.sol` | 399 passed, 0 failed (53 suites). One audit B test now names `ExchangeAction.NothingToRelease` |
| Mainnet fork | `forge test --match-path "test/fork/*" --isolate` | 13 passed |
| Gas | `forge test --match-path test/Gas.t.sol --isolate` | 22 less per execution (sale execute 256,236; bid execute 183,606); creation unchanged |
| Sizes | `forge build --sizes` | Order 7,207 (-34); ExchangeAction 16,753 (-47); ReservedAction 5,150 (-160); Actions 9,689; Market 1,967 |

Not run or unverified: whole suite with `CANDIDATE_RUN=1`; deploy dry run; client: the `/docs` reference and the stored ABI in `packages/protocol` still list `ownerExecutes` and `Unsupported`.

## Independent audit B fixes (D522), 2026-12-07

Branch `claude/scores`, not deployed on any public chain. Report: `docs/audits/2026-12-full-audit-B.md` (Codex, agent-run, about 50 minutes, against `20d3b62`, not a human audit), with its discovery notes and tests cherry-picked. Fixed: S-B1, S-B2, E-B5, E-B8. Reasons and what stays open are in D522.

| Check | Command | Result |
| --- | --- | --- |
| D522 tests | `forge test --match-path test/D522.t.sol` | 7 passed: self-owned creation refused; a listed bid refuses to fill, then fills after release (seller 0.99 ETH, NFT to the bidder); an expired listed bid's 2 ETH forwards to the outer order and returns to the bidder to the wei; three levels with a live middle order; an expired listed sale returns its NFT and 1 ETH spare; forwarding refused while live and to an account residual; no NFT to an order by Claim, Buy or release |
| Core, actions, Scores and audit A | `forge test --match-path 'test/*.t.sol' --no-match-path test/Gas.t.sol` (with `test/audit/` and `test/review/`) | 351 passed, 1 failed: `Scores` `test_archive_orderAsResidual_canClaimThroughItsAction` filled a bid owned by an order; now an order completes with no NFT moved, owned by the router from creation; then 29 of 29. Two recipient tests now expect `OrderRecipient` |
| Audit B tests | `forge test --match-path 'test/audit-b/*.t.sol'` | 39 passed, 4 failed as intended (they demonstrated S-B1 and S-B2); rewritten to assert the D522 outcomes, then 43 of 43 |
| Mainnet fork | `forge test --match-path "test/fork/*" --isolate`; `test/fork/BTechnicalCollections.t.sol` | 9 passed; audit B's 4 passed (BAYC, Azuki, Opepen, Moonbirds at block 26,580,874) |
| Gas | `forge test --match-path test/Gas.t.sol --isolate` | sale execute 252,075 to 256,258 (+4,183); sale claim 105,889 to 109,896; buy without claim 163,253 to 166,473; bid execute 180,354 to 183,628 (+3,274); list +226; bid create +160 |
| Sizes | `forge build --sizes` | Market 1,967; Order 7,241 (+280); Actions 9,689; ExchangeAction 16,800 bytes |

Not run or unverified: whole suite with `CANDIDATE_RUN=1`; deploy dry run (addresses changed); deep invariant campaign; Sepolia redeploy; independent review of D522; a custom action's order holding another order's Actions token (forwarding returns its ETH, but an NFT it would release depends on that action).

## Independent audit A fixes (D521), 2026-12-07

Branch `claude/scores`, not deployed on any public chain. Audit report: `docs/audits/2026-12-full-audit-A.md` (Codex, agent-run, 42 minutes, not a human audit). Fixed: S1, E1, E2, E5, E6, T2, T3 and the compile failure; reasons and what was left by choice are in D521.

| Check | Command | Result |
| --- | --- | --- |
| Clean compile of the renderer test | `forge build test/ScoreRenderer.t.sol` with an empty `--cache-path` and `--out` | Failed before (`memPtr_7 is 1 too deep`, harness with both `structure` and `hash`); now succeeds. The earlier "28 passed" depended on a stale local cache. Hashing moved to `SvgHasher`, which calls the production `ScoreRenderer` |
| Core, actions and Scores | `forge test --match-path "test/{Core,ActionsToken,ActionsTokenSales,ActivationEscrow,Exchange,Metadata,Reserved,Credits,BidApproval,ScoreRenderer,Scores,Smoke,FillVerifier,Invariant}.t.sol` | 266 passed, 1 failed: `test_actions_expiredUnderlyingUnexecutable` asserted the E6 strand; updated to assert the recovered NFT, then 49 of 49 in `Exchange.t.sol` |
| Audit and review tests | `forge test --match-path "test/{audit,review}/*.t.sol"` | 58 passed, 1 failed: `test_actions_listing_release_after_underlying_expires` asserted the same strand; updated, then 4 of 4 |
| Audit regressions | in `test/audit/` | S1: a hostile action's burn reverts the execution, the buyer keeps its token and the 1 ETH stays. E1: a royalty paid to the order reverts `BadRoyalty` at 1 and 100 ETH; with a real receiver the buyer spends exactly 1 ETH (seller 0.94, royalty 0.05, fee 0.01). E2: nested sale pays the capped 0.99 ETH royalty and refuses a reverting lookup. E5: eight nested orders pay the artist 0.05 ETH. E6: release recovers the NFT whether or not the inner expiry was finalized; a stranger cannot. T2: Claim emits `MetadataUpdate`. T3: `tokenURI` answers under a 1,000,000-gas cap with an exhausting, frozen renderer |
| Mainnet fork | `forge test --match-path "test/fork/*" --isolate` | 9 passed: `NFTFork` 5 and the audit's `AuditCollections` 4 (BAYC, Azuki, Opepen, Chimpers at block 26,559,660) |
| Gas | `forge test --match-path test/Gas.t.sol --isolate` | sale execute 248,188 to 252,075 (+3,887, the completion event and call); sale claim 102,099 to 105,889; bid execute 176,489 to 180,354 (+3,865, the royalty-to-order check); buy without claim +122; list +24 |
| Sizes and deploy | `forge build --sizes`; `forge script script/Deploy.s.sol` | Market 1,967; Order 6,961; Actions 9,677; ExchangeAction 16,352 bytes. Dry run plans Market `0xa96a77f71287F916cf29877A7963f5b90EFb3a98`, ExchangeAction `0x1916ce4cE7C04A15B59552659525941a9d067891` (new addresses) |

| Independent review | Separate agent, adversarial pass over `20d3b62` with the audit and the code | No critical, high or medium finding; no legitimate flow newly reverts. Info: a hostile action can emit a spurious `MetadataUpdate` for its own order while executing (cosmetic); the T3 fallback relies on `ActionsMetadata` absorbing a renderer's return-data bomb (comment added); a collection naming an order as royalty receiver blocks its sales, as a reverting `royaltyInfo` already can; outside venues still see no royalty for deeply nested tokens. Its 6 tests (`test/review/D521/`) pass: 1 ETH at 1% fee and 5% royalty ends 0.94 / 0.05 / 0.01 for direct, Buy then Claim, 2- and 8-level nesting and a bid on an Actions token |

Not run or unverified: whole suite with `CANDIDATE_RUN=1`; deep invariant campaign; Sepolia redeploy and client addresses; `ScoresGas`; a nested sale whose inner order is not an `ExchangeAction` sale (its royalty still comes from the gas-limited Actions answer, and its expiry inside a sale order is not recovered by release).

## Approved artwork `shared-phrases-0.1.0` and Scores claims (D520), 2026-12-04

Branch `claude/scores`, not deployed on any public chain. The core (`Market`, `Order`, `Actions`) is unchanged: runtime sizes 1,967 / 6,960 / 9,234 bytes, and the deploy dry run still plans Market `0x386f…2D4D`. Handoff: `docs/actions-scores-handoff/`. Details: docs/SCORES.md.

| Check | Command | Result |
| --- | --- | --- |
| Handoff package | original folder: `node tools/verify-integrity.cjs`; `verify-reference.cjs`; `audit-numerics.cjs` | PASS: 64 files; reference outputs; 0 compatibility disagreements over 4,718,592 length and 310,013 start cases |
| Renderer parity | `forge test --match-path test/ScoreRenderer.t.sol` | 28 passed: 986 addresses × 4 treatments (SHA-256 and length of the expected SVG from `golden.jsonl`); anchor, bridge and 40 rest windows for all 986; 13 numeric regressions present; caller, time, block and chain independence; 1,000-run fuzz bounds |
| Contract outputs vs reference | `forge script script/ScorePreviews.s.sol` and `--sig "random()"`; `node --test scores/web/test/contract-parity.test.mjs` | 448 contract SVGs equal the reference's `render()` byte for byte and recover their address; 5 decoded tokenURIs carry the canonical image of their subject |
| Scores | `forge test --match-path test/Scores.t.sol` | 29 passed: self, recipient, duplicate, zero recipient, stranger; signatures (relayer, replay by nonce, recipient, subject, deadline, wrong signer, malformed, expiry, chain, other collection); revocation by `cancelNonce`; rejected receiver keeps nonce and eligibility; wallet and archive signatures not interchangeable; zero subject; ERC-1271 wallet and self-call; EIP-7702 ECDSA; orders refused live, canceled and from their own activation callback; future order address; archive to the buyer, not seller or payer; bid transferred before execution with a delegated executor; partial, canceled, expired and failed executions; fake order; reentrant receiver; order as beneficiary; signed archive by relayer, bound to recipient and beneficiary, by an ERC-1271 beneficiary, rejected receiver; execution makes no Scores call; metadata traits and cross-collection image equality; unminted and out-of-range ids |
| Actions metadata | `forge test --match-path test/Metadata.t.sol` | 10 passed |
| Web modules | `node --test scores/web/test/*.test.mjs` | 11 passed: vendored reference hashes; handoff example SVGs; four treatments; SVG recovery; events determinism; PNG 1600 × 2240 decoded equal to `raster()`; GIF 1600 × 2240 decoded (frames, 20 cs delay, loop 0, pixel parity), defaults 100/1600/2240/200, progress and cancel; contract parity (2 tests) |
| Scripts | `forge script script/Deploy.s.sol`; `forge script script/ActionsLifecycle.s.sol` | Both ran; Deploy plans the new ScoreRenderer, Scores and ActionsRenderer and logs version and code hashes |
| Local rehearsal | :8545 Anvil (mainnet fork, chain 31337), impersonated senders: `Deploy.run`, `useScoreArt()`, `ScoresDemo` | Broadcast succeeded. Readback: `ScoreRenderer.svg(0xd8c4…3dd6)` equals the oracle; `Scores.market()` and `renderer()` correct; an existing Actions token's URI now carries the score image |
| Browser | Explorer on the rehearsal with the local buyer account | Archive claim confirmed and ownership refreshed; own-address claim confirmed; revoke moved the wallet nonce 0 to 1; minted state offers no second mint; collection lists both mints after reload; SVG import recovered address and treatment; play and stop; no console errors |
| Independent review | Separate agent, adversarial pass over `scores/`, Deploy and their core interactions against the handoff requirements | No critical, high or medium finding. Low: the archive beneficiary is whoever the committed action leaves holding the Actions token at completion (D517, by design); the `_restStart` nonnegativity is argued, not checked in code (a violation would clamp, never write out of bounds, and fail parity); the SVG byte bound is tight while the buffer bound has headroom |

Gas (`forge test --match-path test/ScoresGas.t.sol -vv`; solc 0.8.30, via-IR, 200 runs, Prague; one external call each including the call into the renderer; reads at gas price 0):

| Operation | Gas |
| --- | --- |
| `svg` canonical: zero address / all ones / first fixture | 691,813 / 1,091,129 / 954,125 |
| `svg` canonical, 4 random | 879,299 to 1,101,196; other treatments within 1% |
| Fixture corpus, 986 addresses, canonical | mean 1,074,475; max 1,697,971 (`0xd8c4e28b075c…`); max SVG 7,231 bytes |
| Actions `tokenURI`, live listing | 1,430,605 |
| Scores `tokenURI`: address / archive | 1,167,107 and 1,419,574 / 1,433,522 (5,641 to 7,197 bytes) |
| `claim` / `claimWithSignature` / `claimExecutedAction` | 81,887 / 109,034 / 90,805 |
| Deploy: ScoreRenderer / Scores / ActionsRenderer | 1,986,558 / 2,033,437 / 660,552 |

Runtime sizes: ScoreRenderer 8,787, Scores 8,698, ActionsRenderer 2,640 bytes. Universal bound, derived from the grammar: 648 marks and 15,828 SVG bytes; the fixtures' maximum is 7,231. Rendering was 1.94 million gas for the first fixture before optimization (table lookups as `bytes32`, one word store per mark, bounded arithmetic unchecked). Execution gas is unchanged.

Not run or unverified: any public deployment; marketplace ingestion; signed claims, wallet rejection and wrong network in a real browser wallet; whole suite with `CANDIDATE_RUN=1`. Migration: running `useScoreArt()` on Sepolia would replace the images of its existing Actions tokens (D515 cards today); not done.

## Scores and the shared address artwork (D518), 2026-12-03

Superseded in part by D520: the art, the fixtures, the claim signatures and the web modules below are replaced. Kept for history.

Branch `claude/scores`, not pushed, not deployed. The core (`Market`, `Order`, `Actions`) is unchanged: same runtime sizes, and the deploy dry run plans the same Market address as Sepolia `0x386f…2D4D`. Architecture, notation and deployment steps: docs/SCORES.md.

| Check | Command | Result |
| --- | --- | --- |
| Renderer parity | `forge test --match-path test/ScoreRenderer.t.sol` | 9 passed. All 605 fixture addresses × 3 treatments: SHA-256 and byte length of the raw SVG equal `test/fixtures/scores/vectors.json`. Fuzz 1,000 runs. |
| Contract previews decode | `forge script script/ScorePreviews.s.sol`; `--sig "random()"`; `python3 scores/reference/check_contract_previews.py scores/previews/contract` | 454 contract-returned SVGs identical to the Python reference and decoded back to their addresses from the visible paths |
| Scores | `forge test --match-path test/Scores.t.sol` | 21 passed (authorization, signatures, reservation of orders, archive lifecycle, reentrancy, metadata; list in SCORES.md) |
| Actions metadata | `forge test --match-path test/Metadata.t.sol` | 10 passed after D519: fallback, admin, freeze, refresh, executed and expired status, one card for a listing, an offer and an unknown action (no kind, collection or price), and the image being the order address's score through sale, execution and transfer |
| Web modules | `node --test scores/web/test/*.test.mjs` | 10 passed (JS and contract parity, notation, MIDI, GIF) |
| Browser | explorer on a local static server | View-only mode, playback and cleanup, ENS, five exports, no console errors |
| Independent review | Separate agent, adversarial pass over `scores/`, `ActionsRenderer` (before D519) and Deploy against the owner's requirements | No critical, high, medium or low finding. Notes: no explicit signature revocation (a signature is spent only by the mint or its deadline); the Score is not conveyed by transferring the executed Actions record, which wallets and marketplaces may find confusing. |
| Scripts | `forge script script/Deploy.s.sol` (in-memory); `forge script script/ActionsLifecycle.s.sol` | Both ran; Deploy plans ScoreRenderer, Scores and the new ActionsRenderer |

Gas (`forge test --match-path test/ScoresGas.t.sol -vv`, via-IR, 200 runs, one external call each, read gas at price 0):

| Operation | Gas |
| --- | --- |
| `svg` neutral: zero address (sparsest), heaviest fixture, all-ones (longest SVG) | 1,270,849 / 1,852,817 / 2,175,948 |
| `svg` neutral, 8 random | 1,650,851 to 1,945,447 |
| `svg` black on white, same cases | 738,262 to 1,296,131 |
| Actions `tokenURI`, live listing | 2,419,063 |
| Scores `tokenURI`, address / archive | 1,488,887 and 1,851,359 / 2,385,503 |
| `claim`, `claimWithSignature`, `claimExecutedAction` | 81,882 / 86,368 / 90,706 |

SVG 782 to 2,598 bytes across the fixtures; tokenURI 2,149 to 4,129 bytes. Runtime sizes: ScoreRenderer 5,457, Scores 7,554, ActionsRenderer 2,640 bytes (8,535 before D519, 10,691 before D518). Execution gas is unchanged: nothing is recorded or called at execution.

Not run or unverified: claim transactions through the explorer against deployed contracts (a local Anvil broadcast was refused by this session's permission policy; the logic is covered by Foundry tests); live marketplace rendering; whole suite with `CANDIDATE_RUN=1`; listening quality on real speakers.

## An executed order keeps its Actions token (D517), 2026-12-02

Merged to `main` as `a85abb4` (PR #25; CI forge and fork jobs passed). **Deployed on Sepolia 2026-12-02**, blocks 12,259,231 to 12,259,237; addresses, receipts, readbacks and Etherscan verification in DEPLOYMENT.md. Not deployed on mainnet. Requested by the owner on 2026-12-02; a listing's record goes to the buyer (owner, same day).

| Check | Command | Result |
| --- | --- | --- |
| Every affected test file once | `forge test --match-path <file>` for each of `test/*.t.sol` (except `Gas`) and `test/review/*.t.sol` | All passed after updating 5 tests that asserted the old burn. New: execution keeps the token with the owner at execution (issuer-derived and stored owner); a holder after transfer cannot cancel, execute, release or take 1 ETH of surplus, which the residual then withdraws to the wei; royalty none; a nested sale holding an executed record refuses a buyer (ETH unchanged) and releases the record to its owner; both metadata sources mark `executed`, after the deadline too, and the card drops the last price. Invariant model now expects executed tokens to exist with the end owner (the buyer's recipient after a buy-and-claim, while proceeds still land with the owner at execution) and counts them in `balanceOf`. |
| Gas | `forge test --match-path test/Gas.t.sol --isolate` | Buy and claim 248,188 (was 200,462, +47,726: no burn, but the Actions token moves to the buyer, a new owner slot and the buyer's first balance); claim 102,099 (-3,867); bid execute 176,489 (-5,789); buy without claim 163,131 (was 180,073; lower only because the buyer's balance slot is already nonzero from the first purchase in the same test). The gas test now asserts the buyer holds the record. A first run of this test reused a stale build and reported the pre-change number; it recompiled once the test file changed. |
| Sizes | `forge build --sizes` | Runtime Order 6,960, Actions 9,234, ExchangeAction 15,032, ActionsRenderer 10,691 bytes. |

Lifecycle script `forge script script/ActionsLifecycle.s.sol` ran successfully, no broadcast.

Not run or unverified: whole suite with `CANDIDATE_RUN=1`; mainnet fork tests; independent review; a signed Sepolia walkthrough of a buy-and-claim and a transfer of the executed record; client manifest, indexer release and client port (both treat a burn as the end of an order and must read order state instead).

## A listing sells its order's Actions token (D516), 2026-12-01

Merged to `main` as `b8f882a` (PR #23). **Deployed on Sepolia 2026-12-01**, blocks 12,252,706 to 12,252,713; addresses, receipts and readbacks in DEPLOYMENT.md. Client and indexer port merged in market-client (`6c28d76`); the Sepolia `sales-v1` indexer reached the chain head and the web preview loaded with no console errors. Not deployed on mainnet. Requested and approved by the owner on 2026-12-01 (docs/proposals/ACTIONS_TOKEN_SALES.md). `CoveredNFTPurchase` and `AcquireAndExecute` removed.

| Check | Command | Result |
| --- | --- | --- |
| Every test file once | `forge test --match-path <file>` for each of `test/*.t.sol` and `test/review/*.t.sol`, after the review fixes | 240 passed, 0 failed (plus the 5 fork tests and the gas test below, 246 in the batch). New `ActionsTokenSales.t.sol` (18): list, buy, resell at 2 ETH, claim with every party's absolute ETH and an empty order at the end; buy-and-claim equals a plain sale; claim is free and owner-only; owner cannot buy; excess refunded; bad recipients; asking price bound to its setter (a gift carries no price), revives when returned to the setter, cancel, expiry; a listing created for another owner sells for that owner, not the issuer; setAsk authorization (stranger, bid, foreign action, ended order); resale uses the activation fee snapshot after the fee changes; an expired unclaimed order releases to the buyer only; a seller contract that tries to move, re-price and claim while being paid fails at all three; only the bound action moves ownership and only while executing; ERC-2981 routed to the action (sale 5%, bid none, gas-bomb action none); a nested sale pays the NFT's royalty and blocks a direct sale of the inner order; each asking price carries its setter's royalty limit. |
| Invariant | `forge test --match-path test/Invariant.t.sol` | 2 passed (trace reaches all 28 transitions; default campaign). The handler's former covered kind is now a sale settled by a free claim; `Buy` without claim is not in the campaign. |
| Mainnet fork | `forge test --match-path "test/fork/*" --isolate` | 5 passed (BAYC, Azuki, Opepen, Chimpers; the covered Opepen case was removed). |
| Lifecycle script | `forge script script/ActionsLifecycle.s.sol` | Passed, no broadcast; the acquire scenario was removed. |
| Gas | `forge test --match-path test/Gas.t.sol --isolate` | Buy and claim 200,462 (was 193,743, +6,719); buy without claim 180,073; claim 105,966; list 339,294 first token / 317,406 warm (+3,030); bid create 307,242; bid execute 182,278. |
| Sizes | `forge build --sizes` | Runtime Market 1,967, Order 6,961, Actions 8,794, ExchangeAction 15,199, ActionsRenderer 10,212 bytes. |
| Independent review | Separate agent, adversarial and economic pass over `af33093..fb59e72`; PoCs in `test/review/D516Review.t.sol` (7) | One medium, fixed: a nested sale bought without claiming stranded the buyer when the inner order expired; a nested sale now must claim (`ClaimRequired`). One low, fixed: the config's royalty limit governed every resale; each asking price now carries its setter's limit. Info: any action may move its own order's Actions token while executing (documented trust); ERC-2981 on Actions reports the NFT's full royalty while an internal sale may refuse it above the seller's limit; 3+ levels of nesting exhaust the royalty gas cap and report none. Conservation over list, buy, resell, buy-and-claim checked to the wei. |

Bug found and fixed during implementation: binding the config price to the issuer left a listing created for another owner (`create(spec, owner)`, the app case) never for sale; the price is now bound to the owner named at creation, read through a transient `Order.activationOwner()`.

Not run or unverified: whole suite with `CANDIDATE_RUN=1`; deep invariant campaign; review of the two fixes by a second reviewer; a signed Sepolia walkthrough of list, buy, resell and claim; whether the Netlify production site selects `sales-v1`.

## Owned orders (D514), 2026-11-30

Branch `claude/owned-orders-impl`, not pushed, not deployed. Every order is owned through its Actions token; `Market.create(spec, owner)` with plain CREATE and single-call activation; `OrderSpec {action, deadline, config}`; execution rules in actions. Owner approved docs/proposals/OWNED_ORDERS.md on 2026-11-30.

| Check | Command | Result |
| --- | --- | --- |
| Unit and regression suites | `forge test --match-path "test/{Acquire,ActionsToken,ActivationEscrow,BidApproval,Core,Covered,Credits,Exchange,FillVerifier,Reserved,Smoke}.t.sol"` at `387306c` | 213 passed, 0 failed. Includes owner transfer before execution (proceeds to the new owner, absolute amounts), bought-listing cancel and expiry returning the NFT to the new owner, covered collateral always to the issuer, owner-only execution against non-owners and operators, lazy-mint `ownerOf`/`balanceOf`/event consistency, non-issuer and contract owners, `createMany` all or nothing, reservations made during activation and a stranger unable to reserve another account's artwork. |
| Review suites | `forge test --match-path "test/review/*"` | 13 passed at `387306c`; plus the independent review's 8 PoCs (`OwnedOrdersReview.t.sol`) passed after merge at `ffb5752`. |
| Invariant and gas | `forge test --match-path "test/{Invariant,Gas}.t.sol" --isolate` | 3 passed. Default profile: 128 runs, 8,192 calls, 0 reverts; invariants include one owner per live order, `balanceOf` equals live orders owned, no token for an ended order, proceeds and bid NFTs to the owner at execution, collateral never to a non-issuer, `residual()` equals the recorded ending owner, exact ETH conservation. |
| Lifecycle script | `forge script script/ActionsLifecycle.s.sol` | 7 scenarios passed, no broadcast. |
| Mainnet fork | `forge test --match-path "test/fork/*" --isolate` | 6 passed (BAYC, Azuki, Opepen, Chimpers sales and bids, covered, one-call listings). |
| Gas | `snapshots/GasTest.json` | List 336,220 (first token) / 314,332; sale execute 193,611; bid create 306,662; bid execute 181,834; covered issue 273,060; covered execute 176,943. List plus buy for a repeat seller 507,943 versus 507,818 on `main` (+125). |
| Sizes | `forge build --sizes` | Runtime Market 1,967, Order 6,632, Actions 7,725, ExchangeAction 11,473, CoveredNFTPurchase 5,727, ReservedAction 5,310, AcquireAndExecute 4,231 bytes. |
| Independent review | Separate agent, adversarial and economic pass over `86bb292..4eb98f1` | No critical, high or medium finding. Info: owner-only execution now depends on each action calling `_requireOwner` (by design, D514); a refusing payee blocks only its own order; an Actions token sent to ExchangeAction itself makes that order unsellable (self-inflicted). |

Metadata (D515), added 2026-12-01: `forge test --match-path "test/{...,Metadata}.t.sol"` 227 passed (Metadata 14: built-in fallback when unset, reverting or empty; admin-only and two-step admin; permanent freeze; ERC-4906 refresh; listing, declining listing, offer, fixed-price purchase, order-token listing and unrecognized-action cards; a hostile collection name sanitized; a gas-bomb name falls back to the address); review 21, invariant and gas 3, lifecycle script and `Deploy.s.sol` dry run passed. Gas moved by +44 to +132 per operation. Sizes: Actions 8,138, ActionsRenderer 10,407, ActionsMetadata 1,198 bytes. Rendering a card costs several million gas in a read-only call, which marketplace RPC limits normally allow but is not measured against a real marketplace.

Bug found and fixed during implementation: a stored mint to a non-issuer owner reverted because the order went Live before minting (`94bae3f`).

Not run or unverified: whole suite with `CANDIDATE_RUN=1`; deep invariant campaign; Sepolia deployment; client, indexer and SDK port to the new API; whether selling an order's Actions token should charge the underlying NFT's royalty (open, owner decision). `ExchangeTest` sits near solc's via-IR jump-tag limit; one more test there can trigger an internal compiler error, so split it before adding more.

## Activation pull and many listings (D513), 2026-11-28

Branch `claude/activation-pull`. `IAction.validate` (view) became `onActivate`; `ExchangeAction` sales and `CoveredNFTPurchase` move the issuer's named token into its own order at activation with the issuer's approval to the action; `Market.createAndActivateMany`; `previewActivation` removed. Owner approved the design on 2026-11-28 (DECISIONS D513).

| Check | Command | Result |
| --- | --- | --- |
| Changed and dependent suites | `forge test --match-path "test/{ActivationEscrow,Core,ListingRecovery,Exchange,Covered,Credits,Reserved,Smoke,FillVerifier,Acquire,ActionsToken,BidApproval}.t.sol"` | 228 passed, 0 failed. ActivationEscrow 25 (one-call listing, per-token and approve-all, no approval, stranger, ERC721 operator and non-issuer holders, direct hook calls, a hostile action driving a victim's activation, failed activation undoing the pull, covered rights with expiry and surrender round trips, Actions-token resale, a collection re-entering six entry points, a diverting collection, many: all listed, all or nothing, length mismatch, non-payable). |
| Review and invariant suites | `forge test --match-path "test/review/*"`; `forge test --match-path "test/{Invariant,Gas}.t.sol" --isolate` | All passed (default invariant profile, not the deep campaign). |
| Gas | `forge test --match-path test/Gas.t.sol --isolate` | create+activate sale 303,694 (+1,508); one-call pulled listing 339,221; covered issue 157,303; sale execute 168,597; bid create 219,060; bid execute 162,022. |
| Sepolia deployment | owner ran `forge script script/Deploy.s.sol --rpc-url https://sepolia.gateway.tenderly.co --account ripe0x --broadcast -g 900` from `5f6fb87` | 5 transactions succeeded, blocks 12,233,732 to 12,233,733, 0.00672 ETH. Readback: nine code hashes match the client manifest; eleven contract links (`implementation`, `actions`, `market`, `fees`, `exchange`, `covered`) match. Deployed before PR #20 merged; a merge that changes contract code would leave Sepolia behind main. |
| Mainnet fork | `forge test --match-path test/fork/NFTFork.t.sol --isolate` | 6 passed at block 26,450,000, including one-call listings of BAYC, Azuki (ERC721A), Opepen and Chimpers that then sell with expected proceeds. |
| Sizes | `forge build --sizes` | Runtime Market 2,367, Order 7,220, Actions 7,803, ExchangeAction 10,555, CoveredNFTPurchase 5,557, ReservedAction 4,346 bytes. |
| Client end to end | Client `claude/actions-sepolia` pinned to this branch; Playwright against a local Anvil chain, indexer and production web build | 42/42 passed, desktop and mobile: approve then one-call listing, 10 NFTs in one batched confirmation, 2 NFTs in two plain transactions, one transaction once approved, covered issuance, bids, buys, offers, acquire, reserved, cancel and recovery. |
| Independent review | Separate agent, adversarial and economic pass over the diff | No critical, high or medium finding. Two lows fixed: docs described a config check the code had removed; STATUS and DEPLOYMENT were stale. Its five real-contract checks were added to ActivationEscrow. Measured 45 listings in one `createAndActivateMany` at 13,718,935 execution gas with warm storage (an underestimate). |

Not run or unverified: whole suite with `CANDIDATE_RUN=1`; deep invariant campaign; a cold-state mainnet measurement of a 40-listing batch (the client uses 40 per transaction off Sepolia, 8 on Sepolia); how many calls real wallets accept in one EIP-5792 batch. Approve-all to `ExchangeAction` is now the normal listing path, so a future defect in its bid path would expose every lister's approved collection, not just bid sellers'.

## Mainnet readiness, 2026-11-25

Protocol PRs #17 and #18 merged to `main` (merge commit `c671b3c`); client PRs #7 and #8 merged to client `main` (`eddca79`). Production bytecode unchanged from `45492b9`.

| Check at `main` | Command | Result |
| --- | --- | --- |
| Read-only mainnet dry run | `forge script script/Deploy.s.sol --rpc-url https://mainnet.gateway.tenderly.co --sender 0xCB43078C32423F5348Cab5885911C3B5faE217F9` | Exit 0. Same nine addresses as the candidate table. Estimated 14,341,828 gas, about 0.0165 ETH at a 0.57 gwei base fee. No signer, no broadcast. |
| Mainnet-fork rehearsal | `script/rehearse.sh https://mainnet.gateway.tenderly.co` | Exit 0 at fork block 26,493,718: `Deploy.run()` and `examples()` from Anvil's unlocked account, then the lifecycle simulation. Acquire payer spent exactly 6 ETH (1 premium + 5 exercise price; 1 ETH excess refunded). |

Environment finding: the first fork rehearsal failed `exact spend`. The lifecycle script's actors were `vm.addr(1..9)`, whose private keys are public; on mainnet all nine carry an EIP-7702 delegation (`0xef0100` + `8a67b5…`) that forwards received ETH, so the correct 1 ETH refund was swept. The script now derives actors from unheld keys and requires each to have no code. No fork test uses small-key actors. This is the documented behavior that an ETH transfer calls the receiver's code, not a protocol defect.

### Sepolia deployment, 2026-11-25

Owner ran `Deploy.run()` from `main` with `--account ripe0x` (signer `0xCB43078C32423F5348Cab5885911C3B5faE217F9`). All nine addresses match the candidate table. Seven transactions, all status 1, blocks 12,211,383 to 12,211,389, 69,373,499 gas, 0.0386 Sepolia ETH. Market tx `0x68fd0350a526476ec45453f7daf29d9ff375c943096ae2a149656538ff1fa0e6` (27,540,377 gas). Not submitted to Etherscan or Sourcify.

Readback from chain: runtime sizes Market 2,047, Order implementation 7,409, Actions 7,803, FeeConfig 924, ExchangeAction 10,155, CoveredNFTPurchase 5,131, ReservedAction 4,329, AcquireAndExecute 4,468, FillVerifier 1,058 bytes. `Market.implementation()` and `actions()`, `Actions.market()`, the implementation's `market()` and `actions()`, each action's `market()`, `ExchangeAction.fees()` and `actions()`, and `AcquireAndExecute.market()`, `actions()`, `exchange()`, `covered()` all point at the table addresses. `FeeConfig` admin `0xCB43…17F9`, recipient `0xD4ba7cA95f3983514DDa317C4428CDb8F59c7e72`, `feeBps` 100.

Gas finding: Sepolia now prices state creation far above mainnet. Node estimates: Market deployment 27,979,862 gas on Sepolia versus 3,986,414 on mainnet; an empty contract 214,117 versus 54,469; about 1,557 versus 200 gas per byte of deployed code. Forge simulates with local rules, so the first broadcast (tx `0x55dab960bb0c8744bd95d73d7b1ab482d3e11b475fb0da2e614426ecf3eb0d6f`, gas limit 5,735,671) reverted, created nothing and cost 0.000052 ETH; the rerun used `-g 900`. The node does not expose `eth_config`, so the fork name is unconfirmed. If mainnet adopts this pricing, each order (one new clone) costs several hundred thousand more gas and the 14,341,828-gas mainnet estimate no longer holds; re-estimate with the mainnet node before deploying.

### Sepolia redeploy with D512, 2026-11-25

Owner ran `Deploy.run()` from `main` at `c0c129c` with `--account ripe0x -g 900`. Five transactions, all status 1, blocks 12,211,840 to 12,211,844, 65,526,354 gas, 0.00328 Sepolia ETH; Market tx `0x8a2112817dce080eeae6f85359afd3e78ec20fd354fc227d0f66c7ee081e2f1c`. Market creates the Order implementation and Actions; FeeConfig and FillVerifier were already present and reused. Readback: runtime sizes Market 1,964, Order 7,409, Actions 7,803, ExchangeAction 10,155, CoveredNFTPurchase 5,131, ReservedAction 4,329, AcquireAndExecute 4,468 bytes; every relationship getter matches the address table; all nine code hashes match the client manifest. The client indexer (schema `market_actions_d512`) reports ready on the new Market.

The pre-D512 Sepolia contracts stay live. One owner listing created on them during testing (`0x5e67454b987c0Ba4b191Fc0d43C8a8E6Cd0DE2d2`, Shapes #104) is not visible to the current client.

### Listing recovery at every step and D512, 2026-11-25

The client lists in three transactions (create, deposit, activate). Stopping after any of them, the residual (the seller) recovers the NFT with `release`: in Pending with or without `cancel`, before or after the deadline, after a rejected activation, and after a deposit into an already canceled order. A Live listing past its deadline needs `finalizeExpiry` (anyone) before `release`. Strangers cannot release.

Before D512, the two-transaction alternative (deposit to the predicted address, then `createAndActivate`) stranded the NFT permanently when the deadline passed first, because `create` rejected the expired spec and the address could never get code. D512 removes that check; the test now creates the late order and releases the NFT, and a stranger's late `create` lands at a different address. Losing the exact spec or salt still strands pre-sent backing; that is a frontend responsibility.

| Check | Command | Result |
| --- | --- | --- |
| Changed and dependent suites | `forge test --match-path "test/{Core,ListingRecovery,Exchange,Covered,Credits,Reserved,Smoke}.t.sol"`, `test/review/*`, `test/{FillVerifier,Acquire,ActionsToken}.t.sol`, `test/{BidApproval,Invariant,Gas}.t.sol --isolate` | All passed. ListingRecovery 13, Core 46. Gas snapshot: create 122 gas cheaper. |
| New addresses | `forge script script/Deploy.s.sol` | Seven addresses changed (DEPLOYMENT.md); FeeConfig and FillVerifier unchanged. Market runtime 1,964 bytes. |

Independent review of `ee75358` (read-only, real-contract scratch tests for Covered and Reserved recovery): no high or medium findings; born-expired orders never go live, never mint an Actions token, and cannot consume a reservation. It corrected the code comment, which had overstated the guarantee.

Not run for D512: whole suite with `CANDIDATE_RUN=1`, mainnet fork tests, client manifests regenerated, Sepolia redeploy.

Still not done: owner approval of [RELEASE.md](RELEASE.md) outcomes, independent external audit, Sepolia real-transaction lifecycle with indexer, web and a real wallet, mainnet deployment and canary.

## Unified action candidate, 2026-11-19

**Experimental, unaudited, undeployed.** Production source frozen at `45492b9aa6f7bdfe232a5f174fe5f76d59d414c7` (branch `claude/unified-actions`, based on PR #17 head `0e8832c`). Later commits on the branch change only documentation. Design: [SPEC](SPEC.md), [ACTIONS](ACTIONS.md), decisions D501–D511.

| Check at `45492b9` | Command | Result |
| --- | --- | --- |
| Whole suite incl. mainnet fork | `CANDIDATE_RUN=1 forge test --summary` | exit 0; 202 passed, 0 failed, 0 skipped in 18 suites. Includes 5 mainnet fork tests at block 26,450,000 via `https://mainnet.gateway.tenderly.co` (BAYC and Opepen sales, Azuki and Chimpers bids, Opepen covered purchase) and the default-profile invariant run. |
| Deep invariant | `FOUNDRY_PROFILE=invariant CANDIDATE_RUN=1 forge test --match-path test/Invariant.t.sol` | exit 0; 1,000 runs × 128 calls, `fail_on_revert = true`, 0 reverts, 0 discards, 90.8 s. 21 handler actions each called about 355–425 times in the default run with 0 reverts; expected rejections are asserted with exact selectors inside `probeReject`. The deterministic trace reaches all 28 transition types. Exact model: per-order balance and credits, per-beneficiary credits, token existence and owner, global ETH conservation, every tracked NFT owner. |
| Local rehearsal | `script/rehearse.sh` | exit 0; plain local Anvil 31337 with disposable unlocked key; Deploy, Artwork example and full lifecycle. Receipts include sale fee 0.1, royalty 0.5, refund 1; Actions resale premium 2, fee 0.02; covered royalty credit 0.4; AcquireAndExecute premium 1 + execution 5 with refund 1; both recovery paths returned the NFT. |
| Sizes | `forge build --sizes --skip test --skip script` | Runtime bytes: Order 7,409, Market 2,047 (initcode 18,568), Actions 7,803, ExchangeAction 10,155, CoveredNFTPurchase 5,131, ReservedAction 4,329, AcquireAndExecute 4,468, Artwork 5,968, FeeConfig 924. |
| Gas | `forge test --match-path test/Gas.t.sol --isolate` | create+activate sale 302,308; sale execute 168,764; bid create 219,066; bid execute 162,167; covered issue 155,974; covered execute 167,515; credit withdrawal 37,308. Solc 0.8.30, via-IR, optimizer 200, prague. |
| Static analysis | `slither . --exclude-dependencies --filter-paths 'lib/|test/|script/'` (0.11.5, at `abd057a`, production code then differing only by the royalty cap and the phase-check order) | 27 results: reentrancy reports on paths guarded by the phase lock, timestamp comparisons for the exclusive deadline, assembly, low-level calls, and Market's payable creation. No actionable finding. |
| Independent review | Separate reviewer, owner requirements and audit standard, no prior findings | No critical or high finding. Low R1 reservation executor poisoning (documented, regression in `test/review/`). Not an audit. |

Findings and regressions: bid approval attacks through an Order approval (native withdrawal and active proceeds receiver) in `test/BidApproval.t.sol`; reservation poisoning in `test/review/ReviewReservation.t.sol`.

Replaced coverage: the order, rights, handler and PaintAction suites were removed with their contracts. Their properties (factory determinism, code pin, credits, recovery, NFT trading money terms, royalty cap, rights transfer rules, hostile receivers, composition) are re-covered by `Core`, `ActionsToken`, `Credits`, `Exchange`, `Covered`, `Reserved`, `Acquire` and the invariant. Not reproduced: the legacy Sepolia live fork checks. The FillVerifier suite was restored after the whole-suite run: `forge test --match-path test/FillVerifier.t.sol`, 10 passed.

Remaining unverified: real wallet extensions; any public chain; a funded rehearsal or canary; an independent audit. ERC721 operators of Actions tokens can take the token and execute; see [SECURITY](SECURITY.md).

## Focused contract and client improvements, 2026-11-18

Production source is frozen at `cf7f48d8fae716740c59f882dcc2761497c2a63b`: functional `9d7f43d` authenticates Artwork against its immutable configured Market and removes redundant mint history; separate `cf7f48d` changes only production comments. The client pins complete revision `c211808cf3dd6ed36f41e92d885e6f866a4b9436`, including the fork-test repair, and regenerates ABIs and candidate manifests. The production files are unchanged from cf7f48d. This supersedes the preceding metadata candidate identity, not historical public deployments.

Fresh local suite: 245 passed. Order and rights deep invariant campaigns: each 1,000 runs × 128 calls with fail-on-revert true, zero driver reverts; the deterministic multi-lifecycle scenario passes. Focused regressions: 54 passed. Read-only forks: 14 NFT, 2 covered and 7 Sepolia tests passed, with the historical FillVerifier hash assertion repaired for intentional source metadata changes. Covered activation saves 22,415 isolated gas (232,109 → 209,694). Runtime/initcode Rights 7,951/8,838 bytes.

The signed client rehearsal records 56 local transactions, including a genuinely reverted atomic issuance and both expiry cleanup paths, with exact premium, exercise credit and payout reconciliation. New computed Market is `0x5796242872BCAA3Fb0e16a4388c70f2e80aB966c`; **no rights-enabled public deployment exists or is authorized**. Detailed commands, retained initial failures, code hashes, economic scorecard and limits are in [the verification record](verification/2026-11-18-improvements.md). Remaining client browser verification is tracked in the client status.

## Covered nft client milestone, 2026-11-17

The transferable-rights implementation was merged to `main` at `f70294aa45a435f20a0c8bb9721bd698fc0a4423` (PR #16). The `codex/covered-rights-client` branch adds canonical onchain metadata at source `91b22d39b58e35285eede0120a65ef4e6392959f` (D412–D413); the client began at `b4ee89ed591265964413fec58bc2dd1aca658b68` and records its exact final protocol pin in the client deployment manifests. The 2026-11-16 Sepolia order-only deployment remains a separate verified legacy release. **No rights-enabled public deployment or broadcast is authorized or recorded.**

| Check at metadata source `91b22d3` | Result and boundary |
| --- | --- |
| Solidity local candidate | `CANDIDATE_RUN=1 forge test --no-match-path 'test/fork/*' --summary`: 223 passed in 27 suites, 0 failed or skipped. Both invariant suites ran 128 × 64 calls with zero driver reverts. See `/tmp/market_metadata_candidate_local.log` for the captured run; this is local test evidence, not a public-chain transaction. |
| Pinned fork candidate | `MAINNET_RPC_URL=https://mainnet.gateway.tenderly.co SEPOLIA_RPC_URL=https://sepolia.gateway.tenderly.co forge test --match-path 'test/fork/*' --summary`: 23 passed (14 NFT, 2 rights, 7 legacy Sepolia), 0 failed. Forked historical chain state, not the undeployed rights candidate on public Sepolia. See `/tmp/market_metadata_candidate_forks.log`. |
| Metadata and size | Focused `forge test --match-path test/RightsMetadata.t.sol -vv`: 5 passed, including exclusive expiry before finalization, perpetual rights, absent token URI, exact uint256 deadline and execution callback status. Rights runtime/initcode 8,092/8,979 bytes; Market initcode 20,112 bytes. Direct CREATE gas is 4,284,302 for Market and 1,894,047 for Rights, increases of 740,012 and 739,151 over `f70294a` (D413). Deployment addresses change. |
| Client local signed rehearsal | `pnpm --filter @market/protocol rehearse:rights` executed 47 signed transactions against isolated Anvil chain 31337: 46 successful and one deliberately reverted atomic issuance. The evidence file is in the client at `packages/protocol/evidence/rights-local.json`, recording its exact protocol commit (the metadata bytecode is unchanged from `91b22d3`). It records right sale at 0.2 ETH, resale at 0.3 ETH, 1 ETH exercise, 0.05/0.95 ETH royalty/proceeds credits and release, listing cancellation, surrender, expiry, pending cancellation, atomic issue, and failure rollback. Gas prices in the receipts are nonzero; this is not a public broadcast. |

Slither 0.11.5 ran on the metadata candidate with `slither . --skip-clean --exclude-dependencies --filter-paths 'lib/|test/|script/' --json /tmp/market_metadata_slither_final.json`: exit 255 because detectors reported 25 results; JSON success was true. The 24 previous detector results are unchanged; the added `Rights.tokenURI` timestamp comparison intentionally mirrors the exclusive expiry boundary. This triage found no new actionable issue and is not an independent audit.

Client package tests are reported separately by the client release record. Client browser evidence is recorded in the client release status and is not implied by the contract or local RPC results.


## Merged rights baseline evidence

The following results were collected for the `codex/transferable-rights` candidate based on `79120eb`, then merged through PR #16 at `f70294a`. They describe that earlier build. The metadata build above changes bytecode and addresses. Earlier Sepolia records below remain historical evidence for the order-only release.

### Transferable-rights baseline (merged at `f70294a`)

The redesign adds isolated `Right` accounts, canonical `Rights` ERC721 ownership, activation validation, fixed exercise terms, terminal recovery and per-account ETH payment credits. `CoveredNFTPurchase` and `ReservedPaint` are the two reference handlers. Existing orders, immediate PaintAction, and the direct NFT trading policy remain. **Experimental and unaudited.** No production compatibility claim is made for the new addresses.

| Check | Exact command and result | Limit |
| --- | --- | --- |
| Formatting and compilation | `forge fmt --check` on changed Solidity files and `forge build --sizes --skip test --skip script`: exit 0. Runtime bytes: Market 2,325, Order 2,133, Right 6,118, Rights 4,673, CoveredNFTPurchase 3,610, NFTSale 3,778, NFTBid 4,056, ReservedPaint 2,318, Artwork 5,155. | All below the 24,576-byte runtime limit; Market initcode 16,693 bytes. |
| Local suite | `CANDIDATE_RUN=1 forge test --no-match-path 'test/fork/*' --summary`: exit 0, 218 passed, 0 failed across 25 suites, including passive payout, hostile payout callbacks, atomic issuance and the deterministic multi-account driver scenario. The rights driver then gained an additional atomic-issuance action and more metric labels; its affected campaign is recorded below. | Fork suites ran separately through public Tenderly RPC. |
| Mainnet fork | `MAINNET_RPC_URL=https://mainnet.gateway.tenderly.co SEPOLIA_RPC_URL=https://sepolia.gateway.tenderly.co forge test --match-path 'test/fork/*' --isolate --summary`: exit 0, 16 mainnet tests including 2 new covered-right tests for BAYC and Opepen at block 26,357,000. | Pinned historical collections; fork actors are impersonated. |
| Historical Sepolia fork | Same combined fork command: 7 passed at block 12,150,234, including the legacy arena and the explicit old/new bytecode distinction. | These deployed contracts have no native rights. |
| Previous rights invariant evidence (3e868bc) | The original 1,000 × 128 campaign made 128,000 driver calls, but created only one right per run. Most later calls could skip after that right terminated. | Call count did not measure meaningful transitions; the replacement multi-account campaign below supersedes this coverage claim. |
| Local demonstrations | `forge script script/RightsLifecycle.s.sol:RightsLifecycle --sig 'run()'`: exit 0; covered right sold, resold, exercised, and separately expired and recovered; artwork right sold, resold and exercised after artwork transfer. | Script uses local cheatcodes, not real signed transactions. |
| Deployment simulations | Local `forge script script/Deploy.s.sol:Deploy --sig 'run()'`: exit 0, 7,817,821 simulated gas; `examples()`: exit 0, 1,007,584 simulated gas. Read-only `forge script script/Deploy.s.sol:Deploy --sig 'run()' --rpc-url https://mainnet.gateway.tenderly.co`: exit 0, 10,236,025 estimated gas on a mainnet simulation. | No signer or broadcast. Addresses and estimates reflect the permissionless credit-release build; they are not a real-transaction rehearsal. |
| Static analysis | `slither . --skip-clean --exclude-dependencies --filter-paths 'lib/|test/|script/' --json /tmp/market_credit_slither.json`: Slither 0.11.5, 101 detectors over 29 contracts, 24 reported results. Exit 255 for findings; JSON reports success. Same detector categories, triaged below. | Detector output is not an audit. |
| Rights gas | `forge test --match-path 'test/*Gas.t.sol' --isolate --summary`: 8 tests passed; `snapshots/RightsGasTest.json` and `snapshots/GasTest.json`. | Local Prague / solc 0.8.30 / via-IR / 200 optimizer runs; gas price and basefee are not modeled. |

### Rights invariant model after PR review

The replacement driver keeps up to 32 separate account records, never reusing terminal records. Separate create/deposit/activate actions exercise pending setup; an atomic issue action also supplies fresh active claims throughout the run. A bounded eligible-state scan interleaves transfers, sale escrow/fill/cancel, exercise, surrender, finite expiry, accidental ETH deposits, recovery, payout and issuer bypass attempts. Every record remains subject to NFT custody/delivery, actual live token ownership, pending/terminal token absence, ETH solvency and per-beneficiary credit reconciliation. Sale premiums are independently checked at 0.2 ETH = 0.198 ETH seller + 0.002 ETH fee; exercise at 1 ETH = 0.95 ETH proceeds + 0.05 ETH royalty.

Successful action counters and skipped calls are separate. Forge exposes `afterInvariant` logs for the final run only; they are not campaign aggregates. Creation/activation counters include constructor setup (two created, one backed active and one backed pending). The combined finalization counter includes both pending and active states; the deterministic scenario independently reaches active expiry. Saturation at 32 accounts is counted as a skip. This harness does not exercise an escrow order's token directly; the token is sold or returned before exercise, or expires in escrow.

The accepted rights campaign ran `FOUNDRY_INVARIANT_RUNS=1000 FOUNDRY_INVARIANT_DEPTH=128 FOUNDRY_INVARIANT_FAIL_ON_REVERT=true forge test --match-path test/RightsInvariant.t.sol --fuzz-seed 0x17 -vv`: exit 0, 1,000 runs, 128,000 driver calls, zero driver reverts, plus the deterministic driver test. The unchanged order campaign also passed 1,000 × 128 calls with zero driver reverts at seed `0x17` in the earlier combined `test/*Invariant.t.sol` run.

Final rights run only (128 calls, including 50 skipped calls; constructor setup counts are included below):

| Successful operation | Count | Successful operation | Count |
| --- | ---: | --- | ---: |
| Created / collateral deposited / activated | 19 / 10 / 8 | Direct transfers / listings / sales | 5 / 3 / 2 |
| Exercise / surrender | 5 / 1 | Pending-or-active finalizations / pending cancels | 3 / 9 |
| NFT / free ETH recoveries | 4 / 3 | Credit payouts / bypass attempts | 8 / 10 |
| ETH deposits | 7 | Listing cancellations / stale closes | 0 / 1 |

This final sample did not reach live listing cancellation, and its combined finalizations do not establish a separate active-expiry count. The deterministic driver test reaches both paths and asserts no skipped actions. The 32-account cap was not reached in this sample; all 50 skips lacked a suitable state. No aggregate transition count across the 1,000 runs is claimed.

The model uses one honest local NFT, fixed prices/royalties/fees, funded external actors and zero gas price. Counters describe reached contract paths, not production demand, user profit, arbitrary targets, or adversarial recipient coverage. Dedicated payout and composition tests cover hostile callbacks. An initial broad build also saw a partially written driver and failed compilation; that transient failure is not a candidate result. The first complete replacement run had 282 unintended driver reverts because `vm.prank` was consumed by a `tokenId()` argument evaluation; IDs were moved before impersonation and zero-revert checks then passed. The first deep replacement sample still reached few activations, so a fresh-backed-issue action was added before accepting the strengthened campaign.

### Economic flow scorecard

These are acceptance examples from executed local paths, not owner-approved launch limits. Each right has its own custody and credit balance. The direct NFT sale policy remains the historical O1–O5; right-token premiums use that trading layer, while exercise does not.

| Regime | Input and destination | State after the round trip |
| --- | --- | --- |
| Primary sale and resale | One NFT stays in its backing account through 0.2 ETH and 0.3 ETH right-token premiums. At 1% trading fee, sellers receive 0.198 and 0.297 ETH; fee recipient receives 0.002 and 0.003 ETH. | Final holder pays 1 ETH to exercise. With royalty fixed at activation at 5%, the account credits 0.05 ETH to royalty recipient and 0.95 ETH to issuer's proceeds beneficiary, delivers the NFT and burns the token. Withdrawal takes both credits to zero; residual gets no part of the exercise payment. |
| No buyer, then expiry | One NFT, zero premiums and zero exercise payment. Listing cancellation returns only the token; at the right deadline anyone burns it by finalizing. | The immutable issuer, required as residual for the covered NFT handler, recovers the one NFT. No exercise credit or trading fee arises. An abandoned finite Pending setup can also be finalized by anyone at its deadline and recovered by its configured residual beneficiary. |
| Maximum configured royalty | One NFT, 1 ETH exercise payment, ERC2981 at the issuer's 100% limit. | Royalty credit 1 ETH, issuer proceeds credit 0; residual cannot recover the reserved ETH. |
| Passive accepting beneficiary | One NFT, 1 ETH exercise payment, accepting royalty receiver has no outbound call function. | Third-party release pays 0.05 ETH to the recorded royalty receiver, 0 ETH to caller; 0.95 ETH stays reserved for proceeds. No recipient call occurs during exercise. |
| Refusing royalty beneficiary | One NFT, 1 ETH exercise payment, royalty receiver rejects ETH. | Exercise succeeds with 0.05 ETH royalty and 0.95 ETH proceeds credits. If that contract has no callable withdrawal path, its 0.05 ETH stays reserved and uncollected; the residual cannot take it. |
| Buyer surrender or expiry | One covered NFT right sold or transferred to a buyer; 1 ETH exercise price and 5% committed royalty. A paid surrender test uses a 0.2 ETH premium and 1% trading fee. | Buyer loses the token and gets 0 NFT; issuer recovers 1 NFT. The paid buyer's 0.2 ETH premium is sunk: seller received 0.198 ETH and fee recipient 0.002 ETH. Exercise payment and royalty are both 0 because no exercise occurred. Activation rejects a buyer named as residual. |
| Invalid Pending setup | Issuer creates and deposits one NFT in a Pending account configured with buyer as residual. | Activation rejects. No token or buyer claim is minted. At the deadline anyone finalizes; the configured buyer residual can recover the one NFT with 0 exercise payment. This is a setup loss chosen by the issuer before any transferable entitlement exists. The reference flow checks residual and issuer before deposit; the atomic wallet example reverts the entire invalid setup. |
| Issuer cancellation or buyback | Issuer still holds the token, or buys it back through an ordinary premium sale, then surrenders. | Issuer recovers 1 NFT with 0 exercise payment and 0 exercise royalty. A 0.2 ETH buyback premium pays 0.198 ETH to its listing seller and 0.002 ETH trading fee. |
| Failed delivery | A hostile NFT moves then lies about delivery. | The whole transaction reverts: NFT remains backing, holder retains token and 1 ETH, credits remain zero. |

At the measured local gas units, create plus activate is 359,249 gas paid by the issuer, transfer 71,282 by the holder, premium sale 190,782 by the buyer, exercise 201,511 by the holder, expiry finalization 52,200 by its caller, and NFT recovery 72,939 by the issuer. At a **hypothetical** 1 gwei gas price those costs are 0.000359249, 0.000071282, 0.000190782, 0.000201511, 0.000052200 and 0.000072939 ETH respectively; at 100 gwei they are 100 times higher. A third-party royalty release measured 71,728 gas (0.000071728 ETH at hypothetical 1 gwei, 0.0071728 ETH at 100 gwei), borne by the caller. No test modeled inclusion prices or participant margin. Setup plus activation is 35.9% of a 0.1 ETH primary premium at 100 gwei, so real trading economics require live gas and premium data before launch.

Slither triage: `arbitrary-send-eth` on `Right._call` and `Order.execute` reflects the explicitly authorized handler or terminal recovery call; the right checks `balance - totalCredits`. `locked-ether` on Market reflects value forwarded to an isolated account; a perpetual right can intentionally hold funds indefinitely. `reentrancy-no-eth` on `Right.exercise` and `Order.fill` is bounded by local transient locks; the rights tests reenter transfer, surrender, recovery and exercise and check credit solvency. `reentrancy-events` concerns log order after external calls; state and payout assertions use contract state. Timestamp findings are the explicit deadline policy, tested at the exact boundary. Assembly and low-level calls are the clone argument reader, revert bubbling and authorized ETH transfers. No reported detector established an actionable bypass in the tested supported paths.

Independent read-only AI review of `1283ef5` found four issues. Expired pending setup could strand backing; the core now permits anyone to finalize it at the deadline. The owner resolved the covered NFT dual-role case by requiring issuer-only residual recovery at activation, without changing the generic core. Tests cover buyer surrender, expiry, issuer cancellation and buyback. Ordinary trading handlers intentionally accept exact `Order` clones outside Market (existing test and [NFT_TRADING.md](NFT_TRADING.md)); indexers must check `Market.Created` provenance. At that revision, a passive royalty contract with no outbound function still had a solvent but uncollectible credit; D411 supersedes that payout limitation for accepting receivers. This AI review is not a full or independent human security audit.

A follow-up read-only review of `32d071f` found no active covered-right bypass. It identified the invalid Pending setup destination and the missing sunk premium in the surrender scorecard; both are now tested and disclosed. The handler check remains at activation as the owner specified, and the core's configurable residual rule remains unchanged.

Independent read-only review of `4da3b54` traced the two payout paths, callback reentry, residual reserves and checked issuance; no actionable bypass was found. Review of `402c5c8` verified the multi-account ledger and identified the combined pending/active finalization label, now made explicit. These reviews did not independently rerun the full campaigns.

**Things that don't make sense:** A receiver that both refuses ETH and cannot authorize another destination still cannot collect; a perpetual pending setup with an absent issuer has no deadline cleanup; the no-demand expiry finalizer needs someone willing to pay gas. Issuer-only residual recovery is an address rule and does not track who controls an issuer contract. These require deployment policy or new participant-right decisions if they must be eliminated.

Remaining before a real deployment: independent human security and economic review, live gas and user-margin checks, a real-transaction rehearsal of the redesigned deployment and both rights lifecycles, a current-block fork check, a canary plan and explicit owner authority for any broadcast. The existing `script/rehearse.sh` covers the historical order lifecycle only. No arbitrary handler or external NFT/target is certified by these tests.

## Historical order-only state and evidence

Experimental. The core was merged to `main` on 2026-11-06 (PR #2). PR #3 added the NFT trading handlers and, after a simplification review on 2026-11-10, cut the repository down to the supported release (DECISIONS D301 to D304). PR #4 adds the deployment scripts and developer documentation. **Not audited. Not deployed to mainnet.** No mainnet transaction or paid service has been used.

**Sepolia:** the current release is deployed and verified (2026-11-16): `Market` `0x7c91…1FD4`, `FeeConfig` `0x9A18…06fF` (admin `0xCB43…17F9`, recipient `0xD4ba…7e72`, 1%), `NFTSale` `0xfEf3…a2c8`, `NFTBid` `0x8dbB…017E`, read back after deployment and exercised on a fork pinned after it (`test/fork/SepoliaLive.t.sol`, 7 tests). The admin is the deployer keystore key, by the owner's decision not to use a Safe (residual risk 23). The arena reran onchain against these contracts on 2026-11-16 (all 17 attacks refused, every payout and the 1% fees reconciled to the wei); the lifecycle below ran against the superseded 2026-11-10 contracts and was not rerun. Otherwise the supported release and the PaintAction example are deployed and verified on Sepolia (2026-11-10, from `main` at `865829a`, signer `ripe0x` = `0xCB43…17F9`), and the full lifecycle ran with real transactions: a fixed sale with royalty, a falling sale cancelled and recovered, a persistent rising bid filled twice, topped up, cancelled and recovered, and a PaintAction repaint. On 2026-11-10 and 11 an arena (`script/Arena.s.sol`) traded between separate seller, bidder, holder and royalty contracts, matched a falling sale into a rising bid through an independent matcher, and ran 17 attacks against the live contracts; all were refused and every ETH flow reconciled. Every transaction was dry-run first and read back after. An earlier candidate deployed on 2026-11-06 left `Market`, the implementation and `FillVerifier` (reused) and seven obsolete contracts. Record: [DEPLOYMENT.md](DEPLOYMENT.md#deployment-record).

| Contract | Kind | State |
| --- | --- | --- |
| `Market`, `Order` (`src/`) | Core | `Order` unchanged since PR #2. `Market` records each order's creation time (`createdAt`, D306, 2026-11-16), a recorded core change; this moved `Market`'s address; the new `Market` is deployed on Sepolia (2026-11-16) |
| `NFTSale`, `NFTBid`, `NFTTrade`, `HandlerBase`, `FeeConfig` (`handlers/`) | Supported NFT trading | Unit, fuzz, invariant, composition and mainnet fork tested. Both handlers authenticate their caller (S1, D302) and read the shared `FeeConfig` (D309) for a fee set per order at creation, up to 1%, settable within that cap by a `FeeConfig` admin that also sets a changeable recipient (D305, D307, D309, 2026-11-16); royalty capped at price less fee (D308). Deployed on Sepolia 2026-11-16 |
| `FillVerifier` (`periphery/`) | Optional periphery | Unchanged |
| `PaintAction`, `Artwork` (`examples/`) | Example, not supported for value | Unit tested; pays one payee (D303) |
| `DutchAuction`, `TokenExchange`, `AcquisitionBid`, strategies, `CapitalPool`, demo script | Removed (D301) | History at commit `4598764` |

## Evidence

Candidate: production code at commit `33a5c6d` (the next commit adds two `NFTBid` tests and this file). Toolchain: forge 1.8.1 (`982849d`), solc 0.8.30, EVM Prague, via-IR, 200 optimizer runs. Run 2026-11-10.

| Check | Command | Result |
| --- | --- | --- |
| Full suite | `CANDIDATE_RUN=1 forge test` | Exit 0. 167 passed, 0 failed, 19 suites, including the 14 mainnet fork tests. Fuzz 1,000 runs each. `test/NFTBid.t.sol` then 18 passed with the two added tests. |
| Invariants | `test/Invariant.t.sol` in the full suite | 6 invariants, 128 runs x 64 calls, 0 reverts. About 930 attacker calls and 914 owner attempts on active orders per campaign, none succeeded. |
| Deep invariants | `FOUNDRY_INVARIANT_RUNS=1000 FOUNDRY_INVARIANT_DEPTH=128 forge test --match-path test/Invariant.t.sol` | All 6 hold, 128,000 calls, 0 reverts. |
| Mainnet fork | `forge test --match-path "test/fork/*"` | 14 passed at block 26,357,000 (BAYC, Azuki, Moonbirds, Opepen, Chimpers, ENS, CryptoPunks); gas in `snapshots/NFTFork.json`. |
| Gas | `forge test --match-path test/Gas.t.sol --isolate` | `snapshots/GasTest.json`, table below. |
| Coverage | `CANDIDATE_RUN=1 forge coverage --ir-minimum --report summary --no-match-coverage 'test\|script\|lib' --no-match-path "test/fork/*"` | 90.1% lines (181/201), 90.5% statements, 90.7% branches (39/43), 100% functions over `src/`, `handlers/`, `periphery/`, `examples/`. Uncovered lines are mostly inline assembly, which `--ir-minimum` does not attribute. Approximate. |
| Sizes | `forge build --sizes` | Runtime bytes: `Order` 2,133, `Market` 1,359 (1,277 before the creation-time record, D306), `FeeConfig` 1,902 (new, D309), `NFTSale` 3,520, `NFTBid` 3,718 (smaller than the 4,345 and 4,613 of D307/D308 now the fee logic lives in `FeeConfig`), `FillVerifier` 1,058, `PaintAction` 1,168, `Artwork` 3,813. Each order clone 149. |
| Compiler and EVM | `forge build --use 0.8.28 --evm-version cancun src handlers periphery examples` | Compiles. |
| Static analysis | Slither 0.11.5, 101 detectors, `src/`, `handlers/`, `periphery/`, `examples/` compiled together | 21 results, none actionable. Triage below. |
| Independent review | AI agent on `69f2455` | Nothing above informational; 9 PoC tests, all refusals (SECURITY.md, fifth review). |
| Deployment gas | `forge script script/Deploy.s.sol --rpc-url https://mainnet.gateway.tenderly.co` (simulation) | Supported release 3,682,037 gas, against 6,704,108 for the previous script's eleven contracts (45% less). `examples()`: 424,083. |
| Mainnet fork rehearsal | `script/rehearse.sh https://mainnet.gateway.tenderly.co` | Chain 1 forked at block 26,386,482: Deploy, examples, Lifecycle (fixed sale with royalty, falling sale cancelled and recovered, persistent bid filled twice and topped up, PaintAction) and recover all succeed. |
| Sepolia fork rehearsal | `script/rehearse.sh` | Chain 11155111 forked at block 12,106,569: same, all succeed; `Market` and `FillVerifier` skipped as already deployed. |
| Sepolia deployment | `script/Deploy.s.sol`, `examples()`, `script/Lifecycle.s.sol`, `recover` from `main` | All 29 transactions succeeded; post-state read back (DEPLOYMENT.md). Contracts verified on Etherscan and Sourcify. |
| Sepolia arena | `script/Arena.s.sol` `setup`, `attack`, `settle`, `cleanup` from `main` at `9d0ebe9` | 29 transactions succeeded; 17 attacks refused with the intended errors; payouts sum to the 0.012 ETH the bid paid; all balances end at 0 (DEPLOYMENT.md, Arena). |
| Sepolia live fork | `forge test --match-path test/fork/SepoliaLive.t.sol` at `cd0d369` | 6 passed at block 12,107,304 against the handlers deployed before the fee. Removed with the fee change (their code no longer matches the source); to be rewritten against the redeployed handlers. |
| Fee (D305), superseded by the row below | `forge test --match-path` each of `test/Fee.t.sol`, `NFTSale`, `NFTBid`, `Compose`, `SharedHandler`, `Invariant`, `Eip7702Filler`, `review/*`, and `test/fork/NFTFork.t.sol --isolate` | Evidence for the earlier fixed 0.5% fee (commit `9739154`). All passed on 2026-11-16. `Fee.t.sol` 9 tests: exact split at 1 ETH with 5% royalty (seller 0.945, royalty 0.05, fee 0.005), seller minimum net of fee, royalty above 99.5% refused, refusing fee recipient blocks fills but not recovery, fee recipient cannot reenter, prices under 200 wei pay no fee. The split, the royalty-above-price behaviour and the 200 wei threshold have since changed (D307, D308); see the row below. |
| Settable fee and royalty cap (D306 to D308) | `forge test --match-path` each of `test/Fee.t.sol`, `NFTSale`, `NFTBid`, `Compose`, `SharedHandler`, `Invariant`, `Eip7702Filler`, `Core`, `Clone`, `PaintAction`, `FillVerifier`, `NewOrderType`, `review/*`, `test/fork/NFTFork.t.sol --isolate`, and `test/Gas.t.sol --isolate` | All pass on 2026-11-16 at commit `0a3064a` (binary-search lookup; fee, invariant, sale, bid, gas and fork files rerun after it). Per file: Fee 15, NFTSale 24, NFTBid 18, Compose 6, SharedHandler 5, Invariant (with `setFee` in the fuzz driver: 128 runs, 8,192 calls, 810 `setFee` calls, 0 reverts), Eip7702Filler 4, Core 32, Clone 10, PaintAction 11, FillVerifier 10, NewOrderType 1, `review/*` all pass, mainnet fork 14 (`--isolate`), Gas 6 (`--isolate`). Example split at 1 ETH, 5% royalty, 1% fee: buyer 1, royalty 0.05, fee 0.01, seller 0.94; at 100% royalty: royalty 0.99, fee 0.01, seller 0. Prices under 100 wei pay no fee. Independent AI review of `a867d55` (not an audit): no money or authority defect; its unbounded-scan note was fixed by `0a3064a`, and its doc notes by this revision. **The whole suite (`CANDIDATE_RUN=1 forge test`) was not run at this commit.** |
| Shared `FeeConfig` (D309) | `forge test --match-path` each of `test/Fee.t.sol`, `NFTSale`, `NFTBid`, `Compose`, `SharedHandler`, `Invariant`, `Eip7702Filler`, `Core`, `Clone`, `PaintAction`, `FillVerifier`, `NewOrderType`, `review/*`, `test/fork/NFTFork.t.sol --isolate`, and `test/Gas.t.sol --isolate` | All pass on 2026-11-16 at commit `fc179ad` (fee terms moved to `FeeConfig` with a separate admin and changeable recipient in `bb635b5`; two-step admin handoff in `efeafeb`). Per file: Fee 19 (adds admin-only setters, a recipient change applying to old orders, two-step admin handoff and a withdrawn offer, a refusing recipient being replaceable, and owner recovery while the recipient refuses), NFTSale 24, NFTBid 18, Compose 6, SharedHandler 5, Invariant (fuzz driver now calls `setFee` 736 times and `setRecipient` 691 times; fees checked against the sum of both recipients), Eip7702Filler 4, Core 32, Clone 10, PaintAction 11, FillVerifier 10, NewOrderType 1, `review/*` all pass, mainnet fork 14 (`--isolate`), Gas 6 (`--isolate`). Independent AI review of `bb635b5` (not an audit): no money or authority defect; its one-step-handoff note was fixed in `efeafeb`, and its EOA-admin note is the owner's call (SECURITY.md, 23). **The whole suite (`CANDIDATE_RUN=1 forge test`) was not run at this commit.** |
| Sepolia fee release (2026-11-16) | Broadcast by the owner (`script/Deploy.s.sol`, `ripe0x`); readback with `cast`; `forge test --match-path test/fork/SepoliaLive.t.sol` (fork pinned at block 12,150,234) | 4 transactions succeeded; addresses, sizes and `FeeConfig` settings read back as planned; verified on Etherscan and Sourcify (DEPLOYMENT.md). Live fork: 7 of 7 pass: bytecode matches this build, fee terms, the admin's rate cut binding only later orders and a recipient change binding every fill (1 ETH sales: 0.01 and 0.005 to the new recipient), the arena end to end (every wei returned except 0.000133333333333332 ETH of fees, exactly 1% of its three trades), a royalty receiver refused re-entry, an EIP-7702 wallet buying with `FillVerifier` (seller 0.094, royalty 0.005, fee 0.001), and 64 fuzzed sales conserving ETH. The arena then ran onchain against these contracts (id 2, 31 transactions, all 17 attacks refused, fees 0.000133133333333333 ETH to the recipient, every arena balance 0; DEPLOYMENT.md). The lifecycle script was not rerun |
| Remappings | `forge script script/Deploy.s.sol` with and without OpenZeppelin's nested submodules | Same addresses after `auto_detect_remappings = false` (PR #6); before, a recursive checkout compiled to different addresses. |
| Idempotence | `Deploy.s.sol` broadcast twice to a local mainnet fork | Second run: "No transactions to broadcast". |
| S1 regression | `forge test --match-path test/review/SaleEventPoC.t.sol` | 2 passed; both emitted a false `Sold` before the fix. |

Slither triage. `arbitrary-send-eth` (`Order.execute`): authorized by the lifecycle rules. `arbitrary-send-erc20` (`NFTBid._transfer`): `from` is the authenticated filler. `locked-ether` (`Market`): `create` forwards its ETH into the new order. `reentrancy-no-eth`, `reentrancy-events` (`Order.fill`, both handlers): reentry into the same order is refused by `filling`; events after calls only affect log order. `timestamp`: price schedules are time based by design. `missing-zero-check` (`execute` target): the caller's choice. `assembly`, `low-level-calls`: reviewed (`_arg`, `_isOrder`, `execute`'s revert bubbling, `FillVerifier`'s transient storage).

### Gas

Whole-transaction gas, isolated runs, local mocks (`snapshots/GasTest.json`). Real collections: [NFT_TRADING.md](NFT_TRADING.md#gas).

| Operation | Gas |
| --- | --- |
| Create: NFTSale order | 117,318 |
| Create: NFTBid order, funded | 117,709 |
| Fill: NFTSale, fixed price, no royalty, exact payment | 143,176 |
| Fill: NFTSale, fixed price, no royalty, after one rate change | 150,995 |
| Fill: NFTSale, falling price, royalty, refund | 195,129 |
| Fill: NFTBid, rising collection bid, royalty | 186,861 |
| Fill: NFTBid, last fill closes | 146,770 |
| Fill: PaintAction, paint + resign + close | 109,600 |
| Owner closes | 47,129 |
| Owner withdraws an NFT after closing | 64,080 |

The fill authentication added to `NFTSale` (S1) costs about 2,500 gas per sale fill on the fork. The fee (D305, D307) adds about 12,000 per fill when the recipient already exists, 25,000 more if it does not; moving the fee terms into the shared `FeeConfig` (D309) adds about 5,100 more per fill than the per-handler rate of the previous revision (an external call and its cold storage reads). Recording the creation time (D306) adds about 22,200 to each create (one cold `SSTORE`). Once the rate has been changed, each fill looks up its order's creation time and searches the rate history by binary search: the fixed sale costs 150,995 after one rate change against 143,176 before any.

## Historical release limitations

1. No human audit. AI reviews and Slither only (SECURITY.md).
2. Fork tests impersonate holders; real wallet software and EIP-7702 delegates other than the one Opepen holder's were not exercised.
3. Gas figures are local and fork measurements; real costs depend on calldata, warm or cold accounts and gas price.
4. The full suite ran only on solc 0.8.30 for Prague; 0.8.28 for Cancun was compiled, not tested.
5. Sepolia runs used contracts controlled by one signer and test collections; no third-party wallets, independent fillers or real collections on a public chain.

The historical list above does not establish readiness for the right-enabled candidate. Its remaining checks are listed in the current candidate section at the top of this page.
