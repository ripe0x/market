# Deferred ordinary offer receipt verification

Source `31c7f97730269fde302564a1242d4268bf3dc792`, tree `df7376cb5bd47ef7189388bcd62b7ef5fb038ef2`. Foundry 1.10.1 and native Solidity `0.8.30+commit.73712a01` used Prague, via IR, optimizer 200 and the pinned dependency revisions.

## Focused behavior

```bash
forge test \
  --match-path '{test/market/Offers.t.sol,test/market/OfferCalls.t.sol,test/market/OfferInvariant.t.sol,test/market/RepriseMetadata.t.sol,test/market/Deployment.t.sol,test/market/FeeRights.t.sol,test/market/FeeSnapshots.t.sol,test/RepriseRenderer.t.sol,test/fork/CanonicalMarket.t.sol}' \
  --skip script --no-dynamic-test-linking --use "$MARKET_SOLC" --offline
```

Exit 0 with 85 passes, zero failures and zero skips across 10 suites. The two collection fork cases use Ethereum block 26,559,660 over the Tenderly public gateway. The offer invariant recorded 128 runs and 8,192 calls, with zero handler reverts. [Focused test log](focused-tests.log)

The new regression fills a 1 ETH bid funded with 1.25 ETH by a contract maker that cannot receive ERC1155 tokens. It checks NFT delivery, 0.94 ETH credited to the seller, 0.05 ETH credited to the royalty recipient, 0.01 ETH credited to the fee Income account and a 0.25 ETH return to the original maker. The maker can route a separate claim to a compatible recipient after a rejected claim, and a successful claim permanently consumes the entitlement.

## Exact release artifacts and signed rehearsal

The exact 92-source native standard JSON compilation selected 26 artifacts and completed without compiler errors. The release evidence verifier ran with `--exact-run` and exited 0 with all 26 artifacts, 21 addresses and 21 immutable-bound runtime comparisons matching. The portable input SHA-256 is `5f88ddd62034bfabcffe7e8736c03d2ec29120b8167e47e0be7521827b5bc8ef`. [Build record](release-build.json) · [Runtime comparison](runtime-comparison.json) · [Reproduction commands](../../REPRODUCIBILITY.md)

The [signed local runner](../../DEPLOYMENT.md#signed-local-rehearsal) exited 0 on private loopback Anvil, chain 31337 with Osaka rules. All 17 deployment creation pins matched before and after execution. The runner reconciled nine signed receipts after fee-right initialization, replanned from live state on the same node and confirmed six remaining transactions. All 21 runtime readbacks matched. Deployment transactions had zero value. Total gas paid was 0.076442612642841716 simulated ETH. Market creation used 13,931,003 gas of its planned 16,455,996. Its receipt reported an effective gas price of 1,530,588,231 wei and a block base fee of 530,588,231 wei. [Manifest](local-deployment.json) · [Signed rehearsal record](signed-local-rehearsal.json)

The checks use disposable test signing and permission wallets. Complete nonfork coverage for this source and public chain execution with selected owners and signer remain release work.
