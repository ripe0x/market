# Independent implementation model

Written after reading every Solidity file under `contracts/`, both `examples/market/` contracts, `periphery/RepriseRenderer.sol`, and the relevant local OpenZeppelin execution paths. No project tests, specification, security review, or earlier audit conclusions had been read when this model was recorded. This is a static defensive review. No tests or transactions were executed.

## Identity and authority

Market owns the canonical provenance maps and one ERC721 ledger. Each right account stores fixed issuer, module address and runtime codehash, deadline, execution access, cancellation policy, recovery rule, and config in clone runtime arguments. Each offer stores fixed maker, recipient, module address and runtime codehash, deadline, and config. Both use fixed implementations and a fixed payout relay. Callback state is local to the account.

The issuer can select and fund a commitment at creation. The right token owner can set a native ask, cancel when the commitment permits, and exercise an owner restricted operation. Approved ERC721 operators can transfer the token, but approvals grant no direct account execution or cancellation endpoint. Module controlled exercise is open at the account boundary and must be constrained by the committed module. The offer maker alone may cancel an active offer, and the recipient is fixed. Receipt ownership never changes either identity. Credit beneficiaries may withdraw to their chosen address; another caller may only release a credit to its recorded beneficiary.

## Lifecycle

Right creation runs None and Activating, saves activation terms, enters Finalizing for an ordinary mint, optionally creates an issuer owned ask, then becomes Active and Idle. A native acquisition enters Acquiring and uses an exact pending transfer authorized by the account. Execution enters Executing and either returns to Active and Idle or freezes terminal entitlements before Finalizing. Completed tokens remain transferable receipts. Canceled and expired tokens burn. Expiry is enforced at the deadline before explicit finalization.

Offer creation establishes provenance and performs activation without minting. Each fill can preserve Active state until the module reports completion. Completion alone enters Finalizing and mints one receipt to the maker. Cancel or expiry closes the offer without any token. Cleanup and ETH recovery are separate terminal operations.

## ETH invariant

For rights, balance equals available capital plus assigned credits plus the transaction reserved budget. Native purchase initially reserves all supplied ETH, then converts the exact price and excess refund into protected credits. Only the specified execution value is released into capital before combined exercise. Module calls can spend only available capital. Module credits cannot exceed available capital. Cleanup calls carry zero ETH. Ordinary offers use the same capital and credit split without a purchase budget. Withdrawal clears the liability before forwarding exactly the amount through a relay with no arbitrary calldata or inherited account identity.

## Application policy

NFTDeliveryAction requires issuer custody on activation, moves only the configured token using its approval, and verifies custody. Its native resale allocates the snapshotted fee and the currently reported collection royalty, subject to seller limits. Exercise delivers to an explicit recipient for zero supplied ETH and verifies custody. Cleanup belongs to the frozen closing holder even after receipt transfer.

NFTBidAction buys eligible tokens for the live controller. NFTBidOffer buys them for the immutable recipient. Both bind seller identity to the actual callback actor and present token owner, allocate all of the gross price as credits, consume capacity before token transfer, and verify the final recipient. Their candidate indexes are discovery hints that can retain expired or underfunded entries. Schedules clamp at endpoints; schedule end does not itself expire the account.

ReservedAction obtains independent executor consent and issuer operator authorization for the exact committed operation. Activation and execution check operation hash, deadline, call value, and reservation state. Execution forwards only the committed target value through performAction and checks consumption. Target storage and dependent logic remain external trust assumptions despite a saved runtime codehash.

NFTFeeRights atomically creates exactly one perpetual Income right and one perpetual Rate right for constructor selected owners. The Income right can request only credits assigned to its own account from bounded canonical sources, then allocate its unassigned capital. The Rate right can set only a future activation fee from zero through 100 basis points. Existing accounts use saved accepted terms, and every trading module pins the income address.

## Boundaries requiring explicit interpretation

Module runtime identity does not freeze a module proxy's implementation pointer or external state. An immutable first party module can still call mutable collections and reservation targets. Current royalties are intentionally read at settlement; accepted module fee terms are fixed. The core accepts arbitrary modules and cannot guarantee their economic policies. Passive ERC721 and ERC1155 receiver methods accept assets without adding general asset management or an ERC1155 ownership ledger. Callback free mint, acquisition, and NFT delivery require recipients that can manage the resulting token. Metadata runs through static calls and does not confer account authority.

## Initial conclusion

The source paths read so far support the stated separation of ledger transitions, operation authority, protected credits, and terminal recovery. No confirmed correctness defect has been identified at this stage. The next step is to compare this independently formed model with the stated requirements and read concrete tests for missing coverage. This conclusion is provisional and is not a deployment recommendation.
