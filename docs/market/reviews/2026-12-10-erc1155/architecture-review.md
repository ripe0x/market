# Independent architecture review of the ERC1155 redesign

Date: December 10, 2026.

## Scope and attribution

This is an internal defensive source review of the implementation requested by owner requirement R40. It is independent of the agents that wrote the quantity kernel and execution examples. It is not an external audit, a formal proof, a deployment approval or a claim that arbitrary compatible modules are trustworthy.

The checkout parent at review was `78e09e37614b734d47234ef803b6541ff4a0dc6e`. That commit records the approved design; the implementation reviewed here was present as working tree changes. The source inventory at the end records the exact final files read during this pass. Later source changes require their own review or an explicit diff assessment. The older ERC721 candidate's test counts and deployment evidence do not validate these changes.

The review covered native ERC1155 ownership, unique and series provenance, account phases, quantity asks and partial fills, unit consumption and reserve accounting, expiry claims, receipt authority, the new unique execution context, fixed kernel deployment, existing fee permissions and native receipt delivery, reserved mint and reusable license examples, and the account, shared executor and supported wallet profiles. Existing tests were read as supporting evidence. This reviewer did not run a separate test campaign or perform public chain operations.

## Findings and revisions

Three concrete issues were identified during the pass. All three corrections have been reread in source. Regression execution remains separately attributable to the implementation and final verification records.

### AR1. Shared execution authority needed a resource grant per native account

**Priority:** High for the shared execution example. **Status:** Source correction reviewed; the profile implementation agent reports its revised 19 test suite passing.

Originally, `ProfiledAction` allowed permissionless creation with arbitrary compatible operation config, and `SharedActionExecutor` accepted every genuine account bound to that module. `ProfiledOperationTarget` allocated scarce operation capacity only by operation and executor. A grant to the shared executor therefore admitted newly created sibling accounts rather than identifying the particular tradable entitlement that the resource controller intended to authorize.

The defect was the missing link between native entitlement and target resource authority. Factory provenance demonstrates that Market created an account. It does not establish that the account owns a target reservation.

The revised typed operation ABI includes the native account. Direct account calls, the shared executor and the supported wallet forward their authenticated account, rather than accepting an unrelated account from operation input. Target permissions and execution records are keyed by native account, operation and actual executor. The target independently requires the correct Market, a live Executing account, holder controlled access, the current holder as actor and payer, and matching beneficiary, input and supplied value. A wallet cannot bypass native exercise by invoking the target outside that context.

The target records each resource grant once. The resource controller can authorize a new combination but cannot reprice, revoke or replenish an existing grant. This is local resource authorization and introduces no protocol module approval or registration role.

The regression suite now covers ungranted sibling accounts through the shared executor and through the same holder wallet, direct target invocation outside native execution, distinct execution records, fixed grants and the separate target grant required after a wallet change.

### AR2. The supported wallet lacked frozen residual recovery

**Priority:** Medium for wallet recoverability. **Status:** Source correction reviewed; the profile suite includes the new recovery cases.

`ScopedActionWallet` initially exposed withdrawal of protected account credits, but not withdrawal of terminal unallocated ETH. If an action completed while owned by the wallet, HolderAtClose recovery was frozen to that wallet. Transferring the completed receipt did not move the recovery right. The wallet also had no passive ETH receiver, so permissionless payment to its fixed address did not provide a usable alternative.

The correction adds owner authorized, canonical account checked forwarding for `withdrawUnallocatedEth`, `cancel` and module bounded `release`. These methods preserve the wallet's existing operation guard and rely on the account's own authority and lifecycle checks. They do not expose arbitrary target execution.

The recovery test completes an operation with surplus ETH, transfers the receipt, rejects the new receipt owner's attempt to control the wallet, preserves the balance after a refused payout, then lets the original wallet owner recover the frozen surplus. A separate case covers cancellation and recovery.

### AR3. Unallocated terminal surplus unnecessarily depended on every holder claiming

**Priority:** Medium for settlement liveness. **Status:** Source correction reviewed; focused rerun evidence belongs in the final verification record.

The initial series implementation required `outstandingSupply == 0` before the fixed residual beneficiary could withdraw unallocated ETH. However, `availableCapital()` already excludes every outstanding unit's fixed refund liability and every recorded beneficiary credit. A lost or inactive holder could therefore block unrelated surplus indefinitely, even in a zero reserve series.

Both residual paths now require a terminal state and use the existing available capital bound. Remaining units retain their full fixed reserves. Protected credits remain independent. No active issuer withdrawal was introduced.

The added regression finalizes expiry with all 100 units still outstanding, releases only the 1 ETH surplus, leaves 10 ETH backing in place, and then permits a holder's complete later refund. This implements full liability coverage without requiring every holder to participate in settlement.

## Architecture conclusions

### Ownership and supply

Unique IDs and quantity series have permanently distinct kinds. Creation issues a unique position once with quantity one or a series once with its committed supply. The code has no issuer replenishment endpoint or kind conversion path. Ordinary offer receipts and quantity use receipts have separate kinds and issuance conditions.

A series has balances, supply and per holder orders rather than a fictitious global owner. The custom `ownerOf` convenience applies only to unique IDs and receipts. ERC721 and ERC4906 support are not advertised. The canonical transfer and approval surface is ERC1155.

The ledger validates complete transitions, updates balances, supply and unique owner caches, and calls fixed kernel ownership hooks before recipient callbacks. Native acquisition and activation phases prevent a receiver from transferring or exercising the same live position during incomplete settlement. Zero quantity transfers do not invalidate asks. Duplicate batch entries still pass through balance conservation and the appropriate account hooks.

No remaining remint or supply accounting defect was identified in the inspected paths. This is a bounded source conclusion, not a proof over all possible integrations.

### Quantity orders and accounting

Each holder has its own order and revision. A partial native fill reduces only the seller's remaining order and advances its revision. Ordinary outgoing transfers or use invalidate that holder's order; incoming units preserve the recipient's existing order. Quotes and purchases bind exact onchain offer identity and quantity limits.

Incoming purchase ETH is reserved before external policy reads. The gross purchase amount, deductions, seller proceeds and buyer overpayment become protected credits. Only the designated execution budget becomes available to the combined operation. Secondary purchase premiums do not enlarge a unit's refund reserve.

The checked ETH boundary is:

`account balance >= protected credits + outstanding units * fixed refund per unit + reserved transaction budget`

Consumable execution burns the selected units atomically before the module operation, releasing only their own fixed reserve. Failure reverts that burn, the target operation, new credits and receipt issuance. Remaining holders' reserves stay unavailable to the module. Reusable execution leaves supply unchanged and creates no completion receipt.

Unused execution funding follows a documented accounting priority. Remaining consumed reserve is credited to its holder first, and remaining supplied value to the actual payer, while preexisting unallocated capital is excluded from automatic refund allocation. This is a funding convention, not a claim to trace individual wei.

Expiry claims are independent of a functioning module and remain possible after execution has stopped. They burn the claimant's units and preserve that claimant's own credited entitlement. The cumulative claimed unit record is independent of later transfers. A series being Completed means exhausted through use or claims; metadata correctly describes that state as exhausted rather than implying all units were exercised.

### Authority and execution identity

Holder controlled access is enforced by the fixed account kernel. Token transfer approval does not directly authorize exercise. Explicit ModuleControlled execution remains available for applications where a counterparty satisfies a holder's committed condition. The selected holder balance, actual actor, actual payer and requested beneficiary are distinct values.

New compatible modules require no discretionary verifier, admission list or type enrollment. Automatic `isAccount`, `isOffer` and `isSeries` records authenticate factory provenance. Module and target code still need application specific assessment; provenance does not establish resource ownership or economic value.

The stable native account remains the common commitment, market and settlement address. The concrete execution profiles now demonstrate account, shared executor and supported wallet calls with resource authorization enforced at the appropriate boundary. Wallet authorization is local, explicit and checked for each invocation. An NFT purchase does not install arbitrary wallet code or transfer a previous wallet's independent state.

The new `beneficiary()` context is a requested output destination. Existing unique modules retain their declared input and output rules; the kernel cannot universally certify target effects. The typed profile and quantity examples explicitly enforce their beneficiary policy. Integrators must not infer that every third party module routes every output to the requested address merely because the getter exists.

### Backing examples

The reserved mint example commits aggregate target capacity separately from ETH backing. Its target rejects overbooking and reserves output identifiers before receiver callbacks. Execution checks cumulative use and actual resulting ownership. Existing reservations have no issuer revoke or editing path.

The reusable license example binds an artwork to one series permanently, requires a current license balance and authenticated native execution, and permits repeated use without burning units. It does not grant a share of protocol revenue or governance simply because multiple units exist.

The Income and Rate rights remain unique supply one permissions. The source changes do not add mint authority or expand the bounded fee default beyond zero through 100 basis points for future activations. Existing activation commitments and previously allocated credits remain separate from ownership transfer. Income collection now recognizes series only as another canonical protected credit source.

### Fixed deployment

The core verifies exact runtime hashes for the three stateless kernel deployers. Those checks concern fixed core implementation code, not permissionless action module admission. The deployers bind kernels to their actual calling Market and relay. Their revised CREATE2 salt includes the caller and relay, avoiding dependence on unrelated earlier use of a shared deployer. No mutable implementation pointer or post-deployment deployer authority is introduced.

The generated codehash check, complete artifact size checks and exact deployment graph readback remain required validation gates. This source review does not substitute for those executed checks.

## Material limits and integration requirements

* ERC1155 operator approvals cover every ID in this ownership collection, including valuable unique fee permissions. Although an operator cannot directly exercise as another holder, unrestricted transfer approval can let it transfer a position to itself and then exercise. Native asks and purchases require no blanket transfer approval.
* ERC1155 receiver acceptance is required on mint and native acquisition. A rejecting holder can block receipt issuance and therefore an atomic quantity use. An ordinary offer's final fill also depends on its fixed maker accepting the completion receipt. Contract creators and consumers must support that receipt path.
* Completed receipts confer no old execution, reserve claim, protected credit or frozen recovery authority. Native NFT delivery wraps only completed receipts; it does not turn arbitrary ERC1155 assets or live quantity positions into the ERC721 delivery product.
* Runtime codehash commitments do not freeze proxy implementation slots or mutable external state. Compatible third party modules and targets can have their own authority and trust assumptions. The core intentionally has no universal approval role to certify them.
* The supported wallet is a concrete typed integration, not a general wallet and not an ERC7579 conformance claim. Target permission capacity is scoped by account and actual executor. Moving the token to another wallet does not transfer the old wallet's target grant.
* ETH reserve accounting is native. It does not automatically guarantee a different module's ERC20, NFT or offchain backing. Such modules must enforce their own backing and claim entitlements without spending the core's protected liabilities.
* A quantity series can have several simultaneous holder prices. Its units share a stable account. Public descriptions should not imply a separate executor address for every unit or a single asking price for the whole series.

## Reviewed source inventory

The following SHA-256 hashes identify the source snapshot read after the corrections above. The aggregate inventory hash is `0362be51742658258f9f7126349f98fcdc073c7c014b3c40abfe5a68f872e0e5`, computed from sorted `path SHA256` lines with a final newline. Execution test results, deployment sizes and final commit identity are recorded separately by the release verification work.

| File | SHA-256 |
| --- | --- |
| `contracts/ActionAccount.sol` | `74b88e9d6a482c6dde3760118697ef876ea7bc431980ef36d775166b26489a88` |
| `contracts/ISeriesMarket.sol` | `026a0f49a144f5d0e4ed6692d7a0d5c441bf96df218d39297471d10aa625e99f` |
| `contracts/ISeriesModule.sol` | `addb6d70199e2b7a8109c3884e0e912bb2e608a5ecf6327028442c34a6a133c9` |
| `contracts/Market.sol` | `651d457093caceeac03a85b96f59d4a26537ac4ae742393bafb32980b2e2b35c` |
| `contracts/OfferAccount.sol` | `3869bebf119df570be2ade5fb721ec07b9f799fe88649cd0df8b6fdd45235d9c` |
| `contracts/SeriesAccount.sol` | `60f911b05e260bef76e8a4220bd52c450d9697eefff5df3f84d2adcecef5fd87` |
| `contracts/SeriesTypes.sol` | `7f9bd8af1b2b5a78cf40a8f2fee69047262a4b18d3ae8ca1067cb114991bf35e` |
| `contracts/TokenTypes.sol` | `c71bf332b810e31b1c83c61fcc6fbc3161394faad6d60b44d622f990f019c06f` |
| `contracts/actions/NFTDeliveryAction.sol` | `2137f8dfb427209e30cabc4ee0b10626f7599521d4746878a7d2651c200fef34` |
| `contracts/actions/NFTFeeRights.sol` | `ce251bb08d1c3a8d9beaf59543fbb3643a3a01850185d04a8408420edd4595ae` |
| `contracts/actions/SeriesBase.sol` | `70198721f6520a01b72149609dde167801e160cb7d4ceb01a5d48ce41744eb7e` |
| `contracts/deployment/ActionKernelDeployer.sol` | `4348259d1a85444552b981394685a3528263f180d30341b6597a470820701cfd` |
| `contracts/deployment/OfferKernelDeployer.sol` | `0eb218dab250358ffc69c4b9e0fdd69b7385af02b094b9431bd38258e46d14be` |
| `contracts/deployment/SeriesKernelDeployer.sol` | `c2ddc5b9a0b0229c99d98d54369358ea9458fc10b060bbda6be82dfeae8cd6e0` |
| `contracts/execution/ExecutionProfileTypes.sol` | `ae5514eb77ce57683eb791e2a969d987607bd9767b863dce8c9bd5721eeffeee` |
| `contracts/execution/IProfiledOperation.sol` | `ee81ed2ab4a96ef72618d81fce982c1a772b6c48e65b502cee0d470e988fbd44` |
| `contracts/execution/ProfiledAction.sol` | `4cb6cf143d905b3a99b99a1cab4424cd7f162cdf0baea5487c01d98a32fa062e` |
| `contracts/execution/SharedActionExecutor.sol` | `6f96fbc0ab3e92db53336b990818bb50686b45bce006f968e1071fa1569d8108` |
| `contracts/interfaces/INativeMarketAccount.sol` | `ac08a008598e161577ba4a7962fdbbd1263eabd76019ebd3e27cc845114c6208` |
| `contracts/metadata/ActionsRenderer.sol` | `2c52571edfd1a74aabe791ef0c5cd70dd04c4138e5a9d05b055dbf7a9ad5e6e6` |
| `contracts/metadata/StructuralMetadata.sol` | `c31183d080b9cfe609f109c5244d638266d60f0592e5173531eb8ee2e27ee915` |
| `contracts/series/ReservedMintSeries.sol` | `f9bcc4f723aa43db7dc13dc59ffc1ae5c9ad39c3fcda99d08e1d7361c8b44fc8` |
| `contracts/series/ReusableLicenseSeries.sol` | `cee3cd2b9330936f6ae8e295d14eba1686a59f26cb05d39448d6ba1e1f05d53f` |
| `examples/market/LicensedArtworkTarget.sol` | `47c2f6f49032289640f7801be516d589f65602ab2c39fb96d90a7988e65a7e4f` |
| `examples/market/ProfiledOperationTarget.sol` | `4092d2bcfd92e34445ff80aad15b3319ebf4893eeb1238d0da5ee2604b866ff3` |
| `examples/market/ReservedMintTarget.sol` | `9145a3460bde218c0b6ac99e64a7ea418b02c30f275075879fdfe85cd328d194` |
| `examples/market/ScopedActionWallet.sol` | `8e193d8ba0563f90cef7fead663c2339d30e0edeea60791902f009619d546406` |
