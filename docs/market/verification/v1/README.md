# Market v1 candidate verification

Frozen source `6ac95f0bb22a9ad11efbec60fc6012dce369eaac`, tree `0a77c443bc0ff45f131fd91e33506245b949ec74`. Foundry 1.10.1 and native Solidity `0.8.30+commit.73712a01`, Prague, via IR, optimizer 200, pinned remappings and submodules. Execution scopes and source snapshots are recorded separately. [Reproduction guide](../../REPRODUCIBILITY.md)

## Execution and deployment

| Check | Result |
| --- | --- |
| Complete nonfork inventory | Exit 0. 711 passed, including 250 canonical Market tests, across 22 exact-path batches. Zero failures or skips. The enumerated and executed inventories match. [Results](nonfork-summary.json.gz) · [Scope](nonfork-scope.json.gz) · [Runner output](nonfork.log) |
| Deep invariants | Exit 0. 1,000 runs and 128,000 calls each for actions, offers and series, totaling 384,000 calls and zero handler reverts. Ran the pinned invariant profile with failure on revert. [Deep campaign output](canonical-deep.log) |
| Canonical collection fork | Exit 0. Two cases passed with real Opepen and Azuki NFTs at Ethereum block 26,559,660 through the Tenderly public gateway. The test observes call base fee and gas price of 1,275,402,941 and 2,000,000,000 wei respectively in the fork. [Fork output](canonical-fork.log) |
| Canonical scripts | The local lifecycle demonstrated both fee rights, protected proceeds, and grandfathered NFT fees. Cold gas measuring used 100 bps module fees and a 500 bps royalty fixture. Both scripts exited 0. [Lifecycle output](LocalLifecycle.log) · [Gas output](Measure.log) |
| Strict release graph | 92 sources, 26 selected artifacts, no compiler errors and pinned fixed kernels. The reproduced native invocation matched the frozen source byte for byte. Exact-run verification exited 0 with all 26 artifacts, 21 addresses and 21 immutable-bound runtime comparisons matching. [Build record](release-build.json) · [Kernel check](kernel-hashes.log) · [Exact verification](exact-verify.log) · [Runtime comparison](runtime-comparison.json) |
| Signed local deployment | Exit 0. 15 zero-value transactions with disposable wallets on private Osaka Anvil chain 31337. The runner processed nine receipts, resumed from live state after fee-right initialization and confirmed six more. 21 runtime matches. Total 49,213,654 receipt gas and 0.076750019972177558 simulated ETH, with zero real ETH. [Receipts](signed-local-rehearsal.json) · [Manifest](local-deployment.json) |
| Exact renderer | Exit 0. Independently deployed exact native Reprise creation bytes to private Osaka Anvil. Its runtime matched the canonical rehearsal. All 1,202 tracked direct SVG calls returned the expected length and SHA-256. Paid 0.008277774 simulated ETH in gas. [Renderer results](renderer-parity.json) |
| Public state preflight | No sends. The expected factory runtime matched and seven signer-independent candidate addresses were vacant on both Sepolia and Ethereum at the recorded blocks. Fee-right ownership, dependent addresses and live gas limits require exact public inputs and a new preflight. [Chain reads](public-preflight.json) |

Market runtime is **24,047 bytes**, 529 below the EIP-170 cap. Its 25,654-byte creation code is 25,814 bytes with constructor arguments. Its signed local creation used **13,962,652 gas** at 1,531,187,106 wei effective gas price, and a block base fee of 531,187,106 wei. The plan declared **15,577,082 gas**, leaving 1,200,134 gas beneath the EIP-7825 transaction cap. Actual consumption rose slightly from the receipt candidate while the estimate fell. The current receipt establishes the local transaction, and the public plan must measure again.

## Asset outcomes

These outcomes come from the current test inventory. Fixture balances are ETH and the amounts in this table exclude gas. The fork cases use real collections and primarily prove counterparties, royalties and credits at a pinned state. The signed deployment scope checks gas and bindings.

| Case | Absolute result |
| --- | --- |
| New funding without a refund exit | At 100 units with 0.10 ETH backing each, both factories reject both usage modes when neither expiry nor cancellation is available. All 10 ETH stays with the issuer and the Market creation nonce remains unchanged. |
| Target refuses, then holder exits | A failed use leaves 10 ETH and 100 units intact. For either cancellation or the deadline path, a holder of 40 units receives and withdraws 4 ETH. The other 60 retain 6 ETH in reserve. The target receives zero. |
| Full reserved mint capacity and wind-down | A 10 ETH deposit reserves 100 units. A primary purchase sends 2 ETH to the issuer's credit and a secondary sale allocates 1.20 ETH to the seller. Three mints use 0.30 ETH. The 97 unused units retain 9.70 ETH of reserves. Expiry releases target capacity and assigns 0.30, 0.40 and 9.00 ETH in new claims to their three holders. |
| Reserved operation discovered from the resource | The caller pays 0.15 ETH. A 0.10 ETH acquisition and 0.05 ETH exercise go to the issuer's credit, the target receives zero, the grant is consumed and the requested setting changes. The executing consumer receives the receipt. |
| Real-collection delivery | A 1 ETH Opepen sale funded with 1.05 ETH credits 0.965 ETH to the seller, 0.025 to the royalty recipient, 0.01 to Income and 0.05 to the buyer. The delivery and withdrawals preserve those destinations. |
| Real-collection ordinary bid | A 1.10 ETH Azuki bid allocates 0.99 to the seller, 0.01 to Income and 0.10 to maker recovery. NFT delivery and payout entitlement are complete before the optional maker receipt. |
| Fee rights | New at 25 bps allocates 0.0025 ETH on a 1 ETH commitment. Existing at 100 bps still allocates 0.01 ETH. The former Income holder keeps already allocated claims. The new holder can collect pending and later fees. |

Additional tested scenarios include underfunding, rejected delivery and receipt callbacks, stale orders, partial fills, and independent holder balances. Economic risks and external dependencies are described in [security boundaries](../../SECURITY.md). Launch-specific fee and token exposure, market demand, gas-spike liquidity, actual wallet operation and signed public lifecycle remain conditions for later acceptance. [Public acceptance outcomes](../../DEPLOYMENT.md#public-rehearsals)
