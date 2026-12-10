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

Use Foundry 1.10.1, exact native Solidity `0.8.30+commit.73712a01` and the unchanged compiler settings recorded in [STATUS.md](STATUS.md). Initialize the pinned submodules and retain the frozen Solidity source at `767e573896cd13cc3c125768126e58ff5791c345`. Later evidence or documentation commits do not change that compiled source identity.

Verification uses separate scopes. An independent full 239-source semantic pass completed with AST output and no compiler errors; that result does not establish bytecode correctness. The strict native release graph contains 92 sources and selects 26 release artifacts. Complete nonfork tests run in sequential exact-path batches, and the three canonical scripts are compiled and executed separately. [REPRODUCIBILITY.md](REPRODUCIBILITY.md) defines the native input, schema 2 evidence and all artifact checks. STATUS records the completed native compilation, tests and script runs; a running or partial step is not a successful complete build.

Set the exact local binary paths. Check the generated kernel and metadata hashes, then run the complete test inventory through the checked-in batch runner:

```bash
MARKET_SOLC=/absolute/path/to/solc-0.8.30
MARKET_FORGE=/absolute/path/to/foundry-1.10.1/forge
MARKET_CAST=/absolute/path/to/cast
MARKET_SOURCE_REVISION=767e573896cd13cc3c125768126e58ff5791c345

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
export MARKET_SOURCE_REVISION=767e573896cd13cc3c125768126e58ff5791c345
# Set MARKET_INCOME_OWNER and MARKET_RATE_OWNER to the reviewed initial holders.
"$MARKET_FORGE" script script/market/Deploy.s.sol:Deploy \
  --use "$MARKET_SOLC" --offline --skip test --gas-estimate-multiplier 105
```

A Foundry 1.10.1 dry run on a fresh loopback Anvil chain with Osaka rules planned **16,484,346 gas** for Market creation at 105%. That leaves **292,870 gas (1.75%)** below the [EIP-7825](https://eips.ethereum.org/EIPS/eip-7825) transaction cap. An otherwise identical dry run at 110% planned **17,269,315 gas**, above the cap. The review workflow checks every transaction's planned gas field against the cap, compares the Market address with the manifest, and checks that the local node remains at block zero. Repeat the gas-plan check on the approved chain with the chosen owner addresses and signer before any broadcast. The local gas plan is an estimate for the fixture deployment.

Without `--broadcast`, Foundry simulates. A local simulation may need the standard CREATE2 factory supplied by the script environment. A public RPC dry run must also use the approved chain and signer, without broadcasting, and must read back every binding. Local simulated addresses and emitted manifests are not public deployment evidence.

## Signed local rehearsal

Use `script/market/rehearse_local.py` with the release directory containing `native-input.json`, `native-output.json` and the preflightable `artifacts/` from `recover_release.py` or the release CI archive. Supply pinned local binaries and a fresh output directory.

```bash
python3 script/market/rehearse_local.py \
  --source-revision "$MARKET_SOURCE_REVISION" --release-dir "$MARKET_RELEASE_DIR" \
  --record-dir "$MARKET_REHEARSAL_DIR" --solc "$MARKET_SOLC" \
  --forge "$MARKET_FORGE" --cast "$MARKET_CAST" --anvil "$MARKET_ANVIL"
```

The runner starts a private Osaka Anvil node on loopback, chain 31337, with disposable development accounts. It prepares and authenticates the transaction plan using the existing `Deploy.s.sol` and release evidence tool. It sends each zero-value transaction, reads the signed receipt and checks the deployed runtime. After fee-right initialization it reconciles the first nine receipts and regenerates the plan from the partial deployment. The remaining six transactions must match the intended calls. The runner records selected owners, gas fields and live codehash checks. The [first complete receipt record](verification/erc1155/signed-local-rehearsal.json) shows both stages.

The rehearsal uses local test EOAs. A public run needs its own production signer and owner-wallet checks, public transaction confirmations, and receipt and explorer readbacks as described below.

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
