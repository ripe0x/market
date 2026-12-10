# Market verification status

## Market v1 source candidate

December 10, 2026. Candidate [`6ac95f0bb22a9ad11efbec60fc6012dce369eaac`](https://github.com/ripe0x/market/tree/6ac95f0bb22a9ad11efbec60fc6012dce369eaac), tree `0a77c443bc0ff45f131fd91e33506245b949ec74`, on `codex/market-native-fee-rights`. Both factories require a deadline or holder cancellation for any positive unit refund reserve (D654). Ordinary offers retain the separate optional receipt claim (R42 and D653).

Keep the full accepted ERC1155 deployment graph for qualification. The proposed first-party v1 surface is NFT delivery, ordinary bids, reserved operations and the native fee rights. Quantity balances and claims remain native. The quantity and profiled integrations have explicit known-account or known-seller requirements where discovery is incomplete. [Purpose and scope](PURPOSE.md#proposed-v1-launch-surface)

| Check | Result |
| --- | --- |
| Complete nonfork inventory | **711 passed**, including 250 canonical Market tests, across 22 batches. No failures or skips. |
| Deep canonical invariants | **384,000 handler calls**, 128,000 each across actions, offers and series, with zero reverts. |
| Canonical fork | Two real-collection cases passed at Ethereum block 26,559,660, exercising Opepen and Azuki against the canonical Market. |
| Canonical scripts | Local fee lifecycle and cold gas measurement passed. |
| Build, rendering and signed local deployment | Exact 92-source build and 26 artifacts verified. 15 successful signed deployment receipts, resumption after receipt nine and 21 live runtime matches. Reprise's exact runtime matched all 1,202 golden SVGs. |
| Market capacity | **24,047 bytes** of runtime with 529 bytes of headroom. Market creation used **13,962,652 gas** against a declared limit of **15,577,082**, 1,200,134 below the cap. |
| Read-only public preflight | Expected CREATE2 factory matched on both chains and all seven checked signer-independent addresses were vacant in the recorded state. |

[Verification bundle and asset outcomes](verification/v1/README.md)

The v1 build has local and fork evidence. An independent internal source review found no issue with the new refund guard. Independent qualified human review, approval of the public economic outcomes, the signer and permission wallet selections, signed lifecycle with the public configuration, and separately authorized public deployment remain open. Use the [public release runbook](DEPLOYMENT.md#public-rehearsals). R41 supersedes the December 7 mainnet deployment as the launch target.

## Earlier deferred-receipt candidate

The deferred-receipt checkpoint `31c7f97730269fde302564a1242d4268bf3dc792`, tree `df7376cb5bd47ef7189388bcd62b7ef5fb038ef2`, passed 85 focused tests and its signed local deployment rehearsal. Its artifact sizes and gas figures belong to that checkpoint. [Deferred-receipt evidence](verification/erc1155-receipts/README.md)

## Earlier ERC1155 baseline

These results cover the earlier baseline source `767e573896cd13cc3c125768126e58ff5791c345`, tree `cfb8c6c895449514b5f8c567e98be9c7ceaca399`. Foundry 1.10.1 and native Solidity `0.8.30+commit.73712a01`, Prague, via IR, optimizer 200, with pinned remappings and dependencies. Osaka is the local chain hardfork used for the deployment gas plan.

| Check | Result |
| --- | --- |
| Complete nonfork inventory | **709 passed, 0 failed, 0 skipped**, including **248 canonical Market cases**. All 22 batches matched their listed tests. The three canonical invariant campaigns completed 128 runs and 8,192 calls each, **24,576 calls total**, zero handler reverts. [Original CI](https://github.com/ripe0x/market/actions/runs/48574513741) |
| Two local scripts | `LocalLifecycle` and `Measure` exited 0. The lifecycle exercised both fee permissions and retained the already committed NFT fees. Measurements cover the royalty-enabled NFT fixtures. [Original script evidence](verification/erc1155/README.md) |
| Native release graph | 92 compiler sources, 26 selected source-qualified artifacts, zero compiler errors. Portable input SHA-256 `df902d648b95d2dad463f557617d63808b8a7672ee5d1ddb05687c8811d4a342`. [Release build](verification/erc1155/release-build.json) |
| Deploy and readback | On local Osaka chain 31337, 17 creation pins matched before and after, with **21 addresses and 21 bound runtimes** independently matched. Tampered Market creation bytecode failed with `ArtifactMismatch` before deployment. [Passing release CI](https://github.com/ripe0x/market/actions/runs/48588935611) |
| Deployment capacity | 24,021 Market runtime bytes, 555 bytes below EIP-170. Compiler creation bytecode 25,628 bytes, 25,788 including constructor arguments. The 105% gas plan sets 16,484,346 gas for Market creation, 292,870 below EIP-7825. All 15 simulated transactions fit the cap. [Gas plan](verification/erc1155/gas-plan.json) |

The test and local script jobs ran at `eca56ebb88b4dfbf9599742341791723a4456ad7`. Relative to the frozen implementation, their checkouts change only the independently identified deployment script among Solidity sources. The nonfork runner skips script compilation, and neither successful local script imports Deploy. The original release job failed when Foundry refused the independent artifact directory. `c69f1fc` gave only the two validation directories read access in a CI-specific profile. `3321250` added the Osaka gas check after the documented 110% limit exceeded the cap in an otherwise successful dry run. The corrected release job ran at `3321250abf962ac8c20b110927c819c0c04374c2`. The two successful companion jobs and test suite were reused. [Verification bundle](verification/erc1155/README.md)

### Baseline fork coverage and signed rehearsal

The focused Foundry 1.10.1 run of `test/fork/CanonicalMarket.t.sol` passed both cases against Ethereum mainnet state pinned at block 26,559,660 through Tenderly. It exercised live Opepen ERC2981 delivery and a live Azuki NFT bid against canonical ERC1155 Market, including absolute credits and withdrawals. Transactions ran in the test fork. [Fork results](verification/erc1155/CanonicalMarketFork.log)

The exact artifact-bound deployment path produced 15 successful signed receipts on private Osaka Anvil. The runner stopped after nine confirmed transactions, reconciled the receipts and both issued roles, then generated the six remaining transactions from the same node's live state. All 21 independently derived runtime hashes matched live bytecode. Market creation used 13,955,003 gas with a 16,484,346 planned limit. The successful rehearsal spent 0.076734010164763833 simulated ETH in gas. [Signed rehearsal](verification/erc1155/signed-local-rehearsal.json) · [Artifact binding](verification/erc1155/signed-local-bindings.json)

## Historical verification

The previous ERC721 implementation `cd285bd99e5b248246a61783df9bbe0ff0d9ec08` used tree `623e181af53a5ffca1a2c8098612205a683bcc34`. Its 643 nonfork and 182 canonical tests, compiler inputs, addresses and reviews belong to that tree. [Prior status](https://github.com/ripe0x/market/blob/78e09e37614b734d47234ef803b6541ff4a0dc6e/docs/market/STATUS.md), [native fee evidence](verification/native-fee-rights/PUBLICATION.md), [December 9 review](reviews/2026-12-09-full/README.md)
