# Market

Market is a permissionless Ethereum protocol in which every order is an order for an authorized contract action. Ordinary NFT sales and bids, fixed-price purchases and reserved artwork operations all use the same account implementation, the same `IAction` interface and the same lifecycle, executed through `Order.execute(input)`. Every order is owned through its `Actions` ERC721 token, so any order, a plain listing included, can be held, moved or sold by people and contracts.

The core (`Market`, `Order`, `Actions`) has no owner, fee, allowlist or upgrade path. The shared `ExchangeAction` charges a trading fee of at most 1%, fixed per order at activation. Covered purchase and reserved action executions carry no trading fee.

> **Status: experimental, unaudited, undeployed candidate.** Tests and automated reviews are evidence about tested behaviour, not a safety claim ([STATUS](docs/STATUS.md), [SECURITY](docs/SECURITY.md)). The owned-orders design (D514) is not deployed; the Sepolia addresses in [DEPLOYMENT](docs/DEPLOYMENT.md) run the earlier D513 code.

## How it works

1. **Create.** `Market.create(spec, owner)` deploys an isolated `Order` clone with the issuer, the action implementation and its runtime code hash, the deadline and the full config appended to its code, and activates it in the same call. The action brings backing in (`onActivate`): ETH sent with creation, the issuer's NFT moved in with the issuer's approval to the action, or a target's reservation made for the order. The order's `Actions` token (token id = order address) goes to `owner`, the issuer by default. `createMany` does this for many orders in one call.
2. **Execute.** `execute(input)` runs the action's `onExecute`. The action decides who may execute: anyone for sales and bids, only the owner for a fixed-price purchase.
3. **Own.** The owner can cancel a live order, and receives what the action pays or delivers to the owner: a sale's proceeds, a bid's NFTs. Transferring the token hands all of that on.
4. **End and clean up.** Each order ends Completed, Canceled or Expired (anyone, at the exclusive deadline). The owner at that moment becomes the residual: `release` cleans up backing as the action decides and `withdrawSurplus` returns free ETH. Credited payees withdraw their credits. Cleanup is separate from termination and retryable.

| Implementation | Who executes | What it does |
| --- | --- | --- |
| `ExchangeAction` | Anyone | ERC721 sale (escrowed) or bid (funded, replenishable, up to N tokens) for ETH with price schedules, ERC2981 royalty and a snapshotted fee; proceeds and bought NFTs go to the owner |
| `CoveredNFTPurchase` | Owner | Pay a fixed price for one escrowed NFT; royalty snapshotted at activation; price credited to the issuer |
| `ReservedAction` | Owner or anyone (config) | Executes one operation a target reserved for the order (proposed `IReservedActionTarget`) |
| `AcquireAndExecute` (periphery) | | Buys a listed covered purchase's Actions token and executes it atomically |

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
actions/       ActionBase, ExchangeAction, FeeConfig, CoveredNFTPurchase, ReservedAction
reservations/  IReservedActionTarget and the ReservedActionTarget helper
periphery/     AcquireAndExecute, FillVerifier
examples/      Artwork (palette and renderer reservations)
test/          unit, regression, invariant and gas tests; test/fork: mainnet fork
script/        Deploy.s.sol, ActionsLifecycle.s.sol, rehearse.sh
docs/          SPEC, ACTIONS, SECURITY, DECISIONS, DEPLOYMENT, STATUS
```

## License

MIT, see [LICENSE](LICENSE).
