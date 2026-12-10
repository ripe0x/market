# Rights and funded offers

Market separates owning a permission from satisfying an offer. These can share discovery, readable commitments and payment rules without sharing ownership semantics.

## Choosing an account

| Question | Action right | Ordinary offer |
| --- | --- | --- |
| What is committed? | An operation with its module and backing | Conditions under which capital pays a counterparty |
| Account | `ActionAccount` | `OfferAccount` |
| Create | `Market.create` or `createAndList` | `Market.createOffer` |
| Live NFT | One transferable ownership token | None |
| Who invokes it? | The holder under `OwnerOnly`, or an actor admitted by an explicit module policy | A counterparty admitted by the offer module |
| Entry point | `execute` | `fill` |
| Cancellation | The holder when committed policy allows | The immutable maker |
| Terminal free ETH | Committed recovery policy | The immutable maker |
| Successful completion | Original NFT remains as a receipt | One receipt is minted to the maker |
| Cancellation or finalized expiry | Original NFT burns | No receipt is minted |
| Provenance | `Market.isAccount` | `Market.isOffer` |

NFT delivery and the owner-only reserved operation mode use holder authority. The reservation module also retains its explicitly selected public exercise mode. A seller accepting a funded bid uses the offer's public fill path. The seller receives payment for satisfying the bid without acquiring any ownership token.

`NFTBidAction` remains an optional module for a different product: a transferable funded bid position. Its NFT conveys control of future acquisitions and terminal capital. That mode is explicit, uses the right account path, and is not deployed by the default release script. No existing bid position behavior is silently removed.

## Immutable offer terms

`OfferSpec` contains a module address, exclusive deadline, delivery recipient and complete module config. The actual caller of `createOffer` becomes the immutable maker. A zero recipient resolves to that same caller.

An offer stores the maker, resolved recipient, module address, module runtime code hash, deadline and config in immutable clone arguments. Its activation terms are written once. `commitmentHash()` binds those values, their activation terms, the chain, the core, the implementation and the offer address.

The maker controls cancellation and terminal unallocated ETH. The delivery recipient receives the NFT in the default bid module. They can be different addresses. Neither identity changes when a receipt is transferred.

A contract calling the factory is the maker. A contract calling `fill` is the actor. A wrapper must deliberately manage those responsibilities and any token approvals. Market does not infer the wrapper's user or use `tx.origin`.

## Ordinary NFT bid journey

The maker creates and funds an offer with `NFTBidOffer`. Its config specifies the collection, a single token or collection scope, a bounded price schedule, `maxFills` and `expectedFeeBps`. Activation requires that exact fee rate from the module's immutable policy address and records the rate and fixed income account in activation terms. A different current rate, including a lower rate, requires the maker to submit a new accepted value. The default module uses ETH and ERC721 NFTs; other condition and asset types belong in other modules.

A seller discovers a candidate using the module's bounded pages, authenticates its Market and module, reads the committed recipient and criteria, and obtains a current fill quote. Candidates are not promises of present fillability. Quotes do not reserve a price, token, funds or transaction ordering.

The seller approves the immutable module for the selected token and calls:

```solidity
offer.fill(abi.encode(tokenId, minimumProceeds, proceedsRecipient));
```

The module validates the authenticated actor, supplied value, exact callback context, token ownership, criteria, start time, remaining capacity, available funding and minimum proceeds. It consumes one fill and allocates the gross payment before moving the selected token from that actor to the committed recipient. It then verifies delivery. A failure reverts the complete fill.

Seller proceeds, collection royalty and module fee become protected credits in the offer account. Filling does not depend on each beneficiary accepting an immediate ETH transfer. Each beneficiary can claim to itself or choose its own withdrawal recipient.

An offer can remain open across partial fills and can receive more ETH by ordinary transfer. Anyone funding it accepts that free terminal capital belongs to its maker. Funding does not issue shares, increase `maxFills`, or create a refund claim for the funder.

`maxFills` counts successful purchases, not distinct NFT identifiers or guaranteed retained inventory. The module does not maintain a set of previously purchased IDs. A recipient may dispose of a purchased token afterward, and a later qualifying transfer is a new purchase under the original criteria. Strategies requiring distinct acquisitions need an explicit additional condition.

## Payments and discovery

The account invariant is:

```text
balance >= totalCredits
availableCapital = balance - totalCredits
```

An offer has no acquisition transaction and no reserved acquisition budget. Its bound module can allocate credits only during filling. Module calls can spend only available capital. Terminal module cleanup carries zero ETH. There is no unrestricted maker call or universal asset sweep.

The default NFT modules share strict royalty inspection, fee rounding, royalty capping and payout admission in an internal library. The library introduces no deployed dependency. The modules bind a separate immutable fee policy address and income recipient. The canonical policy starts at 100 basis points; its Rate NFT holder can set the default for new activations from zero through 100. Each offer retains its accepted fee tuple through all partial fills, later funding and terminal settlement. Current policy changes or unavailability do not replace that offer's saved terms. The core charges no fee.

Fees are credited to the canonical policy's fixed income account. Its transferable Income NFT authorizes collection of credits assigned to that account. It grants no control over an offer's maker, delivery recipient, seller proceeds or remaining capital. The separate Rate NFT likewise cannot reprice an existing offer. These are ordinary action rights described in [FEE_RIGHTS.md](FEE_RIGHTS.md); sellers continue to fill an ordinary bid without acquiring either right.

For gross price `p`, the module fee is `floor(p * feeBps / 10_000)`. The required royalty is capped at `p - fee`; seller base proceeds are the remainder. The seller's minimum applies to those base proceeds even if the seller is also the royalty or fee beneficiary.

The module keeps distinct candidate scopes for one token and a collection. Each page examines at most 64 entries. The returned revision identifies mutation during pagination. Restart a traversal when it reports a stale cursor. Recheck current terms, schedule, funding, capacity, eligibility and seller proceeds when filling.

Completion removes the candidate. Cancellation or expiry can be pruned permissionlessly or removed through terminal module cleanup. Future start times and insufficient funding do not make a candidate permanently invalid, so they are not reasons to prune it.

Both first party bid modules exclude this Market's entire ownership collection. Bidding on a capability requires criteria for its remaining rights, capital, capacity and external backing; a generic NFT ID does not express those properties.

## Lifecycle and receipts

Offer persistent states are None, Active, Completed, Canceled and Expired. Public fill, lifecycle, cleanup and withdrawal entrypoints require the account to be idle. Passive ETH and token receipt remain available in every phase; ERC721 receipt approvals are ledger operations. Its authenticated module callbacks use Activating, Executing and Releasing phases; finalization and withdrawals have separate phases. `fill` uses Executing internally without introducing holder authority.

The deadline is exclusive. After it passes, filling stops immediately and anyone can finalize expiry. The maker can cancel before expiry. Cancellation and expiry do not depend on successful module cleanup. Any terminal state permits the maker's free ETH recovery while preserving credits.

Only a completed offer causes Market to mint a receipt. The recipient is the fixed maker, and the token ID is the offer address encoded as an integer. Minting has no ERC721 receiver callback. An incomplete, canceled or expired offer never has a token in this collection.

The completed receipt uses the same immutable address-derived artwork as action receipts. Transfers change only receipt ownership. The maker's recovery rights and every allocated beneficiary credit remain independent of the receipt.

The immutable artwork mapping itself is unchanged. Metadata describes rights and offer receipts through a structural interface shared by both account kinds; offers do not expose a synthetic controller.

## Public interfaces and authentication

Integrations can import `IMarketPublic`, `IActionAccount`, `IOfferAccount` and `INFTBidOffer` without importing concrete factory or module implementations. `IAccountMetadata` contains shared structural reads.

`IMarket` and `IOfferMarket` are narrow kernel callback interfaces. `IActionModule` and `IOfferModule` define different authenticated module callbacks. A right module must authenticate `isAccount`; an offer module must authenticate `isOffer`. The two registries are disjoint.

`accountOf(id)` returns only a right account. `offerOf(id)` returns only an ordinary offer. `recordOf(id)` authenticates either structural record, including accounts without a current token. These reads do not imply a token exists. Use ERC721 ownership reads for actual token existence, or `tokenOwner(record)` for a zero result when no token exists.

Canonical provenance proves the immutable account rules. It does not approve an arbitrary module, certify the external target, or guarantee a recipient can manage delivered assets. Integrations must explicitly select the module and dependency assumptions they accept.

## Standards and later extensions

The first canonical collection uses ERC721 for unique rights and completed receipts. A repeatable action can remain one unique permission with several permitted invocations. That does not by itself make its invocations interchangeable units.

The subsequent standards reassessment recommends a canonical ERC1155 ownership system with immutable unique position and quantity series modes. This is a proposal for design confirmation, not the implementation described in this document. It includes native quantity asks, partial fills, consumption and terminal claims; the current ERC721 source does not provide those behaviors.

This implementation does not claim ERC7513 compliance. The detailed reassessment finds that adoption is technically possible, including with immutable verification and ordinary calls. It recommends a native Market profile because the additional verification and execution conventions do not currently supply enough demonstrated interoperability value. Missing marketplace features and the reference implementation's administrative choices are not inherent incompatibilities.

No new token standard, global resource index, verification authority, upgrade pointer or protocol fee is introduced by the rights and offers separation.

[STANDARDS.md](STANDARDS.md) records the complete comparison, the proposed ERC1155 architecture, its implementation requirements, and the precise ERC7513 assessment. Existing source and validation remain attributed to the ERC721 candidate.
