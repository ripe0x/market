# Proposal: a listing sells its order's Actions token

Status: requested by the owner on 2026-12-01 ("write it up and implement it", with the
recommendations below). Implemented on branch `claude/actions-token-sales` as D516. Not deployed.

## Problem

D514 made every order carry an Actions token, but a listing never sells it. A buyer pays the
listing order and receives the NFT; the listing order's Actions token stays with the seller and
burns. The buyer never holds an Actions token, so the protocol's central object plays no part in
its most common trade. The one action whose Actions token was worth buying, `CoveredNFTPurchase`,
charged its price at execution, which made it a separate product (an option) rather than the
listing itself.

## Model

1. **An order is an action waiting to happen. Its Actions token is the authority over it.** For
   a sale order, owning the order's Actions token means the order's NFT is yours to claim.
2. **A listing is an asking price for the order's Actions token.** The price lives in the sale
   action (`ExchangeAction`), never in the core.
3. **Buying** pays the current owner of the order's Actions token (minus royalty and fee) and
   moves the order's Actions token to the buyer. The order stays live and keeps the NFT.
4. **Claiming** is the owner's free execution: the order delivers the NFT and completes, and its
   Actions token burns.
5. **Buy and claim** is one execution. It is the default in the client, so an ordinary buyer
   simply receives the NFT. A buyer who wants the order's Actions token stops after buying and
   can claim later, resell it with a new asking price, or hold it.

### Worked example: Shapes #1138 at 0.01 ETH

1. Seller lists: one transaction creates the order, pulls #1138 into it (D513) and makes the
   seller the owner of the order's Actions token. The config's schedule is the initial asking
   price, bound to the seller as the owner named at creation.
2. Alice buys without claiming: 0.01 ETH in; royalty, 1% fee and proceeds paid to the seller;
   the order's Actions token moves to Alice. #1138 stays in the order.
3. Alice sets an asking price of 0.02 ETH. Bob buys and claims in one execution: royalty and fee
   on 0.02, proceeds to Alice, #1138 to Bob. The order completes; its Actions token burns.

## Rules

- **An asking price is bound to the account that set it.** It applies only while that account
  owns the order's Actions token. A transfer by any other route (a gift, an outside marketplace)
  leaves the new owner with no asking price until they set one. If the order's Actions token
  returns to the account that set an asking price, that price applies again; `cancelAsk` clears
  it.
- **The initial asking price is the config's schedule**, bound to the owner named at creation:
  the issuer by default, or the owner an app named when it created the listing for a user. It
  costs no storage write when that owner is the issuer (one slot otherwise) and applies while that
  owner owns the order's Actions token. The core exposes the owner being activated
  (`Order.activationOwner()`, transient) so the action can record it.
- **A sale clears the asking price.** The buyer starts with none.
- **Asking prices expire.** A stored asking price may carry its own expiry; every asking price
  also stops at the order's deadline, when the order can no longer execute.
- **The order's deadline never strands a buyer.** If a bought, unclaimed order expires, the
  owner when it ended is its residual, and only the residual may release the NFT (D514).
- **The fee rate is the one the order snapshotted at activation** (at most the issuer's
  `maxFeeBps`) for every sale of that order's Actions token. The fee recipient is the one current
  at the sale.
- **Royalty is the NFT's ERC-2981 royalty for the sale price** on every sale of the order's
  Actions token, refused above the limit set with the asking price (the config's `maxRoyaltyBps`
  for the initial price, the setter's own for later ones).
- **A nested sale must claim.** When the sale's NFT is another order's Actions token, `Buy`
  reverts `ClaimRequired`, so the buyer owns the inner order and is its residual if it ends.
- **Owners cannot buy from themselves.** An owner claims instead.

## Core change

`Order.transferOwnership(to)`: only the bound action, only while Executing. It moves the order's
Actions token through `Actions.move`, which skips approvals and the liveness check that a normal
transfer applies (an executing order is not Idle), and still refuses the zero address and the
order itself. This is new authority for actions: an action can now change who owns its order
during an execution. A buyer of an order's Actions token already trusts that order's action for
everything the owner receives, so this adds no new trust in the action, but it is listed in
SECURITY.md.

`Actions.royaltyInfo(id, price)` (ERC-2981): asks the order's action through a gas-capped
static call to `IActionRoyalty.royaltyOf(order, price)`. An action that does not answer, reverts
or answers with no receiver gives no royalty. `ExchangeAction` answers with the escrowed NFT's
royalty for a sale order, so a marketplace that honours ERC-2981 pays the NFT's royalty when it
resells an order's Actions token. A sale through `ExchangeAction` of another order's Actions
token now reads this too.

## Removed

`CoveredNFTPurchase` and `AcquireAndExecute`. A listing's Actions token is now what a covered
purchase's Actions token was, and buy-and-claim replaces acquire-and-execute. A later price at
execution (an option) can return as a config field of the sale action if wanted.

## Owner decisions taken with this proposal

| Question | Decision |
| --- | --- |
| Reverse D514's "no asking price"? | Yes, in the sale action only; the core still knows no prices |
| Fee on resales of an order's Actions token | Same snapshotted rate as the first sale |
| NFT royalty when an outside marketplace resells an order's Actions token | ERC-2981 on Actions, routed to the action |

## Cost

Measured in `snapshots/GasTest.json` after implementation; see docs/STATUS.md.
