# Market verification status

## Native ERC1155 redesign, December 10

The owner approved the redesign in R40. The working candidate now implements unique and quantity ERC1155 ownership, partial native trading, unit claims and use receipts, fixed kernel deployment helpers, and concrete scoped execution profiles. Internal review has produced revisions to shared target entitlement, wallet recovery, terminal series surplus and metadata return gas budgeting. Final combined validation and source binding are in progress.

The implementation evidence for this candidate will be recorded above the historical snapshot below. The earlier ERC721 counts and deployment graph do not validate the changed contracts. No public deployment or merge has occurred.

## Historical ERC721 verification snapshot

The remainder of this record is retained for its explicitly frozen source and is superseded for the current implementation by the December 10 section above.

Market `1.0.0` is the first canonical release and has not been publicly deployed. The current candidate adds native Income and Rate permission NFTs and explicitly accepted activation fee terms. Its complete build, full local regression suite, lifecycle and deployment simulations, and exact invocation evidence verification are recorded for the frozen source below.

The renewed full internal source review is complete, at the owner's explicit request. [INTERNAL-REVIEW.md](INTERNAL-REVIEW.md) records its recommendations, standards decision, tweet comparison and material tradeoffs. The three separate passes found no confirmed implementation defect within their declared scope. Owner design confirmation remains open and precedes deployment preparation. Earlier test counts remain supporting execution evidence and are not presented as another test run.

The Income permission collects assigned credits and available capital while preserving existing beneficiary claims. The Rate permission changes only the default offered to future NFT accounts, within the immutable zero through 100 basis point limit. Existing accounts retain their accepted terms. Both permissions are ordinary Market rights, issued once to fixed initial owners during deployment setup and listed only by their holders. See [FEE_RIGHTS.md](FEE_RIGHTS.md).

## Frozen candidate

| Identity | Value |
| --- | --- |
| Review branch | `codex/market-native-fee-rights` |
| Published implementation source | `cd285bd99e5b248246a61783df9bbe0ff0d9ec08` |
| Original local implementation source | `1ea401ff58dfb1fa558adeac7a24e1bf470f9fab` |
| Source tree | `623e181af53a5ffca1a2c8098612205a683bcc34` |
| Comparison baseline | `cfd1bdc10f188a8b47be823570a73ff2778b020e` |
| Validation date | December 9, 2026 |

The change adds `NFTFeeRights`, a narrow fee policy interface and fee snapshots in the NFT modules. It preserves the separate right and ordinary offer account models. The core contracts, Reprise artwork algorithm and approved artwork handoffs are unchanged from the comparison baseline. The default deployment uses `NFTBidOffer`; the transferable `NFTBidAction` remains optional. Current account semantics are described in [OFFERS.md](OFFERS.md) and [MODULES.md](MODULES.md).

The published and original implementation commits have the identical complete Git tree. [PUBLICATION.md](verification/native-fee-rights/PUBLICATION.md) records the mapping and preserves the original commits. Original compilation, tests, lifecycle, measurements and source reviews retain their original attribution. Local deployment and evidence verification were subsequently repeated with the published source reference.

## Completed local validation

The complete linked build contains 205 repository and dependency sources and exactly 205 compiler inputs, with no source edits or generated helper inputs. Dynamic test linking was disabled. The successful build log was recovered from the implementation session; the resumption used that build and verified its inputs, artifacts and deployment evidence against the frozen source. The [build inventory](verification/native-fee-rights/release-build.json) records the exact identities. The [validation record](verification/native-fee-rights/validation.json) separates recovered and newly executed evidence.

| Check | Result |
| --- | --- |
| Complete linked build | Passed; 205 compiler sources, Solidity 0.8.30 |
| Full nonfork suite | 643 passed across 75 suites; zero failures or skips |
| Canonical `test/market` subset | 182 passed across 13 suites |
| Native fee rights and snapshot checks | 24 passed across two suites; included in the full and canonical counts |
| Ordinary offer journeys and generic offer calls | 14 journeys and six call checks passed; included in the full and canonical counts |
| Right accounting and authority invariant | 128 runs, 8,192 calls, zero handler reverts |
| Offer accounting and lifecycle invariant | 128 runs, 8,192 calls, zero handler reverts |
| Native fee rights lifecycle simulation | Passed; both rights purchased and exercised, existing rates and prior claims preserved |
| Local operation measurement simulation | Passed; fixture and scope described in [MEASUREMENTS.md](MEASUREMENTS.md) |
| Local deployment simulation and binding readbacks | Passed on chain ID 31337 with distinct test owners |
| Release evidence generation and exact invocation verification | 13 artifacts, 12 derived addresses and 12 bound runtime hashes matched |
| Both account implementation opcode checks | Zero executable `DELEGATECALL` and `SELFDESTRUCT`, excluding compiler metadata and PUSH data |

The focused fee tests cover one time issuance, fixed initial owners, transferred execution authority, bounded rate changes, exact creator consent, preserved account fees, atomic acquisition and exercise, pending income transfer, and protected beneficiary claims. The rejected withdrawal recipient case preserves the allocated income claim. These checks do not establish compatibility with arbitrary modules, targets or holder contracts.

The [local lifecycle](../../script/market/LocalLifecycle.s.sol) buys the Rate permission and changes the default from 100 to 50 bps. It verifies that an existing delivery keeps 100 bps and a new delivery accepts 50 bps. It then completes both NFT deliveries, sells and exercises the Income permission, preserves the previous owner's claim and sale proceeds, transfers a completed receipt and withdraws the resulting credits.

The test suite includes historical regressions as well as canonical tests; the separate canonical count identifies the latter. Fork tests were excluded. The scripts reused the complete build, and Foundry trace parser warnings did not prevent their execution or assertions. No live chain, signing account or broadcast was used.

The [runtime comparison](verification/native-fee-rights/runtime-comparison.json) reconstructs the graph recorded in the [local manifest](verification/native-fee-rights/local-deployment.json). Initial Income and Rate owners `0x0000000000000000000000000000000000000fee` and `0x0000000000000000000000000000000000000bee` are explicit local fixtures. The fee recipient is the derived Income account, not either holder address. Initialization used Market CREATE nonces 4 and 5. These addresses and successful local bindings are not public deployment evidence. The latest deployment harness used 28,158,378 gas across the simulated graph with the published source reference, rather than in one production transaction. The original local source reference run used 28,158,828 gas and remains preserved in the publication record.

[MEASUREMENTS.md](MEASUREMENTS.md) records current artifact sizes and operation observations. Market remains 21,994 runtime bytes and 47,372 initcode bytes including its constructor argument, leaving 2,582 and 1,780 bytes respectively under the enforced limits. The new fee policy has 8,218 runtime bytes. Current metadata regression tests pass their existing response and gas budgets; historical renderer sample maxima are not presented as fresh measurements.

[REPRODUCIBILITY.md](REPRODUCIBILITY.md) explains the complete compiler archives and exact verification. The current record verifies the complete Forge build and its archived inputs. A separate native Solidity standard JSON replay has not been run for this candidate; an earlier snapshot's replay does not cover it.

## Renewed full internal review

The [December 9 full review](reviews/2026-12-09-full/README.md) is separate from the narrower native fee reviews below. Architecture, defensive correctness and economics reviewers each read all 32 canonical contracts and formed independent source models. Their inventories distinguish complete reading from selected supporting material and inventory only entries. Root verified the canonical source hashes against the published implementation, checked official standards and adjudicated the full reports.

No confirmed implementation defect, new required test gate or production correction was identified. The recommendation is to retain the current architecture while explicitly confirming lifetime accepted fees and separate Income and Rate ownership. Documentation now explains that earlier low fees can persist in long lived accounts and that bid capacity counts purchases, not guaranteed distinct holdings. ERC721 remains the current ownership standard; quantity and ERC7513 profiles remain separate future design work.

No source, test, script, dependency or compiler configuration change accompanied this review. No executable test was rerun merely to repeat the existing count. [Source verification](reviews/2026-12-09-full/source-verification.json), [adjudication](reviews/2026-12-09-full/adjudication.json) and unmodified independent reports preserve the evidence and limits. These internal AI source reviews do not replace an external audit or establish public chain behavior.

## Earlier independent fee source reviews

Two separate AI source reviews cover the native fee permission change and its relevant existing accounting and authority paths. Neither reviewer compiled, ran the final suite, simulated transactions or used a public chain. Execution results are recorded separately above.

The [economics and composition review](reviews/2026-12-09-native-fee-rights/economics/report.md) reports no confirmed contract correctness defect in its inspected scope. It records the two permissions' different incentives, immutable existing fees, protected claims, bounded income collection and ordinary Market composition. Its one low severity documentation precision item was corrected: setting the future default to zero does not remove fees already accepted by existing accounts. The accompanying inventory contains 29 files and matches the reviewed working source.

The [source correctness review](reviews/2026-12-09-native-fee-rights/source/independent-source-review.md) is pinned to the implementation commit and tree above. It reports no confirmed correctness defect in the inspected issuance, authorization, fee snapshot, collection, deployment and evidence paths. Its inventory distinguishes primary source inspection, supporting paths, documentation and test-name inspection. It did not independently validate test assertions or reported execution results.

These source reviews do not constitute a full external audit, formal proof or deployment approval. Canonical account membership and module code commitments do not certify arbitrary permissionless modules or external systems. Review inventories and the frozen source identify the scope of each conclusion; subsequent inspected-source changes need a scoped followup.

## Pinned toolchain

| Input | Value |
| --- | --- |
| Solidity | `0.8.30+commit.73712a01` |
| Foundry | `1.10.1`, commit `7c15a1dd0ca75f2b4d6d7961ac55aacbe5cf6378` |
| EVM and optimizer | Prague, 200 runs, via IR |
| OpenZeppelin | `cab19933c33c2ad1d4c7a84864a3601dddfd16f3` |
| forge-std | `f3dae6e6ee381f25eb6a246f7da9b85c91a68219` |

## Earlier frozen evidence

The preceding rights and offers implementation was frozen at `fb6783ecb1b0fc568d6c98f6e493284a2fa8876b`, with documentation and review publication at `cfd1bdc10f188a8b47be823570a73ff2778b020e`. It recorded 619 nonfork tests, 158 canonical tests, 12 artifacts, nine derived addresses and nine bound runtimes. Its [frozen status](https://github.com/ripe0x/market/blob/cfd1bdc10f188a8b47be823570a73ff2778b020e/docs/market/STATUS.md), [verification bundle](verification/rights-offers/README.md) and [independent reviews](reviews/2026-12-09-rights-offers/README.md) retain that source scope.

The earlier canonical implementation and tooling were frozen at `58a03e808a9b6e256af3f72f6f89f3083e8f51d1`, with later documentation and review commits ending at `83fc7f734a6f1cd9e07904e08242a876c736fbcc`. Its recorded 598-test run, native compiler replay and original evidence remain scoped to that source. The [earlier frozen status](https://github.com/ripe0x/market/blob/83fc7f734a6f1cd9e07904e08242a876c736fbcc/docs/market/STATUS.md), [December 9 reviews](reviews/2026-12-09/README.md) and [finding closure record](AUDIT-CLOSURE.md) remain available.

Historical audit prompts retain their named targets. Use the matching frozen evidence tool when reproducing an old record. Older test counts, addresses, artifact hashes and reviews are not reassigned to the native fee rights change.

## Remaining release boundaries

The current source and local evidence are ready for review. The default graph now includes the fee policy and its two ordinary permission accounts in addition to both account implementations and the default NFT modules. Any subsequent compiled source, constructor term or deployment configuration change requires corresponding evidence updates.

Design confirmation and the renewed internal review come first. Later public acceptance work remains Sepolia deployment, complete functionality transactions and readbacks, then a separately authorized mainnet deployment. That later work must select actual initial Income and Rate holders and the intended signer, verify source, and compare deployed runtime and immutable bindings to the frozen candidate. The permission account addresses depend on Market's creation history at initialization, so actual accounts and recipient bindings must be checked on the selected chain. No public source verification or chain transactions are claimed here.

External collections, royalty policies, reservation targets, recipient usability and application specific outcome requirements retain the assumptions in [SECURITY.md](SECURITY.md). No local test or module runtime hash freezes those dependencies.
