# Pre-audit release preparation qualification

**All automated qualification stages passed at `cfde65932ae619f14de24b7d9427c848df5fbe60`. This is the source-bound pre-audit candidate, not an independently audited or publicly deployable release.**

[Exact tested commit](https://github.com/ripe0x/market/commit/cfde65932ae619f14de24b7d9427c848df5fbe60) · [Successful workflow run 48698899809](https://github.com/ripe0x/market/actions/runs/48698899809)

The previous candidate and earlier prototype record remain intact. The subsequent README, API, audit and evidence commits are documentation changes; use the exact tested commit for artifact comparison.

## Completed changes

1. Standalone buy and sell recheck required backing after ERC1155 receiver acceptance. Regression targets deliberately revoke backing in the receiver hook; attempted sales revert including order, credit, escrow, ownership and external target effects. Combined execution already checks readiness after receipt and verifies the required outcome.
2. Atomic initial issuance/listing through a narrow factory path, plus optional NFTListings. The helper accepts the actual NFT owner as caller, requires per-token authority, deposits the precise NFT into the predicted action, creates/list the freshly issued right and confirms discovery. No privilege over arbitrary existing native units. Rollback covers transfer, approval consumption, creation nonce and initial receiver rejection.
3. Listed CREATE2 identities are domain-separated from unlisted identities and commit initial price and minimum net. A malicious issuer cannot substitute a newly listed issuance for pre-authorized unlisted custody. Initial listing is an issuance term; later asks remain holder controlled. Generic initial mint and ask can designate a recipient for fresh units without a separate signature; pre-authorizers must inspect exact listed/unlisted identity. NFTListings explicitly authenticates its recipient.
4. ERC2981 external advertisement restored. A policy has an explicit royaltyInfo read (zero for nonroyalty policies); native fee is not advertised as creator royalty. Canonical NFT native deductions still cap royalty by price minus accepted fee; external advertisement caps by gross and does not subtract a fee that is not charged externally. Expired/exhausted rights and receipts report zero. Required policy failure does not silently become zero royalty. External marketplaces remain voluntary royalty payers; ordinary transfers cannot enforce native fees.
5. Native ledger movements now directly use the pinned OpenZeppelin balance update and standard receiver acceptance in a private locked path. Removed the pending-transition record and bypass flag. Supply, balances, order effects and credits precede callbacks. Ordinary ERC1155 transfers retain the inherited holder/operator authorization and single/batch receiver semantics. Tests inspect actual callback state and data. This removed 1,244 bytes from the intermediate 23,398-byte Market before adding listed-address protection.
6. Verified prepaid ETH redemption using Payments.depositFor as an ordinary action target with no application module or policy. MintBuyer now records the actual integrating caller's optional receipt entitlement; only that caller can claim it, separately from execution.
7. Reprise renderer's complete 1,202 golden fixture comparisons rerun. The original art source is unchanged. The existing metadata lifecycle and malformed-renderer regressions also pass.
8. Distinct disposable Income and Rate wallets in the signed local deployment; optional NFTListings added to the deployment readback. Complete signed local lifecycle covers exact NFT approval/list, purchase and exercise, receipt claim, rate change, new listing at changed fee, independently funded native bid, acceptance and exercise, income collection and withdrawal. Actual live readback matches all economic outcomes.
9. Branch README now describes the replacement directly. Actual integration API and source-first independent review instructions are in API.md and AUDIT.md. Old deployment scripts remain historical and must not be used for this graph.

## Qualification evidence

Foundry 1.10.1 (`7c15a1dd0ca75f2b4d6d7961ac55aacbe5cf6378`), Solidity 0.8.30, pinned repository optimizer/remappings and dependencies. OpenZeppelin gitlink `cab19933c33c2ad1d4c7a84864a3601dddfd16f3`; forge-std `f3dae6e6ee381f25eb6a246f7da9b85c91a68219`.

| Check | Result |
| --- | --- |
| Scoped Solidity suite | 43 passed, 0 failed, 0 skipped |
| Stateful invariant | 128 runs / 8,192 calls, 0 reverts |
| Deep stateful invariant | 1,000 runs / 128,000 calls, 0 reverts |
| Indexed heap fuzz | 1,000 runs; separate 1,024 bid stress |
| Abstract models | 410,000 attempted/generated cases plus 4,848 states and 17,179 transitions |
| Historical Ethereum fork | 2 passed: Opepen atomic listing/ask/exercise, Azuki native action bid/exercise |
| Reprise golden art | 1,202 exact fixture comparisons; 12 tests passed in RepriseRendererTest |
| Private signed deployment | 7 successful transactions, 10 exact runtime readbacks (including two clones) |
| Private signed trading lifecycle | 14 successful transactions, live state/ownership/royalty/fee/receipt/custody readback |
| Core runtime opcode check | Passed on compiled implementation, Market and Payments; fixed EIP1167 clone delegation excluded |

Workflow run 15 has three successful jobs: prototype 149693148506, fork 149693148050 and artwork 149693148499. Artifact IDs and digests:
- Prototype 16479949349, SHA-256 `486a2906e769d5466b14edb7e87d641f0cec8de79aa1ee990ab7b04d2bc2727f`. Downloaded and independently matched digest, verified revision and inspected both signed receipt records.
- Fork 16480317734, SHA-256 `962fd94e040ee9f1ae868fb6f16a35d1bb4062ca586d36c18247bb70b7a12749` (workflow metadata).
- Artwork 16480597181, SHA-256 `661e9ffce6c0750b9345998409724ea375196f6c87e8d2bf18a25fe6dc0c8aa8` (workflow metadata).

All 21 signed local transactions have status 1. Largest deployment gas used 7,339,558, largest declared limit 9,541,425. Largest lifecycle gas used 948,389, largest declared limit 3,002,300. Both below 16,777,216. Total deployment gas used 16,042,462 across seven transactions, and lifecycle 4,686,372 across fourteen. These are actual local signed receipts, not mainnet cost forecasts.

| Signed local operation | Gas used |
| --- | ---: |
| ERC721 per-token approve | 48,340 |
| First atomic listing | 948,389 |
| Native buy and exercise | 536,544 |
| Historical receipt claim | 109,400 |
| Rate execution | 131,841 |
| Second atomic listing | 894,217 |
| Native bid | 232,516 |
| Accept bid | 318,811 |
| Standalone NFT exercise | 327,447 |
| Income execution | 132,018 |
| Credit withdrawal | 36,397 |

Runtime sizes (bytes): Market 22,423 (2,153 EIP170 headroom), Action 9,668, Payments 1,038, NFTPolicy 5,354, NFTListings 2,745, FeePolicy 2,488, ScopedMetadata 5,250, signed RepriseRenderer 18,292, Income/Rate each 45. Market initcode in scoped build 34,154 bytes, before its constructor argument. The exact local artifact and ABI digest record is in qualification-run15.json.

The final local NFT is held by the expected seller, both consumed actions have zero outstanding supply, first optional receipt is held by the expected buyer, second remains unclaimed, Rate=25 bps, bid escrow=0, Income credit=0 after collection, seller credit=0 after withdrawal, buyer credit=1.895 ETH, royalty credit=0.15 ETH, and vault balance=liability=2.045 ETH. Those values were independently read from the private chain after signed transactions.

## Failed runs and corrective review

Runs 10 and 11 passed; 11 added seven focused release tests and full artwork parity. Run 12 passed 38 scoped tests, forks, art, invariant and deployment readback, but signed lifecycle reverted. Run 13 passed 41 tests and reduced ledger size; signed lifecycle still reverted. Run 14 passed 42 tests including listed/unlisted custody substitution; signed lifecycle still reverted. Run 13's retained Anvil log was downloaded and identified the failure at the first signed buy-and-execute (block 12) as custom error 0x1c26714c, independently decoded as InsufficientGas(). Cheap target execution gas was not enough to provide required unused forwarding headroom under the script's default broadcast estimation. No contract guard was loosened. Run 15 explicitly budgets gas for guarded calls in the local-only rehearsal, adds a low-gas rollback/high-gas success regression, and passes all jobs. Actual gas limits were inspected in the signed receipts. This does not establish the minimum safe gas limit for every arbitrary target; clients must estimate using real sender, calldata, value and state and preserve forwarding headroom.

## Release gates

- The replacement is ready for source-first independent review, not approved for public deployment. The qualified source revision is an audit target; further material changes invalidate affected evidence. No independent human audit, formal proof or Daybreak scan is claimed.
- Accept explicit tradeoffs: initial issuer-selected ask for fresh supply, listed address commitment, fixed ETH surplus/refund rules, no generic asset rescue, voluntary external royalties/native fee bypass through plain transfers, current-state standing bids, potentially rejecting highest bidder, receipt identity and external target trust. Shared Payments settled-credit custody remains a distinct audit boundary.
- Qualify external target and smart wallet compatibility beyond the tested examples, malicious-policy and gas-boundary cases, and independent economics/authority analysis. Full historical suite is not claimed for the replacement; removed mechanisms are not replacement functionality. All original 1,202 renderer golden fixtures were rerun, but not every possible metadata output.
- Production canonical path/name cutover and production deployment tooling remain deliberately unperformed. The prior candidate is still present in the repository; ScopedMarket is the transitional artifact name. Do not rename/move or merge without regenerating source-bound release evidence. Freeze the final ABI/bytecode and production role wallet bindings, with a clean independent build. Check the exact production gas plan and repeat the full qualification.
- No public chain signing, public testnet deployment, mainnet deployment or merge occurred. Public rehearsal and release require separate owner authorization and independent qualification.

The previous reference-model and prototype evidence remains historical. This record is the latest source-qualified pre-audit implementation.
