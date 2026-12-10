# Market local measurements

## Current v1 candidate

Candidate `6ac95f0` has **24,047 Market runtime bytes** with 529 bytes of EIP-170 headroom. Compiler creation code is 25,654 bytes and complete initcode is 25,814 bytes. Market creation used 13,962,652 gas against a declared limit of 15,577,082 in the Osaka rehearsal. The limit left 1,200,134 gas of EIP-7825 headroom. The previous candidate consumed slightly less gas despite its higher estimate. Use each chain's actual plan for its deployment. [Current candidate evidence](verification/v1/README.md)

## Earlier deferred-receipt measurements

Deferred-receipt candidate `31c7f977` has **23,901 Market runtime bytes** with 675 bytes of EIP-170 headroom. Compiler creation code is 25,508 bytes and complete initcode is 25,668 bytes. The signed Osaka rehearsal used 13,931,003 gas for Market creation with a declared limit of 16,455,996 and 321,220 gas of EIP-7825 headroom. [Current candidate evidence](verification/erc1155-receipts/README.md)

## Earlier ERC1155 measurements

The earlier frozen release source is `767e573896cd13cc3c125768126e58ff5791c345`. The local artifacts use native Solidity 0.8.30, Prague, via IR, optimizer 200 and Foundry 1.10.1. Market has 24,021 runtime bytes and 555 bytes of EIP-170 headroom. Its 25,628-byte creation code is 25,788 bytes with the five constructor addresses. [Release build](verification/erc1155/release-build.json), [current status](STATUS.md)

The 105% plan on local Anvil with Osaka rules budgets 16,484,346 gas for Market creation. The EIP-7825 per-transaction limit leaves 292,870 gas of headroom. These are proposed limits for an unsigned transaction plan. [Gas plan](verification/erc1155/gas-plan.json)

The current cold operation log uses a fixture fee policy set to 100 bps and a 500 bps collection royalty.

| Operation | Local execution gas |
| --- | ---: |
| Create NFT delivery | 529,363 |
| Find delivery through custody | 31,277 |
| Buy a delivery right with royalty | 312,649 |
| Buy and execute a delivery right with royalty | 455,986 |
| Partial ordinary NFT bid fill with royalty | 250,051 |
| Withdraw a protected credit | 59,742 |

The [measurement log](verification/erc1155/Measure.log) excludes intrinsic gas, calldata and refunds. The separate [lifecycle log](verification/erc1155/LocalLifecycle.log) exercises the actual fee permissions. Comparable quantity workflows, selected wallet execution and public transaction gas are still evidence gaps.

## Historical ERC721 checkpoint

These figures describe the first canonical Market release candidate, `1.0.0`, at source `1ea401ff58dfb1fa558adeac7a24e1bf470f9fab`. They were recorded on December 9, 2026 with Solidity 0.8.30, Prague EVM, optimizer 200, via IR and Foundry 1.10.1. Artifacts and new local simulations use the same complete build with dynamic test linking disabled. [STATUS.md](STATUS.md) records the verification scope.

Published implementation `cd285bd99e5b248246a61783df9bbe0ff0d9ec08` has the exact same complete Git tree as the original source named above. The [publication record](verification/native-fee-rights/PUBLICATION.md) preserves this equivalence without presenting the original operation measurements as another run.

The [preceding frozen measurements](https://github.com/ripe0x/market/blob/cfd1bdc10f188a8b47be823570a73ff2778b020e/docs/market/MEASUREMENTS.md) belong to the rights and offers snapshot. Their source identities, addresses and runtime hashes must not be combined with this candidate's results.

## Contract sizes

Creation bytecode excludes appended constructor arguments. The last column includes those arguments for the documented graph or optional module. Script harnesses and test fixtures are not deployment targets. `NFTBidAction`, `ScoreRenderer` and `ReservedSwitchboard` are included in artifact verification but are not deployed by the default script.

| Contract | Runtime bytes | Creation bytecode bytes | Initcode including arguments |
| --- | ---: | ---: | ---: |
| `Market` | 21,994 | 47,340 | 47,372 |
| `ActionAccount` | 15,703 | 15,993 | 16,057 |
| `OfferAccount` | 7,519 | 7,753 | 7,817 |
| `PayoutRelay` | 325 | 351 | 351 |
| `NFTFeeRights` | 8,218 | 8,847 | 8,975 |
| `NFTDeliveryAction` | 12,952 | 13,723 | 13,787 |
| `NFTBidAction` | 14,755 | 15,526 | 15,590 |
| `NFTBidOffer` | 13,733 | 14,500 | 14,564 |
| `ReservedAction` | 11,132 | 11,299 | 11,331 |
| `ActionsRenderer` | 6,069 | 6,225 | 6,257 |
| `RepriseRenderer` | 18,292 | 18,318 | 18,318 |
| `ScoreRenderer` | 8,787 | 8,813 | 8,813 |
| `ReservedSwitchboard` | 3,873 | 3,899 | 3,899 |

Every listed runtime fits 24,576 bytes and every listed initcode fits 49,152 bytes. Market has 2,582 bytes of runtime headroom and 1,780 bytes of initcode headroom including its constructor argument. Both account implementations contain zero executable `DELEGATECALL` or `SELFDESTRUCT` after excluding compiler metadata and PUSH data.

The initialized Income and Rate accounts are ordinary clones with 180 runtime bytes each, including immutable arguments. They are not separate compiler artifacts. The [runtime comparison](verification/native-fee-rights/runtime-comparison.json) reconstructs their exact code and bindings alongside the ten compiled contracts in the default deployment graph.

The authoritative build uses `forge build --force --build-info --sizes --no-dynamic-test-linking` with the pinned compiler. The [complete inventory](verification/native-fee-rights/release-build.json) ties compiler input and artifact hashes to the frozen source. It contains 205 repository and dependency sources and exactly 205 compiler inputs, with no source edits or generated helpers. Select artifacts by full source and contract, such as `contracts/Market.sol:Market`, because historical contracts share some names. Do not combine an incremental build's sizes with another build's addresses or runtime hashes.

## Reprise metadata checks

All five current [metadata regression tests](../../test/market/RepriseMetadata.t.sol) passed in the full suite. They cover artwork binding, lifecycle text, image preservation through ownership and receipt transitions, deployment limits and token URI budgets for real delivery accounts.

The budget regression creates 24 actual NFT delivery accounts and cools the dependencies before each measurement. It compares Market's exact ABI response with the direct adapter response and decodes the image against Reprise output for the account address. Structural fallback cannot satisfy that comparison. This sample covers delivery rights, not a separate population of offer receipts or fee permissions.

Direct rendering is limited to 8,000,000 gas in the test, and Market has a 9,200,000 gas outer allowance. Production limits remain 8,000,000 child gas, a 1,000,000 processing and fallback reserve, and 196,608 response bytes. Passing these budgets does not establish a worst case across every address or RPC call limit.

The earlier 24-account sample maxima and the 39,264-byte response bound remain in the [preceding measurements](https://github.com/ripe0x/market/blob/cfd1bdc10f188a8b47be823570a73ff2778b020e/docs/market/MEASUREMENTS.md) and [historical bound calculation](verification/rights-offers/metadata-bound.json). No new sample maxima or response bound calculation are claimed for this source. The [Reprise mapping](../../reprise/MAPPING.md), artwork code and approved handoffs are unchanged.

## Operation execution gas

The [measurement harness](../../script/market/Measure.s.sol) uses the same complete build. It resolves dependency addresses before cooling relevant accesses, uses the actual NFT trading modules with a `StaticFeePolicy` fixture set to 100 bps and a collection royalty of 500 bps, and verifies balances, ownership and liabilities. The fixture supplies the fee interface without deploying the native permission policy. These observations therefore do not measure issuance, acquisition or exercise of the Income and Rate rights, and creation includes the fixture's fee read rather than a live `NFTFeeRights` read.

Values include harness dispatch overhead, exclude transaction intrinsic and calldata gas, and are before refunds. They are local execution observations, not wallet cost estimates or a comparison of savings across versions.

| Operation | Gas |
| --- | ---: |
| Create NFT delivery, 96 byte config | 478,376 |
| Set native ask | 211,733 |
| Discover delivery from NFT custody | 30,973 |
| Quote native ownership sale with royalty and custody | 94,479 |
| Native purchase with royalty and custody | 310,352 |
| Execute NFT delivery and complete | 209,028 |
| Withdraw credit through relay | 59,698 |
| Create and list NFT delivery | 635,578 |
| Native purchase and execute with royalty | 431,596 |
| Cancel and burn | 160,862 |
| Terminal NFT cleanup | 134,588 |
| Create ordinary funded NFT bid, 288 byte config | 461,140 |
| Quote ordinary bid fill with royalty | 57,880 |
| Partial ordinary bid fill with royalty | 249,815 |
| Query a full 64 candidate bid page | 190,533 |
| Recover terminal unallocated ETH | 54,177 |
| Quote eight distinct nonzero payouts | 73,845 |
| Purchase with eight distinct nonzero payouts | 412,881 |
| Create a generic action with 4 KiB config | 1,265,893 |

The ordinary bid measurements use `NFTBidOffer`. The optional transferable `NFTBidAction` has different ownership semantics and is not measured by this script. The eight payout case verifies every credited destination, seller base proceeds, aggregate liabilities and resulting ownership under the 500,000 gas policy allowance. The 4 KiB case verifies the complete immutable configuration by hash after activation. Larger configurations cost more to embed; the core makes no constant creation cost claim.

The complete measurement harness used 52,822,425 gas including local deployments and setup. It has no broadcast path and is not a production contract. The separate native fee rights lifecycle simulation used 21,330,144 gas including setup. That scenario uses the actual fee policy and both permissions, but does not isolate each permission operation's gas. The default deployment simulation used 28,158,828 gas across its graph. None of these totals describes a single public transaction. The [validation record](verification/native-fee-rights/validation.json) identifies their commands and logs.

## Read budget checks

The maximum accepted renderer result is 196,608 ABI bytes. The current full suite passes the existing boundary regression and cold 8 KiB activation terms fallback check with the unchanged processing reserve.

Bounded royalty tests cover a valid collection read near the 200,000 gas limit and an above limit case. Delivery ownership pricing, the core's separate royalty advertisement and external ERC721 bid quotation and fills preserve their stated success or explicit failure behavior. A failed settlement reverts its ownership, capital, credits and capacity effects atomically.

Both NFT bid modules and NFT delivery share the same economic library, including the 200,000 gas allowance for accepted collection royalty reads. Market retains a separate 500,000 gas allowance for querying its bound module's ownership royalty. Completed receipt royalty queries return zero before a module call. Fee policy reads at activation are separately bounded to 50,000 gas; existing account settlement uses the accepted fee snapshot.
