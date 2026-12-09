> Historical development record. These names, measurements and pins belong to [snapshot 1cc4497](https://github.com/ripe0x/market/tree/1cc4497f1495b5a281e5c666cf327658210c951b). See [the canonical Market release](../../README.md) for current source and verification.

# V2 local measurements

Measured on 2026-12-08 with Solidity 0.8.30, Prague EVM, optimizer 200, via IR and Foundry 1.10.1. These figures describe the remediation candidate after a clean complete project build. [STATUS.md](https://github.com/ripe0x/market/blob/1cc4497f1495b5a281e5c666cf327658210c951b/docs/v2/STATUS.md) identifies the release evidence; earlier candidate measurements remain historical.

## Production contract sizes

Creation bytecode excludes appended constructor arguments. The final column includes those arguments for the documented graph. The script harnesses and test fixtures are not deployment targets. ScoreRenderer remains compatible and optional.

| Contract | Runtime bytes | Creation bytecode bytes | Initcode including arguments |
| --- | ---: | ---: | ---: |
| MarketV2 | 18,409 | 35,806 | 35,838 |
| ActionAccountV2 | 15,661 | 15,951 | 16,015 |
| PayoutRelay | 325 | 351 | 351 |
| NFTDeliveryAction | 12,159 | 12,684 | 12,780 |
| NFTBidAction | 14,115 | 14,654 | 14,750 |
| ReservedActionV2 | 10,917 | 11,084 | 11,116 |
| ActionsRendererV2 | 4,070 | 4,225 | 4,257 |
| RepriseRenderer | 18,860 | 18,886 | 18,886 |
| ScoreRenderer | 8,787 | 8,813 | 8,813 |

Every listed runtime fits 24,576 bytes and every listed initcode fits 49,152 bytes. The combined Market factory and ledger has 6,167 bytes of runtime headroom. The account implementation contains no DELEGATECALL or SELFDESTRUCT in its instruction stream after excluding compiler metadata and PUSH data.

The authoritative build uses `forge build --force --build-info` with the pinned compiler. The [build inventory](https://github.com/ripe0x/market/blob/1cc4497f1495b5a281e5c666cf327658210c951b/docs/v2/verification/release-build.json) records exact compiler input and artifact digests. It includes 182 repository sources plus two Foundry generated deployment helpers; Foundry preprocessing affects selected test sources. All production source inputs match the repository files. Do not combine sizes from incremental builds with this release's addresses or runtime hashes. Unchanged artwork source alone does not identify the complete compiler input.

## Reprise metadata measurements

The metadata regression creates 24 actual NFT delivery accounts and cools the dependencies before each measurement. It compares Market's exact ABI response with the direct adapter response and decodes the image against Reprise output for the account address. Structural fallback cannot satisfy that comparison.

| Measurement across 24 accounts | Maximum |
| --- | ---: |
| Adapter call, including caller overhead | 3,154,131 gas |
| Market token URI call, including caller overhead | 3,177,951 gas |
| ABI response length | 5,792 bytes |

Direct rendering is limited to 8,000,000 gas in the test, and Market has a 9,200,000 gas outer allowance. Production limits remain 8,000,000 child gas, a 1,000,000 processing and fallback reserve, and 196,608 response bytes. These sample maxima do not establish a worst case across every address or every RPC call limit.

The Reprise grammar bounds SVG output to 21,504 bytes. Combining that with the longest current lifecycle description, a conservative ten byte status string, both Base64 encodings and ABI padding gives at most 39,264 response bytes. The art source, mapping and original handoffs remain unchanged; lifecycle descriptions account for the metadata text change.

## Operation execution gas

Run `forge script script/v2/MeasureV2.s.sol:MeasureV2` against the same complete build. The harness cools relevant accesses, uses actual NFT modules with a 100 bps fee and 500 bps collection royalty, and verifies balances, ownership and liabilities. Values include harness dispatch overhead, exclude transaction intrinsic and calldata gas, and are before refunds. They are local execution measurements rather than wallet cost estimates.

| Operation | Gas |
| --- | ---: |
| Create NFT delivery, 64 byte config | 464,329 |
| Set native ask | 211,694 |
| Discover delivery from NFT custody | 30,857 |
| Quote native ownership sale with royalty and custody | 84,377 |
| Native purchase with royalty and custody | 297,573 |
| Execute NFT delivery and complete | 208,608 |
| Withdraw credit through relay | 59,698 |
| Create and list NFT delivery | 621,452 |
| Native purchase and execute with royalty | 424,384 |
| Cancel and burn | 158,017 |
| Terminal NFT cleanup | 134,438 |
| Create funded NFT bid, 256 byte config | 583,541 |
| Quote funded bid execution with royalty | 54,107 |
| Partial bid fill with royalty | 279,991 |
| Query a full 64 candidate bid page | 190,511 |
| Recover terminal unallocated ETH | 56,691 |
| Quote eight distinct nonzero payouts | 73,884 |
| Purchase with eight distinct nonzero payouts | 410,123 |
| Create a generic action with 4 KiB config | 1,245,810 |

The eight payout case verifies every credited destination, seller base proceeds, aggregate liabilities and resulting ownership under the 500,000 gas policy allowance. The 4 KiB case verifies the complete immutable configuration by hash after activation. Larger configurations cost more to embed; the core makes no constant creation cost claim.

The full measurement harness used 56,720,201 gas including local deployments and setup. It has no broadcast path and is not a production contract. The separate local NFT lifecycle simulation used 12,737,036 gas including its setup.

## Read budget checks

The maximum accepted renderer result is 196,608 ABI bytes. The existing boundary regression and a cold 8 KiB activation terms fallback check pass with the current lifecycle descriptions and unchanged processing reserve.

Bounded royalty tests cover a valid collection read near the 200,000 gas limit and an above-limit case. Delivery ownership pricing, the core's separate royalty advertisement and external ERC721 bid quotation and fills preserve their stated success or explicit failure behavior. Failure leaves ownership, capital, credits, capacity and the current offer unchanged.

NFT modules now use the same 200,000 gas allowance for accepted collection royalty reads. The obsolete special allowance for live action bids has been removed with that unsupported criterion. Market retains a separate 500,000 gas allowance for querying its bound module. Completed receipt royalty queries return zero before a module call.
