# Rights and ordinary offers review record

Review date: 2026 December 9.

Published source: [`fb6783ecb1b0fc568d6c98f6e493284a2fa8876b`](https://github.com/ripe0x/market/commit/fb6783ecb1b0fc568d6c98f6e493284a2fa8876b).

Source tree: `e529fc6c59d014e79c68d6bfb5d72f93c4d53477`.

Comparison baseline: `83fc7f734a6f1cd9e07904e08242a876c736fbcc`.

## Independent review lanes

Two independent AI reviewers formed their models from source before reading technical documentation or tests. These were defensive source reviews with separate scopes. They were not external professional audits, formal proofs, or public deployment confirmations.

| Review | Evidence | Result within inspected scope |
| --- | --- | --- |
| Authority, lifecycle, accounting, interfaces and preservation | [Source review](independent-source-review.md), [28 file inventory](source-inventory.json) | No confirmed contract defect. Two low severity verification script discrepancies were corrected and checked in source. |
| Economic allocation, maker and holder authority, receipts and ordinary offer tradeoffs | [Economics report](economics/report.md), [initial source model](economics/source-model.md), [36 file inventory](economics/source-sha256.json) | No confirmed economic implementation defect. One documentation statement was narrowed and two runtime coverage limits were identified. |

The source reviewer identified an outdated hardcoded evidence summary and a measurement helper that read Market after cooling it. The final evidence script derives its displayed component counts from the actual results. The measurement helper resolves all dependency addresses before cooling them. Later coordinated validation executed both corrected scripts successfully.

## Source identity

The reports preserve the identities available when their reviews happened. The first reviewer captured an uncommitted file inventory. The economics reviewer used local implementation commit `6193e42da9e1c54ff95cfe1b44be406a5ae53b84`. Six additional generic offer tests were then committed locally as `c61af4e43357a50a0e3e5a3127ae45f70c344eca`, without changing production or scripts.

The published source commit consolidates those implementation and test changes onto the stated baseline. Its complete Git tree equals the local `c61af4e` tree. Every production and script hash in both review inventories matches the published source and the final working files. The separate Reprise preservation hash also matches. [Published source equivalence](published-source-equivalence.json) records these checks.

This equality links the source conclusions to the public snapshot. It does not imply either reviewer inspected or ran tests that were added after their review, or extend their conclusions beyond the listed files and properties.

## Coordinated followup

The economics reviewer observed that the ordinary NFT bid journeys did not invoke the new account's generic module call path. [OfferCalls.t.sol](../../../../test/market/OfferCalls.t.sol) adds six ordinary local non NFT service tests covering call identity, activation and fill context, forwarded value, target return values, protected credits, completion, cleanup and authorization checks. These six tests passed as part of the final complete suite. This closes that specific observed coverage gap.

The report also noted that the new tests did not exercise a rejecting withdrawal recipient. The later generic call suite does not establish that separate behavior. That remains a stated limit of this validation record, rather than being silently treated as covered by the existing rights tests.

The offer phase documentation now applies its idle requirement to fill, lifecycle, cleanup and withdrawal entrypoints. It explicitly distinguishes passive receipts and ERC721 ledger approvals.

The coordinating validation recorded 619 passing tests across 73 suites, including 158 canonical tests across 11 suites. The local lifecycle, corrected measurement script and deployment simulation passed. The fresh evidence verifies 12 compiled artifacts, nine addresses and nine bound runtimes. Full details, logs and limitations are in the [validation bundle](../../verification/rights-offers/README.md).

## Scope limits

Neither independent lane executed Forge or a public transaction. No new conclusion about vendor internals, the artwork algorithm, arbitrary modules, arbitrary targets or every possible composition is implied. The historical review reports remain scoped to their original snapshots. This package does not authorize deployment or replace the planned Sepolia transaction confirmations.
