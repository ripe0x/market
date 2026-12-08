# Audit B economic discovery (Phase 1, independent)

Target: `20d3b62214698c9b5520822f26e4a5efb6b6a31c`, branch `codex/full-audit-2026-12-b`, worktree `/Users/dd/CascadeProjects/market-audit-2026-12-b`. Scope: economic destinations and incentives in Market, Order, Actions, ExchangeAction, ReservedAction, Artwork and Scores. No target source changes. Discovery inputs were the source, OWNER-REQUIREMENTS, SPEC, ACTIONS, the verified pre-D521 decisions extract and the supplied audit/holistic standards. Did not read D521 or earlier audit material. Local test file: `test/audit-b/economic_flows.t.sol`.

## Runtime and evidence

- Before target-source reading: `forge --version` = 1.8.1, commit `982849d3140c01fd3b72905759581a132df7aa98`; `forge test --match-path test/Smoke.t.sol --cache-path /tmp/market-b-economic-clean-cache --out /tmp/market-b-economic-clean-out` exited 0, 1 passed. Pinned Git revision verified by `git rev-parse HEAD`.
- Build after economic test additions: `forge build --skip test/audit-b/technical_composition.t.sol --cache-path /tmp/market-b-economic-clean-cache --out /tmp/market-b-economic-clean-out` exited 0. `--skip` avoids recompiling another lane's in-progress test. Earlier full worktree build exited 0 after the test's one explicit-cast compile repair. Forge printed dependency lock warnings (forge-std/OpenZeppelin absent from foundry.lock); it did not report a compile error.
- Initial economic batch: `forge test --match-path 'test/audit-b/economic_*.t.sol' --cache-path /tmp/market-b-economic-clean-cache --out /tmp/market-b-economic-clean-out -vv` exited 0, 3/3 passed. After adding discovered gap cases, same command exited 0, 6/6 passed. New material counterexample tests were then compiled and run with `--match-test 'test_salePreFundingMovesToBuyerResidual|test_unrelatedNftSentToSaleOrderHasNoReleasePath'`, exited 0, 2/2. New dependency-paused tests compiled and run with `--match-test 'test_feeRecipientPaused_saleCanCancelRecoverNft|test_artworkArtistRefusesEth_targetValueAccumulates'`, exited 0, 2/2. All use the same isolated cache and output. No full suite, fork, public RPC or broadcast.
- Follow-up: `forge build --skip test/audit-b/technical_composition.t.sol --cache-path /tmp/market-b-economic-clean-cache --out /tmp/market-b-economic-clean-out` exited 0. `forge test --match-path 'test/audit-b/economic_*.t.sol' --match-test 'test_collectionBidHundredFills_partialAndComplete|test_nestedSale_premiumRoyaltyAndUnderlyingClaim' --cache-path /tmp/market-b-economic-clean-cache --out /tmp/market-b-economic-clean-out -vv` exited 1: 100-fill case passed, nested case failed with `ERC721InvalidApprover(test contract)`. Cause was a one-call `vm.prank(SELLER)` consumed by the preceding external `market.actions()` view in the test expression. Stored the Actions address before `vm.prank`, swept this file for the same pattern, rebuilt with the same command (exit 0), then reran only `test_nestedSale_premiumRoyaltyAndUnderlyingClaim` with the same match path/cache/out (exit 0, 1/1). This was a harness setup error, not target behavior. Final all-economic integrated pass remains for the lead's audit verification.
- User-call gas follow-up: same focused build exited 0; `forge test --match-path 'test/audit-b/economic_*.t.sol' --match-test test_userCallGasProxiesAt20Gwei --cache-path /tmp/market-b-economic-clean-cache --out /tmp/market-b-economic-clean-out -vv` exited 0, 1/1. It measures immediate EVM gas spans around individual user calls in one local test at 10 gwei basefee / 20 gwei gas price. Values below are arithmetic gas-span proxies, not debits to prank wallets or included-transaction quotes.
- Local environment: `vm.warp(2_000_000_000)` (absolute); `vm.fee(10 gwei)` and `vm.txGasPrice(20 gwei)` in setup. Actual fee and royalty payee `receive()` callbacks assert both values *inside a state-changing ETH transfer*. The NFT collection is a real ERC721 with adversarial ERC2981 answers (0%, 5%, 10%, 200%), not a replacement for a trusted protocol party. External actor wallet funding uses `vm.deal`. Foundry prank actors are not charged transaction gas, so buyer net-balance assertions exclude gas. No live-chain facts or runtime gas expense are claimed.

## Rights and buckets

| Actor/bucket | Asset or authority | Inflow; outflow; final claimant |
| --- | --- | --- |
| Market | Registry only; no ETH | `create` forwards all `msg.value` to the new order. Observed Market balance 0. |
| Sale order | One configured ERC721, free ETH, Actions token authority | Configured NFT pulled from issuer at activation; owner may sell its Actions token or claim NFT. BuyAndClaim pays the seller/royalty/fee, moves Actions token and NFT to buyer, then buyer becomes residual. Cancel/expiry release only the configured NFT to terminal residual's recipient. Any free ETH at termination belongs to residual. Unrelated ERC721 has no generic exit. |
| Bid order | Free ETH and Actions token authority | Owner or any third party may deposit. Each fill pays seller, royalty and fee and transfers seller NFT directly to current order owner. Remainder stays free until owner cancels or order ends; terminal residual withdraws it. Depositor has no claim. |
| Order credit | ETH liability `creditOf`, included in `totalCredits` | ReservedAction credits the issuer if owner-only, otherwise the current owner, for `price-targetValue`. It reduces free balance. Anyone can `releaseCredit` to beneficiary; only beneficiary can redirect with `withdrawCredit`. Failed receiver restores credit. Terminal residual cannot withdraw encumbered ETH. |
| FeeConfig recipient | ETH per trade | Fee rate snapshot at activation, 0–1%; recipient mutable at execution. Fee is paid immediately from sale price/bid price. Refusal reverts entire trade; admin may change recipient. |
| ERC2981 receiver | ETH per trade | Royalty answer capped at `price-fee`, paid immediately. Seller's sale royalty cap and bid seller's `minProceeds` can refuse the fill. A rejecting receiver reverts. |
| Artwork | Reserved operation and target-value ETH | ReservedAction sends `targetValue` only on execution. `Artwork.withdraw()` sends its entire balance to immutable artist. If artist refuses ETH, value stays in Artwork without alternate destination. |
| Actions token | Live order control, executed record | Minted at activation, transferred by ERC721 or ExchangeAction. Cancel/expiry burns; execution keeps it as a transferable record with no residual authority. Actual residual is frozen at end. |
| Scores token | Per-address collectible, no financial claim | Ordinary subject or signed delegate mints; completed order's residual may mint its archive. Transferable, no fee, no burn, no ETH balance/claim over subject or Order. |

## One-screen scorecard

All numbers are local tests at timestamp 2,000,000,000, basefee 10 gwei and gas price 20 gwei. `P` excludes gas paid to a block producer. 1 ETH = 10^18 wei.

| Regime / round trip | Input | Destination and final state | Result |
| --- | ---: | --- | --- |
| Quiet sale | 1 ETH, fee 1%, royalty 5% | seller 0.94 ETH; creator 0.05; treasury 0.01; buyer gets NFT and executed record; order 0 | PASS, matrix |
| Boundaries | 1 wei / 99 wei; fee 1%; royalty 5% | fees 0 / 0 wei; royalties 0 / 4 wei; seller 1 / 95 wei | PASS, matrix |
| Maximum split | 100 ETH, fee 1%, collection asks 200% royalty | fee 1 ETH; royalty capped to 99 ETH; seller 0; buyer spends 100 ETH | PASS, matrix; only with seller cap 100% / min proceeds 0 |
| Zero fee / maximum royalty | 100 ETH, fee 0%, asks 200% | fee 0; royalty capped 100 ETH; seller 0 | PASS, matrix |
| Small sale | 0.001 ETH, fee 1%, royalty 5% | seller 0.00094; creator 0.00005; fee 0.00001 ETH | PASS, matrix |
| Token-only sale then claim | 1 ETH, 5% / 1% | same 0.94 / 0.05 / 0.01 ETH split; NFT stays in order then claimed by buyer; order 0 | PASS |
| Bid, one fill then cancellation | donor adds 100 ETH, P=1 ETH, 5% / 1% | NFT to bidder; seller 0.94, creator 0.05, fee 0.01; 99 ETH to bidder on cancel; donor recovers 0 | PASS; economic finding E1 |
| Collection bid, 100 fills | bidder funds 105 ETH; 100 × 1 ETH purchases; 5% / 1% | 100 NFTs to bidder; seller 94 ETH, creator 5, fee recipient 1; 5 ETH unencumbered after completion, withdrawn by bidder; credits always 0 | PASS; snapshots at fills 1, 50, 99, 100 |
| Zero demand / expiry | bid has 1 ETH bidder + 99 ETH donor | 100 ETH to bidder on expiry and withdrawal, 0 to donor | PASS; E1 |
| Pre-funded sale | donor adds 100 ETH, P=1 wei | seller 1 wei; buyer buys NFT for 1 wei and withdraws 100 ETH surplus; donor 0 | PASS; economic finding E2 |
| Sale cancellation | 100 ETH ask, no buyer | configured NFT returns to seller; order 0 | PASS |
| Reserved action | P=1 ETH, targetValue=0.001 ETH, owner-only | Artwork 0.001 until artist withdraw; issuer credit 0.999 until issuer redirects; both buckets end 0 | PASS |
| Reserved zero demand | P=100 ETH but no exercise | cancel/release clears reservation; art stays with original owner; 0 ETH moves | PASS |
| Dependency paused | fee receiver rejects ETH | sale rolls back, NFT remains; seller cancels/releases it; buyer and seller ETH unchanged | PASS |
| Artist refuses ETH | targetValue=1 ETH | exercise succeeds, Artwork holds 1 ETH; `withdraw` reverts; no alternate destination | PASS; economic finding E4 |
| Unrelated NFT deposit | third party safe-transfers token to sale order | named NFT returned after cancellation; unrelated NFT remains in terminal order | PASS; economic finding E3 |
| Scores | completed sale archive | residual mints archive for 0 ETH; later transfer of Score changes no Order residual | PASS |
| Nested sale | 1 ETH premium on Actions token owning a 3 ETH listed NFT | seller 0.94, creator 0.05, fee recipient 0.01 ETH; wrapper passes underlying Actions token to buyer, underlying claim passes NFT for 0 more ETH; both orders and credits 0 | PASS |

**User-call gas spans at 20 gwei (local arithmetic).** Each span surrounds the named call in a single Foundry test; fee and royalty callbacks assert the configured gas environment. Approvals, minting, separate transaction base charges, inclusion competition and real sender gas debits are excluded. Calls share warmed state, so these are neither comparable standalone transaction gas estimates nor guaranteed lower/upper bounds for mainnet.

| User call | Measured gas span | Span × 20 gwei |
| --- | ---: | ---: |
| List sale (`Market.create`, NFT pre-approved) | 338,369 | 0.00676738 ETH |
| Cancel live sale | 62,449 | 0.00124898 ETH |
| Release NFT after cancel | 105,024 | 0.00210048 ETH |
| Buy Actions token, retain backing | 248,010 | 0.00496020 ETH |
| Buy and claim in one call | 228,928 | 0.00457856 ETH |
| Create funded bid | 319,485 | 0.00638970 ETH |
| Accept bid (`Order.execute`) | 216,993 | 0.00433986 ETH |
| Claim backing as current sale owner | 124,100 | 0.00248200 ETH |

The eight measured spans sum to 1,643,358 gas and 0.03286716 ETH at 20 gwei. Buy and BuyAndClaim occur at different warm-state points, so their apparent ranking is a harness artifact, not a product gas conclusion. The 100-fill bid span proxy below averages 173,577 gas per fill and 0.0034715478 ETH per fill at 20 gwei; separate transactions would incur additional base charges and different cold-access costs.

## Economic findings, distinct from security findings

**E1, donor funding is an unrecoverable gift to bid owner.** `Order.receive` accepts ETH from anyone; no deposit ledger exists. `Order.withdrawSurplus` authorizes only the terminal residual. A donor's 100 ETH deposit funds a 1 ETH fill; 99 ETH goes to the bidder after cancellation and the donor cannot reclaim any. In the zero-demand/expiry case, the bidder receives all 100 ETH (including a 99 ETH donor top-up). This is consistent with current source/documented top-ups and the historical O6 owner-recovery rule, but participant messaging should explicitly say deposits irrevocably benefit the owner. Exact executable tests above. No repair proposed without owner economic choice.

**E2, pre-funded sale surplus passes to a buyer.** Any address may send ETH to a live sale order. At a 1 wei `BuyAndClaim`, `ExchangeAction._sell` moves the Actions token to the buyer before `Order._end` records the residual. It pays only the 1 wei price and leaves the prior 100 ETH untouched. Buyer then withdraws that 100 ETH as residual. A user mistaking a listing address for a bid/funding address can lose the whole amount to a buyer; seller's cancellation race determines who receives it. It also means historical O2's "order ends empty" is conditional on no prior free ETH. This is a destination/product-rule issue, not demonstrated unauthorized withdrawal: buyer is the valid terminal residual.

**E3, unrelated ERC721 transfer into an order is one-way.** `Order.onERC721Received` accepts any collection/token. `ExchangeAction.onRelease` transfers only the configured `nft/tokenId`, while `Order.call` is restricted to its action during execution/release. A 2-token test cancels and releases the configured token; the unrelated token remains owned by the terminal order; owner direct `Order.call` reverts. This is a source-path proof for the first-party ExchangeAction; no collection-level seizure or future action upgrade is assumed. D514's documentation explicitly warns that unknown assets may be unrecoverable, whereas old O6's unconditional "everything" is stale for this architecture. A wallet or indexer should not promise universal asset recovery.

**E4, Artwork artist receipt can trap execution revenue.** `Artwork.withdraw` sends the full balance to its immutable `artist` and reverts on refusal. An artist contract that rejects ETH can still mint an artwork and allow an exercised reservation; the target accumulates 1 ETH, but withdrawal reverts and no alternate recipient exists. This does not block the buyer's paid action, so the artist can lose its proceeds after successful execution. The artist address is issuer-chosen at Artwork deployment; its receiver behavior should be checked before relying on revenue.

## Ratchets and rules to challenge

- `Market.isOrder` only gains entries; `Order.state` moves Live to one terminal state; Actions on completed orders remain transferable records; Scores mint permanently and `Scores.nonces` only increase; reservation state moves None to Reserved to Consumed/Released and each executor address is single-use. `ExchangeAction.executions` increments up to `maxExecutions`. These cannot unwind. Ask the owner whether permanent Scores and one-use reservation executors are intended at launch scale; current source/decisions say yes, but numeric limits were not approved in the newer right brief.
- No minimum sale price. At 1 or 99 wei the 1% fee rounds to zero, so the protocol and seller may earn less than a single transaction's gas at 20 gwei. This is allowed by D415's explicit zero/one-wei economics; it is a user incentive concern, not an arithmetic defect. Foundry's prank-wallet balances do not include gas, so the tests do not establish net after-gas margin.
- A collection that asks 200% royalty receives at most `P-F`; seller gets zero only if it knowingly permits the 100% cap, or bid seller supplies minProceeds 0. The exchange's decision to pay royalties over seller proceeds is exposed by 100 ETH case (99 ETH creator, 1 ETH fee). This follows D308's owner choice, but creates a zero-proceeds listing configuration that deserves clear UI presentation.
- `feeBps` can move up or down within 0–1%; an order snapshots it on activation, while `recipient` can change before execution. Current owner requirements still include historical language about the rate at Market creation; D503/D516 in the verified pre-D521 record supersede that. Treat old O4/O9 gas and date terms as stale for this bytecode.
- There is no `Right` or `Rights` contract in this target. R11–R19 and O11–O19 are prospective direction in OWNER-REQUIREMENTS, not acceptance evidence for this specific deployed architecture. This source implements cancelable Orders and transferable Actions tokens. A right-holder cannot rely on the old noncancelable issuer/backing promise here.

## Bounds and gaps

- These local tests demonstrate exact named paths and prices, not all external ERC721 implementations, arbitrary callback interleavings, live collection royalty behavior, or real mainnet inclusion. No fork, live RPC, recent block, signed transaction, app preview, score marketplace or independent gas-cost debit was run. Deployment source-to-bytecode correspondence is unverified; no release-readiness claim.
- `vm.fee`/`vm.txGasPrice` and callback checks establish EVM fee environment only for nonzero payment callbacks. No one-wei callback fires, and Foundry does not deduct gas from prank actor balances; exact user after-gas economics remain a gap. Test gas totals include harness setup, so they are not transaction gas estimates.
- The 100-fill test measured `17,357,739` gas in the 100 immediate `Order.execute` call spans (average `173,577.39`), a local 20 gwei arithmetic proxy of `0.34715478 ETH` for those spans. The enclosing Foundry test used `23,982,000` gas including setup, 100 mints, approvals, assertions and recovery. These 100 calls share one test transaction's warmed state and exclude separate transaction base charges and actual actor gas debits. They cannot be read as a mainnet 100-transaction quote. All 100 royalty and fee payments reached callbacks asserting 10 gwei basefee and 20 gwei gas price.
- Third-party recipient refusing ETH was exercised for fee and Artwork artist; a separate royalty-refusal trace was not run in this lane. Code and existing non-audit tests suggest atomic rollback but do not count as this lane's direct evidence. Mutable external dependency pause, proxy action/target behavior and compositional callback paths remain open for the other lanes/lead.
- Score art rendering has no asset custody and was not analyzed for pixel parity. Score signature and authority security belongs to the technical lane; this lane checked only no ETH fee and archive's lack of residual rights.

## Things that don't make sense

1. **Confirmed:** A sale order accepts 100 ETH from anyone and hands it to a 1-wei buyer after completion. It is valid by current residual rules but unintuitive as a listing deposit destination (E2).
2. **Confirmed:** The core advertises ERC721 receipt support, while first-party sale recovery cannot return unrelated accepted tokens (E3).
3. **Question:** OWNER-REQUIREMENTS still carries historical O2/O4/O6/O9 wording alongside superseding decisions and prospective right outcomes. A launch scorecard needs one current approved numeric set for this candidate; old gas figures and unconditional recovery should not be reused.
4. **Question:** Zero/one-wei activity at 20 gwei has no fee revenue and likely has gas cost orders of magnitude larger than the traded amount. Exact included-transaction cost and UX policy remain unmeasured.
