# Independent economics and authority review

Review date: 2026 December 9.

Candidate: `6193e42da9e1c54ff95cfe1b44be406a5ae53b84`.

Comparison baseline: `83fc7f734a6f1cd9e07904e08242a876c736fbcc`.

## Result

The reviewed source implements the intended separation between a transferable action right, an ordinary funded offer, and a historical receipt. I found no confirmed defect in the inspected economic allocation, maker authority, receipt authority, cancellation, or ETH recovery paths. This conclusion is limited to the source and test inspection described below. It does not establish universal correctness or constitute deployment approval.

The principal behavioral change is deliberate: the default funded bid now fixes the maker and NFT recipient and has no live ownership token. The original transferable bid position remains available as `NFTBidAction`, with the same position ownership and recovery semantics, but it is no longer deployed by the standard release script. The documentation explicitly records this choice. Sources: `contracts/offers/NFTBidOffer.sol:15` through `25`; `contracts/actions/NFTBidAction.sol:11` through `17`; `script/market/Deploy.s.sol:32` through `38` and `66` through `76`; `docs/market/OFFERS.md:21` through `23`; `docs/DECISIONS.md:9` through `13`.

No production changes were made by this review lane. One minor documentation wording issue was sent to the coordinating reviewer. A concrete limitation in the new test evidence is recorded separately below and is not presented as a contract defect.

## Method and source identity

I first read `CLAUDE.md`, then all 30 contracts under `contracts/`, both current example contracts, and all four current script files. I recorded `source-model.md` before opening technical documentation or tests. I then compared the current source against the baseline, inspected the current rights and offers documentation, and read the new offer journeys, invariant, and supporting fixtures. I also inspected selected preservation assertions for transferable bids, fees, public reservations, owner restricted reservations, and non NFT composition.

The initial review inventory contains 36 files. Every initial SHA256 matches the candidate commit named above. Of those files, 15 are unchanged from the baseline, 10 changed, and 11 were added. `baseline-comparison.json` records the candidate and baseline hashes and the disposition of each file. `SHA256SUMS` and `source-sha256.json` preserve the original current source inventory.

This lane performed static reading, source comparison, and hash equality checks. It ran no Forge commands while the coordinating build lane was active. It did not compile or execute the contracts, reproduce vulnerabilities, create exploit code, call an RPC, sign, broadcast, deploy, or alter production files or tests. The report does not adopt earlier test counts as current independent evidence. Runtime and complete suite results belong in the coordinating verification record for the exact candidate.

The vendor implementations and artwork algorithm were not independently reviewed here. Their unchanged or compatible use was considered only where visible in the canonical source. Selected test inspection establishes what those tests assert, not that this lane observed them passing.

## Economic authority by stage

### Ordinary offers

| Stage | Who provides value or assets | Who receives value or assets | Authority and ownership |
| --- | --- | --- | --- |
| Creation | The actual factory caller supplies any initial ETH | The offer account receives free capital | The caller becomes immutable maker. Zero recipient resolves to maker. No NFT exists. |
| Later funding | Any sender may transfer ETH | Free offer capital increases | The sender gains no shares, refund claim, cancellation right, or receipt entitlement. |
| Partial fill | The authenticated NFT owner supplies one eligible token; the offer supplies the gross ETH price | The fixed recipient receives the NFT. Seller proceeds, royalty, and fee become separate credits. | Capacity decreases. The offer remains active. Maker and recipient remain unchanged. |
| Final fill | The same rules apply to the last permitted fill | The fixed recipient receives the NFT. Market mints one receipt to maker. | The offer becomes completed. The receipt carries historical ownership only. |
| Cancellation | No new payment | Existing credits stay owed; unspent capital remains in the account until recovery | Maker alone may cancel before expiry. No receipt is minted, even after partial fills. |
| Expiry | No new payment | Existing credits stay owed; unspent capital remains until recovery | Filling stops at the exclusive deadline. Anyone may finalize expiry. No receipt is minted. |
| Credit withdrawal | Account discharges an existing liability | Beneficiary or the destination chosen by that beneficiary | Anyone can trigger payment to the beneficiary. Only the beneficiary can redirect. |
| Free ETH recovery | Account discharges terminal free capital | Maker or the destination chosen by maker | Anyone can trigger payment to maker. Only maker can redirect. Receipt transfer has no effect. |

Sources: `contracts/Market.sol:90` through `115` and `217` through `227`; `contracts/OfferAccount.sol:159` through `188`, `232` through `260`, and `289` through `312`; `contracts/offers/NFTBidOffer.sol:131` through `173`.

The maker, recipient, seller, proceeds beneficiary, royalty beneficiary, fee beneficiary, and eventual receipt owner may be different addresses. The code does not infer a wrapper's end user. A contract posting an offer is the maker, and a contract filling must itself own the selected token. The tests explicitly exercise both contract maker and contract seller participation. Sources: `contracts/Market.sol:97` through `105`; `contracts/offers/NFTBidOffer.sol:142` through `159`; `test/market/Offers.t.sol:388` through `427`.

### Rights and public execution

| Mode | Purchase of live right | Exercise | Terminal entitlement |
| --- | --- | --- | --- |
| NFT delivery | Buyer becomes controller. Ask price allocates seller proceeds, immutable module fee, and royalty. | Controller supplies zero ETH and selects NFT destination. | Closing holder owns free ETH recovery and configured NFT cleanup. Receipt resale does not move those rights. |
| Optional transferable NFT bid | Buyer becomes controller. The native ask has no module deduction. Purchase proceeds remain credits rather than bid capital. | An eligible seller supplies zero ETH and receives credits. The current controller receives the NFT. | Closing holder receives unspent capital. Completed receipt remains with the holder at completion and may later move independently. |
| Reserved action with `OwnerOnly` | Buyer becomes controller. Native ask has no module deduction and requires matching current backing. | Controller supplies the exact exercise price. Target receives targetValue; issuer gets the remainder as credit. | Closing holder receives free ETH. Module cleanup releases the target grant. |
| Reserved action with `ModuleControlled` | Buyer becomes controller under the same native sale rules. | A public actor satisfying the module and target conditions supplies exact exercise price. Target receives targetValue; current controller gets the remainder. | The same holder recovery and target cleanup rules apply. The public actor does not acquire the receipt merely by exercising. |

Sources: `contracts/ActionAccount.sol:291` through `305`, `485` through `542`; `contracts/actions/NFTDeliveryAction.sol:97` through `175`; `contracts/actions/NFTBidAction.sol:131` through `188`; `contracts/actions/ReservedAction.sol:110` through `170`; `contracts/actions/ActionBase.sol:46` through `67` and `144` through `159`.

An ERC721 operator can transfer a right under ordinary approval rules. It does not acquire listing, cancellation, or owner restricted execution authority. Native purchase is explicitly for the actual caller. Every right transfer and every successful execution invalidates the old native ask. Public execution remains a selected policy, so the architecture retains non NFT public actions as well as holder restricted rights. Sources: `contracts/ActionAccount.sol:231` through `273`, `308` through `318`, and `514` through `527`.

## Allocation and fee assessment

The core contains no fee recipient or protocol fee policy. Module constructors fix the first party NFT rate and recipient, with a maximum of 100 basis points. The standard release selects exactly 100. Changing module economics requires deploying and choosing another module; it cannot reprice an existing commitment. Sources: `contracts/Market.sol:37` through `69`; `contracts/nft/NFTTradeEconomics.sol:13` through `27`; `contracts/actions/NFTTradeBase.sol:11` through `36`; `contracts/offers/NFTBidOffer.sol:22` through `25` and `62` through `67`; `script/market/Deploy.s.sol:29` through `30`.

For gross price P and rate b, the fee is floor(P multiplied by b divided by 10,000). The royalty is queried against the gross price and capped at P less the fee. Seller base proceeds are exactly the remainder. Every successful NFT fill therefore allocates the full gross price to protected credits. No rounding dust becomes a protocol surplus. At the default rate, prices below 100 wei produce zero fee. This follows directly from the floor rule and is the existing policy, rather than a new offer regression. Sources: `contracts/nft/NFTTradeEconomics.sol:30` through `39`; baseline `contracts/actions/NFTTradeBase.sol:51` through `57`.

For a 1 ETH purchase with a 1 percent module fee and 5 percent reported royalty, credits are 0.94 ETH seller proceeds, 0.05 ETH royalty, and 0.01 ETH fee. A 100 percent reported royalty is capped to 0.99 ETH, leaving zero base proceeds and preserving the 0.01 ETH fee. The seller accepts that latter trade only with a minimum consistent with zero base proceeds. Overlapping beneficiaries receive the sum of their assigned credits, but the seller minimum still applies to base proceeds, not the beneficiary's total across roles. Sources: `contracts/offers/NFTBidOffer.sol:152` through `168`; `contracts/OfferAccount.sol:220` through `229`; `test/market/Offers.t.sol:109` through `151` and `323` through `339`.

Required royalty queries fail explicitly if support or return data is unavailable or malformed. Only an explicit valid lack of ERC2981 support yields zero royalty. The shared library preserves the previous bounds, rounding, capping, and beneficiary rules. It is internal code and introduces no mutable economic dependency. The actual collection remains an external dependency whose royalty configuration and behavior are not frozen by the module code hash. Sources: `contracts/nft/NFTTradeEconomics.sol:42` through `90`; `contracts/actions/NFTTradeBase.sol:43` through `64`; `docs/market/SECURITY.md`, section Immutable terms and external state.

Price schedule interpolation is also preserved. Increasing schedules round the increment down; decreasing schedules round the discount down. Consequently a price halfway from 10 to 13 wei is 11 wei, while halfway from 13 to 10 wei is 12 wei. End time clamps price and does not itself expire the offer. Zero duration uses endPrice at and after the start. The independent deadline is exclusive. Sources: `contracts/offers/NFTBidOffer.sol:189` through `198`; `contracts/actions/NFTBidAction.sol:203` through `212`; `contracts/OfferAccount.sol:115` through `122`.

The offer balance model is balance at least totalCredits, with available capital equal to their difference. Credit allocation checks free capital, increments both beneficiary and total liabilities, and performs no external payment. The complete gross payment is allocated before NFT movement. A failed token transfer or failed delivery read reverts capacity, credits, discovery removal, and token effects atomically. Terminal recovery uses only free capital. Withdrawal failure restores the liability through transaction rollback. Sources: `contracts/OfferAccount.sol:125` through `127`, `220` through `256`, and `296` through `312`; `contracts/offers/NFTBidOffer.sol:161` through `173`; `contracts/PayoutRelay.sol:10` through `14`.

## Preservation and deliberate changes from baseline

1. **Existing account money and authority paths are preserved.** `ActionAccount` changes only add public interface imports and interface advertisement. Its purchase reserve, credits, ownership revision, cancellation, execution, and recovery implementations are unchanged. `ActionBase`, `NFTBidAction`, `ReservedAction`, the reservation helper, relay, and both non NFT examples are identical to baseline. The hash comparison records these facts.

2. **The default bid product changes.** The default script replaces the transferable `NFTBidAction` deployment with `NFTBidOffer`. Existing applications using the old module schema, current controller recipient, or native position resale must continue to choose the optional right module explicitly. Its source remains supported and is included in the evidence component inventory. The script does not deploy both. This is recorded policy D630, not an unintended deletion. Sources: `script/market/Deploy.s.sol:32` through `38`, `66` through `76`, `86` through `92`; `script/market/release_evidence.py:15` through `28`; `docs/DECISIONS.md:12`.

3. **Receipts now include two record types in one collection.** Integrators must use `isAccount`, `isOffer`, or `recordOf` rather than assume every Market token is an `ActionAccount`. `accountOf` deliberately rejects offer records. Offer receipt ownership does not substitute for maker authority. Sources: `contracts/Market.sol:164` through `183`, `217` through `227`, and `265` through `280`.

4. **Completed offer receipts can be sold through NFT delivery.** The delivery admission rule now recognizes completed records from both registries. It still rejects live and expired but unfinalized capabilities. A delivery sale of the completed receipt applies its delivery module fee, while the underlying completed receipt advertises zero royalty. This sale does not affect the original offer's credits or maker capital. Sources: `contracts/actions/NFTDeliveryAction.sol:177` through `186`; `contracts/Market.sol:284` through `287`; `test/market/Offers.t.sol:468` through `518`.

5. **Ordinary offers deliberately omit live transfer and replacement authority.** Maker and recipient cannot be reassigned; funds cannot be withdrawn while active; configuration and capacity cannot be edited. The maker may cancel before expiry and recover unallocated ETH, then create a different offer. Any third party funding follows the maker's terminal entitlement. These are the specified fixed commitment semantics. Sources: `contracts/OfferAccount.sol:61` through `110`, `175` through `188`, and `240` through `260`; `docs/market/OFFERS.md:27` through `33` and `51`.

6. **Partial completion is not full receipt completion.** A partial fill creates enforceable seller, royalty, and fee credits and delivers the NFT, but it does not mint a receipt. Subsequent cancellation or expiry never creates that receipt. `maxFills` counts successful transfers rather than unique token IDs or unique sellers. The scope rule does not promise collection diversity. Sources: `contracts/offers/NFTBidOffer.sol:145` through `173` and `255` through `260`; `contracts/OfferAccount.sol:289` through `293`; `test/market/Offers.t.sol:212` through `238`.

7. **Receipt uniqueness is per account.** Each completed offer can mint only its address derived token ID once. The state is terminal, the mint path checks that the token does not already exist, and no offer receipt burn path exists. The receipt certifies completion under the selected module's semantics, not an independently certified market valuation or an arm's length purchase. Canonical provenance alone does not approve arbitrary modules. Sources: `contracts/Market.sol:217` through `227` and `265` through `280`; `contracts/OfferAccount.sol:159` through `188`; `docs/market/OFFERS.md:88` through `94`.

8. **NFT receipt and recovery remain intentionally narrow.** Bids deliver directly to the chosen recipient with `transferFrom` and no recipient callback. The recipient must be able to manage the asset. The bid module's terminal release only removes its index entry, so unsolicited NFTs have no generic rescue route. This preserves the prior bid semantics. Sources: `contracts/offers/NFTBidOffer.sol:169` through `186`; `contracts/actions/NFTBidAction.sol:184` through `200`.

## Discovery and non NFT composition

The new bid module provides distinct token and collection scopes and returns at most 64 candidates per page. A membership insertion or removal advances the scope revision; an invalid continuation is explicitly stale. Partial fills, funding, and price changes do not advance membership revision. A caller must therefore refresh capacity, capital, time, royalties, and its own seller conditions at fill time. Neither `active` nor a candidate entry promises that the account is idle or that a particular seller has approval. Sources: `contracts/offers/NFTBidOffer.sol:79` through `110` and `201` through `243`; `contracts/OfferAccount.sol:120` through `123` and `159` through `163`.

Underfunded and future offers intentionally remain candidates. Cancellation and expiry do not depend on module cleanup, so an entry can remain until anyone prunes it or invokes release. The bound limits protect each query; they do not provide global best price selection, an immutable multi page snapshot, or an automatic maintenance service. This is explicit in the source and documentation. Sources: `contracts/offers/NFTBidOffer.sol:211` through `243`; `docs/market/OFFERS.md:68` through `72`.

The non NFT reservation path is preserved exactly against the baseline. It maintains both owner restricted and public exercise modes, verifies the current grant for a native sale, and verifies exact consumption before completion. The example consumer discovers from a target scope, acquires and executes using onchain terms, verifies the resulting resource setting, retains the receipt, and separately preserves free capital for its initiating caller. The new offers path does not reduce this market to an NFT exchange. Sources: `contracts/actions/ReservedAction.sol:80` through `170`; `examples/market/ReservedSwitchboard.sol:63` through `82`; `examples/market/ReservedSwitchConsumer.sol:36` through `77`; `test/market/Integration.t.sol:77` through `114` and `127` through `152`; `test/market/Modules.t.sol:906` through `943`.

## Findings and evidence limits

### Confirmed implementation defects

None were confirmed in the inspected economic and authority scope. No production remediation is proposed by this lane.

### Documentation precision note

At the time inspected, `docs/market/OFFERS.md:76` said that public mutations require an idle account. That is broader than the source. Passive ETH receipt is accepted in every phase, as are passive token receipt hooks, and ERC721 approval operations belong to the ledger. The precise rule applies to guarded fill, lifecycle, cleanup, and withdrawal entrypoints. Evidence: `contracts/OfferAccount.sol:159` through `202`, `240` through `279`, and `315` through `318`.

The coordinating reviewer was asked to narrow the wording and preserve the passive receipt exception. This is a documentation observation with no identified loss of funds or authority defect. No project documentation was edited by this review lane.

### Test evidence boundary

The new journeys inspect fixed identities, partial and final fills, fee and royalty credits, cancellation, expiry, funding, wrong actor and input rejection, receipt transfer, interface based contract participation, and receipt resale. Sources: `test/market/Offers.t.sol:61` through `518`.

The new invariant explicitly uses ordinary local sellers, maker, recipients, and collection behavior. It independently models capital, credits, fill count, state, and receipt ownership across funding, filling, withdrawals, closure, recovery, and receipt transfer. That is useful accounting evidence when executed, but it does not exercise hostile external behavior or arbitrary offer modules. Sources: `test/market/OfferInvariant.t.sol:15` through `17`, `64` through `149`, and `180` through `223`.

One concrete unvalidated surface is `OfferAccount.call`. The new offer tests bind `NFTBidOffer`, which makes no `a.call` operation. The tests therefore do not directly exercise this new kernel's generic module spending path, including its execution capital ceiling and zero value release requirement. Likewise the ordinary fixture does not establish failure behavior for a rejecting withdrawal recipient. This is an evidence limit, not a demonstrated implementation bug. The existing rights tests execute a different implementation and should not be described as runtime coverage of those new offer paths. Sources: `contracts/OfferAccount.sol:204` through `229` and `296` through `312`; `contracts/offers/NFTBidOffer.sol:118` through `186`; `test/market/Offers.t.sol:48` through `58`; `test/market/OfferInvariant.t.sol:159` through `175`.

Before making a claim of direct runtime coverage for generic offer modules, use a controlled local offer module to exercise the permitted call phases and verify that free capital limits and withdrawal rollback preserve existing credits. The present report makes no such claim. No reproduction or test implementation was created by this lane.

### Coordination follow up

After this report was drafted, the coordinating reviewer reported that the offer documentation phase statement had been narrowed. The reviewer also authorized a separate test only `OfferCalls` suite using an ordinary non NFT module and target, covering account call identity, call value, protected credits, completion, cleanup, and ordinary authorization and value guards. That work was in progress when this lane completed. It does not change the gap observed in the tests inspected above, and this lane did not inspect or execute the later suite.

The coordinating reviewer also reported that the existing complete local suite had passed 613 tests and that local scripts had passed. Those are results reported by the coordinating lane, not executions observed or performed by this lane. Their commands, source identity, and final evidence belong in the main verification record.

## Deliverables

1. `source-model.md`: the model written before documentation and tests.
2. `report.md`: this final independent economic and authority assessment.
3. `source-sha256.json`: original reviewed source inventory.
4. `SHA256SUMS`: the same inventory in standard hash file form.
5. `baseline-comparison.json`: per file baseline and candidate hashes, with confirmed equality to the initial review inventory.
