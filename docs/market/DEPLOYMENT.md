# Market deployment and release manifest

The first canonical Market release, `1.0.0`, has not been publicly deployed. The repository work and local verification do not authorize public broadcasting, funded signing or real asset transactions. Existing deployment records under `docs/DEPLOYMENT.md` continue to describe the previous generation.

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

Use the toolchain and compiler settings recorded in [STATUS.md](STATUS.md). Initialize pinned submodules. From the clean candidate commit, force a complete project build before collecting release evidence:

```bash
forge build --force --build-info --sizes --no-dynamic-test-linking
forge test --match-path 'test/market/*.t.sol'
CANDIDATE_RUN=1 forge test --no-match-path 'test/fork/*' --no-dynamic-test-linking
forge script script/market/LocalLifecycle.s.sol:LocalLifecycle
forge script script/market/Measure.s.sol:Measure
```

`Measure` runs locally and has no broadcast path. It reports operation execution gas with cold accesses, including required royalty queries and a full bounded bid page. Measurements exclude transaction intrinsic/calldata gas and refunds. They are not wallet transaction cost quotes.

Keep source and compiler inputs unchanged between that build, the tests, the measurements and deployment simulation. Do not combine runtime sizes or address predictions from unrelated incremental compilation sessions. The compiler input inventory and artifact digests in the verification record describe the complete release build; build caches are not release provenance. The checked-in [evidence generator and verifier](../../script/market/release_evidence.py) archives the complete compiler standard JSON input and defines the exact JSON serialization and portable fingerprint. Follow [REPRODUCIBILITY.md](REPRODUCIBILITY.md) to generate or independently check the bundle. The recorded build ID and exact input hash identify one build invocation; the portable fingerprint and artifact comparisons are the cross-environment checks.

The deployment script accepts `MARKET_INCOME_OWNER`, `MARKET_RATE_OWNER` and `MARKET_SOURCE_REVISION` from the environment, or explicit `run(address,address,string)` arguments in that order. The two owners may be the same reviewed address. The fee recipient is derived from the initialized income account. The source revision must be the full lowercase 40 character SHA of the actual clean candidate. It is an input claim, so the operator must verify it against the checkout; validating its format does not prove source provenance.

```bash
export MARKET_SOURCE_REVISION="$(git rev-parse HEAD)"
# Set MARKET_INCOME_OWNER and MARKET_RATE_OWNER to the reviewed initial holders.
forge script script/market/Deploy.s.sol:Deploy
```

Without `--broadcast`, Foundry simulates. A local simulation may need the standard CREATE2 factory supplied by the script environment. A public RPC dry run must also use the approved chain and signer, without broadcasting, and must read back every binding. Local simulated addresses and emitted manifests are not public deployment evidence.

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
