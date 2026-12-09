> Historical reference: this document describes the earlier implementation. The canonical Market release and its current verification are documented in [docs/market](market/README.md). Addresses and verification records below retain their original scope.

# Release outcomes and scorecard (protocol `a8d925b`)

**Status: outcomes O1 to O9 and the 0.05 ETH canary cap approved by the owner on 2026-12-07 ("Approve as written"). The owner accepted the stated reasons for the values that only increase the same day ("Accept those reasons").** It covers the code deployed on Sepolia on 2026-12-07 (`main` `f5ccdcd`, source identical to `a8d925b`): sales that sell the order's Actions token (D516), executed records (D517), Scores (D518 to D520) and the audit fixes (D521 to D524). The 2026-11-25 draft described covered purchases, which D516 removed. Amounts in the Sepolia column are test amounts, not launch settings.

## Proposed outcomes

| # | Outcome (where assets end up) | Number |
| --- | --- | --- |
| O1 | A sale buyer pays the asking price, at most their `maxPrice`; anything sent above it returns to them in the same transaction. The owner of the order's Actions token at the sale receives `price - fee - royalty`. | Fee at most 1% (100 bps); 0 wei of overpayment kept. |
| O2 | A royalty never exceeds `price - fee` nor the asking price's `maxRoyaltyBps`. Reselling a sale order's Actions token pays the royalty of the NFT that order holds, on the resale price. | Seller receives at least `price * (10000 - feeBps - maxRoyaltyBps) / 10000`. |
| O3 | A bid pays the seller at least their `minProceeds` and delivers the NFT to the bid order's owner. The bidder's unspent deposit is withdrawable after cancel or expiry. | 100% of free balance recoverable by the residual. |
| O4 | The owner of a sale order's Actions token can always get the NFT out: `Claim` while live, `release` after cancel or expiry, and a nested sale's release finalizes and releases the expired inner order. | 100% of escrowed NFTs recoverable. |
| O5 | A reserved action takes exactly `price`, sends `targetValue` to the target and credits `price - targetValue` to the side that did not execute; no fee. | 0 wei fee; 100% of the credit withdrawable. |
| O6 | ETH sent into an order that holds nothing more follows its Actions token: the owner at the order's end is the residual, and a wrapper order forwards it with `forwardSurplus` (D524). | 100% recoverable by whoever owns the token at the end. |
| O7 | The fee of a live order never changes. The fee admin can set only the rate (at most 1%, applies to later activations) and the recipient (later executions), and hand over the admin role. The metadata admin can change only how Actions tokens look, until it freezes. No one moves an order's assets except through its bound action. | Max fee 100 bps; fee admin powers: 2 plus handover; metadata admin: presentation only. |
| O8 | No ETH is stranded: every order keeps `balance >= totalCredits`, and every credit is withdrawable by its beneficiary in every terminal state. | 0 wei shortfall. |
| O9 | Market, Actions, ExchangeAction, ReservedAction and Scores hold no user ETH between transactions. Scores charges nothing and has no admin. | 0 wei. |

## Scorecard

| # | Tests on this code | Deep invariant (1,000 × 128, 2026-12-07) | Mainnet fork | Sepolia, real transactions (2026-12-07) | Mainnet canary |
| --- | --- | --- | --- | --- | --- |
| O1 | Pass (`Exchange`, `ActionsTokenSales`) | Pass | Pass | 0.01 ETH sale with 5% royalty: buyer sent 0.011, refunded 0.001; fee 0.0001, royalty 0.0005, seller 0.0094. Ask at 0.004: fee 0.00004, seller 0.00396 | Pending |
| O2 | Pass, incl. royalty capped at `price - fee` and nested royalty (D521) | Pass | Pass (BAYC, Azuki, Opepen, Moonbirds, Chimpers) | Actions token resold at 0.002: royalty 0.0001 (5% of 0.002), fee 0.00002, seller 0.00188 | Pending |
| O3 | Pass (`Exchange`, `BidApproval`) | Pass | Pass | Bid of 0.004 filled twice at 0.002: seller 0.00198 each, fee 0.00002 each, bid left with 0 | Pending |
| O4 | Pass (`ActionsTokenSales`, `D522`, `D523`) | Pass | n/a | Claim after Buy delivered TestNFT #3; cancel and release returned #4; expiry release returned #5; nested release returned #6 | Pending |
| O5 | Pass (`Reserved`) | Pass | n/a | 0.003 paid: 0.001 to Artwork, 0.002 credited and withdrawn, 0 fee | Pending |
| O6 | Pass (`D523`, `audit-b3`) | Pass | n/a | 0.001 sent to an inner order went to the outer order and was withdrawn by its owner | Pending |
| O7 | Pass (`Core`, `Exchange`, `Metadata`, review PoCs) | Pass | n/a | FeeConfig 100 bps, admin `0xCB43…17F9`; metadata admin set the renderer | Pending |
| O8 | Pass (`Credits`) | Pass | n/a | All 10 orders hold 0 ETH at the end | Pending |
| O9 | Pass | Pass | n/a | Market, Actions, ExchangeAction, ReservedAction hold 0; fee recipient +0.0002 exactly | Pending |

"Tests on this code": `CANDIDATE_RUN=1 forge test` passed on D523 (434 passed, 0 failed, including 13 mainnet fork tests); D524 changed only a comment. Deep invariant: `FOUNDRY_PROFILE=invariant CANDIDATE_RUN=1 forge test --match-path test/Invariant.t.sol` at `bcd787c` (contract source identical to `a8d925b`): exit 0, 1,000 runs × 128 calls with `fail_on_revert = true`, 0 reverts, 140 s. Its handler creates sales, bids, reserved orders and listings and drives BuyAndClaim, Claim, bid fills, transfers, cancel, expiry, release, credits, surplus and fee changes; it does not drive `Buy` alone, `setAsk`, nested sales or `forwardSurplus`, which the focused tests cover.

## Values that only increase

Owner, 2026-12-07, accepted these reasons:

1. `Market.isOrder` entries are permanent (provenance; Scores refuses orders by it).
2. `ExchangeAction` bid execution counts only increase (no fill past `maxExecutions`).
3. Reservation records are permanent per executor address (each reservation is used once).
4. Burned Actions token ids are never reused (each order address is created once).
5. Scores tokens are never burned, and each executed order's archive Score mints once.
6. `ActionsMetadata.freeze()` is permanent.

## Proposed canary

After a mainnet deploy, rerun `script/SepoliaLifecycle.s.sol` on mainnet from the deploy signer without the Artwork step, with throwaway test collections. That moves about 0.03 ETH through orders and returns all of it except the 1% fee to the fee recipient, plus gas. Proposed cap: **0.05 ETH moved through orders**. Needs the owner's number and a separate broadcast approval.

## Gaps

- No launch-scale amounts measured (for example a 100 ETH sale or a 1,000-item collection bid).
- No independent human audit. Audits A and B and their retests were run by AI agents (`docs/audits/`). The owner accepted launching without one on 2026-12-07 ("1-3 is fine", in answer to the open items: these reasons, launching without a human audit, the mainnet dry run).
- Sepolia contracts are not verified on Etherscan.
- The web client has not run a real wallet flow against Sepolia; its hosting still selects an older release.
- Sepolia prices contract creation about 5 times Forge's model; mainnet deploy gas comes from the mainnet dry run.
- The core has no caps or pause; a canary limits only the owner's own usage.
