# Market deployment and release manifest

The first canonical Market release, `1.0.0`, has not been publicly deployed. The repository work and local verification do not authorize public broadcasting, funded signing or real asset transactions. The owner superseded the December 7 mainnet deployment as the launch target in [R41](../../OWNER-REQUIREMENTS.md#fresh-canonical-deployment-2026-12-10). Existing records under `docs/DEPLOYMENT.md` describe that historical generation.

Historical contracts share some Solidity names with this release. Select artifacts by full source and contract, such as `contracts/Market.sol:Market`, and use the source-qualified script commands below. The older `script/Deploy.s.sol` is a historical deployment entrypoint.

## Deployment graph

`script/market/Deploy.s.sol:Deploy` creates RepriseRenderer, ActionsRenderer, StructuralMetadata, three stateless kernel deployers, Market, NFTFeeRights, NFTDeliveryAction, NFTBidOffer, ReservedAction, ReservedMintSeries, ReusableLicenseSeries and ProfiledAction. ProfiledAction creates its fixed SharedActionExecutor at CREATE nonce 1. Market creates its payout relay at CREATE nonce 1. Its constructor takes `(renderer, structuralMetadata, actionDeployer, offerDeployer, seriesDeployer)` and checks the exact runtime hashes of the predeployed structural helper and three deployers and requests the fixed ActionAccount, OfferAccount and SeriesAccount implementations through ordinary calls. Each deployer uses CREATE2 with salt keccak256(abi.encode(actualCaller, relay)) and constructor arguments binding that caller as Market. Kernel addresses therefore do not depend on unrelated uses of the public deployers. Structural metadata is a separate fixed deployment so the core creation transaction retains headroom below the EIP7825 transaction gas cap; bytecode size checks alone are insufficient. The optional transferable `NFTBidAction` is outside this deployment graph. The renderer is deployed before Market and needs no mutable bootstrap tied to Market.

The fee rights constructor fixes the initial Income and Rate NFT owners and starts the default NFT fee at 100 basis points. Its one time `initialize()` call creates both ordinary Market action accounts and mints their NFTs to those owners. The script initializes the rights before deploying the NFT trading modules, which bind the policy and its permanent income account. Listing either NFT is a later operation authorized by its current owner. Anyone can submit initialization, but nobody can substitute the initial owners or issue additional permissions through that policy.

The Rate NFT controls the default for new activations within the immutable 0 through 100 bps limit. An activation must explicitly accept its current rate, and the resulting account retains those terms for its lifetime. The Income NFT controls pending and future income. Already allocated beneficiary credits remain separate. See [FEE_RIGHTS.md](FEE_RIGHTS.md). There is no additional fee administrator, metadata setter, required Scores collection or migration authority in this graph.

The metadata adapter takes an immutable artwork address implementing `svg(address)`. The release binds `reprise-neutral-solidity-v1`; `ScoreRenderer` remains ABI compatible, and both original artwork handoffs remain unchanged. The Reprise Solidity mapping matches its own reference and intentionally produces different images than the original Python handoff for the same addresses. See [MAPPING.md](../../reprise/MAPPING.md). Neither the adapter nor Market permits replacing an existing artwork binding.

The script uses salt `keccak256("market.actions.1.0.0")` through Foundry's standard CREATE2 path. Constructor arguments, compiler metadata, dependencies and source changes affect addresses. `addresses(incomeOwner, rateOwner)` derives the CREATE2 components. Existing code is reused only at its corresponding derived address, and the script verifies bindings after deployment simulation or execution.

The two permission accounts are ordinary Market CREATE clones. Their addresses depend on Market's nonce when initialization occurs. With a fresh Market and no intervening account creation, Income uses nonce 2 and Rate uses nonce 3. The script records the actual nonce when it initializes them and checks both addresses. When reusing an already initialized policy it records `feeRightsInitializedThisRun: false` and nonce zero, meaning no creation nonce was observed in that run. The verifier then checks the permission runtimes without claiming independent address derivation.

Matching CREATE2 component addresses on Ethereum and Base requires identical factory, salt and initcode, including both initial owner addresses. Matching the permission accounts additionally requires the same Market creation nonce at initialization. Because the trading modules pin the income account in their runtime, equal module addresses alone do not establish equal runtime code across chains. Record and compare the complete bindings on each chain. This release does not promise that a sequence of separate public transactions makes those nonces identical.

## Reproducible local verification

Use Foundry 1.10.1, exact native Solidity `0.8.30+commit.73712a01` and the unchanged compiler settings recorded in [STATUS.md](STATUS.md). Initialize the pinned submodules and retain the frozen Solidity source at `6ac95f0bb22a9ad11efbec60fc6012dce369eaac`. Later evidence or documentation commits do not change that compiled source identity.

The strict native release graph contains 92 sources and selects 26 release artifacts. Complete nonfork tests use sequential exact-path batches. The three canonical scripts have separate execution records. See [REPRODUCIBILITY.md](REPRODUCIBILITY.md) for the native input, schema 2 evidence and artifact checks, and [STATUS.md](STATUS.md) for completed verification on this source.

Set the exact local binary paths. Check the generated kernel and metadata hashes, then run the complete test inventory through the checked-in batch runner:

```bash
MARKET_SOLC=/absolute/path/to/solc-0.8.30
MARKET_FORGE=/absolute/path/to/foundry-1.10.1/forge
MARKET_CAST=/absolute/path/to/cast
MARKET_SOURCE_REVISION=6ac95f0bb22a9ad11efbec60fc6012dce369eaac

python3 script/market/kernel_hashes.py --check \
  --forge "$MARKET_FORGE" --cast "$MARKET_CAST" --use "$MARKET_SOLC" --offline

python3 script/market/test_batches.py \
  --source-revision "$MARKET_SOURCE_REVISION" \
  --forge "$MARKET_FORGE" --use "$MARKET_SOLC" --offline \
  --record-dir /absolute/path/to/market-test-records \
  --artifact-dir /absolute/path/to/market-test-artifacts
```

`--artifact-dir` is optional. The runner records the complete frozen nonfork source inventory, separately lists and executes each batch, and requires those test identities to match with no failures or skips. It keeps the repository's assertions and test settings, disables dynamic test linking and sets `CANDIDATE_RUN=1` itself. Remove ambient `FOUNDRY_*` and `DAPP_*` overrides before running. Only its completed aggregate summary establishes complete nonfork coverage; individual successful batches do not.

Compile and execute the local lifecycle and measurement scripts as separate commands, preserving their logs. The canonical deployment simulation follows below:

```bash
"$MARKET_FORGE" script script/market/LocalLifecycle.s.sol:LocalLifecycle \
  --use "$MARKET_SOLC" --offline --skip test
"$MARKET_FORGE" script script/market/Measure.s.sol:Measure \
  --use "$MARKET_SOLC" --offline --skip test
```

`Measure` runs locally and has no broadcast path. It reports operation execution gas with cold accesses, including required royalty queries and a full bounded bid page. Measurements exclude transaction intrinsic/calldata gas and refunds. They are not wallet transaction cost quotes.

Keep the frozen source, compiler and code generation settings unchanged across native artifact compilation, tests, measurements and deployment simulation. Each scope has its own explicit input and output selection. Do not combine runtime sizes or address predictions from unrelated incremental compilations. The checked-in [evidence generator and verifier](../../script/market/release_evidence.py) records `compilationScope: release-graph`, archives its complete standard JSON input and generic `invocation-input.json.gz`, and verifies the 26 artifacts against the frozen Git source, metadata, settings, size, opcode, address and runtime requirements. Its `localScriptArtifacts` is empty in this scope; script execution evidence is separate. Build caches do not establish source provenance. The archived native input can be replayed with the exact compiler and independently verified using the recorded scope.

The recovered release workflow stages exact native compiler artifacts through `MARKET_NATIVE_ARTIFACT_DIR` and runs independent source and artifact checks before and after the simulation. Use that provenance for a release plan. The direct script invocation below can use the Forge artifact cache, with exact creation hashes enforced in both paths. Public execution still needs a rehearsed transaction-by-transaction runner and receipt readbacks for the new graph. [Deployment readiness review](reviews/2026-12-10-erc1155/release-readiness.md)

The deployment script accepts `MARKET_INCOME_OWNER`, `MARKET_RATE_OWNER` and `MARKET_SOURCE_REVISION` from the environment, or explicit `run(address,address,string)` arguments in that order. The two owners may be the same reviewed address. The fee recipient is derived from the initialized income account. The source revision must be the full lowercase 40 character SHA of the actual clean candidate. It is an input claim, so the operator must verify it against the checkout; validating its format does not prove source provenance.

```bash
export MARKET_SOURCE_REVISION=6ac95f0bb22a9ad11efbec60fc6012dce369eaac
# Set MARKET_INCOME_OWNER and MARKET_RATE_OWNER to the reviewed initial holders.
"$MARKET_FORGE" script script/market/Deploy.s.sol:Deploy \
  --use "$MARKET_SOLC" --offline --skip test --gas-estimate-multiplier 105
```

The signed Foundry 1.10.1 rehearsal on private Osaka Anvil set a **15,577,082 gas** limit for Market creation at the 105% multiplier. The transaction used **13,962,652 gas** and its declared limit left **1,200,134 gas (7.15%)** below the [EIP-7825](https://eips.ethereum.org/EIPS/eip-7825) cap. The review workflow checks all planned limits and matches the Market address to its unsigned manifest. Repeat the gas-plan check on the approved chain with the chosen owners and signer before broadcast. [Local receipt evidence](verification/v1/signed-local-rehearsal.json)

Without `--broadcast`, Foundry simulates. A local simulation may need the standard CREATE2 factory supplied by the script environment. A public RPC dry run must also use the approved chain and signer, without broadcasting, and must read back every binding. Local simulated addresses and emitted manifests are not public deployment evidence.

## Signed local rehearsal

Use `script/market/rehearse_local.py` with the release directory containing `native-input.json`, `native-output.json` and the preflightable `artifacts/` from `recover_release.py` or the release CI archive. Supply pinned local binaries and a fresh output directory.

```bash
python3 script/market/rehearse_local.py \
  --source-revision "$MARKET_SOURCE_REVISION" --release-dir "$MARKET_RELEASE_DIR" \
  --record-dir "$MARKET_REHEARSAL_DIR" --solc "$MARKET_SOLC" \
  --forge "$MARKET_FORGE" --cast "$MARKET_CAST" --anvil "$MARKET_ANVIL"
```

The runner starts a private Osaka Anvil node on loopback, chain 31337, with disposable development accounts. It prepares and authenticates the transaction plan using the existing `Deploy.s.sol` and release evidence tool. It sends each zero-value transaction, reads the signed receipt and checks the deployed runtime. After fee-right initialization it reconciles the first nine receipts and regenerates the plan from the partial deployment. The remaining six transactions must match the intended calls. The runner records selected owners, gas fields and live codehash checks. The [signed receipt record](verification/v1/signed-local-rehearsal.json) shows both stages.

The rehearsal uses local test EOAs. A public run needs its own production signer and owner-wallet checks, public transaction confirmations, and receipt and explorer readbacks as described below.

## Public rehearsals

The first-party acceptance surface is [defined in PURPOSE.md](PURPOSE.md#proposed-v1-launch-surface). Verify the two fee permissions, the reserved operation, escrowed NFT delivery and the fixed-maker bid on the candidate actually deployed. Keep fixture setup separate from canonical deployment.

Public setup requires the reviewed revision on up-to-date `main`, the `ripe0x` signer address, both initial fee-right holders, applicable chain ID, and the allowed gas and asset budgets. Check the wallet owners can both receive and operate their ERC1155 permission before requesting the initialization transaction. For contract owners, include the actual receiver, ownership and authority configuration in that check. Verify the CREATE2 factory runtime and candidate addresses at the pinned preflight block. Recheck occupancy, sender nonce and gas on the chosen chain immediately before an authorized action.

Use the same source-qualified Deploy entrypoint and independently verified native artifacts in the public dry run. The following uses the Sepolia gateway and an explicit sender. Supply reviewed public addresses and a Foundry configuration that grants read access to the verified artifact directory as in the review workflow.

```bash
MARKET_RPC=https://sepolia.gateway.tenderly.co
test "$("$MARKET_CAST" chain-id --rpc-url "$MARKET_RPC")" = 11155111
MARKET_NATIVE_ARTIFACT_DIR="$MARKET_RELEASE_DIR/artifacts" \
  "$MARKET_FORGE" script --root "$PWD" script/market/Deploy.s.sol:Deploy \
  --sig 'run(address,address,string)' "$MARKET_INCOME_OWNER" "$MARKET_RATE_OWNER" "$MARKET_SOURCE_REVISION" \
  --use "$MARKET_SOLC" --offline --skip test --no-dynamic-test-linking \
  --gas-estimate-multiplier 105 --rpc-url "$MARKET_RPC" --sender "$MARKET_SIGNER"
```

Preserve the dry-run plan, manifest and artifact comparison. Decode each pending transaction and compare the actual initcode, salt, constructor arguments, dependencies and native value. Bring a single intended transaction for approval and verify its receipt and live post-state before the next one. If the plan differs from expected state, reconcile confirmed receipts and regenerate the pending suffix. The local gas plan is evidence for its own fixture and can differ from a fresh public estimate.

Acceptance checks after a Sepolia deployment:

1. Check both fee-right holder addresses, default of 100 bps, Market bindings and exact live code. Exercise both permissions using the intended wallet paths. Use the rate snapshot sequence below and restore the intended test rate after both activations.
2. From a collection and token ID, locate the escrowed delivery right. Settle an exact ask and verify ERC721 ownership, seller and fee credits, and withdrawal recipients. Exercise a cancellation before launch promotion and verify collateral returns to the holder entitled at close.
3. Fill a fixed-maker bid from the NFT's subject. Check the fixed recipient owns the NFT, seller and protocol proceeds are exact, unused funding returns to the maker, and the optional receipt route can mint once.
4. Use the independent switchboard consumer from only the target and resource key, desired setting and spend/time bounds. Check the target's grant is consumed and the setting changed, the issuer's proceeds are exact and the receipt belongs to the executing contract. Test the failure and recovery cases on a private fork where they do not consume public budget.
5. Compare deployed runtime, role and manifest readbacks to the exact artifact records. Record the explorer verification links and reconcile all deposits, credits and withdrawals.

Use these proposed acceptance amounts for controlled fixtures. They are the expected credits and result before gas. The fixture operator must confirm the royalty rate and asset IDs before using them.

| Flow | Sepolia acceptance | Proposed mainnet canary |
| --- | --- | --- |
| NFT delivery | 0.002 ETH ask, 0.0021 paid. At a 5% royalty and the committed 100 bps fee, the seller receives 0.00188 ETH, royalty gets 0.00010, Income gets 0.00002, buyer recovers 0.00010. The delivered NFT reaches the selected recipient. | Same price and payment with a zero-royalty controlled NFT. The seller receives 0.00198 ETH, Income 0.00002, buyer 0.00010. |
| Fixed NFT bid | 0.0025 ETH funded, 0.002 fills. At a 5% royalty and 50 bps saved fee, the seller receives 0.00189 ETH, royalty 0.00010, Income 0.00001. The maker recovers 0.00050 and the fixed recipient receives the NFT. | Same funding and fill with a zero-royalty controlled NFT and the 100 bps default. The seller receives 0.00198 ETH, Income 0.00002, and the maker recovers 0.00050. |
| Reserved operation | 0.001 ETH ask plus 0.00050 ETH exercise, with zero required target payment. The issuer receives 0.00150 ETH and the consumer verifies the requested change. | Same amounts and postcondition. |
| Protocol rights | Lower the default to 50 bps after the delivery activation, then restore 100 after the bid activation. Confirm the delivery retains 100 and the bid retains 50. The Income holder collects exactly 0.00003 ETH from those two sources. | Read and authenticate the Rate right with the 100 bps default. The Income holder collects exactly 0.00004 ETH from those two sources. |

The three mainnet actions would send 0.0061 ETH in total before gas. Propose a 0.01 ETH cap on the team's asset exposure for those controlled actions, subject to owner approval and a separate fee ceiling. Use accounts and test assets under the approved operators' control. If another participant changes the available terms or expected state, read back the new state before relying on the scenario.

For mainnet use `https://mainnet.gateway.tenderly.co` and chain 1. Recreate address, gas and transaction evidence on that chain. The canary budget applies to the team's own actions because the contracts are open to third parties. Confirm the proposed asset movements and a separate transaction fee ceiling before requesting the first mainnet transaction. Publish the verified manifest after onchain acceptance and keep legacy exits available when clients switch generations.

## Required readbacks

Run python3 script/market/kernel_hashes.py --check before the build. The generated source literals must match exact stateless deployer and StructuralMetadata runtime code under the pinned compiler and settings. Regenerate them after a kernel or dependency source change, including a metadata change, then repeat the check. This is a build consistency gate, with no mutable onchain registration.

The script checks code exists for each deployed component; Market's renderer, all three account implementations, structural helper and relay; each implementation's identity and core/relay bindings; renderer's Reprise artwork binding; all module Market bindings; each CREATE2 kernel derivation, the fixed shared executor and ERC1155 interface declarations; NFT policy, fee rate and recipient; module schemas and supported common interfaces. For both permission accounts it verifies canonical right membership, issuer and module, recorded module hash, core implementation, active and idle state, owner exclusive access, no expiry or cancellation, recovery policy, role config and activation terms. Fresh initialization also checks both initial NFT owners and nonce derived account addresses. The emitted manifest records the artwork mapping version and code hashes and reports binding readback success separately from explorer source verification.

`IMarket` and `IOfferMarket` are separate privileged account interfaces; `IMarketPublic` exposes factories and provenance for consumers. Their ERC165 IDs are derived from the declared interfaces. The default bid uses `market.nft-bid-offer.config.fee-terms.1` and `IOfferModule`. The optional transferable bid uses `market.nft-bid.config.fee-terms.1` and `IActionModule`. Delivery uses `market.nft-delivery.config.fee-terms.1`. Fee rights use `market.nft-fee-rights.config.1`, `IActionModule` and the narrow `INFTFeePolicy` interface. Integrations must select the correct account kind, ABI and schema. Reserved targets used by new actions must support the exact executor consent protocol documented in [MODULES.md](MODULES.md).

A public release additionally records the actual chain, transaction receipts and explorer source verification references for every required component. Compare runtime hashes and constructor/configuration readbacks to the reviewed candidate. Existing deployments and stateful bindings must never be repointed to a new version.

Follow the unchanged repository deployment policy: deploy only from up-to-date `main`, use the Foundry keystore `ripe0x`, use the approved Tenderly public gateway, perform a dry run from the same signer, broadcast one confirmed operation at a time, and read back afterward. A deployment decision is separate from merging this candidate.

## Manifest fields

The script emits `ReleaseManifest` after its broadcast scope has ended. This is a script execution log, not an onchain registry event. The script checks the core version against the release it supports and reads `Market.VERSION()` into the manifest. Account and module interface versions are declared compatibility labels; ERC165 IDs, module schemas and artifact ABI hashes provide the derived interface evidence. The JSON has these groups:

| Group | Fields |
| --- | --- |
| Identity and build | `version`, `chainId`, `sourceRevision`, `sourceReference`, `compiler`, `evmVersion`, `optimizerRuns`, `viaIR` |
| Contracts | `market`, `collection`, `implementation`, `offerImplementation`, `payoutRelay`, `renderer`, `artworkRenderer`, `feeRights`, `delivery`, `bid`, `reserved`, `incomeAccount`, `rateAccount` |
| Artwork | `artworkVersion`; the immutable `artworkRenderer` is included in runtime commitments as `artworkCodehash` |
| Economics | `initialNFTFeeBps`, `maxNFTFeeBps`, `nftFeeBps`, `feeRecipient`, `feePolicyMutableState` |
| Permission owners and issuance | `initialIncomeOwner`, `initialRateOwner`, `incomeOwner`, `rateOwner`, `feeRightsInitializedThisRun`, `feeRightsInitializationNonce` |
| Runtime commitments | One code hash for every listed deployed implementation and both permission clones |
| ABI and schemas | Account/module interface versions; privileged and public core, right and offer module, royalty and fee policy interface IDs; all four default module schema hashes |
| Evidence | `bindingReadback`, `sourceVerificationStatus`, `sourceVerificationReferences` |
| Dependency scope | `mutableDeploymentDependencies`, `dependencyScope`, `economicCore`, `firstPartyModules`, `nativePermissions`, `presentation`, `optionalPeriphery` |

The deployed code and dependency addresses are fixed. `mutableDeploymentDependencies` describes replaceable dependency bindings, so it remains empty. `feePolicyMutableState` separately records the bounded fee default controlled by the Rate NFT and its application only to new activations. NFT ownership and ordinary account state also change through their published operations. Per action NFTs, royalty policies and reservation targets can have mutable assumptions and require individual assessment; the manifest says this explicitly. The script initially marks explorer source verification as not submitted. Update the published release record only after actual verification succeeds.

## Later releases

Compatible modules deploy at new addresses under the existing accepted core. Common accounting, lifecycle or authority changes deploy a new Market and collection with newly bound modules. Publish a separate manifest and require explicit consumer opt-in. Keep old manifests available.

Migration is voluntary replacement using an old position's permitted exits. A holder cannot sweep fixed beneficiary collateral or other payees' credits. A helper calling a new factory becomes the issuer; any supported migration helper needs explicit issuer, backing, beneficiary and authorization semantics before use.
