# Followup assessment of documentation corrections

Review date: 2026 December 9

This followup occurred after the complete independent economics report was frozen. It assesses only the corrections to ECO I01 and ECO I02 in the main implementation checkout. The independent source assessment, findings, and provenance in the original report remain unchanged. No prior findings or peer source conclusions were read for this followup.

## Exact reviewed identities

The documentation diff was reviewed against main checkout HEAD `5582cf957d2cd2807b1e2aafeeaaf7ed0ff596fd`. Changed claims were compared directly with implementation source at `58a03e808a9b6e256af3f72f6f89f3083e8f51d1` using `git show` in the untouched audit checkout. The original audit commit remains `0a33221f986c96d1e70847baf6399226d17fecc5`.

| Artifact | SHA256 of reviewed bytes |
| --- | --- |
| `docs/market/SPEC.md` | `d2b18df234380e5d04d48bbd493c975599df2cb1a38621019592e812bb3ba865` |
| `docs/market/MODULES.md` | `119dc18e50d2b2e354d8f6adacb55f9c8a5ad78864c9dd0b8d22a74b462c456a` |
| Original `report.md` | `e456114cc28588ee33495d2a03b521380e6610d34201de8e049bdf1c3d1fd839` |
| Original `source-model.md` | `b3a064ef27392e6f6cf06efb5e0cd032e422281f00fea0b6f2477ea55d6bc279` |

Both original review artifact hashes were rechecked and remained unchanged.

## Closure outcomes

### ECO I01: Closed

The added paragraph in `docs/market/MODULES.md`, line 73, states both interpolation formulas, their integer rounding directions, the 10 to 13 and 13 to 10 wei midpoint examples, and the zero duration rule. The preceding paragraph separately identifies `endTime` as the interpolation endpoint and account expiry as a different condition.

These claims match `contracts/actions/NFTBidAction.sol`, `priceAt`, lines 203 through 212. The first branch returns `endPrice` at or after `endTime`; the second returns `startPrice` at or before `startTime`. Interior values add or subtract the floored positive change supplied by the pinned OpenZeppelin `Math.mulDiv`. With equal start and end times, the first branch supplies `endPrice` at the common timestamp. `quoteExecution` uses this same function, as shown in lines 112 through 123. The documented midpoint values follow directly from integer arithmetic. Severity remains informational and closure confidence is high.

### ECO I02: Closed

The revised specification identifies the current compiled creation and purchase types, callback signatures, and `Payout` field order instead of deferring them to a future ABI. Those statements and excerpts match `contracts/MarketTypes.sol`, `contracts/IActionModule.sol`, and `contracts/ActionAccount.sol`, `buy` and `buyAndExecute`.

The concrete bid discovery description matches `NFTBidAction` storage, `candidates`, `_add`, and `_remove`: arrays per scope, limits from 1 through 64, revision changes on insertion or removal, replacement by the last entry during removal, empty stale continuations, and zero as the ending cursor. Funding and schedule changes do not update membership revisions. The separate discovery interface matches `contracts/reservations/IReservedActionDiscovery.sol` and the target's `scopeExecutor` mapping. The merged factory and ledger statement matches `Market` inheritance, membership storage, creation entry points, and immutable account implementation. Severity remains informational and closure confidence is high.

## Checks and remaining limitation

I inspected the complete two file diff with `git diff 5582cf957d2cd2807b1e2aafeeaaf7ed0ff596fd -- docs/market/SPEC.md docs/market/MODULES.md`. The corresponding `git diff --check` exited zero. A direct diff against the frozen implementation over canonical contracts, examples, current scripts, both artwork implementations, tests, Foundry configuration, submodule configuration, and dependency pointers was empty and exited zero. No build or test was run for this documentation followup. Neither document nor either frozen review artifact was modified by this reviewer.

The existing `testFuzzPriceScheduleClampsAndInterpolates` in `test/market/Modules.t.sol`, lines 980 through 989, still calculates its expectation with the production formula. Its restricted input widths and fixed duration also remain unchanged. Independently chosen midpoint, endpoint, zero duration, boundedness, and monotonicity checks would strengthen that test evidence. This is the residual test quality limitation already identified in the independent report; it does not keep either corrected documentation finding open or establish a settlement defect.
