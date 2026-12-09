# Native fee rights: independent source correctness review

Review date: December 9, 2026.

Source commit: `1ea401ff58dfb1fa558adeac7a24e1bf470f9fab`.

Source tree: `623e181af53a5ffca1a2c8098612205a683bcc34`.

Comparison baseline: `cfd1bdc10f188a8b47be823570a73ff2778b020e`.

The companion [source inventory](source-inventory.json) records exact file hashes and distinguishes complete source inspection, changed paths, supporting paths, documentation, and test-name inspection.

## Result

No confirmed correctness defect was identified in the inspected native fee permission change. The source implements two persistent, separately transferable permissions while preserving the fee terms and payment claims already committed by individual trading accounts.

This conclusion is limited to the inspected source and interfaces. This reviewer did not compile, execute tests, simulate transactions, query a public chain, sign, deploy, or perform exploit reproduction. Local execution results and release readiness belong to the coordinating validation record. This is an independent AI source review, not a complete audit or deployment approval.

## Method and scope

The review began with the project instructions and the change against the comparison baseline. The fee policy, its two permissions, the changed NFT trading fee paths, and the relevant existing factory and account accounting were inspected before reading the fee rights guide or the other economics review.

Primary source inspection covered `NFTFeeRights`, `INFTFeePolicy`, `NFTTradeBase`, `NFTTradeEconomics`, and all fee-related changes in `NFTDeliveryAction`, `NFTBidAction`, `NFTBidOffer`, and `INFTBidOffer`. Supporting inspection covered the relevant canonical creation, callback authentication, ownership transfer, execution, capital, credit and withdrawal paths. Deployment setup and the changed reproducibility machinery were inspected for consistency with the source model. The local lifecycle script was read as a scenario specification, not treated as execution evidence.

Only the names of the two focused test suites were inspected in this review. Their assertions and reported results were not independently validated here. No production source was modified by this reviewer.

## Authority and initialization

`NFTFeeRights.initialize()` issues both roles through ordinary `Market.create` calls. Its initial owners are immutable constructor arguments. The initializing caller supplies no recipient or role choice. Successful initialization occurs once, and both creations are in the same transaction.

The activation callback checks canonical account provenance, the actual issuer, initialization phase, issuance role, fixed initial owner, zero activation capital, and the complete intended lifecycle policy. The public factory does not independently grant authority to another account that merely names this module.

Both role accounts use `OwnerOnly` access, have no deadline, and prohibit holder cancellation. Their successful execution returns `complete == false`, retaining their live authority and original NFTs. `ActionBase` authenticates the execution context, and the module additionally checks the current controller and exact role account. ERC721 operator approval remains transfer authority and does not itself confer exercise authority.

The new implementation does not modify `Market`, `ActionAccount`, or `OfferAccount`. It adds no privileged core owner, mutable implementation pointer, general rescue authority, or fee mechanism to the kernel. Native ownership sales use the inherited ordinary ask and settlement path; the fee permissions themselves return no module sale deductions.

Evidence: `NFTFeeRights.constructor`, `initialize`, `onActivate`, `onExecute`; `ActionBase._activating`, `_executing`, `_requireOwner`; `Market._create`; `ActionAccount._executeFor` and `onOwnershipChanged`.

## Committed fee terms

The Rate permission can select a future default from zero through 100 basis points. The ceiling is constant. The fixed Income account remains the policy recipient. Neither permission has a setter for the ceiling, recipient, policy binding, module code, or another account's activation terms.

Each changed trading module requires exact `expectedFeeBps` consent during activation and saves the accepted rate and recipient. A policy response is obtained through a bounded read, checked for the expected encoding and economic bounds, and checked against the module's immutable recipient binding.

The inspected delivery sale payouts, bid-position quotes and fills, ordinary-bid quotes and fills, and per-account views decode the saved activation terms. They do not substitute the policy's later default. A change in the default therefore leaves existing delivery resales, remaining bid fills and later top-ups subject to the already accepted rate. A later policy read failure does not introduce a policy dependency into those saved-term paths.

Consumers must distinguish `feeBps()`, which reports the default for future activations, from `viewOf(account)` and `activationTerms()`, which describe an existing commitment. This API distinction is documented and remains necessary for accurate interfaces and quotes.

Evidence: `NFTTradeBase._snapshotFee`, `_currentFee`, `_decodeFeeTerms`; `NFTTradeEconomics.currentFee`, `decodeFeeTerms`; changed activation, view, quote and settlement paths in the three trading modules.

## Income ownership and prior claims

Income collection accepts a bounded list of canonical action or offer accounts. Through the Income account, it invokes the fixed `withdrawCredit(incomeAccount)` selector with zero ETH. The source withdrawal is authorized by the actual beneficiary account. This path does not provide arbitrary target calldata, source capital recovery, or control over another beneficiary's credit.

After source withdrawals, collection allocates the Income account's `availableCapital()` to the chosen beneficiary. That value excludes outstanding credits and reserved acquisition payment. Seller proceeds and buyer refunds created by native acquisition are protected accounting liabilities, and cannot be counted again as collectable income.

Transferring the Income NFT moves control of still unallocated capital, credits still owed to the permanent Income account, and future credits assigned there. Credits already allocated to a named beneficiary continue belonging to that beneficiary. Collection and final withdrawal remain distinct operations.

The canonical source requirement authenticates the fixed account implementation, not arbitrary application economics. A compatible module may assign a credit to the Income account. Collection can receive that assigned credit, but gains no additional authority over the source. Any source withdrawal failure or unmet minimum reverts the complete collection transaction. Source enumeration is explicit and bounded; no global income scan is promised.

Evidence: `NFTFeeRights._collect`; `ActionAccount.availableCapital`, `credit`, `_creditReserved`, `_withdrawCredit`; corresponding offer credit and withdrawal paths; `PayoutRelay.pay`.

## Deployment and evidence boundaries

The deployment script constructs Market, constructs the policy with fixed initial owners, initializes both permissions, then constructs the trading modules that read and pin that policy. Its checks inspect both permissions' provenance, module and code commitment, policy, active state, role configuration and activation terms. Fresh initialization also checks the initial owners and rate.

The module addresses use the existing CREATE2 deployment scheme. The two permission account addresses instead depend on Market's creation nonce at initialization. The source correctly treats those addresses separately: fresh initialization records and verifies the nonce, while reused initialization does not claim a newly derived permission address. The evidence code reconstructs the ordinary clone runtime and its immutable arguments as well as the compiled components' immutable bindings.

Consequently, identical permission account addresses across chains require matching Market creation history at initialization. This is a deployment constraint, not a guarantee supplied by using the same CREATE2 factory and salt for the top-level components. The manifest and verification process must retain the actual permission addresses and recipient bindings from the selected chain.

The local lifecycle source exercises a purchase and use of the Rate permission, a change from 100 to 50 basis points for new delivery accounts, both fee levels, an Income permission sale and collection, preservation of previous credits, receipt transfer, and withdrawals. Reading the script does not establish that it ran successfully.

Evidence: `Deploy.addresses`, `_run`, `_verifyBindings`, `_verifyRight`, `_manifest`; `release_evidence.runtime_comparison`; `LocalLifecycle.run`.

## Deliberate limitations retained

The Rate and Income permissions can have different owners. The Rate owner can select zero for future accounts. Existing higher-rate commitments can still generate their accepted fees, so changing the future default does not control every future payment.

Neither permission expires or has administrator recovery. Loss of ownership control can render the permission unusable. The Rate account has no general withdrawal path for donated capital, and neither role is a universal token rescue mechanism. These properties follow the explicit narrow design and were not classified as defects.

Final validation must remain tied to this source snapshot, or to a later snapshot whose relevant changes are separately reviewed. Historical checks for the preceding rights-and-offers implementation do not establish coverage of these new fee permission paths.
