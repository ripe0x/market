# Economics and authority source model

Date: 2026 December 9.

Review baseline: `83fc7f734a6f1cd9e07904e08242a876c736fbcc`.

This model was recorded after reading `CLAUDE.md`, all canonical contracts under `contracts/`, the two `examples/market/` contracts, and the four current `script/market/` files. It was recorded before reading project technical documentation or tests. The working tree contains the proposed rights and offers changes on top of the baseline commit. No Forge command, chain call, signing, deployment, or production edit was performed by this review lane.

## 1. Three economic objects

`Market` combines an immutable factory, two provenance registries, and one ERC721 ledger. Every right account uses a fixed `ActionAccount` implementation. Every ordinary offer uses a separate fixed `OfferAccount` implementation. Both implementations and the payout relay are created by the Market constructor and cannot be replaced. The core has no protocol fee settings. The module address, its runtime code hash, its encoded configuration, the original issuer or maker, and lifecycle policy are embedded in immutable clone arguments. See `contracts/Market.sol:37` through `69`, `117` through `161`, and `90` through `115`.

There are three economically different objects:

1. A live right has an ERC721 whose current holder controls native listing, permitted cancellation, and owner restricted execution. Public execution can be selected by the module policy. Ownership can move before completion.
2. An ordinary live offer has no ERC721. Its maker and delivery recipient never change. Anyone may submit a fill, subject to its module. The maker alone can cancel it.
3. A completed receipt is a collectible in the same Market collection. It carries no live execution, credit, or terminal recovery entitlement. A completed right retains its existing token. A completed ordinary offer creates one token for its original maker.

The token ID is the corresponding account address converted to `uint256`. `isAccount` and `isOffer` are distinct, permanent provenance records. `recordOf` authenticates either kind independently of token existence. `accountOf` accepts only rights, and `offerOf` accepts only offers. `tokenOwner` returns zero when an offer receipt has not been issued or a canceled or expired right has been burned. See `contracts/Market.sol:164` through `227`.

## 2. Right ownership, payment, and closure

The caller of `create` or `createAndList` remains the immutable issuer, including when the caller gives initial token ownership to another address. `createAndList` permits an initial listing only when the issuer is also the initial holder. The ledger mints only after activation succeeds. The factory does not invoke a receiver hook during issuance. See `contracts/Market.sol:72` through `87` and `132` through `161`.

The current active holder can list a native ask. An ask commits to its seller, price, seller minimum, expiry, seller terms, ownership epoch, and revision. Every ownership change, including a self transfer, invalidates the old ask. An execution also invalidates an outstanding ask. An ERC721 approval permits ownership transport but does not authorize account execution, cancellation, or listing. See `contracts/ActionAccount.sol:231` through `278`, `422` through `446`, and `514` through `527`.

The native buyer submits the exact expected ask hash, maximum purchase price, and optional deadline. Purchase money is reserved before external reads. Module payouts, seller net proceeds, and any overpayment become protected beneficiary credits. The designated execution budget remains separate until `buyAndExecute` starts execution. Failed execution reverts the entire combined purchase. The buyer becomes the holder before execution. See `contracts/ActionAccount.sol:291` through `305` and `485` through `527`.

Native resale policy is mandatory for a listed right. The core requests a bounded module response, accepts at most eight payouts, rejects invalid positive beneficiaries, and requires total deductions at most the gross price. The seller net must meet the stored minimum. Overlapping beneficiaries accumulate credits; they do not receive duplicate gross payments. See `contracts/ActionAccount.sol:449` through `482` and `545` through `581`.

`OwnerOnly` requires the actor to be the current controller. `ModuleControlled` lets the committed module decide which public actor can execute. Completion freezes the current token owner as `closingHolder`. Native ETH recovery is either that closing holder or the fixed beneficiary selected at creation. Those identities do not follow later receipt transfers. Cancellation requires current holder authority and the committed cancellation flag. Anyone can finalize an elapsed deadline. Cancellation and expiry burn the token; completion retains it. See `contracts/ActionAccount.sol:308` through `341` and `530` through `542`, and `contracts/Market.sol:198` through `215`.

After closure, only the frozen ETH beneficiary may redirect free ETH. Anyone can trigger free ETH payment to that beneficiary. Protected credit owners can redirect their own credit withdrawals; anyone can release a credit only to its existing beneficiary. Failed forwarding reverts the accounting change. Payouts go through a fixed relay so the receiver observes the relay, rather than the action account, as the ETH sender. See `contracts/ActionAccount.sol:365` through `389` and `559` through `575`, and `contracts/PayoutRelay.sol:10` through `14`.

## 3. Ordinary offer funding, filling, and closure

`createOffer` fixes the caller as maker. A zero recipient resolves to the maker. The clone receives the supplied ETH, registers under `isOffer`, activates its module, and becomes active without minting a token. The immutable maker and recipient cannot be the payout relay or the offer itself. See `contracts/Market.sol:90` through `115` and `contracts/OfferAccount.sol:61` through `86`.

Any address can add ETH through the account receive function. Funding has no depositor ledger. All free capital is committed to the offer while active, and all terminal free ETH belongs to the maker regardless of who supplied it. Maker withdrawal while active is unavailable. Partial fills retain the active offer and its remaining free capital. See `contracts/OfferAccount.sol:125` through `127`, `159` through `188`, and `240` through `260`.

`fill` is public. The account supplies the actual caller, actual attached value, input hash, immutable config, and activation terms to the committed module. A completed module callback sets the account terminal and requests exactly one receipt mint. An incomplete callback retains the active state. Direct cancellation is maker only. Expiry finalization is public and does not consult the module. See `contracts/OfferAccount.sol:159` through `188` and `289` through `293`.

The sole completion receipt is minted to the maker, even when the delivered assets go to a different recipient. It uses the offer address as its token ID in the existing Market collection. The receipt can transfer only while the offer is completed and idle. No ownership hook changes the maker, recipient, credits, or free ETH entitlement. Cancellation and expiry issue no receipt, including after partial fills. See `contracts/Market.sol:217` through `227` and `265` through `280`.

The accounting identity is free capital equals account ETH balance minus total protected credits. The module can spend free capital only in activation or execution; cleanup calls must carry zero ETH. Only an execution callback can allocate credits. Offer ownership plays no role in either credit withdrawal or free ETH recovery. Anyone can release a beneficiary's credit to that beneficiary, and anyone can release free ETH to the maker. Only the beneficiary or maker can redirect the respective payment. See `contracts/OfferAccount.sol:204` through `256` and `296` through `312`.

`OfferBase` authenticates Market provenance, the bound module, phase, actor, supplied ETH, input hash, complete config hash, and activation terms hash. Its callback guard is specific to the calling account, allowing different accounts to compose. The `ActionBase` has a separate provenance path and callback namespace. An ordinary offer cannot authenticate as a right. See `contracts/offers/OfferBase.sol:28` through `90` and `contracts/actions/ActionBase.sol:30` through `117`.

## 4. Ordinary NFT bid economics

`NFTBidOffer` buys a specified token or any token in a committed collection. Its immutable schedule is linear between two price points and clamps outside that interval. It accepts increasing and decreasing schedules, free prices, future starts, and a positive maximum fill count. Activation requires collection code, a valid interval, a deadline after the start when present, and canonical collection scope encoding. It deliberately rejects the bound Market collection. It does not require full funding at creation. See `contracts/offers/NFTBidOffer.sol:117` through `128`, `189` through `205`, and `255` through `260`.

The seller is the account fill caller and must currently own the named NFT. The seller approves the module to move the token. An approved operator alone cannot fill for a different owner. The seller chooses a minimum net payment and a proceeds recipient. The fill must supply zero ETH. The fixed delivery recipient cannot also be the seller. See `contracts/offers/NFTBidOffer.sol:131` through `159`.

For each fill, gross price is split into fee, capped royalty, and seller proceeds. The account must have the entire gross price as free capital. Capacity and credits are updated before the NFT transfer, and the postcondition requires observable ownership by the fixed recipient. Any failed transfer or ownership check reverts every part of the fill. No ETH recipient callback is required during this settlement. See `contracts/offers/NFTBidOffer.sol:152` through `173`.

`maxFills` counts completed transfers. There is no stored uniqueness set for token IDs or sellers. A collection offer can therefore buy an eligible token again if it later returns to another owner. A token specific offer can also have capacity greater than one. This is a source property to communicate accurately, rather than an assumed unique item guarantee.

The module retains no NFT backing and provides no generic NFT recovery route. It transfers each accepted NFT directly from the seller to the fixed recipient using `transferFrom`, without a receiver hook. The recipient must therefore be able to manage that NFT. Sending unrelated NFTs directly to an offer is outside the supported cleanup flow. `onRelease` only removes a terminal discovery entry. See `contracts/offers/NFTBidOffer.sol:169` through `186`.

## 5. Fees, royalties, and rounding

The shared `NFTTradeEconomics` logic caps module construction at 100 basis points. A positive fee requires a nonzero recipient different from the payout relay. Each deployed NFT module fixes its rate and recipient immutably. The default release script uses 100 basis points. There is no core fee. See `contracts/nft/NFTTradeEconomics.sol:13` through `39`, `contracts/actions/NFTTradeBase.sol:11` through `36`, `contracts/offers/NFTBidOffer.sol:22` through `25` and `62` through `67`, and `script/market/Deploy.s.sol:29` through `38`.

For gross price P, fee is floor(P multiplied by feeBps divided by 10,000). The royalty query uses P. The payable royalty is min(reported royalty, P minus fee). The seller receives exactly P minus fee minus payable royalty. Thus all gross price is allocated with no protocol dust. Small prices can round the fee to zero. Increasing schedule interpolation rounds the increment down; decreasing interpolation rounds the discount down, leaving the integer price rounded up relative to the exact decreasing line. See `contracts/nft/NFTTradeEconomics.sol:30` through `39` and `contracts/offers/NFTBidOffer.sol:191` through `198`.

Royalty support and value reads are strict and bounded. A collection must answer ERC165 consistently. Explicit absence of ERC2981 means zero royalty. Failed or malformed required queries revert. A positive royalty requires a nonzero well formed address; the settlement module additionally rejects the settling account or payout relay as a positive credit beneficiary. The collection's royalty policy remains an external dependency and can vary between quote and fill. Seller minimum proceeds protect fill acceptance. See `contracts/nft/NFTTradeEconomics.sol:42` through `90` and `contracts/offers/NFTBidOffer.sol:98` through `109` and `152` through `157`.

The optional `NFTBidAction` retains the same funded bid mechanics but uses the current right controller as delivery recipient, permits transfer and native sale of the live position, and returns free ETH to the closing holder. Its own position resale has zero module payout. The ordinary offer is therefore an additional economic route, not a transfer of legacy bid authority to receipt ownership. See `contracts/actions/NFTBidAction.sol:11` through `14`, `131` through `143`, and `167` through `188`.

## 6. Delivery rights and non NFT actions

`NFTDeliveryAction` escrows the issuer's NFT during activation. The holder may deliver it to a chosen recipient with zero execution ETH. Native resale of the live entitlement charges the immutable module fee and collection royalty, with an optional seller royalty bound and an independent seller net floor. External ERC721 transfer alone has no native settlement. Completed receipts have zero advertised Market royalty. A completed receipt from the same Market can back a new delivery right; a live same Market capability cannot. See `contracts/actions/NFTDeliveryAction.sol:82` through `113`, `135` through `186`, and `contracts/Market.sol:282` through `302`.

Delivery cleanup belongs to the frozen closing holder even if the completed receipt later moves. Anyone can return the committed NFT to that holder; only that holder can select a different recipient. Cleanup also applies if the committed NFT later returns to the account. See `contracts/actions/ActionBase.sol:144` through `159` and `contracts/actions/NFTDeliveryAction.sol:116` through `132`.

`ReservedAction` keeps the core asset agnostic. It reserves an exact target operation, deadline, and target call value, requiring independent executor consent and resource authority. Exercise supplies exactly the committed price and forwards only targetValue. For an owner restricted right, the issuer gets the difference. For a public action, the current controller gets the difference. Native resale applies no module fee. The target must confirm consumption before credits and completion succeed. See `contracts/actions/ReservedAction.sol:124` through `170`.

The included switchboard example reserves a change to a named resource without tokenizing that resource. Its target reservation survives resource ownership changes. Scope discovery and an independent consumer can discover, purchase, execute, and verify the outcome from contract state. The consumer retains the receipt while recording free capital recovery for its initiating caller. See `examples/market/ReservedSwitchboard.sol:10` through `16`, `63` through `82`, and `examples/market/ReservedSwitchConsumer.sol:36` through `77`.

## 7. Discovery, receipts, and default release

Ordinary bids have module local token and collection scopes. Each page is at most 64 addresses and reports a revision. Insertion and removal change the revision, and a stale continuation returns an explicit stale flag. Terminal entries and elapsed expiry can be pruned by anyone. Future starts and insufficient funds do not qualify for pruning because future funding or time may make them fillable. Partial fills do not change membership revision. Structural views and fill quotes must therefore be refreshed independently of membership pagination. See `contracts/offers/NFTBidOffer.sol:75` through `110` and `201` through `243`.

Discovery reports candidates, not a guarantee of current funding, seller ownership, approval, or idle execution phase. Structural views avoid collection ownership and royalty calls; quotes add live royalties and may revert when those calls are unavailable. The core has no global market index. Delivery discovery derives the live entitlement from NFT custody, and reservation discovery authenticates a target's current scope pointer. See `contracts/actions/NFTDeliveryAction.sol:68` through `78` and `contracts/actions/ReservedAction.sol:80` through `105`.

The default deployment bundle now contains NFT delivery, ordinary NFT offers, and reserved actions. `NFTBidAction` remains in production source and the release evidence component list, but the default `Deploy.Release` and manifest do not deploy or list it. Optional tradable funded positions therefore require a separate module deployment and discovery integration. See `script/market/Deploy.s.sol:32` through `38`, `66` through `76`, `86` through `92`, and `232` through `234`, and `script/market/release_evidence.py:15` through `28`.

## 8. Validation boundary and follow up questions

This is a source derived economic and authority model. No runtime outcome, compiler result, gas number, full suite result, or deployment binding is claimed here. Later review will compare the baseline, inspect documentation and selected tests, and distinguish actual implementation defects from deliberate policy choices.

The follow up questions are whether the documentation accurately distinguishes ordinary bids from optional tradable positions, names the original maker as receipt recipient and free ETH beneficiary, describes partial completion history without promising a receipt after cancellation, describes candidate pagination as membership only, and explains the separate actor and payee rules for public and holder restricted reservations.
