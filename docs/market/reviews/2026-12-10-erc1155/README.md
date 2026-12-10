# Native ERC1155 internal review record

December 10, 2026. The final implementation is [`767e573896cd13cc3c125768126e58ff5791c345`](https://github.com/ripe0x/market/commit/767e573896cd13cc3c125768126e58ff5791c345), tree `cfb8c6c895449514b5f8c567e98be9c7ceaca399`. The owner approved implementation and iterative internal review in R40.

## Independent passes

| Report | Scope and source | Executed work |
| --- | --- | --- |
| [Architecture](architecture-review.md) | Quantity ownership, accounting, authority, execution identity, examples and fixed deployment. Its 27 file snapshot precedes the last two narrow corrections. | Source review and review of focused test assertions. Runtime test results remain separately attributed. |
| [Correctness](correctness-review.md) | ERC1155 ledger, quantity settlement, fee rights, callback and target boundaries, metadata and final construction. All 35 focal fingerprints match the published source. | Earlier focused batch and fee suites with Foundry 1.7.1; final deployment suite with Foundry 1.10.1, all using exact Solc 0.8.30. |

[Source verification](source-verification.json) independently compares the report inventories with Git objects and working files. Twenty five architecture fingerprints match the final source. Its two later changes are explicitly covered by the final correctness pass: Market's separate exact-codehash-bound metadata deployment, and the target's narrow earned-revenue withdrawal. The original architecture report remains unchanged rather than acquiring a source scope it did not read.

## Root adjudication

The initial review found overly broad resource grants for the shared executor, missing wallet access to frozen recovery funds and an unnecessary requirement that every series holder claim before unrelated terminal surplus could leave. Each was corrected. The correctness review also identified the missing target revenue payout and added direct ERC1155 batch and Series income collection coverage.

Root retained the existing renderer boundary assertions and corrected the outer gas reserve. The final deployment check identified narrow EIP7825 estimation headroom; the stateless structural helper was moved to a separate transaction and bound by its exact compiled runtime. Focused construction tests verify wrong-helper and wrong-factory rejection, actual metadata reads, immutable bindings and deterministic addresses after previous factory use.

The final test fixture revision removes repeated creation bytecode from the compiler workload. It reads the exact source-qualified artifacts and performs normal CREATE with unchanged constructor arguments, caller and nonce semantics. The correctness pass independently checked fidelity and exact byte equality for nine production components. No production code or compiler setting changed in that correction.

No remaining confirmed implementation issue was identified within the declared review scopes. The full final build, regression, invariant, lifecycle, deployment and source evidence is recorded separately in [STATUS.md](../../STATUS.md) and the [ERC1155 verification bundle](../../verification/erc1155/README.md). Earlier focused counts are not added to the complete suite as extra passing tests.

These are internal AI reviews with bounded coverage. They do not certify arbitrary permissionless modules, mutable external targets, every wallet or public chain deployment. [INTERNAL-REVIEW.md](../../INTERNAL-REVIEW.md) records the design, tweet comparison and material integration limits.
