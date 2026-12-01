# Proposal: every order is owned through its Actions token

Status: approved by the owner on 2026-11-30 and implemented on branch `claude/owned-orders-impl` (D514, docs/STATUS.md). Gas below is from the prototype; current figures are in `snapshots/GasTest.json`. Original status: Nothing here is implemented on `main` or deployed. A prototype of
the whole proposal is on branch `claude/owned-orders-prototype` (commit `bbc4968`); only its gas
test was run.

## Goal

Every order uses the whole primitive, including the most common one: a plain NFT listing. Today an
Actions token exists only for Holder orders, so a listing never touches it. The primitive should
stay minimal, so that future actions nobody has thought of yet need no core change.

## Model

1. **Order.** One isolated account committing to one action. Unchanged: clone, committed config,
   `IAction` implementation, `execute`, credits, release.
2. **Actions token.** Every order mints one at activation. Token id is the order address. Whoever
   holds it **owns** the order.
3. **Executor.** Who may execute is part of the action's semantics, so the action enforces it
   (`ActionBase._requireOwner`), not the core. A sale is executable by anyone; a fixed-price
   purchase only by its owner. `Admission` leaves the core (D6).
4. **Owner powers.** Ending a live order early (cancel), and anything the action implementation
   pays or delivers to "the owner". The core knows no prices.
5. **No price in the core.** Execution costs live in each action's committed config. Selling an
   order is an ordinary order whose config names that order's Actions token. Two prices appear only
   when two orders are combined, never as a core feature.

An order is created live in one call (D7), so it has a token for its whole life. Every terminal
transition burns.

## How each existing use maps

| Use | Executor | Owner at activation | What the owner gets |
| --- | --- | --- | --- |
| Listing (`ExchangeAction` sale) | Anyone | Seller | Proceeds at execution; NFT back on cancel |
| Bid (`ExchangeAction` bid) | Anyone (whoever supplies a matching NFT) | Bidder | Each bought NFT; leftover ETH at the end |
| Fixed-price purchase (`CoveredNFTPurchase`) | Owner | Issuer, who usually sells the token | The right to execute (pay the fixed price, receive the NFT) |
| Artwork operation (`ReservedAction`) | Either | Issuer | Per action |

Selling a listing, a bid or a fixed-price purchase is the same thing: an `ExchangeAction` sale of
that order's Actions token.

### Worked example: Shapes #1129 at 0.01 ETH

1. Seller lists. One transaction creates the order "anyone who pays 0.01 receives #1129", pulls
   #1129 into it (D513) and makes the seller its owner.
2. Buyer executes with 0.01. #1129 goes to the buyer; 0.0001 to the fee recipient; 0.0099 to the
   owner, the seller. The order completes and the token burns.
3. If the seller had moved the token to a vault first, the vault would receive the 0.0099, and
   only the vault could cancel.

## Decisions

### D1. Initial owner: accept a receiver at activation (recommended)

`create(spec, owner)` and `createMany(specs, owner)`. Zero means the issuer.

Why:
- **No new authority.** The issuer could mint to itself and transfer one call later, so a receiver
  grants nothing new. It saves that call and its gas.
- **Composability.** A vault, launch tool or app can create an order and hand it to a user in one
  transaction, without ever holding ERC721s or making a second call. A creator can issue a
  fixed-price purchase straight to an agreed counterparty.
- **No callback.** The mint never calls `onERC721Received`, as today, so activation cannot be
  re-entered. Minting to a contract that cannot handle ERC721 is the issuer's own choice, like
  `transferFrom`.
- **A creation argument, not part of the spec.** Only the issuer creates, so nobody else can
  choose it.

Cost: owner equal to the issuer keeps the lazy mint (D4). Any other owner is stored at activation,
an extra cold storage write of about 20k gas.

Risk: unsolicited orders in someone's wallet. Anyone can already transfer tokens to anyone, so this
adds no new spam path; clients should show only orders the viewer created or acquired.

### D2. Leftovers go to the owner when the order ended; the action decides what is whose

The core has one rule: `release` and `withdrawSurplus` belong to **the owner when the order
ended**. It is stored only when it differs from the issuer, so the common untransferred case writes
nothing. The committed `residual` field is removed (D6).

What a release sends, and to whom, is the action's call, because only the action knows whose asset
it is:
- `ExchangeAction` sale: the escrowed NFT goes where the ending owner chooses. A bought listing that
  is later canceled returns the NFT to the listing's buyer.
- `CoveredNFTPurchase`: the collateral always returns to the issuer who funded it, whoever triggers
  the release. The holder of a fixed-price purchase never takes the issuer's collateral.

Rejected: a second token for the maker side of owner-executed orders. Complete, but every such
order pays for two tokens. An action can add it later if tradable maker positions are wanted.

### D3. Proceeds and deliveries follow the owner at execution

`ExchangeAction` reads the owner during execution and pays sale proceeds and delivers bid NFTs to
it. `SaleTerms.proceedsTo` and `BidTerms.recipient` are removed. Transfers during execution are
already impossible (`Actions` refuses transfers unless the order is live and idle), so the owner
cannot change between check and payment.

A refusing owner blocks only its own order, as a refusing `proceedsTo` does today.

### D4. Lazy mint (recommended)

Activation writes only the owner's balance and the `Transfer` event. `ownerOf` derives the owner as
the issuer of a live order until the first transfer stores a real owner. Burning happens while the
order is still live, just before its terminal state.

Measured in the first prototype (`87ee448`, branch `claude/owned-orders-gas-prototype`) against a
stored mint: listing about 21k gas cheaper, buy about 8k dearer, net about 14k cheaper per list and
buy. The extra read cost comes from deriving the owner through
`Market.isOrder`, `state` and `issuer`; a cheaper read path is worth trying in implementation.

### D5. No salt: orders are created with plain CREATE

Market deploys each clone with `CREATE` (`Clones.cloneWithImmutableArgs`). There is no salt, no
counter and no `orderAddress`. The EVM's own account nonce of Market keeps every address unique.

Why:
- **Contract first.** A contract that creates an order gets its address back from the call and
  can reserve, fund, list or hand it on in the same transaction. Nothing needs the address before
  the order exists.
- **Prediction only served pre-funding and client batches.** D513 pulls the issuer's NFT during
  activation and `create` forwards ETH, so nothing is sent to an undeployed address any more.
  Multi-step flows that need the address belong in a contract, not in the core's API.
- **Relisting identical terms just works.** No collisions, so no `FailedDeployment` from a reused
  salt.
- **D512 goes away.** Born-expired creation existed only to rescue backing sent to a predicted
  address, so `create` can reject a deadline at or before now again.

What is kept: every commitment is still appended to the clone's code and readable after the order
ends, and `Market.isOrder` authenticates it. The address no longer encodes the commitments; the
code and the registry do.

### D6. The spec holds only what the core uses

```solidity
struct OrderSpec {
    address action;
    uint64 deadline; // 0 = none
    bytes config;
}

function create(OrderSpec calldata spec, address owner) external payable returns (Order);
function createMany(OrderSpec[] calldata specs, address owner) external returns (Order[] memory);
```

The issuer is the caller and the action's code hash is read at creation; neither is a parameter.

Removed:
- `admission`: each shipped action accepts exactly one value (`ExchangeAction` Public,
  `CoveredNFTPurchase` Holder), so it was a parameter the user could only get wrong.
  `ReservedAction`, which allows either, takes it in its config. Actions expose `executor(order)`
  for clients.
- `residual`: both shipped actions require it to equal the issuer, and D2 replaces it.

Kept: `action` (it is the order), `deadline` (generic expiry lets anyone end a dead order and
wallets read liveness without understanding the action; an action cannot extend its own life) and
`config` (the action's terms).

Cost: the core no longer guarantees owner-only execution. Each owner-executed action must call
`_requireOwner`, and review must check it as it checks payouts.

### D7. One call creates a live order; no Pending state

`create` deploys the order and activates it in the same call. If activation fails, the whole call
reverts, so a half-made order never exists. The lifecycle is Live, then exactly one terminal state.

Pending existed for three reasons, none of which survives:
- Backing sent to a predicted address before creation: replaced by D513's pull and removed with
  the salt (D5).
- A bid funded before activation: `create` is payable.
- Reserved artwork actions, where the target reserved an operation for the order's address before
  activation checked it. Replaced by the D513 pattern: the target's owner approves the action on
  the target, and the action makes the reservation during activation, then checks it.
  `IReservedActionTarget` is this project's own proposed interface, so it gains that operator path.

Removed with it: the external `activate` and its caller rules, cancel and release of Pending
orders, D507's Pending-reservation cleanup, D508's Pending recovery and D512.

Cost: everything an action needs must arrive during activation, through approvals granted to the
action, the ETH sent, or an operator path on the target. A target that lets only its owner reserve
directly works only when the issuer is a contract that creates and reserves in one transaction.

### D8. `config` stays opaque bytes; its encoding gets tighter

The core never reads `config`; only the order's action does. Keeping it opaque is what lets an
action nobody has written yet ship without a core change, and the clone's code is the cheapest
permanent storage for it.

Rejected:
- **Typed fields in the core** (nft, tokenId, price): the core becomes asset-aware and every new
  kind of action needs a core change.
- **A generic schema or key-value format in the core:** more code and gas for something only the
  action interprets.
- **Config in the action's storage:** mutable, costs storage writes, and is not part of the order's
  own immutable code.
- **Only a hash in the order, full config in calldata and events:** about 6k gas cheaper to create,
  but recovering an order would depend on events or an indexer (D502).

Readability: each action exposes a typed `describe(order)` view so wallets and other contracts can
read terms without decoding bytes. `Actions.tokenURI` keeps never calling the action; clients show
`describe` only for actions they recognize, because an unknown action can describe itself as
anything.

Gas: deploying the clone costs 200 gas per byte of code. Today's sale config is ABI-encoded with a
nested dynamic `terms` field: 416 bytes, about 83,200 gas, roughly a quarter of a listing. Making
each action's `Config` a fixed-size struct with no nested bytes removes three words (96 bytes,
about 19,200 gas) at no added complexity. Splitting sale and bid into separate fixed layouts is the
natural way to do it. A hand-packed layout could reach about 105 bytes (about 62,000 gas saved), but
custom offset decoding is easy to get wrong; measure before choosing it. These figures are computed
from the encoding, not measured.

## Gas

Prototype of this whole proposal on branch `claude/owned-orders-prototype` (commit `bbc4968`):
`forge test --match-path test/ProtoOwned.t.sol --isolate` (with `--skip` for the unported files),
local, no fork, same `TestNFT` as `test/Gas.t.sol`. Baseline is `main` at `86bb292`, measured with
the same flows. The test also checks where each flow settled (NFT delivered, seller paid 0.99 ETH,
fee 0.01 ETH, bid NFT to the bidder, collateral delivered).

| Operation | Today (`main`) | Proposal | Change |
| --- | ---: | ---: | ---: |
| List in one call (pull), seller's first order | 338,837 | 336,178 | −2,659 |
| List in one call (pull), seller already owns an order | 339,221 | 314,290 | −24,931 |
| Buy (sale execute) | 168,597 | 193,500 | +24,903 |
| **List plus buy, seller already owns an order** | **507,818** | **507,790** | **−28** |
| List plus buy, seller's first order | 507,434 | 529,678 | +22,244 |
| Bid, created live in one call | 314,189 | 306,620 | −7,569 |
| Bid execute | 162,022 | 181,815 | +19,793 |
| Fixed-price issue (pull), issuer's first token | 313,644 | 273,013 | −40,631 |
| Fixed-price execute | 167,356 | 176,872 | +9,516 |

Where it comes from:
- **Cheaper creation:** plain CREATE, 21 fewer fixed bytes in the clone, and the fixed-size sale
  config (288 bytes instead of 416) save more than the lazy mint costs.
- **Dearer execution:** reading the owner, burning the token (one balance write) and the extra
  calls into `Actions`. An early version derived the owner four times per execution (+33,509 on a
  buy); `burn` now returns the owner it burned from, leaving two derivations.
- **First token:** an owner's first Actions token turns a zero balance slot nonzero, about 20,000
  gas once per address while it holds any order.

Not measured: reserved artwork actions (not ported), a hand-packed config, and real collections on
a fork. A further saving is possible by skipping the registry check when an order asks about its
own token; it needs a careful look because `_ownerOf` also guards transfers.

## Core changes

- `Order`: always mint at activation, with an `owner` argument; always burn at termination; live
  cancel by the owner; no admission or residual; ending owner stored when not the issuer.
- `Actions`: mint for every order; lazy owner; burn while live; metadata describes the order for
  wallets (for example "Listing: Shapes #1129, 0.01 ETH") because a transferred listing token now
  moves real value.
- `Market`: plain `CREATE`, no salt and no `orderAddress`; slim `OrderSpec`; owners on activation.
- `ExchangeAction`: proceeds and deliveries to the owner; config fields removed.
- `CoveredNFTPurchase`: `_requireOwner`; collateral always to the issuer. `ReservedAction`:
  executor in config. `AcquireAndExecute`: checks the action instead of admission.

This changes Market bytecode and every address derived from it: a full redeploy, new code hashes,
new client manifest, indexer and SDK changes. Record as D514 once approved.

## Tests required (hostile cases included)

- Owner transfer between listing and execution: proceeds reach the new owner; the old owner cannot
  cancel.
- Transfer attempted during execution, release or activation reverts.
- Cancel of a bought listing returns the NFT to the new owner (D2); expiry likewise.
- Fixed-price purchase expiry returns collateral to the issuer, never to the holder.
- An owner-executed action rejects every non-owner, including approved operators.
- Two identical specs from one issuer create two distinct orders.
- Receiver at activation: zero reverts, contract receiver gets no callback, non-issuer owner stored.
- Lazy owner: `ownerOf`, `balanceOf` and `Transfer` events stay consistent through activate,
  transfer, transfer back, cancel, expiry and completion; no token is readable for an
  ended order.
- A refusing owner blocks only its own sale.
- Invariant suite extended: every live order has exactly one owner; balances equal live orders
  held.
- Gas snapshots and the mainnet-collection fork run.

## Risks

- **Phishing surface.** A listing token now carries the NFT's value. A user tricked into
  transferring "Market Action" tokens loses the listing. Clear metadata and client warnings matter.
- **Wallet clutter.** Every listing appears as an NFT in the seller's wallet until it ends.
- **Gas.** List plus buy costs the same as today for a seller who already owns an order, and about
  22,000 more on an address's first order.
- **Scope.** A core redesign needs its own independent review before any deployment.

## Things that don't make sense yet

- The token means maker control in anyone-executed orders and taker control in owner-executed
  orders. It is
  consistent as "control", but users will read a fixed-price purchase token and a listing token
  differently. Metadata must say which.
- `ExchangeAction` sales of Actions tokens currently charge no underlying royalty (D407 history).
  Selling a listing token moves a royalty-bearing NFT's value without a royalty. Decide whether a
  sale of an order's token should charge the underlying collection's royalty when that order holds
  an NFT.
