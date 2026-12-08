# V2 local measurements

Measured on 2026-12-08 with Solidity 0.8.30, Prague EVM, optimizer 200, via IR and Foundry 1.10.1. [STATUS.md](STATUS.md) records the candidate verification. These measurements describe the implementation candidate and are separate from historical V1 measurements.

## Production contract sizes

Creation bytecode excludes appended constructor arguments. The last column includes those arguments for the documented deployment graph. The script harnesses and test fixtures are not deployment targets.

| Contract | Runtime bytes | Creation bytecode bytes | Initcode including arguments |
| --- | ---: | ---: | ---: |
| MarketV2 | 17,196 | 34,483 | 34,515 |
| ActionAccountV2 implementation | 15,572 | 15,855 | 15,919 |
| PayoutRelay | 325 | 351 | 351 |
| NFTDeliveryAction | 12,114 | 12,466 | 12,562 |
| NFTBidAction | 14,648 | 15,014 | 15,110 |
| ReservedActionV2 | 10,603 | 10,770 | 10,802 |
| ActionsRendererV2 | 2,967 | 3,122 | 3,154 |
| RepriseRenderer | 18,292 | 18,318 | 18,318 |
| ScoreRenderer, unchanged and optional | 8,787 | 8,813 | 8,813 |

Every production runtime fits the 24,576 byte limit, and every listed initcode fits the 49,152 byte limit. The combined factory and ledger therefore fit without a separate ownership contract. This is a size feasibility result; it does not claim a gas saving against a separately implemented V2 ledger.

These sizes were rebuilt after integrating PR #30. Its historical report gives Reprise sizes of 18,860 runtime bytes and 18,886 creation bytes. The current pinned build produces the table above from the unchanged renderer source; the historical artifact is unavailable, so no cause for that difference is asserted.

## Reprise metadata measurements

`RepriseMetadataV2Test.testRealAccountTokenURIsFitTheExistingMarketBudget` creates 24 actual NFT delivery accounts and cools the metadata dependency accounts before each measurement. It compares the exact ABI response returned through Market with the adapter's direct response and decodes the image against `RepriseRenderer.svg(account)`. Returning structural fallback cannot satisfy that comparison.

| Measurement across 24 accounts | Maximum |
| --- | ---: |
| Adapter call, including caller overhead | 3,146,526 gas |
| Market token URI call, including caller overhead | 3,170,115 gas |
| ABI response length | 5,696 bytes |

Direct rendering is limited to 8,000,000 gas in the test, and the Market call has a 9,200,000 gas outer allowance. The production limits remain 8,000,000 child gas, a 1,000,000 gas reserve and 196,608 response bytes. These sample maxima do not establish a worst case for every address or compatibility with every RPC call limit.

The grammar bounds Reprise SVG output to 21,504 bytes. For the current V2 metadata template and longest status string, two Base64 encodings and ABI padding expand that to at most 39,104 response bytes, below the existing cap.

## Operation execution gas

The following measurements are retained from the initial V2 candidate. The Reprise integration does not change the economic core or module source, and those operations do not invoke the artwork renderer.

Run `forge script script/v2/MeasureV2.s.sol:MeasureV2`. The harness cools relevant accesses, uses actual NFT modules with a 100 bps fee and 500 bps collection royalty, and checks resulting balances, ownership and liabilities. Values include harness dispatch overhead, exclude transaction intrinsic and calldata gas, and are before gas refunds. They are reproducible local execution measurements, not wallet transaction cost estimates.

| Operation | Gas |
| --- | ---: |
| Create NFT delivery, 64 byte config | 464,329 |
| Set native ask | 211,694 |
| Discover delivery from NFT custody | 30,857 |
| Quote native ownership sale with royalty | 80,281 |
| Native purchase with royalty | 293,258 |
| Execute NFT delivery and complete | 208,608 |
| Withdraw credit through relay | 59,698 |
| Create and list NFT delivery | 621,452 |
| Native purchase and execute with royalty | 422,069 |
| Cancel and burn | 158,017 |
| Terminal NFT cleanup | 134,438 |
| Create funded NFT bid, 288 byte config | 590,593 |
| Quote funded bid execution with royalty | 54,136 |
| Partial bid fill with royalty | 279,604 |
| Query a full 64 candidate bid page | 190,511 |
| Recover terminal unallocated ETH | 56,691 |
| Quote eight distinct nonzero payouts | 73,169 |
| Purchase with eight distinct nonzero payouts | 408,805 |
| Create a generic action with 4 KiB config | 1,245,810 |

The eight payout case verifies every credited destination, seller base proceeds, aggregate liabilities and resulting ownership. It validates the first release's eight entry policy limit under its 500,000 gas query allowance. The 4 KiB case verifies the complete immutable configuration by hash after activation. Larger configurations cost more to embed in clone code; the core does not claim constant creation cost for arbitrary bytes.

The full measurement harness used 56,974,909 gas including repeated local deployments and setup. It is a simulation harness with no broadcast path and is not itself a production contract.

## Read budget boundary regressions

The maximum accepted renderer response is 196,608 ABI bytes, containing a 196,544 byte URI string. A controlled renderer returns that response after using its permitted rendering gas. The prior 250,000 processing reserve failed the boundary test. The 1,000,000 reserve passes at outer call budgets of 8,300,000 and 9,200,000 while keeping the child renderer at or below 8,000,000. A separate cold 8 KiB activation terms case verifies fallback after renderer exhaustion.

The royalty boundary fixture computes a valid five percent ERC2981 royalty by reading stored shares. Its near-limit cold read measured 190,218 gas including caller overhead. Delivery pricing, Market royalty advertisement, and a specific live Action bid quote and fill all succeed. A larger schedule measured 225,370 gas and is rejected explicitly without changing ownership, capital, credits, capacity or the current offer.

Underlying collection queries retain a 200,000 gas ceiling. The supported composed path gives a module 750,000 to query its pinned Market, and gives Market 500,000 to query the bound action module. The larger wrapper budgets pay for surrounding authentication and interface work without increasing the underlying collection allowance.
