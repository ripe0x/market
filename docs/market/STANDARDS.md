# Market standards and ownership model

## Recorded decision

The current candidate uses ERC721 for individualized rights and completed receipts. ERC1155 quantities and an ERC7513 interoperability profile are possible later extensions. No ERC7513 compliance claim is made. This is decision D631 and the standards section of [OFFERS.md](OFFERS.md), checked against published implementation `cd285bd99e5b248246a61783df9bbe0ff0d9ec08`.

The earlier suggestion to make all actions consumable ERC1155 units was superseded. That suggestion combined two separate questions: how ownership is represented, and what happens when a permission is exercised. The current design answers each explicitly.

## What is implemented

| Surface | Current role | Boundary |
| --- | --- | --- |
| ERC721 and metadata | `Market` inherits the pinned OpenZeppelin ERC721 ledger. A right has one token whose ID is the account address as an integer. | Ownership identifies the holder; the account and module define execution policy and lifecycle. Ordinary offers have no live ownership token. |
| ERC165 | Core, account and module surfaces advertise their supported interfaces. | An interface answer does not certify correct semantics or an external dependency. Canonical provenance and accepted module selection remain necessary. |
| ERC2981 | Market advertises module royalties; NFT trading modules query supported underlying collection royalties. | Advertisement and native settlement are separate. Outside venues decide whether to pay an advertised royalty. The complete native payout policy also handles module fees and seller limits. |
| ERC4906 | The ledger advertises the interface and emits metadata update events for ownership and completion transitions. Anyone may request a batch refresh. | The refresh function changes no renderer or permission. Time dependent expiry can change a read without an autonomous transaction; clients must read current lifecycle state. |
| ERC1155 receiving | Both account kinds accept standard single and batch ERC1155 asset transfers through passive hooks. | This is asset receipt, not an ERC1155 ownership ledger, quantity permission product, or guarantee that the selected module can recover arbitrary assets. |
| ERC7513 | Not implemented and not claimed. | A future integration needs an explicit semantic mapping and a useful consumer, rather than a compliance label based on conceptual similarity. |
| Market module and account interfaces | Published Solidity interfaces describe native asks, execution, offers, conditions, provenance and claims. | These are protocol interfaces. Existing ERC ownership interfaces do not standardize all these operations. |

Source: [Market](../../contracts/Market.sol), [ActionAccount](../../contracts/ActionAccount.sol), [OfferAccount](../../contracts/OfferAccount.sol), [public interfaces](../../contracts/interfaces/), [NFTTradeEconomics](../../contracts/nft/NFTTradeEconomics.sol).

## Why ERC721 fits the current rights

Each right identifies one account with its own configuration, backing, deadline, execution policy, credits and recovery rules. One current holder controls the ownership side of that position. For an OwnerOnly action, that holder also controls exercise. A public execution policy may permit a counterparty to perform a committed operation without owning the position; ownership and permitted execution actors remain separate concepts.

The Income and Rate permissions illustrate why repeated use does not require multiple token units. Each is one continuing authority with a current owner. The Income holder can collect repeatedly; the Rate holder can select future defaults repeatedly. Both operations return incomplete execution, so their original NFTs stay active. The module defines repeatability. ERC721 defines the singular ownership record.

The same model can describe a limited position with several remaining operations. A hypothetical permission allowing its holder ten operations can remain one indivisible position whose remaining capacity falls from ten to nine. Selling it transfers the remaining position as a whole. The standard does not require one execution per NFT.

The optional funded bid position is similar: one holder controls the future acquisition destination and, under its policy, terminal capital. Ordinary bids take the separate offer path because their fixed maker and recipient do not need a tradable ownership position.

These choices match [ERC721's distinct token ownership interface](https://eips.ethereum.org/EIPS/eip-721). They do not imply ERC1155 is unable to represent a unique token. ERC1155 can represent a supply of one too. Selecting that representation here would still require Market to define a unique controller and every existing lifecycle rule, while gaining no quantity semantics for the products currently supplied.

## When ERC1155 would add a meaningful capability

[ERC1155](https://eips.ethereum.org/EIPS/eip-1155) supports balances and amounts per token type, along with batch operations. A useful Market extension might issue interchangeable permissions for the same operation under the same terms, with several holders each owning a quantity. Another possibility is a reusable access license shared by multiple holders. Consumable credits and reusable access are different products even if both use ERC1155.

Before implementing such a product, its design must answer:

1. What makes units equivalent, including target, price, deadline and backing?
2. Does use consume a unit, reduce another allowance, or leave an access license unchanged?
3. How much collateral or execution capacity backs the outstanding supply?
4. Who can issue more units, and how does that affect existing holders?
5. Who may cancel, and how are partial consumption and refunds handled?
6. Does a unit grant exclusive access, or can other holders use the same target concurrently?
7. How do quantities relate to account addresses, native asks and receipts?

Changing the token interface answers none of those economic questions. A quantity layer can be designed around additional modules, targets and a separate token contract where the current account model supports its authority. The existing Market ownership collection itself will remain ERC721 forever. Replacing that ledger would require a different core and collection with voluntary adoption. Passive ERC1155 receivers alone do not provide an extension or prove one correct.

## Where ERC7513 landed

[ERC7513](https://eips.ethereum.org/EIPS/eip-7513) describes executable NFTs using Smart NFT, Smart Manager and Intent Proxy interfaces. Its manager checks both token ownership and verification status, with a role for trusted verifiers. It recommends ERC1155 for a model in which holding a unit can grant access to reusable functionality. The proposal was marked Draft when checked on December 9, 2026. Its status was not the reason for the current selection.

Market shares the broad idea of tradable executable permissions, but its supplied semantics differ. It binds a particular commitment and isolated account to an owned position, supplies native onchain asks, separates acquisition and execution, distinguishes ordinary offers, and gives no global verifier permission to admit or disable modules. An account being canonical proves its origin and fixed kernel rules, not the quality of its module.

Adoption would require deciding how verification status, execution access, ownership, quantities and batching map to these actual rights. An optional adapter could be considered for a concrete consumer; that is a separate design and review task. Merely exposing an execute method, or switching to ERC1155, would not establish compliance.

The current recommendation is to preserve the permissionless core and test any standards integration against a real interoperability requirement. This recommendation and the complete design remain subject to the owner's requested confirmation in [INTERNAL-REVIEW.md](INTERNAL-REVIEW.md).

## Transfer, execution and receipt distinctions

An ERC721 approval authorizes transfer. It does not directly authorize account execution, cancellation or ask changes. An approved operator can nevertheless transfer the token to itself and become the holder, with the authority that ownership entails. Applications must not describe approval as harmless or economically separate from control.

Completion and ownership are also separate. A completed right keeps its original NFT as a transferable historical receipt. An ordinary offer mints one receipt to its maker only when it completes. Neither receipt conveys old execution authority, previously allocated credits or frozen recovery claims. Canceled and finalized expired rights burn; ordinary offers have no token to burn.

Perpetual rights are possible when the deadline is zero, including both fee permissions. Other rights can have explicit deadlines or target conditions. Neither ERC721 nor ERC1155 guarantees that an arbitrary external target will remain usable indefinitely.

## Primary specifications checked

The assessment uses the official [ERC721](https://eips.ethereum.org/EIPS/eip-721), [ERC1155](https://eips.ethereum.org/EIPS/eip-1155), [ERC7513](https://eips.ethereum.org/EIPS/eip-7513), [ERC165](https://eips.ethereum.org/EIPS/eip-165), [ERC2981](https://eips.ethereum.org/EIPS/eip-2981), and [ERC4906](https://eips.ethereum.org/EIPS/eip-4906) texts. This source comparison is not a blanket conformance certification, wallet integration test, or standards submission.
