# Market deployment and release manifest

The first canonical Market release, `1.0.0`, has not been publicly deployed. The repository work and local verification do not authorize public broadcasting, funded signing or real asset transactions. Existing deployment records under `docs/DEPLOYMENT.md` continue to describe the previous generation.

Historical contracts share some Solidity names with this release. Select artifacts by full source and contract, such as `contracts/Market.sol:Market`, and use the source-qualified script commands below. The older `script/Deploy.s.sol` is a historical deployment entrypoint.

## Deployment graph

`script/market/Deploy.s.sol:Deploy` creates the stateless `RepriseRenderer`, `ActionsRenderer`, `Market`, `NFTDeliveryAction`, `NFTBidOffer` and `ReservedAction`. The Market constructor creates the payout relay at CREATE nonce 1, fixed `ActionAccount` implementation at nonce 2, and fixed `OfferAccount` implementation at nonce 3. The optional transferable `NFTBidAction` is not part of this deployment graph. The renderer is deployed before Market and needs no Market-specific mutable bootstrap. The default NFT fee is 100 basis points with an explicitly supplied immutable recipient. There is no FeeConfig admin, metadata setter, required Scores collection or migration authority in this graph.

The metadata adapter takes an immutable artwork address implementing `svg(address)`. The release binds `reprise-neutral-solidity-v1`; `ScoreRenderer` remains ABI compatible, and both original artwork handoffs remain unchanged. The Reprise Solidity mapping matches its own reference and intentionally produces different images than the original Python handoff for the same addresses. See [MAPPING.md](../../reprise/MAPPING.md). Neither the adapter nor Market permits replacing an existing artwork binding.

The script uses salt `keccak256("market.actions.1.0.0")` through Foundry's standard CREATE2 path. Constructor arguments, compiler metadata, dependencies and source changes affect addresses. `addresses(feeRecipient)` derives the expected graph. Existing code is reused only at its corresponding derived address, and the script verifies bindings after deployment simulation or execution.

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

The deployment script accepts `MARKET_FEE_RECIPIENT` and `MARKET_SOURCE_REVISION` from the environment, or explicit `run(address,string)` arguments. The source revision must be the full lowercase 40 character SHA of the actual clean candidate. It is an input claim, so the operator must verify it against the checkout; validating its format does not prove source provenance.

```bash
export MARKET_SOURCE_REVISION="$(git rev-parse HEAD)"
# Set MARKET_FEE_RECIPIENT to the reviewed public recipient address.
forge script script/market/Deploy.s.sol:Deploy
```

Without `--broadcast`, Foundry simulates. A local simulation may need the standard CREATE2 factory supplied by the script environment. A public RPC dry run must also use the approved chain and signer, without broadcasting, and must read back every binding. Local simulated addresses and emitted manifests are not public deployment evidence.

## Required readbacks

The script checks code exists for each deployed component; Market's renderer, both account implementations and relay; each implementation's identity and core/relay bindings; renderer's Reprise artwork binding; all module Market bindings; NFT fee rate and recipient; module schemas and supported common interfaces. The emitted manifest records the artwork mapping version and code hashes and reports binding readback success separately from explorer source verification.

`IMarket` and `IOfferMarket` are separate privileged account interfaces; `IMarketPublic` exposes factories and provenance for consumers. Their ERC165 IDs are derived from the declared interfaces. The default bid uses `market.nft-bid-offer.config.1` and `IOfferModule`. The optional transferable bid retains `market.nft-bid.config.1` and `IActionModule`. Integrations must select the correct account kind, ABI and schema. Reserved targets used by new actions must support the exact executor consent protocol documented in [MODULES.md](MODULES.md).

A public release additionally records the actual chain, transaction receipts and explorer source verification references for every required component. Compare runtime hashes and constructor/configuration readbacks to the reviewed candidate. Existing deployments and stateful bindings must never be repointed to a new version.

Follow the unchanged repository deployment policy: deploy only from up-to-date `main`, use the Foundry keystore `ripe0x`, use the approved Tenderly public gateway, perform a dry run from the same signer, broadcast one confirmed operation at a time, and read back afterward. A deployment decision is separate from merging this candidate.

## Manifest fields

The script emits `ReleaseManifest` after its broadcast scope has ended. This is a script execution log, not an onchain registry event. The script checks the core version against the release it supports and reads `Market.VERSION()` into the manifest. Account and module interface versions are declared compatibility labels; ERC165 IDs, module schemas and artifact ABI hashes provide the derived interface evidence. The JSON has these groups:

| Group | Fields |
| --- | --- |
| Identity and build | `version`, `chainId`, `sourceRevision`, `sourceReference`, `compiler`, `evmVersion`, `optimizerRuns`, `viaIR` |
| Contracts | `market`, `collection`, `implementation`, `offerImplementation`, `payoutRelay`, `renderer`, `artworkRenderer`, `delivery`, `bid`, `reserved` |
| Artwork | `artworkVersion`; the immutable `artworkRenderer` is included in runtime commitments as `artworkCodehash` |
| Economics | `nftFeeBps`, `feeRecipient` |
| Runtime commitments | One code hash for every listed deployed implementation |
| ABI and schemas | Account/module interface versions; privileged and public core, right and offer module, and royalty interface IDs; all three default module schema hashes |
| Evidence | `bindingReadback`, `sourceVerificationStatus`, `sourceVerificationReferences` |
| Dependency scope | `mutableDeploymentDependencies`, `dependencyScope`, `economicCore`, `firstPartyModules`, `presentation`, `optionalPeriphery` |

The deployment contracts have no mutable administrative pointer. `mutableDeploymentDependencies` is scoped to those contracts. Per-action NFTs, royalty policies and reservation targets can have mutable assumptions and require individual assessment; the manifest says this explicitly. The script initially marks explorer source verification as not submitted. Update the published release record only after actual verification succeeds.

## Later releases

Compatible modules deploy at new addresses under the existing accepted core. Common accounting, lifecycle or authority changes deploy a new Market and collection with newly bound modules. Publish a separate manifest and require explicit consumer opt-in. Keep old manifests available.

Migration is voluntary replacement using an old position's permitted exits. A holder cannot sweep fixed beneficiary collateral or other payees' credits. A helper calling a new factory becomes the issuer; any supported migration helper needs explicit issuer, backing, beneficiary and authorization semantics before use.
