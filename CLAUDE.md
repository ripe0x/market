# Market: project instructions

The current implementation candidate is Market V2, an immutable onchain market for authorized contract actions. `MarketV2` combines the factory, canonical account registry and ERC721 ledger. `ActionAccountV2` holds the immutable commitment, native offer, phase boundaries, credits and frozen recovery policy. `IActionModule` defines operation callbacks and mandatory native ownership sale policy. Read `README.md`, then `docs/v2/README.md`, `docs/v2/SPEC.md`, `docs/v2/MODULES.md`, `docs/v2/SECURITY.md`, `docs/v2/STATUS.md` and `docs/DECISIONS.md`.

V2 is implemented in explicit versioned paths. The existing unversioned contracts, tests and deployment records preserve the previous generation. Historical decisions describe their own generation unless a V2 decision explicitly supersedes them for new deployments. Do not reinterpret a historical deployed address as V2.

## Layout

* `src/v2/`: `MarketV2`, `ActionAccountV2`, fixed `PayoutRelay`, bounded static calls, shared types and interfaces.
* `actions/v2/`: shared callback authentication and immutable NFT economics; NFT delivery, funded bids and reserved operations.
* `reservations/v2/`: executor consent, versioned generic reservation bookkeeping and optional discovery. The unversioned target helper preserves the previous generation.
* `periphery/v2/`: immutable canonical metadata with the narrow `IAddressArtworkV2.svg(address)` interface. The V2 deployment binds `periphery/RepriseRenderer.sol`; the original `ScoreRenderer` remains compatible.
* `examples/v2/`: a non-NFT resource with target enforced reservations and an independent onchain consumer.
* `test/v2/`: V2 kernel, module, integration, accounting and authority tests.
* `script/v2/`, `docs/v2/`: V2 deployment, local lifecycle, specification and verification evidence.
* Existing unversioned paths remain V1. `scores/` retains its approved renderer and existing optional collection. The approved source handoff under `docs/actions-scores-handoff/` must never be edited.
* `reprise/` holds the separately versioned `reprise-neutral-solidity-v1` mapping, matching reference, tools and previews. Its original approved handoff under `reprise/handoff/` must never be edited. Read `reprise/MAPPING.md` before making artwork changes; the original Python and Solidity v1 produce different images for the same addresses.
* V1's `script/Deploy.s.sol` offers an explicit metadata admin switch to Reprise (D525). V2 has no such switch: its artwork and metadata bindings are immutable at deployment.

## Rules for changes

1. Keep the core small and asset-agnostic. Application policy belongs in an action implementation or an external target. Record consequential decisions in `docs/DECISIONS.md`.
2. No `delegatecall` beyond a clone's own call into its fixed implementation, and no fees, admin, global resource indexes, signature validation, changeable implementation pointers or upgrade paths in the core. The kernel implementation must never contain `DELEGATECALL` or `SELFDESTRUCT`. Canonical membership and ordinary ERC721 ownership are core state; operation-specific candidate indexes belong to modules.
3. First party modules act through the authenticated account's bounded `call` and `credit` APIs, validate complete callback context with `ActionBaseV2`, and guard callbacks per calling account. Never forward arbitrary unvalidated input as target calldata. Approvals belong to the module and may be used only during its genuine authenticated callback: delivery activation moves the issuer's named NFT; a bid execution moves the actor's named NFT; reservation activation requests the issuer's exact committed operation. Core policies, native ownership settlement, asset cleanup entitlement and ETH recovery must stay distinct. Neither a module call nor token approval grants privileged core transitions or an owner arbitrary call path.
4. Every change to authority, settlement or money handling needs a focused test, including a hostile case. Fix the design rather than the test when a test exposes a problem.
5. Keep `docs/v2/STATUS.md` accurate and preserve the historical `docs/STATUS.md` record: what was run, the result, and what remains unverified. Never call the contracts safe or audited.
6. No mainnet deployment, funded signing, real-asset transactions or paid services without the owner's explicit approval.

## Commands

```bash
forge build
forge test --match-path test/v2/<File>.t.sol     # per V2 change
forge script script/v2/LocalLifecycleV2.s.sol:LocalLifecycleV2   # local simulated lifecycles; no broadcast
CANDIDATE_RUN=1 forge test                       # whole suite, once per release candidate
forge test --match-path test/Gas.t.sol --isolate # updates snapshots/GasTest.json
forge test --match-path "test/fork/*" --isolate  # mainnet fork, updates snapshots/NFTFork.json
# V2 deployment configuration and simulation commands: docs/v2/DEPLOYMENT.md
```

Tests must use `skip()` or absolute `vm.warp` values: with via-IR, `block.timestamp` may be cached within a test function, so `vm.warp(block.timestamp + n)` twice does not advance twice. Foundry clears transient storage between top-level calls in a test, so anything relying on it within one transaction (an execution, a `FillVerifier` snapshot and check) must run inside a single external call.

## Deployment

Deploy only from an up-to-date `main`. Signer: the Foundry keystore `ripe0x` (`--account ripe0x`), never a Ledger or another project's keystore. RPC: Tenderly's public gateways, `https://sepolia.gateway.tenderly.co` for Sepolia and `https://mainnet.gateway.tenderly.co` for mainnet. Follow the global chain-operations rules: dry run from the same signer, one confirmed broadcast at a time, readback after each.
