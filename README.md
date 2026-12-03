# Market

Market is a permissionless Ethereum protocol in which every order is an order for an authorized contract action. Ordinary NFT sales and bids and reserved artwork operations all use the same account implementation, the same `IAction` interface and the same lifecycle, executed through `Order.execute(input)`. Every order is owned through its `Actions` ERC721 token, so any order, a plain listing included, can be held, moved or sold by people and contracts. A listing sells exactly that: buying a listing buys the order's Actions token, and its owner claims the NFT, in the same transaction by default (D516).

The core (`Market`, `Order`, `Actions`) has no owner, fee, allowlist or upgrade path. The shared `ExchangeAction` charges a trading fee of at most 1%, fixed per order at activation. Reserved action executions carry no trading fee.

> **Status: experimental, unaudited, undeployed candidate.** Tests and automated reviews are evidence about tested behaviour, not a safety claim ([STATUS](docs/STATUS.md), [SECURITY](docs/SECURITY.md)). The listing design in D516 is not deployed; the Sepolia addresses in [DEPLOYMENT](docs/DEPLOYMENT.md) run earlier code.

## How it works

1. **Create.** `Market.create(spec, owner)` deploys an isolated `Order` clone with the issuer, the action implementation and its runtime code hash, the deadline and the full config appended to its code, and activates it in the same call. The action brings backing in (`onActivate`): ETH sent with creation, the issuer's NFT moved in with the issuer's approval to the action, or a target's reservation made for the order. The order's `Actions` token (token id = order address) goes to `owner`, the issuer by default. `createMany` does this for many orders in one call.
2. **Execute.** `execute(input)` runs the action's `onExecute`. The action decides who may execute: for a sale, anyone may buy the order's Actions token and only its owner may claim the NFT; for a bid, anyone who supplies a matching NFT.
3. **Own.** The owner can cancel a live order, and receives what the action pays or delivers to the owner: a sale's NFT (by claiming) or proceeds, a bid's NFTs. Transferring the order's Actions token hands all of that on.
4. **End and clean up.** Each order ends Completed, Canceled or Expired (anyone, at the exclusive deadline). The owner at that moment becomes the residual: `release` cleans up backing as the action decides and `withdrawSurplus` returns free ETH. Credited payees withdraw their credits. Cleanup is separate from termination and retryable.

| Implementation | Who executes | What it does |
| --- | --- | --- |
| `ExchangeAction` | Anyone buys; owner claims | Sale: the order holds one NFT and sells its own Actions token at an asking price the owner sets; buy, buy and claim, or claim. Bid: funded, replenishable, up to N NFTs, delivered to the owner. ETH, price schedules, ERC2981 royalty and a snapshotted fee |
| `ReservedAction` | Owner or anyone (config) | Executes one operation a target reserved for the order (proposed `IReservedActionTarget`) |

Details: [core specification](docs/SPEC.md), [actions and integration guide](docs/ACTIONS.md), [security model](docs/SECURITY.md), [decisions](docs/DECISIONS.md).

## Usage

Requires [Foundry](https://getfoundry.sh). Dependencies are pinned submodules: forge-std and OpenZeppelin Contracts v5.7.0.

```bash
git submodule update --init
```

```bash
forge build
```

```bash
forge test --no-match-path "test/fork/*"
```

```bash
FOUNDRY_PROFILE=invariant forge test --match-path test/Invariant.t.sol
```

```bash
forge test --match-path "test/fork/*" --isolate
```

```bash
script/rehearse.sh
```

Fork tests use `https://mainnet.gateway.tenderly.co`. `script/Deploy.s.sol` deploys through the standard CREATE2 deployer and only simulates without `--broadcast`. `script/rehearse.sh` deploys and runs `script/ActionsLifecycle.s.sol` on a throwaway local Anvil.

## Repository

```
src/           Market, Order (with IAction), Actions: the core
actions/       ActionBase, ExchangeAction, FeeConfig, ReservedAction
reservations/  IReservedActionTarget and the ReservedActionTarget helper
periphery/     FillVerifier, ActionsMetadata, ActionsRenderer
scores/        ScoreRenderer and Scores (contracts), reference, web explorer, previews
examples/      Artwork (palette and renderer reservations)
test/          unit, regression, invariant and gas tests; test/fork: mainnet fork
script/        Deploy.s.sol, ActionsLifecycle.s.sol, rehearse.sh
docs/          SPEC, ACTIONS, SECURITY, DECISIONS, DEPLOYMENT, STATUS, SCORES
```

## License

MIT, see [LICENSE](LICENSE).
