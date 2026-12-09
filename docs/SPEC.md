> Historical reference: this document describes the earlier implementation. The canonical Market release and its current verification are documented in [docs/market](market/README.md). Addresses and verification records below retain their original scope.

# Market specification

Market is a permissionless protocol for orders over authorized contract actions. The core is three contracts: `Market`, `Order` and `Actions`. Everything an order does is defined by an action implementation that obeys `IAction`. Every order is owned through its `Actions` token. This document specifies the core. Action implementations are in [ACTIONS.md](ACTIONS.md); the threat model is in [SECURITY.md](SECURITY.md); the design record is D514 in [DECISIONS.md](DECISIONS.md).

## Terms

| Term | Meaning |
| --- | --- |
| Order | An isolated account (ERC-1167 clone of the fixed `Order` implementation) for one action. |
| Action | A contract implementing `IAction`, shared by many orders. |
| Issuer | The account that called `Market.create`. |
| Owner | The current owner of the order's Actions token. Controls a live order's early end and, through the action, receives what the action pays or delivers to the owner. For a sale order, the owner may claim its NFT and sets its asking price. |
| Deadline | Exclusive. At `block.timestamp >= deadline` execution and token transfer stop. Zero never expires. |
| Residual | The owner when the order ended. Controls `release` and `withdrawSurplus` afterwards. |
| Config | Opaque bytes only the action reads, appended to the clone's code. |
| Activation terms | Bytes the action returns from `onActivate`, stored once at activation. |
| Credit | ETH inside an order reserved for a beneficiary. |

Who may execute is the action's rule, not the core's. `ActionBase._requireOwner` restricts execution to the owner.

## Market

Immutable, no admin, no fee. `constructor(IActionsMetadata metadata)` deploys `Actions` (with that metadata source) and the `Order` implementation.

- `create(OrderSpec spec, address owner) payable`: deploys an order issued by `msg.sender` with plain `CREATE`, forwarding `msg.value`; sets `isOrder[order] = true` and emits `Created(order, issuer, action, spec)` before any callback; then activates it, minting its token to `owner` (zero means the issuer). A failing activation reverts the whole call, so no half-made order exists.
  - Reverts `BadDeadline` for a nonzero deadline at or before now, `NoActionCode` for an action without code, `DelegatedAction` for an EIP-7702 delegation designator, and `Clones.CloneArgumentsTooLong` for a config too long for clone code.
- `createMany(specs, owner)`: `create` for each spec, issued by the caller and owned by `owner`, in one call that succeeds or reverts as a whole. No ETH.
- `isOrder(account)`: true only for orders this Market created.

`OrderSpec { address action; uint64 deadline; bytes config; }`

Addresses are not predictable from the spec and carry no salt. A contract that creates an order gets its address from the return value and can act on it in the same transaction.

## Order

### Commitments

Read from the clone's own code: `issuer()`, `action()`, `actionCodehash()`, `deadline()`, `config()`, `tokenId()` (the order's address as a uint256). The code hash pins runtime bytecode only; it does not freeze a proxy's target, mutable storage, dependencies or privileges held elsewhere.

### State

`state()` is one of Live, Completed, Canceled, Expired (`None` only before activation inside `create`). Terminal states never change.

`phase()` (transient) is Idle, Activating, Executing, Releasing or Withdrawing. Every state-changing entrypoint requires Idle, so an order never runs two operations at once. Independent orders remain composable within one transaction.

Readable context: `owner()` (live orders; after execution the holder of the kept token, which has no authority), `residual()` (ended orders), `actor()`, `suppliedValue()`, `releaseRecipient()`, `activationOwner()` (only during activation), `activationTerms()`, `creditOf(beneficiary)`, `totalCredits()`, `freeBalance()` (`balance - totalCredits`), `isExpired()`, `isLive()` (Live, Idle and unexpired).

### Lifecycle

| Function | Caller | Allowed from | Effect |
| --- | --- | --- | --- |
| `activate(owner)` | Market only, inside `create` | before activation | `onActivate` (phase Activating), store terms, Live, mint the token to `owner` without a receiver callback |
| `execute(input) payable` | whoever the action accepts | Live, before deadline | `onExecute`; `complete` ends the order as Completed |
| `cancel()` | owner | Live, before deadline | Canceled |
| `finalizeExpiry()` | anyone | Live, finite deadline reached | Expired |
| `release(recipient, input)` | anyone; only the residual may name a recipient other than itself | terminal | `onRelease`; backing cleanup, as the action decides |

Every terminal transition records the owner as the residual (stored only when it is not the issuer), then enters the terminal state. Cancel and expiry burn the token while the order is still Live; execution keeps it with that owner as a record (D517). After the deadline `cancel` reverts `DeadlinePassed`, so expiry is recorded as expiry.

### Action authority

- `call(target, value, data)`: only the bound action, only while Executing or Releasing. Releasing calls carry no ETH. `value` never exceeds `freeBalance()`.
- `credit(beneficiary, amount)`: only the bound action, only while Executing, `amount <= freeBalance()`.
- `transferOwnership(to)`: only the bound action, only while Executing. Moves the order's Actions token to `to` (not zero, not the order) through `Actions.move`, without approval, and the order stays Live (D516).

Neither the issuer, the owner nor the residual can make arbitrary calls as the order.

### Withdrawals

- `releaseCredit(beneficiary)`: anyone pays a beneficiary its whole credit.
- `withdrawCredit(recipient)`: a beneficiary sends its own credit anywhere.
- `withdrawSurplus(recipient, amount)`: the residual takes free ETH once the order has ended.
- `forwardSurplus()`: once the order has ended and its residual is a Market order, anyone sends the whole free balance to that residual (D522).

Each debits before the transfer, runs in phase Withdrawing and reverts on failure, restoring the liability. Credits survive every terminal state. An ETH transfer with empty calldata still calls the receiver with the order as `msg.sender`.

### Receiving

`receive()` accepts ETH at any time (bid funding). `onERC721Received` accepts ERC721s. The implementation itself rejects both.

## Actions

ERC721 named "Market Actions" (`ACTION`). Token id = order address; one token per order, existing while the order is Live and kept after it is executed (D517). A kept token is a transferable record with no authority over the order.

- `mint(to, id)`: only the order, while Activating. When `to` is the issuer, only the balance and the `Transfer` event are written: until the first transfer the owner is derived as the issuer of a live or executed order. Any other owner is stored.
- `burn(id) returns (address from)`: only the order, as it is canceled or expires; returns the owner it burned from.
- Transfers require the order to be live (Live, Idle, unexpired) or executed (Completed), and reject the order itself as recipient. Approvals and operators work as in ERC721.
- `move(id, to)`: only the order, while Executing (its `transferOwnership`); no approval or liveness check; refuses zero and the order.
- `royaltyInfo(id, price)` (ERC-2981, `supportsInterface(0x2a55205a)`): the order's action's `IActionRoyalty.royaltyOf(order, price)` under a 100,000 gas cap, only while the order is Live; an executed order, a revert, no receiver or an amount above the price gives none.
- `orderOf(id)`, `isLive(id)`.
- `metadata()`: the immutable `IActionsMetadata` set at construction. `tokenURI(id)` returns its answer, or `defaultURI(id)` when it is unset, reverts or answers empty.
- `defaultURI(id)`: Base64 JSON from the order's commitments and state only: issuer, action, action code hash, config hash, activation terms hash, deadline and status (`live`, `busy`, `expired` or `executed`, a filterable trait). No action or target is called.
- `refreshMetadata()`: anyone emits ERC-4906 `BatchMetadataUpdate(0, max)`. `supportsInterface(0x49064906)` is true.

## IAction

```solidity
interface IAction {
    function onActivate(address order, bytes calldata config) external returns (bytes memory activationTerms);
    function onExecute(address actor, uint256 suppliedValue, bytes calldata config, bytes calldata activationTerms, bytes calldata input)
        external returns (bool complete, bytes memory result);
    function onRelease(address actor, address recipient, bytes calldata config, bytes calldata activationTerms, bytes calldata input)
        external returns (bytes memory result);
}
```

`onActivate` brings backing in and checks it. It may move the issuer's own assets into the order, or have a target reserve an operation for it, using authority the issuer granted to the implementation, and must check the result by state; a revert undoes the whole creation.

Anyone can call an action directly with any arguments. An implementation must authenticate that `msg.sender` is a Market order bound to it, in the matching phase, with `actor`, `suppliedValue`, `releaseRecipient`, config and activation terms equal to the order's readable values. `actions/ActionBase.sol` does this. An action that restricts execution to the owner must call `_requireOwner` on every execution.

## Periphery

- `FillVerifier`: transient snapshot and outcome checks a caller can use around an execution.
- `ActionsMetadata`: the deployed metadata source. A two-step admin may replace its renderer until `freeze()`, which is permanent (D515).
- `ActionsRenderer`: the same JSON for every order, from the order alone (D519): name "Market Action 0x…", the core's description, the score of the order's address as the image, and issuer, action and status traits. It knows no action.

## Toolchain

Solidity 0.8.30, `evm_version = prague`, optimizer 200 runs, via-IR, fixed remappings (`auto_detect_remappings = false`). Remappings and metadata affect bytecode and therefore the deployment addresses of the core contracts.
