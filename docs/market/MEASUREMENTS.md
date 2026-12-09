# Market local measurements

Measured for the first canonical Market release candidate, `1.0.0`, with Solidity 0.8.30, Prague EVM, optimizer 200, via IR and Foundry 1.10.1. These figures come from one clean complete project build. [STATUS.md](STATUS.md) identifies the verification record; [earlier measurements](history/precanonical/MEASUREMENTS.md) retain their original development scope.

## Production contract sizes

Creation bytecode excludes appended constructor arguments. The last column includes those arguments for the documented graph. Script harnesses and test fixtures are not deployment targets. `ScoreRenderer` remains compatible and optional.

| Contract | Runtime bytes | Creation bytecode bytes | Initcode including arguments |
| --- | ---: | ---: | ---: |
| `Market` | 18,579 | 35,991 | 36,023 |
| `ActionAccount` | 15,655 | 15,945 | 16,009 |
| `PayoutRelay` | 325 | 351 | 351 |
| `NFTDeliveryAction` | 12,159 | 12,684 | 12,780 |
| `NFTBidAction` | 14,112 | 14,651 | 14,747 |
| `ReservedAction` | 11,132 | 11,299 | 11,331 |
| `ActionsRenderer` | 4,070 | 4,225 | 4,257 |
| `RepriseRenderer` | 18,860 | 18,886 | 18,886 |
| `ScoreRenderer` | 8,787 | 8,813 | 8,813 |

Every listed runtime fits 24,576 bytes and every listed initcode fits 49,152 bytes. The combined Market factory and ledger has 5,997 bytes of runtime headroom. The account implementation contains no DELEGATECALL or SELFDESTRUCT in its instruction stream after excluding compiler metadata and PUSH data.

The authoritative build uses `forge build --force --build-info` with the pinned compiler. The [complete inventory](verification/release-build.json) ties the input and artifact hashes to source commit `58a03e808a9b6e256af3f72f6f89f3083e8f51d1`. It contains 184 source files from the checkout and pinned dependencies and five Foundry generated deployment helpers. Foundry preprocessing changes three test compiler inputs; all production source inputs match their repository files. Select artifacts by full source and contract, such as `contracts/Market.sol:Market`, because historical contracts share some names. Do not combine sizes from incremental builds with another build's addresses or runtime hashes.

## Reprise metadata measurements

The metadata regression creates 24 actual NFT delivery accounts and cools the dependencies before each measurement. It compares Market's exact ABI response with the direct adapter response and decodes the image against Reprise output for the account address. Structural fallback cannot satisfy that comparison.

| Measurement across 24 accounts | Maximum |
| --- | ---: |
| Adapter call, including caller overhead | 3,154,131 gas |
| Market token URI call, including caller overhead | 3,177,951 gas |
| ABI response length | 5,792 bytes |

Direct rendering is limited to 8,000,000 gas in the test, and Market has a 9,200,000 gas outer allowance. Production limits remain 8,000,000 child gas, a 1,000,000 processing and fallback reserve, and 196,608 response bytes. These sample maxima do not establish a worst case across every address or every RPC call limit.

The Reprise grammar bounds SVG output to 21,504 bytes. Combining that with the longest current lifecycle description, a conservative ten byte status string, both Base64 encodings and ABI padding gives at most 39,264 response bytes. The artwork source, mapping and original handoffs remain unchanged.

## Operation execution gas

Run `forge script script/market/Measure.s.sol:Measure` against the same complete build. The harness cools relevant accesses, uses actual NFT modules with a 100 bps fee and 500 bps collection royalty, and verifies balances, ownership and liabilities. Values include harness dispatch overhead, exclude transaction intrinsic and calldata gas, and are before refunds. They are local execution measurements rather than wallet cost estimates.

| Operation | Gas |
| --- | ---: |
| Create NFT delivery, 64 byte config | 464,390 |
| Set native ask | 211,694 |
| Discover delivery from NFT custody | 30,857 |
| Quote native ownership sale with royalty and custody | 84,377 |
| Native purchase with royalty and custody | 297,634 |
| Execute NFT delivery and complete | 208,608 |
| Withdraw credit through relay | 59,698 |
| Create and list NFT delivery | 621,513 |
| Native purchase and execute with royalty | 424,433 |
| Cancel and burn | 158,075 |
| Terminal NFT cleanup | 134,438 |
| Create funded NFT bid, 256 byte config | 583,602 |
| Quote funded bid execution with royalty | 54,107 |
| Partial bid fill with royalty | 279,991 |
| Query a full 64 candidate bid page | 190,511 |
| Recover terminal unallocated ETH | 56,691 |
| Quote eight distinct nonzero payouts | 73,884 |
| Purchase with eight distinct nonzero payouts | 410,184 |
| Create a generic action with 4 KiB config | 1,245,871 |

The eight payout case verifies every credited destination, seller base proceeds, aggregate liabilities and resulting ownership under the 500,000 gas policy allowance. The 4 KiB case verifies the complete immutable configuration by hash after activation. Larger configurations cost more to embed; the core makes no constant creation cost claim.

The full measurement harness used 56,759,053 gas including local deployments and setup. It has no broadcast path and is not a production contract. The separate local NFT lifecycle simulation used 12,780,182 gas including its setup.

## Read budget checks

The maximum accepted renderer result is 196,608 ABI bytes. The existing boundary regression and a cold 8 KiB activation terms fallback check pass with the current lifecycle descriptions and unchanged processing reserve.

Bounded royalty tests cover a valid collection read near the 200,000 gas limit and an above limit case. Delivery ownership pricing, the core's separate royalty advertisement and external ERC721 bid quotation and fills preserve their stated success or explicit failure behavior. Failure leaves ownership, capital, credits, capacity and the current offer unchanged.

NFT modules use the same 200,000 gas allowance for accepted collection royalty reads. Market retains a separate 500,000 gas allowance for querying its bound module. Completed receipt royalty queries return zero before a module call.
