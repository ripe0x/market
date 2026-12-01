# Actions and integration guide

Every order runs one action implementation through `Order.execute(input)` and is owned through its Actions token. This guide covers the shipped implementations, the reservation interface, how to integrate them, and recovery. Which promise comes from where:

| Promise | Source |
| --- | --- |
| Commitments are fixed and readable; lifecycle, ownership, deadline, phase guard, credit accounting, token mint/burn rules | Core (`Market`, `Order`, `Actions`) |
| Who may execute, prices, fees, royalties, custody checks, delivery, who gets what on release | The action implementation |
| A reserved operation stays available to its executor until used, released or expired | The target contract (for `ReservedAction`) |

Every action exposes typed views of its config (`saleConfigOf`, `bidConfigOf`, `configOf`) and `ownerExecutes(order)`.

## ExchangeAction: sales and bids

One shared contract. Anyone may execute. The order's owner is the maker: a sale pays its proceeds to the owner and a bid delivers each bought token to the owner, both read at execution. Moving the Actions token moves both.

```solidity
struct Schedule { uint256 startPrice; uint256 endPrice; uint64 startTime; uint64 endTime; }
struct SaleConfig { Side side; IERC721 nft; uint256 tokenId; Schedule schedule; uint16 maxFeeBps; uint16 maxRoyaltyBps; }
struct BidConfig { Side side; IERC721 nft; bool anyToken; uint256 tokenId; Schedule schedule; uint16 maxFeeBps; uint64 maxExecutions; uint64 minActionTimeLeft; }
```

Both layouts are fixed-size with the side first (`sideOf(order)`), so a sale config is 288 bytes of clone code.

**Price.** Linear from `startPrice` at `startTime` to `endPrice` at `endTime`, then constant. Equal prices give a fixed price. Interpolation uses `mulDiv` and rounds the movement down, so the price never moves further from `startPrice` than the line. An order may activate before `startTime`; execution before it reverts `NotStarted`. Activation rejects a finite deadline at or before `startTime`.

**Money.** `price` is all the buyer spends. `fee = price * feeBps / 10_000`, where `feeBps` is `FeeConfig.feeBps()` at activation and must not exceed `maxFeeBps`; it is stored as the activation terms and never changes. The fee goes to `FeeConfig.recipient()` at execution. `royalty` is the collection's ERC2981 answer, capped at `price - fee`; a reverting lookup or a nonzero royalty without receiver reverts. `proceeds = price - fee - royalty`. All transfers are immediate and atomic with the execution.

**Sale.** Creation pulls the NFT from the issuer with the issuer's approval to ExchangeAction (`approve` for the token or `setApprovalForAll`); an order that already holds it needs none. Input `abi.encode(address recipient, uint256 maxPrice, uint64 minActionTimeLeft)`. The buyer sends at least the price; the excess returns to the actor. The royalty must not exceed `maxRoyaltyBps` of the price. The sale completes on delivery. To withdraw a listing: the owner calls `cancel()`, then `release(recipient, "")`. A canonical Actions token that is no longer live cannot move and its release reverts `ActionNotLive`; `cancel` still works.

**Bid.** Funded by ETH sent at creation or to the order later; each execution checks current free balance. Input `abi.encode(uint256 tokenId, uint256 minProceeds, address proceedsTo)`, no ETH. The seller approves **ExchangeAction**, preferably for the single token, never the order. ExchangeAction moves only the executing actor's named token, to the bid order's owner. `maxExecutions` must be positive; the order completes after the last one. `anyToken` requires `tokenId == 0`. To withdraw: the owner calls `cancel()`, then `withdrawSurplus`.

**Actions tokens.** Trading one requires its underlying order to be live with at least `minActionTimeLeft` before its deadline (sale: purchaser input; bid: bid term). Collection-wide bids on Actions are refused. Ordinary NFTs require `minActionTimeLeft == 0`. The Actions collection reports no ERC2981 royalty: selling an order's token charges no royalty on the NFT that order holds.

`quote(order, input)` is advisory: it does not check custody, funding, approvals, remaining executions or liveness. Event: `Exchanged(order, tokenId, side, actor, nftRecipient, proceedsTo, price, fee, royalty)`.

## CoveredNFTPurchase

Only the owner may execute: pay a fixed price and receive one escrowed ordinary NFT. The issuer usually sells the order's token; the owner is then the buyer side, and the issuer keeps the claim to the price and to the collateral. Canonical Actions tokens are refused as collateral.

`Config { IERC721 nft; uint256 tokenId; uint256 price; uint16 maxRoyaltyBps; }`

Creation pulls the NFT from the issuer with the issuer's approval to CoveredNFTPurchase. Activation snapshots `(royaltyTo, royalty)` from ERC2981 for `price`, within `maxRoyaltyBps`. Execution input `abi.encode(address recipient)` with exactly `price` ETH: delivers the NFT, credits the royalty and `price - royalty` to the issuer, completes and burns the token. No trading fee. A zero price is allowed. Cancellation by the owner and expiry charge no royalty; once the order has ended, `release` returns the NFT to the issuer whatever recipient is named. An issuer that still owns or buys back the token can cancel and recover its collateral.

## ReservedAction and IReservedActionTarget

`IReservedActionTarget` is this project's proposed interface, not an Ethereum standard:

```solidity
enum ReservationState { None, Reserved, Consumed, Released }
function reserve(address owner, address executor, bytes calldata operation, uint64 deadline, uint256 value) external;
function reservationOf(address executor) external view returns (bytes32 operationHash, uint64 deadline, uint256 value, ReservationState state);
function performAction(bytes calldata operation, bytes calldata input) external payable returns (bytes memory);
function releaseReservation() external;
```

`reserve` requires that `owner` controls the resource the operation touches and that the caller is `owner` or authorized by it. Naming the owner lets an approved contract reserve only resources of the account it acts for, never those of another account that approved the same contract. The target records one permanent reservation per executor address and enforces the operation hash, exact `msg.value`, its own deadline and single consumption (consumed before effects; a revert restores it). Release only affects the caller's reservation and never clears a newer grant in the same scope. `reservations/ReservedActionTarget.sol` implements this bookkeeping; the inheriting target implements `_authorizeReservation`. A target needs no knowledge of Market.

`ReservedAction` `Config { target; bytes operation; uint256 price; uint256 targetValue; bool ownerOnly; }`, `targetValue <= price`. Activation calls `target.reserve(issuer, order, operation, deadline, targetValue)`, so the issuer must first authorize ReservedAction on the target (for Artwork, an ERC721 approval); it then checks the recorded reservation and commits the target's runtime code hash. Execution (owner only when `ownerOnly`) takes exactly `price`, calls `performAction{value: targetValue}` from the order, verifies consumption and credits `price - targetValue` to the side that did not execute: the issuer when `ownerOnly`, otherwise the owner. Anyone may release an ended order's reservation.

`examples/Artwork.sol` reserves one palette or renderer change among an allowed bitmask (`operation(tokenId, kind, allowed)`), for the token owner or an operator it approved. Reservations survive transfer, block burning while live, and do not stop the owner's own later changes. A perpetual reservation to an unusable executor occupies its scope permanently.

## AcquireAndExecute

`acquireAndExecute(Params)` buys a listed `CoveredNFTPurchase` order's Actions token and executes it to `recipient` in one call. It binds the listing, account, NFT and token id, execution price, activation terms hash, `maxPremium`, `maxTotal`, `recipient`, `refundTo` and an exclusive `deadline`, and checks both orders' Market provenance, implementations, custody and liveness. It pays from the call's ETH only and refunds the rest to `refundTo`. The underlying order's actor and ending owner are the helper; the event records the payer and recipient.

## Integration walkthrough

1. Build an `OrderSpec { action, deadline, config }`.
2. Grant the action what activation needs: approve the action for the token (sale, covered), authorize ReservedAction on the target (reserved), or send ETH with creation (bid).
3. `Market.create{value}(spec, owner)` (owner zero: yourself), or `createMany(specs, owner)`. The return value is the order address. Simulate `create` to see the terms it would store.
4. Execute with `order.execute{value}(input)`.
5. To hand an order on, transfer its Actions token. To end it early, the owner calls `cancel()`.
6. After termination, withdraw credits (`releaseCredit`/`withdrawCredit`), and the residual releases backing (`release`) and surplus (`withdrawSurplus`).

### Discovery and recovery without an indexer

Treat any order address from an index as untrusted. Authenticate with `Market.isOrder(addr)`, then read `issuer()`, `action()`, `actionCodehash()` (compare with the deployed action's code hash), `deadline()` and `config()` directly from the order, and `residual()` once it has ended. These remain readable after termination and burn, so recovery needs only the address and the configured Market.
