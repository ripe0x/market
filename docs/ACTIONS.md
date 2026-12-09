> Historical reference: this document describes the earlier implementation. The canonical Market release and its current verification are documented in [docs/market](market/README.md). Addresses and verification records below retain their original scope.

# Actions and integration guide

Every order runs one action implementation through `Order.execute(input)` and is owned through its Actions token. This guide covers the shipped implementations, the reservation interface, how to integrate them, and recovery. Which promise comes from where:

| Promise | Source |
| --- | --- |
| Commitments are fixed and readable; lifecycle, ownership, deadline, phase guard, credit accounting, token mint/burn rules | Core (`Market`, `Order`, `Actions`) |
| Who may execute, prices, fees, royalties, custody checks, delivery, who gets what on release | The action implementation |
| A reserved operation stays available to its executor until used, released or expired | The target contract (for `ReservedAction`) |

Every action exposes typed views of its config (`saleConfigOf`, `bidConfigOf`, `configOf`); who may execute is read from the config (`ReservedAction.Config.ownerOnly`; `ExchangeAction` lets anyone execute, except a sale's Claim, which is the owner's). `CoveredNFTPurchase` and `AcquireAndExecute` were removed by D516: a sale order's Actions token is now what a covered purchase's Actions token was, and `BuyAndClaim` replaces acquire-and-execute.

## ExchangeAction: sales and bids

One shared contract. In a **sale** (D516) the order holds one NFT and what is for sale is the order's Actions token: its owner may claim the NFT at any time, and anyone else may buy the order's Actions token at its asking price. In a **bid**, anyone may execute by supplying a matching NFT, which goes to the owner of the bid order's Actions token.

```solidity
struct Schedule { uint256 startPrice; uint256 endPrice; uint64 startTime; uint64 endTime; }
struct SaleConfig { Side side; IERC721 nft; uint256 tokenId; Schedule schedule; uint16 maxFeeBps; uint16 maxRoyaltyBps; }
struct BidConfig { Side side; IERC721 nft; bool anyToken; uint256 tokenId; Schedule schedule; uint16 maxFeeBps; uint64 maxExecutions; uint64 minActionTimeLeft; }
```

Both layouts are fixed-size with the side first (`sideOf(order)`), so a sale config is 288 bytes of clone code.

**Price.** Linear from `startPrice` at `startTime` to `endPrice` at `endTime`, then constant. Equal prices give a fixed price. Interpolation uses `mulDiv` and rounds the movement down, so the price never moves further from `startPrice` than the line. An order may activate before `startTime`; execution before it reverts `NotStarted`. Activation rejects a finite deadline at or before `startTime`.

**Money.** `price` is all the buyer spends. `fee = price * feeBps / 10_000`, where `feeBps` is `FeeConfig.feeBps()` at activation and must not exceed `maxFeeBps`; it is stored as the activation terms and never changes. The fee goes to `FeeConfig.recipient()` at execution. `royalty` is the collection's ERC2981 answer, capped at `price - fee`; a reverting lookup or a nonzero royalty without receiver reverts. `proceeds = price - fee - royalty`. All transfers are immediate and atomic with the execution.

**Sale.** Creation pulls the NFT from the issuer with the issuer's approval to ExchangeAction (`approve` for the NFT or `setApprovalForAll`); an order that already holds it needs none. Input `abi.encode(SaleMode mode, address recipient, uint256 maxPrice, uint64 minActionTimeLeft)`:

| Mode | Who | Effect |
| --- | --- | --- |
| `BuyAndClaim` | anyone but the owner | pays the asking price; the NFT and the order's Actions token go to `recipient`; the order completes and `recipient` keeps the Actions token as an executed record and is the residual |
| `Buy` | anyone but the owner | pays the asking price; the order's Actions token moves to `recipient`; the order stays live and keeps the NFT |
| `Claim` | the owner only, no ETH | the NFT goes to `recipient`; the order completes and its Actions token stays with the owner as an executed record |

A buyer sends at least the price; the excess returns to the actor. No NFT goes to a Market order: a `recipient`, or a release recipient, that is one reverts `OrderRecipient` (D522). Proceeds go to the owner of the order's Actions token at the moment of the sale. The royalty must not exceed `maxRoyaltyBps` of the price. `Exchanged.nftRecipient` is zero for `Buy`; Actions emits the `Transfer`.

**Asking prices.** The config's schedule is the initial asking price, bound to the owner named at creation (the issuer unless `create` named another owner, as an app creating a listing for its user does). `setAsk(order, schedule, expiry, maxRoyaltyBps)` and `cancelAsk(order)` let the current owner of a live sale order's Actions token set or clear its own (`AskSet`, `AskCanceled`). An asking price applies only while the account that set it owns the order's Actions token, so a buyer, or anyone who receives the order's Actions token by transfer, starts with none; if it returns to that account, that account's price applies again. A stored price may expire; every price also stops at the order's deadline. `askOf(order)` returns the price that applies and whether it is active. The fee rate is the order's activation snapshot for every sale of its Actions token. Each asking price carries its setter's royalty limit; the config's `maxRoyaltyBps` applies to the initial price only. When the NFT is another order's Actions token, a sale must claim (`Buy` reverts `ClaimRequired`), so the buyer becomes the other order's owner. An Actions token enters an order only while that order activates, moved by that order's own action with the holder's approval; `create` with an order as owner, and every other transfer into an order, revert `InvalidTransfer` (D523). The core does not check that the action will release it. An Actions token carries what its order holds, including ETH forwarded into it later, so a buyer of a wrapper order's Actions token gets that too (D524).

**Ending a sale.** The owner claims the NFT (one execution), or calls `cancel()` and then `release(recipient, "")`. If the order expires, the owner of its Actions token at that moment is the residual and alone may release the NFT, so a buyer who never claimed is never stranded. A canonical Actions token that is no longer live cannot move and its release reverts `ActionNotLive`; `cancel` still works.

**Bid.** Funded by ETH sent at creation or to the order later; each execution checks current free balance. Input `abi.encode(uint256 tokenId, uint256 minProceeds, address proceedsTo)`, no ETH. The seller approves **ExchangeAction**, preferably for the single token, never the order. ExchangeAction moves only the executing actor's named token, to the bid order's owner; while that owner is a Market order (the bid's Actions token is listed), the bid reverts `OrderRecipient`. `maxExecutions` must be positive; the order completes after the last one. `anyToken` requires `tokenId == 0`. To withdraw: the owner calls `cancel()`, then `withdrawSurplus`.

**Actions tokens as the NFT of another order.** A sale or bid may name another order's Actions token as its NFT. Trading one requires the other order to be live with at least `minActionTimeLeft` before its deadline (sale: purchaser input; bid: bid term). Collection-wide bids on Actions are refused. Ordinary NFTs require `minActionTimeLeft == 0`. Actions answers ERC-2981 through the order's action (`royaltyOf(order, price)`): for a sale order, the NFT it holds pays its royalty, so reselling a sale order's Actions token, here or on any marketplace that honours ERC-2981, pays that NFT's royalty.

`quote(order, input)` is advisory: it does not check custody, funding, approvals, remaining executions or liveness. Event: `Exchanged(order, tokenId, side, actor, nftRecipient, proceedsTo, price, fee, royalty)`.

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

## Integration walkthrough

1. Build an `OrderSpec { action, deadline, config }`.
2. Grant the action what activation needs: approve the action for the NFT (sale), authorize ReservedAction on the target (reserved), or send ETH with creation (bid).
3. `Market.create{value}(spec, owner)` (owner zero: yourself), or `createMany(specs, owner)`. The return value is the order address. Simulate `create` to see the terms it would store.
4. Execute with `order.execute{value}(input)`.
5. To hand an order on, transfer its Actions token. To end it early, the owner calls `cancel()`.
6. After termination, withdraw credits (`releaseCredit`/`withdrawCredit`), and the residual releases backing (`release`) and surplus (`withdrawSurplus`).

### Discovery and recovery without an indexer

Treat any order address from an index as untrusted. Authenticate with `Market.isOrder(addr)`, then read `issuer()`, `action()`, `actionCodehash()` (compare with the deployed action's code hash), `deadline()` and `config()` directly from the order, and `residual()` once it has ended. These remain readable after termination and burn, so recovery needs only the address and the configured Market.
