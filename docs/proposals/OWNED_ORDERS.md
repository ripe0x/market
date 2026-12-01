# Proposal: every order is owned through its Actions token

Status: proposal, not approved. Nothing here is implemented on `main` or deployed. A gas prototype
exists on branch `claude/owned-orders-gas-prototype` (commit `87ee448`); only its gas test was run.

## Goal

Every order uses the whole primitive, including the most common one: a plain NFT listing. Today an
Actions token exists only for Holder orders, so a listing never touches it. The primitive should
stay minimal, so that future actions nobody has thought of yet need no core change.

## Model

1. **Order.** One isolated account committing to one action. Unchanged: clone, committed config,
   `IAction` implementation, `execute`, credits, release.
2. **Actions token.** Every order mints one at activation. Token id is the order address. Whoever
   holds it **owns** the order.
3. **Executor.** Each order commits who may execute it: `Anyone` (any account the action accepts,
   repeatedly until it completes) or `Owner` (only the token owner, in one call that must
   complete). This replaces `Admission { Public, Holder }`.
4. **Owner powers.** Ending a live order early (cancel), and anything the action implementation
   pays or delivers to "the owner". The core knows no prices.
5. **No price in the core.** Execution costs live in each action's committed config. Selling an
   order is an ordinary order whose config names that order's Actions token. Two prices appear only
   when two orders are combined, never as a core feature.

Pending orders have no token; the issuer cancels them, as today. Every terminal transition burns.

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

`activate(address owner)` and `createAndActivate(spec, salt, owner)`; `createAndActivateMany` takes
one owner per order. Zero reverts. The SDK fills in the issuer by default.

Why:
- **No new authority.** The issuer could mint to itself and transfer one call later, so a receiver
  grants nothing new. It saves that call and its gas.
- **Composability.** A vault, launch tool or app can create an order and hand it to a user in one
  transaction, without ever holding ERC721s or making a second call. A creator can issue a
  fixed-price purchase straight to an agreed counterparty.
- **No callback.** The mint never calls `onERC721Received`, as today, so activation cannot be
  re-entered. Minting to a contract that cannot handle ERC721 is the issuer's own choice, like
  `transferFrom`.
- **Activation parameter, not a commitment in the address.** Only the issuer (or Market for the
  issuer) can activate, so nobody else can choose it. A bid funded while Pending can choose its
  owner when it goes live.

Cost: owner equal to the issuer keeps the lazy mint (D4). Any other owner is stored at activation,
an extra cold storage write of about 20k gas.

Risk: unsolicited orders in someone's wallet. Anyone can already transfer tokens to anyone, so this
adds no new spam path; clients should show only orders the viewer created or acquired.

### D2. Who receives leftovers after an order ends (needs owner decision)

The token means control in both executor modes, but control sits on different sides:
- **Anyone** orders: the owner is the maker (seller, bidder). Leftovers belong to the owner. A
  bought listing that is later canceled must return the NFT to the buyer of the listing, not the
  original seller.
- **Owner** orders: the owner is the taker. Leftovers (collateral after expiry, unexercised
  backing) belong to the issuer who funded it, not to the holder.

Recommended rule: the residual is **the owner when the order ended** for `Anyone` orders, and the
issuer's committed `residual` for `Owner` orders. The ending owner is stored only when it differs
from the issuer, so the common untransferred case writes nothing.

Rejected alternatives:
- Always the committed residual: a bought listing could never return its NFT to its new owner.
- Always the ending owner: the holder of a fixed-price purchase would take the issuer's collateral
  at expiry.
- A second token for the maker side of `Owner` orders: complete, but every such order pays for two
  tokens. Can be added later as an action-level feature if tradable maker positions are wanted.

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

Measured effect against a stored mint: listing about 21k gas cheaper, buy about 8k dearer, net
about 14k cheaper per list and buy. The extra read cost comes from deriving the owner through
`Market.isOrder`, `state` and `issuer`; a cheaper read path is worth trying in implementation.

## Gas

`forge test --match-path test/Gas.t.sol --isolate`, local, no fork. Baseline is `main` at `86bb292`
with one added snapshot (bid activate). "First token" is an owner whose Actions balance was zero
(one more storage slot goes from zero to nonzero); "warm" is an owner already holding one.

| Operation | Today | Stored mint | Lazy mint |
| --- | ---: | ---: | ---: |
| List (create + activate), first token | 303,694 | +52,574 | +31,051 |
| List in one call (D513 pull), warm | 339,221 | +35,474 | +13,951 |
| Buy (sale execute) | 168,597 | +16,047 | +23,825 |
| Bid activate, first token | 123,172 | +52,574 | +31,051 |
| Bid execute | 162,022 | +11,247 | +19,025 |
| Fixed-price issue (already minted today) | 157,303 | −1,804 | −23,327 |
| Fixed-price execute | 167,356 | −31 | +11,416 |

**List plus buy, warm owner:** today 507,818; stored mint +51,521 (+10.1%); lazy mint +37,776
(+7.4%). **First listing ever:** stored +68,621; lazy +54,876.

Limits: the prototype changes only what affects gas on these paths. It does not implement D1, D2's
storage of the ending owner, the executor rename, or any cleanup of now-unused fields, and its
other tests were not run. Numbers are from one local run without a fork; real collections add their
own transfer costs equally to both sides.

## Core changes

- `Order`: always mint at activation, with an `owner` argument; always burn at termination; live
  cancel by the owner; executor check `Anyone`/`Owner`; ending owner stored when not the issuer.
- `Actions`: mint for every order; lazy owner; burn while live; metadata describes the order for
  wallets (for example "Listing: Shapes #1129, 0.01 ETH") because a transferred listing token now
  moves real value.
- `Market`: `createAndActivate` and `createAndActivateMany` take owners.
- `ExchangeAction`: proceeds and deliveries to the owner; config fields removed.
- `CoveredNFTPurchase`, `ReservedAction`, `AcquireAndExecute`: executor rename; payouts unchanged.

This changes Market bytecode and every address derived from it: a full redeploy, new code hashes,
new client manifest, indexer and SDK changes. Record as D514 once approved.

## Tests required (hostile cases included)

- Owner transfer between listing and execution: proceeds reach the new owner; the old owner cannot
  cancel.
- Transfer attempted during execution, release or activation reverts.
- Cancel of a bought listing returns the NFT to the new owner (D2); expiry likewise.
- `Owner` order expiry returns collateral to the issuer's residual, never to the holder.
- Receiver at activation: zero reverts, contract receiver gets no callback, non-issuer owner stored.
- Lazy owner: `ownerOf`, `balanceOf` and `Transfer` events stay consistent through activate,
  transfer, transfer back, cancel, expiry and completion; no token is readable for a Pending or
  ended order.
- A refusing owner blocks only its own sale.
- Invariant suite extended: every live order has exactly one owner; balances equal live orders
  held.
- Gas snapshots and the mainnet-collection fork run.

## Risks

- **Phishing surface.** A listing token now carries the NFT's value. A user tricked into
  transferring "Market Action" tokens loses the listing. Clear metadata and client warnings matter.
- **Wallet clutter.** Every listing appears as an NFT in the seller's wallet until it ends.
- **Gas.** About 7% more per list and buy with the lazy mint, more on an owner's first token.
- **Scope.** A core redesign needs its own independent review before any deployment.

## Things that don't make sense yet

- D2 gives the token two meanings, maker in `Anyone` orders and taker in `Owner` orders. It is
  consistent as "control", but users will read a fixed-price purchase token and a listing token
  differently. Metadata must say which.
- `ExchangeAction` sales of Actions tokens currently charge no underlying royalty (D407 history).
  Selling a listing token moves a royalty-bearing NFT's value without a royalty. Decide whether a
  sale of an order's token should charge the underlying collection's royalty when that order holds
  an NFT.
