# Market verification status

## Current ERC1155 candidate

December 10, 2026. The native ERC1155 implementation on `codex/market-native-fee-rights` is frozen at [`767e573896cd13cc3c125768126e58ff5791c345`](https://github.com/ripe0x/market/tree/767e573896cd13cc3c125768126e58ff5791c345), tree `cfb8c6c895449514b5f8c567e98be9c7ceaca399`. It implements R40 and D638 through D642. The [owner review](reviews/2026-12-10-erc1155/owner-review.md) covers architecture, acceptance scenarios, standards, economics and open integration decisions.

[R41](../../OWNER-REQUIREMENTS.md#fresh-canonical-deployment-2026-12-10) supersedes the December 7 mainnet deployment as the launch target. The accepted canonical graph will be deployed fresh after owner review and separate authorizations. The current graph has local evidence only.

## Verification completed

Foundry 1.10.1 and native Solidity `0.8.30+commit.73712a01`, Prague, via IR, optimizer 200, with pinned remappings and dependencies. Osaka is the local chain hardfork used for the deployment gas plan.

| Check | Result |
| --- | --- |
| Complete nonfork inventory | **709 passed, 0 failed, 0 skipped**, including **248 canonical Market cases**. All 22 batches matched their listed tests. The three canonical invariant campaigns completed 128 runs and 8,192 calls each, **24,576 calls total**, zero handler reverts. [Original CI](https://github.com/ripe0x/market/actions/runs/48574513741) |
| Two local scripts | `LocalLifecycle` and `Measure` exited 0. The lifecycle exercised both fee permissions and retained the already committed NFT fees. Measurements cover the royalty-enabled NFT fixtures. [Original script evidence](verification/erc1155/README.md) |
| Native release graph | 92 compiler sources, 26 selected source-qualified artifacts, zero compiler errors. Portable input SHA-256 `df902d648b95d2dad463f557617d63808b8a7672ee5d1ddb05687c8811d4a342`. [Release build](verification/erc1155/release-build.json) |
| Deploy and readback | On local Osaka chain 31337, 17 creation pins matched before and after, with **21 addresses and 21 bound runtimes** independently matched. Tampered Market creation bytecode failed with `ArtifactMismatch` before deployment. [Passing release CI](https://github.com/ripe0x/market/actions/runs/48588935611) |
| Deployment capacity | 24,021 Market runtime bytes, 555 bytes below EIP-170. Compiler creation bytecode 25,628 bytes, 25,788 including constructor arguments. The 105% gas plan sets 16,484,346 gas for Market creation, 292,870 below EIP-7825. All 15 simulated transactions fit the cap. [Gas plan](verification/erc1155/gas-plan.json) |

The test and local script jobs ran at `eca56ebb88b4dfbf9599742341791723a4456ad7`. Relative to the frozen implementation, their checkouts change only the independently identified deployment script among Solidity sources. The nonfork runner skips script compilation, and neither successful local script imports Deploy. The original release job failed when Foundry refused the independent artifact directory. `c69f1fc` gave only the two validation directories read access in a CI-specific profile. `3321250` added the Osaka gas check after the documented 110% limit exceeded the cap in an otherwise successful dry run. The corrected release job ran at `3321250abf962ac8c20b110927c819c0c04374c2`. The two successful companion jobs and test suite were reused. [Verification bundle](verification/erc1155/README.md)

## Canonical fork coverage and signed local rehearsal

The focused Foundry 1.10.1 run of `test/fork/CanonicalMarket.t.sol` passed both cases against Ethereum mainnet state pinned at block 26,559,660 through Tenderly. It exercised live Opepen ERC2981 delivery and a live Azuki NFT bid against canonical ERC1155 Market, including absolute credits and withdrawals. Transactions ran in the test fork. [Fork results](verification/erc1155/CanonicalMarketFork.log)

The exact artifact-bound deployment path produced 15 successful signed receipts on private Osaka Anvil. The runner stopped after nine confirmed transactions, reconciled the receipts and both issued roles, then generated the six remaining transactions from the same node's live state. All 21 independently derived runtime hashes matched live bytecode. Market creation used 13,955,003 gas with a 16,484,346 planned limit. The successful rehearsal spent 0.076734010164763833 simulated ETH in gas. [Signed rehearsal](verification/erc1155/signed-local-rehearsal.json) · [Artifact binding](verification/erc1155/signed-local-bindings.json)

The production signer and permission wallets still require selection and verification, followed by chain-specific receipt and explorer readbacks in an authorized release.

## Owner review and deployment boundary

The [deployment readiness review](reviews/2026-12-10-erc1155/release-readiness.md) compares current behavior with [Market’s purpose](PURPOSE.md) and records the remaining design and release gates. Its scope is the frozen ERC1155 implementation above.

The main design gap is onchain lookup for some shipped quantity and profiled actions. Owner review also covers fixed-maker receipt compatibility, permanently committed series ETH and the narrow deployment margin. The current evidence covers local fixtures and nonfork tests, including three canonical invariant campaigns. Public-chain rehearsal, production permission owners and signer selection, external review and broadcast approvals remain ahead of launch. [Owner review](reviews/2026-12-10-erc1155/owner-review.md), [deployment steps](DEPLOYMENT.md)

## Historical verification

The previous ERC721 implementation `cd285bd99e5b248246a61783df9bbe0ff0d9ec08` used tree `623e181af53a5ffca1a2c8098612205a683bcc34`. Its 643 nonfork and 182 canonical tests, compiler inputs, addresses and reviews belong to that tree. [Prior status](https://github.com/ripe0x/market/blob/78e09e37614b734d47234ef803b6541ff4a0dc6e/docs/market/STATUS.md), [native fee evidence](verification/native-fee-rights/PUBLICATION.md), [December 9 review](reviews/2026-12-09-full/README.md)
