# Market: project instructions

The first canonical release candidate is Market `1.0.0`, an immutable onchain market for authorized contract actions. `Market` combines the factories, separate right and offer provenance registries, and ERC1155 ledger for unique positions, quantity series and receipts. `SeriesAccount` adds per holder asks, fixed supply, consumption or reusable use, protected refund reserves and claims. `ActionAccount` holds the immutable right commitment, native ownership offer, phase boundaries, credits and frozen recovery policy. `OfferAccount` holds ordinary funded conditions with a fixed maker and recipient, protected credits and maker recovery; completion makes its optional receipt claimable by the maker. `IActionModule` and `IOfferModule` define distinct authenticated callbacks. `NFTFeeRights` uses two ordinary rights for assigned income and the bounded NFT fee default offered to future accounts; existing accounts retain their accepted activation terms. Read `README.md`, then `docs/market/README.md`, `docs/market/SPEC.md`, `docs/market/OFFERS.md`, `docs/market/FEE_RIGHTS.md`, `docs/market/MODULES.md`, `docs/market/SECURITY.md`, `docs/market/STATUS.md` and `docs/DECISIONS.md`.

Canonical contracts live under `contracts/`, with current scripts, examples, tests and documentation under their `market/` paths. The older source and deployment records remain historical experiments. They are not the canonical release graph. Preserve historical decisions and the source snapshots to which they apply. Contract names occur in both historical and canonical source, so use full source selectors when deploying or inspecting artifacts.

## Layout

* `contracts/`: `Market`, `ActionAccount`, fixed `PayoutRelay`, bounded static calls, shared types and interfaces.
* `contracts/actions/`: shared callback authentication, NFT delivery, funded bid positions, reserved operations and native NFT income and rate permissions.
* `contracts/interfaces/INFTFeePolicy.sol`, `contracts/nft/`: the narrow current fee interface and shared validation of accepted NFT economics. Modules pin their policy and income recipient; each account snapshots the exact rate it accepts.
* `contracts/reservations/`: executor consent, generic reservation bookkeeping and optional discovery. The historical helper remains at its original path.
* `contracts/metadata/`: immutable canonical metadata with the narrow `IAddressArtwork.svg(address)` interface. The Market deployment binds `periphery/RepriseRenderer.sol`; the original `ScoreRenderer` remains compatible.
* `examples/market/`: a non-NFT resource with target enforced reservations and an independent onchain consumer.
* `test/market/`: Market kernel, module, integration, accounting and authority tests.
* `script/market/`, `docs/market/`: Market deployment, local lifecycle, specification and verification evidence.
* The original root source paths remain historical. `scores/` retains its approved renderer and existing optional collection. The approved source handoff under `docs/actions-scores-handoff/` must never be edited.
* `reprise/` holds the separately versioned `reprise-neutral-solidity-v1` mapping, matching reference, tools and previews. Its original approved handoff under `reprise/handoff/` must never be edited. Read `reprise/MAPPING.md` before making artwork changes; the original Python and Solidity v1 produce different images for the same addresses.
* The historical `script/Deploy.s.sol` offers an explicit metadata admin switch to Reprise (D525). Market has no such switch: its artwork and metadata bindings are immutable at deployment.

## Rules for changes

1. Keep the core small and asset-agnostic. Application policy belongs in an action implementation or an external target. Record consequential decisions in `docs/DECISIONS.md`.
2. No `delegatecall` beyond a clone's own call into its fixed implementation, and no fees, admin, global resource indexes, signature validation, changeable implementation pointers or upgrade paths in the core. The kernel implementation must never contain `DELEGATECALL` or `SELFDESTRUCT`. Canonical membership and ERC1155 ownership are core state; operation-specific candidate indexes belong to modules.
3. First party modules act through the authenticated account's bounded `call` and `credit` APIs, validate complete callback context with `ActionBase` or `OfferBase` for their distinct account kind, and guard callbacks per calling account. Never forward arbitrary unvalidated input as target calldata. Approvals belong to the module and may be used only during its genuine authenticated callback: delivery activation moves the issuer's named NFT; a bid fill moves the actor's named NFT; reservation activation requests the issuer's exact committed operation. Core policies, native ownership settlement, asset cleanup entitlement and ETH recovery must stay distinct. Neither a module call nor token approval grants privileged core transitions or an owner arbitrary call path.
4. Every change to authority, settlement or money handling needs a focused test, including a hostile case. Fix the design rather than the test when a test exposes a problem.
5. Keep `docs/market/STATUS.md` accurate and preserve the historical `docs/STATUS.md` record: what was run, the result, and what remains unverified. Never call the contracts safe or audited.
6. No mainnet deployment, funded signing, real-asset transactions or paid services without the owner's explicit approval.
7. Keep NFT fee changes within the explicitly authorized Rate right: zero through 100 bps for future activations only. Require exact `expectedFeeBps` consent and use saved activation terms in every existing account quote, fill and delivery resale. The Income right may collect only assigned credits and unallocated capital through its bounded source path. Protected beneficiary credits and native sale proceeds never become claimable income. Neither right introduces a core administrator or universal rescue.
8. Push committed Market work to its corresponding GitHub review branch as work proceeds. The owner's December 9 standing authorization is recorded in OWNER-REQUIREMENTS.md R36 and supersedes the historical per-push approval gate. Use the connected ripe0x account when command line write credentials are unavailable, verify exact file trees, and preserve source identity mappings if publication metadata changes a local commit ID. Merge and public chain authorization remain separate.
9. The owner approved D638 through D642 and requested implementation followed by iterative internal review and validation (R40). Native ERC1155 quantity behavior, permissionless creation and concrete scoped execution profiles are required. Preserve source attribution; earlier ERC721 verification does not validate this redesign. Public deployment remains a separate authorization.

## Commands

```bash
python3 script/market/kernel_hashes.py --check  # exact immutable deployer code hashes
forge build
forge test --match-path test/market/<File>.t.sol     # per Market change
forge script script/market/LocalLifecycle.s.sol:LocalLifecycle   # local simulated lifecycles; no broadcast
CANDIDATE_RUN=1 forge test                       # whole suite, once per release candidate
forge test --match-path test/Gas.t.sol --isolate # updates snapshots/GasTest.json
forge test --match-path "test/fork/*" --isolate  # mainnet fork, updates snapshots/NFTFork.json
# Market deployment configuration and simulation commands: docs/market/DEPLOYMENT.md
```

Tests must use `skip()` or absolute `vm.warp` values: with via-IR, `block.timestamp` may be cached within a test function, so `vm.warp(block.timestamp + n)` twice does not advance twice. Foundry clears transient storage between top-level calls in a test, so anything relying on it within one transaction (an execution, a `FillVerifier` snapshot and check) must run inside a single external call.

## Deployment

Deploy only from an up-to-date `main`. Signer: the Foundry keystore `ripe0x` (`--account ripe0x`), never a Ledger or another project's keystore. RPC: Tenderly's public gateways, `https://sepolia.gateway.tenderly.co` for Sepolia and `https://mainnet.gateway.tenderly.co` for mainnet. Follow the global chain-operations rules: dry run from the same signer, one confirmed broadcast at a time, readback after each.
