# Market verification status

Market `1.0.0` is the first canonical release and has not been publicly deployed. The current work adds native Income and Rate permission NFTs and explicitly accepted activation fee terms. The 24 focused fee rights and fee snapshot tests pass. Its complete build, full regression suite, deployment evidence and final independent review pins are being refreshed.

The completed results below belong to the preceding rights and offers snapshot. They are preserved here until the new evidence is frozen and do not establish coverage of the fee rights changes. Current fee rights semantics are documented in [FEE_RIGHTS.md](FEE_RIGHTS.md).

## Preceding frozen candidate

| Identity | Value |
| --- | --- |
| Review branch | `codex/market-rights-and-offers` |
| Implementation source | `fb6783ecb1b0fc568d6c98f6e493284a2fa8876b` |
| Source tree | `e529fc6c59d014e79c68d6bfb5d72f93c4d53477` |
| Comparison baseline | `83fc7f734a6f1cd9e07904e08242a876c736fbcc` |
| Validation date | December 9, 2026 |

The implementation adds an offer account with a fixed maker and recipient, a default ordinary NFT bid module, disjoint account provenance, public integration interfaces, and a collectible receipt minted only on offer completion. Existing right operations and the optional transferable bid position remain available. The default deployment selects `NFTBidOffer`; deploying the optional `NFTBidAction` is a separate module choice.

The shared NFT economic library preserves the existing fee, royalty and payout policy. NFT delivery recognizes completed receipts from either account kind. The Reprise artwork algorithm and approved handoffs are unchanged. See [OFFERS.md](OFFERS.md) for the user and contract semantics.

## Completed local validation

All results below use the frozen candidate and the pinned toolchain. The complete build explicitly disables dynamic test linking and includes all 200 tracked Solidity sources under the configured roots and pinned dependencies. The resulting compiler input also contains 200 sources, with no test source edits or generated helper inputs. The [build inventory](verification/rights-offers/release-build.json) records the source identities, artifact hashes and bytecode sizes.

| Check | Result |
| --- | --- |
| Complete clean build | Passed; 200 compiler sources |
| Full nonfork suite | 619 passed across 73 suites; zero failures or skips |
| Canonical `test/market` subset | 158 passed across 11 suites |
| New ordinary offer journeys | 14 passed, including contract maker and seller participation, partial fills, cancellation, expiry, receipt transfer and resale |
| New generic non NFT offer call checks | 6 passed; account caller identity, phase and value, protected capital, completion, cleanup and ordinary authorization guards |
| New offer accounting and lifecycle invariant | 128 runs, 8,192 calls, zero handler reverts |
| Existing right accounting and authority invariant | 128 runs, 8,192 calls, zero handler reverts |
| Local NFT lifecycle simulation | Passed |
| Local measurement simulation | Passed |
| Local deployment simulation and binding readbacks | Passed on chain ID 31337 |
| Release evidence generation and exact invocation verification | 12 artifacts, nine derived addresses and nine immutable bound runtime hashes matched |
| Both account implementation opcode checks | Zero executable `DELEGATECALL` and `SELFDESTRUCT`, excluding compiler metadata and PUSH data |

The generic offer call tests use an ordinary local service and target. They directly validate the new offer kernel's call path, which the NFT bid module itself does not use. These tests close that specific runtime evidence gap reported by the economics reviewer. They do not establish compatibility with arbitrary modules or targets, and they do not add a rejecting withdrawal recipient fixture.

The final scripts reuse the complete build. Their Foundry trace parser warnings did not prevent successful execution or assertions. The test suite includes historical regressions as well as canonical tests; the separate canonical count identifies the latter. Fork tests were excluded, and no live chain was accessed.

The [runtime comparison](verification/rights-offers/runtime-comparison.json) reconstructs the graph recorded in the [local manifest](verification/rights-offers/local-deployment.json). Its fee recipient, `0x0000000000000000000000000000000000000fee`, is an explicit local fixture. These predicted addresses and successful local bindings are not public deployment evidence. The deployment harness used 24,513,246 gas across the simulated graph, rather than in one production transaction.

[MEASUREMENTS.md](MEASUREMENTS.md) records current contract sizes, operation costs and renderer measurements. Market has 21,994 runtime bytes and 47,372 initcode bytes including its constructor argument, leaving 2,582 and 1,780 bytes respectively under the enforced limits. The fresh [metadata bound](verification/rights-offers/metadata-bound.json) is 39,264 ABI response bytes, below the configured 196,608 byte limit.

[REPRODUCIBILITY.md](REPRODUCIBILITY.md) explains the archived complete compiler inputs and exact verification. This candidate's archives were generated and checked against the complete native linked Forge build. A separate native Solidity standard JSON replay of the new archive has not been run. The earlier snapshot's replay does not cover this candidate.

## Independent source reviews

Two separate reviewers formed their source models before inspecting project tests and documentation. Their reports preserve the original reviewed file inventories and the evidence available to each reviewer at that time. Neither reviewer claims to have run the final test suite or deployment simulation.

The [source and architecture review](reviews/2026-12-09-rights-offers/independent-source-review.md) covers 28 production and script files. It identified two low severity script discrepancies: a hardcoded evidence success summary retained earlier component counts, and the measurement setup read Market after cooling it. Both were corrected and independently checked in source before the frozen build. The reviewer reported no confirmed contract authority, lifecycle, accounting or preservation defect within the inspected scope.

The [economics and authority review](reviews/2026-12-09-rights-offers/economics/report.md) covers 36 production, script and example files. It reported no confirmed implementation defect in that scope. It documented the deliberate fixed maker and recipient semantics, optional transferable bid position, completion only receipts, bounded discovery, and preserved module economics. Its documentation precision note was addressed by narrowing the offer phase rule to guarded entrypoints. Its observed generic offer call coverage gap prompted the six later local tests described above.

These are independent source passes with separately recorded local correctness evidence. They are not a full external audit, formal proof or deployment approval. Canonical membership and module code commitments do not certify arbitrary permissionless modules or external systems.

## Pinned toolchain

| Input | Value |
| --- | --- |
| Solidity | `0.8.30+commit.73712a01` |
| Foundry | `1.10.1`, commit `7c15a1dd0ca75f2b4d6d7961ac55aacbe5cf6378` |
| EVM and optimizer | Prague, 200 runs, via IR |
| OpenZeppelin | `cab19933c33c2ad1d4c7a84864a3601dddfd16f3` |
| forge-std | `f3dae6e6ee381f25eb6a246f7da9b85c91a68219` |

## Earlier frozen evidence

The prior implementation and tooling were frozen at `58a03e808a9b6e256af3f72f6f89f3083e8f51d1`, with later documentation and review commits ending at the comparison baseline. That source had a recorded 598-test nonfork run, complete compiler archives, native replay and separate independent reviews. Those counts and fingerprints belong to that earlier source.

The [original frozen status](https://github.com/ripe0x/market/blob/83fc7f734a6f1cd9e07904e08242a876c736fbcc/docs/market/STATUS.md), [earlier December 9 reviews](reviews/2026-12-09/README.md), [finding closure record](AUDIT-CLOSURE.md) and original `verification/` records remain available. Their snapshots are not repinned to the ordinary offer changes. Use the matching frozen evidence tool when reproducing an old record. Historical audit prompts retain their named targets.

## Remaining release boundaries

The new source freeze and local evidence are ready for review. The default graph includes both account implementations and the ordinary `NFTBidOffer` module. Its addresses and runtime commitments are newly derived; they must not be substituted with the earlier graph's records. Any subsequent compiled source, constructor term or deployment configuration change requires corresponding evidence updates.

The intended public chain sequence remains Sepolia deployment, complete functionality transactions and readbacks, then a separately authorized mainnet deployment. Confirm the actual production fee recipient and intended signer, verify source, and compare deployed runtime and immutable bindings to the frozen candidate. No public source verification or chain transactions are claimed here.

External collections, royalty policies, reservation targets, recipient usability and application specific outcome requirements retain the assumptions in [SECURITY.md](SECURITY.md). No local test or module runtime hash freezes those dependencies.
