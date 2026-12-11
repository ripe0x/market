# Market 1.0.0 internal completion record

> Follow-up: the subsequent implementation changes and exact qualification are recorded in [FOLLOWUP.md](FOLLOWUP.md). The record below remains source-bound historical evidence.

**Qualified canonical candidate:** `56671831b470329ab517a915d4695ae13d8bd584`  
**Complete successful qualification:** [run 97](https://github.com/ripe0x/market/actions/runs/48814731996)  
**Date:** December 11, 2026

The owner instructed completion of the decision reconciliation. The canonical protocol implementation, local verification, unsigned release planning, read-only preflight and representative native client inspection/simulation are implemented and tested. This is a pre-audit candidate, not an independently audited or authorized production release.

The [original reconciliation](scoped-actions/DECISION-RECONCILIATION.md) is retained as historical input. The complete prior checkout remains accessible at [378901a](https://github.com/ripe0x/market/tree/378901aa3ffa42ea50960521c2558f42e30a92a7) and on archive/market-before-canonical-cutover. The separate experiment branch remains intact. No public deployment, merge, real asset operation or production signing occurred.

## Completion against the earlier checklist

| Item | Status | Evidence / remaining boundary |
| --- | --- | --- |
| Agreed functional architecture and reductions | Implemented and requalified | Current API.md and DECISIONS.md; nine of ten relocated scoped contract source blobs are byte-identical, Metadata changes only its contract name and relative interface import. |
| Custody assurance | Focused abstract proof and EVM verification completed | Z3 proves 11 transition obligations covering solvency, bounded arithmetic, caller-owned credit, exact delta and surplus. Existing EVM withdrawal/rollback and stateful accounting tests plus bounded callback models remain. Full Solidity/EVM formal proof is not claimed. |
| Fixed-beneficiary conditional collateral | Completed | test/market/Assurance.t.sol demonstrates exact partial expenditure, native acquisition and remaining fixed refund on surrender. |
| Canonical paths/version/CI | Completed on review branch | VERSION 1.0.0 is release target; contracts/, examples/market/, test/market/, script/market/, docs/market/, primary CI for main and pull requests. No production merge. Superseded generations preserved at archival checkout. |
| Artwork preservation | Completed | All 278 protected handoff, fixture and renderer blobs compared unchanged. 1,202 golden SVGs passed. Reprise script-build runtime differs from older evidence; exact new artifact readback verified. |
| Exact transaction verification | Completed for private rehearsal | All 21 actual transaction and receipt responses checked, including declared gas limits, gas used, chain, sender, nonce, value and calldata. All six top-level CREATE inputs include exact constructor ABI bytes. Initialization call bound to expected fee application. |
| Exact artifact/runtime provenance | Completed for private configuration | Reconstruct expected immutable slots by compiler AST identifier, then compare complete runtime bytes. Independent CREATE address and immutable-role CREATE2 derivation; exact clone payloads and commitments. |
| Unsigned release planning | Implemented and validated | prepare_release.py exports source-bound ABI/bytecode package, all ten predicted addresses/runtime hashes, ordered unsigned transaction plan; compare with actual private deployment. |
| Read-only preflight tooling | Implemented and validated locally | preflight_release.py checks plan, chain, nonce, pending nonce, balance for supplied budget, address code/nonce/balance vacancy and observed block. Public flag is read-only; actual production configuration and public state check remain unperformed. |
| Representative wallet compatibility | Completed | Safe v1.4.1 historical fork; no core adapter. Not comprehensive certification of all wallets or ERC4337. |
| Client inspection and simulation | Implemented in separate client review branch | [Client commit 3ac856f](https://github.com/ripe0x/market-client/commit/3ac856fdefe020078d6baae66b34eef298442c25), [client run 2](https://github.com/ripe0x/market-client/actions/runs/48814927348). New /native-preview route, exact native ABI subset, deployment identity, quote, inspect and RPC simulation. Both protocol/web typechecks and seven tests passed, including actual private deployment. |
| Full client/indexer conversion and launch UI | Open | Historical client plan/v1 implements earlier NFT order semantics. New preview does not replace all legacy listing, indexer, discovery or wallet-write flows. Do not retarget old app to new Market. |
| Independent qualified security/economic audit | Open, mandatory | Current AUDIT.md and source-bound qualification package available. No independent human audit, third-party attestation or claim of airtight security. |
| Actual production configuration and final release freeze | Open, mandatory | Role owners, deployer, fee, signer procedure, network and actual nonce need owner confirmation. Freeze exact reviewed package/digest; re-run with confirmed configuration. |
| Public testnet and mainnet | Open, separate approval | Public state preflight, dry-run and signer authorization, public testnet rehearsal/readback, then separately approved mainnet release. No public broadcast. |

## Executed evidence

The first canonical run [95](https://github.com/ripe0x/market/actions/runs/48812826564) passed contract/fork/art/model tests but its new verifier rejected the CLI transaction JSON format. This was a tooling failure, not counted as a completed qualification. Run [96](https://github.com/ripe0x/market/actions/runs/48813366175) used standard raw RPC transaction/receipt responses and passed all stages. Run [97](https://github.com/ripe0x/market/actions/runs/48814731996) additionally passed complete offline identity derivation and read-only private-chain preflight before signing.

| Check at exact final tested revision | Result |
| --- | --- |
| Solidity 0.8.30 / Foundry 1.10.1, pinned dependency configuration | Built |
| Active Market regression and assurance tests | 57 passed, zero failures/skips |
| Standard independent stateful model | 8,192 EVM handler calls, zero unexpected reverts |
| Deep independent stateful model | 128,000 EVM handler calls, zero unexpected reverts |
| Indexed heap fuzz | 1,000 runs, 1,024-bid stress retained |
| Abstract models | 410,000 generated/attempted cases, 28,800 bounded vault cases, plus 4,848 finite states and 17,179 transitions |
| SMT arithmetic model | 11 unsatisfiable counterexample queries |
| Historical Ethereum fork | Opepen, Azuki and Safe v1.4.1, three passed |
| Approved Reprise renderer | 12 tests passed, 1,202 exact reference comparisons |
| Private unsigned plan and preflight | Ten expected vacant addresses before signing, planned runtime hashes derived from artifact templates and expected immutable values |
| Private signed deployment | Seven successful transactions; exact inputs match plan |
| Private signed trading lifecycle | Fourteen successful transactions; ownership, royalties, fee roles, credit and escrow readback |
| Runtime comparison | Ten exact expected runtimes including immutable role clones |
| Client compiler ABI check / unit / local integration | Six unit/ABI tests and one local integration test passed; both TypeScript checks passed |

The client pin `65aaf420bcc6fce3b6ba3c60db251ab1ef091ca8` differs from the final qualified protocol revision only in workflow, deployment documentation and release/preflight Python tooling. Contract source is unchanged across the two commits.

The final signed local Market deployment uses 6,637,362 gas; maximum declared gas across all 21 transactions is 8,628,570. All satisfy the applicable 16,777,216 cap. Total deployment gas used is 15,160,160 across seven transactions; trading lifecycle totals 3,957,589 across fourteen. Market runtime 20,587 bytes, headroom 3,989 bytes, Action 8,551 bytes, Payments 850 bytes, Metadata 5,330 bytes. Market initcode 31,029 bytes before its constructor argument; exact top-level initcode including arguments checked. Signed Reprise runtime 18,860 bytes for this script compilation; the renderer source and approved fixtures are unchanged. These are local measurements, not a production gas guarantee.

## Proof scope

The Payments symbolic proof models a funded deposit and authorized debit as integer and mapping transitions. Its assumptions are an initially valid aggregate liability, actual caller identity, checked arithmetic and atomic EVM rollback. It proves the specified transition properties; it does not itself prove the correspondence of arbitrary compiled bytecode, all callback paths or external targets. The Solidity suite, independent ledger and private transaction readbacks provide separate evidence. Independent review still must assess the actual implementation.

## Evidence artifacts and handoff

- [Run 97 core artifact](https://github.com/ripe0x/market/actions/runs/48814731996/artifacts/16537224647), SHA-256 reported by GitHub: e71c4a21903d078983078bab7dcbc1717591aab02dfca652ceebea1a03c82492. Contains build, tests, model, SMT logs, offline packages, preflight, signed receipts, full ABI and bytecode manifest, exact readback.
- [Run 97 fork artifact](https://github.com/ripe0x/market/actions/runs/48814731996/artifacts/16536094859), SHA-256 reported by GitHub: 9c143bf044dce9bb0f0409bf916454b1f3b4ccb809014c090ed39eb9e47ee2cf.
- [Run 97 artwork artifact](https://github.com/ripe0x/market/actions/runs/48814731996/artifacts/16538350684), SHA-256 reported by GitHub: 58bf9d491130137357d0e2496a2b65b30326c67ac69cc9db2baf9d68db1b8de0.
- [Client review branch](https://github.com/ripe0x/market-client/tree/codex/native-market-integration), [client integration instructions](https://github.com/ripe0x/market-client/blob/3ac856fdefe020078d6baae66b34eef298442c25/NATIVE-INTEGRATION.md).

The workflow logs and artifact metadata were reviewed; ZIP digests were not independently recomputed in this pass. Preserve exact artifact evidence before public review and final freeze.

## Remaining sequence

Keep the functional architecture closed unless a concrete issue requires a change. Complete the native client/indexer launch integration separately, with the exported ABI and actual approved deployment configuration. Submit the exact qualified candidate and evidence to independent qualified review. Resolve and regression-test findings, confirm production configuration and economic residual acceptance, freeze/requalify the exact public artifacts, then perform separately authorized public rehearsal and deployment.

The local release tooling is ready for review; it is not a public signing tool. No claim is made that all production release gates or the entire web application are complete.
