# Market local measurements

These figures describe the first canonical Market release candidate, `1.0.0`, at source `fb6783ecb1b0fc568d6c98f6e493284a2fa8876b`. They were recorded on December 9, 2026 with Solidity 0.8.30, Prague EVM, optimizer 200, via IR and Foundry 1.10.1. All artifacts come from the same complete build with dynamic test linking disabled. [STATUS.md](STATUS.md) records the verification scope.

The [preceding frozen measurements](https://github.com/ripe0x/market/blob/83fc7f734a6f1cd9e07904e08242a876c736fbcc/docs/market/MEASUREMENTS.md) belong to the earlier source. Their sizes, addresses and runtime hashes must not be combined with this candidate's results.

## Contract sizes

Creation bytecode excludes appended constructor arguments. The last column includes those arguments for the documented graph or optional module. Script harnesses and test fixtures are not deployment targets. `NFTBidAction`, `ScoreRenderer` and `ReservedSwitchboard` are included in artifact verification but are not deployed by the default script.

| Contract | Runtime bytes | Creation bytecode bytes | Initcode including arguments |
| --- | ---: | ---: | ---: |
| `Market` | 21,994 | 47,340 | 47,372 |
| `ActionAccount` | 15,703 | 15,993 | 16,057 |
| `OfferAccount` | 7,519 | 7,753 | 7,817 |
| `PayoutRelay` | 325 | 351 | 351 |
| `NFTDeliveryAction` | 12,276 | 12,801 | 12,897 |
| `NFTBidAction` | 14,107 | 14,646 | 14,742 |
| `NFTBidOffer` | 13,078 | 13,620 | 13,716 |
| `ReservedAction` | 11,132 | 11,299 | 11,331 |
| `ActionsRenderer` | 6,069 | 6,225 | 6,257 |
| `RepriseRenderer` | 18,292 | 18,318 | 18,318 |
| `ScoreRenderer` | 8,787 | 8,813 | 8,813 |
| `ReservedSwitchboard` | 3,873 | 3,899 | 3,899 |

Every listed runtime fits 24,576 bytes and every listed initcode fits 49,152 bytes. Market has 2,582 bytes of runtime headroom and 1,780 bytes of initcode headroom including its constructor argument. Both account implementations contain zero executable `DELEGATECALL` or `SELFDESTRUCT` after excluding compiler metadata and PUSH data.

The authoritative build uses `forge build --force --build-info --sizes --no-dynamic-test-linking` with the pinned compiler. The [complete inventory](verification/rights-offers/release-build.json) ties compiler input and artifact hashes to the frozen source. It contains 200 repository and dependency sources and exactly 200 compiler inputs, with no source edits or generated helpers in this run. Select artifacts by full source and contract, such as `contracts/Market.sol:Market`, because historical contracts share some names. Do not combine an incremental build's sizes with another build's addresses or runtime hashes.

## Reprise metadata measurements

The [metadata regression](../../test/market/RepriseMetadata.t.sol) creates 24 actual NFT delivery accounts and cools the dependencies before each measurement. It compares Market's exact ABI response with the direct adapter response and decodes the image against Reprise output for the account address. Structural fallback cannot satisfy that comparison. This sample measures delivery right accounts; it is not a separate sample of offer receipts.

| Measurement across 24 accounts | Maximum |
| --- | ---: |
| Adapter call, including caller overhead | 3,159,444 gas |
| Market token URI call, including caller overhead | 3,182,885 gas |
| ABI response length | 5,792 bytes |

Direct rendering is limited to 8,000,000 gas in the test, and Market has a 9,200,000 gas outer allowance. Production limits remain 8,000,000 child gas, a 1,000,000 processing and fallback reserve, and 196,608 response bytes. These sample maxima do not establish a worst case across every address or every RPC call limit.

The unchanged [Reprise grammar](../../reprise/MAPPING.md) bounds SVG output to 21,504 bytes. Recalculating the full response for the current longest name, the current longest lifecycle description of 176 bytes, a conservative ten byte status string, both Base64 encodings and ABI padding gives at most 39,264 response bytes. The [bound calculation](verification/rights-offers/metadata-bound.json) records its inputs. This is a size bound, separate from the measured gas sample. The artwork source, mapping and original handoffs remain unchanged.

## Operation execution gas

The [measurement harness](../../script/market/Measure.s.sol) uses the same complete build. It resolves dependency addresses before cooling relevant accesses, uses actual NFT modules with a 100 bps fee and 500 bps collection royalty, and verifies balances, ownership and liabilities. Values include harness dispatch overhead, exclude transaction intrinsic and calldata gas, and are before refunds. They are local execution measurements, not wallet cost estimates or a cross-version savings claim.

| Operation | Gas |
| --- | ---: |
| Create NFT delivery, 64 byte config | 467,312 |
| Set native ask | 211,733 |
| Discover delivery from NFT custody | 30,857 |
| Quote native ownership sale with royalty and custody | 84,452 |
| Native purchase with royalty and custody | 300,316 |
| Execute NFT delivery and complete | 208,857 |
| Withdraw credit through relay | 59,698 |
| Create and list NFT delivery | 624,513 |
| Native purchase and execute with royalty | 427,388 |
| Cancel and burn | 160,862 |
| Terminal NFT cleanup | 134,438 |
| Create ordinary funded NFT bid, 256 byte config | 450,067 |
| Quote ordinary bid fill with royalty | 48,343 |
| Partial ordinary bid fill with royalty | 248,837 |
| Query a full 64 candidate bid page | 190,533 |
| Recover terminal unallocated ETH | 54,177 |
| Quote eight distinct nonzero payouts | 73,962 |
| Purchase with eight distinct nonzero payouts | 412,881 |
| Create a generic action with 4 KiB config | 1,265,893 |

The ordinary bid measurements use `NFTBidOffer`. The optional transferable `NFTBidAction` has different ownership semantics and is not measured by this script. The eight payout case verifies every credited destination, seller base proceeds, aggregate liabilities and resulting ownership under the 500,000 gas policy allowance. The 4 KiB case verifies the complete immutable configuration by hash after activation. Larger configurations cost more to embed; the core makes no constant creation cost claim.

The full measurement harness used 51,478,987 gas including local deployments and setup. It has no broadcast path and is not a production contract. The separate local NFT lifecycle simulation used 15,227,596 gas including setup. The local default deployment simulation used 24,513,246 gas across its contract graph. None of these totals describes a single public transaction.

## Read budget checks

The maximum accepted renderer result is 196,608 ABI bytes. The existing boundary regression and a cold 8 KiB activation terms fallback check pass with the current lifecycle descriptions and unchanged processing reserve.

Bounded royalty tests cover a valid collection read near the 200,000 gas limit and an above limit case. Delivery ownership pricing, the core's separate royalty advertisement and external ERC721 bid quotation and fills preserve their stated success or explicit failure behavior. A failed settlement reverts its ownership, capital, credits and capacity effects atomically.

Both NFT bid modules and NFT delivery share the same economic library, including the 200,000 gas allowance for accepted collection royalty reads. Market retains a separate 500,000 gas allowance for querying its bound module's ownership royalty. Completed receipt royalty queries return zero before a module call.
