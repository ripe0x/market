# ERC1155 and settlement correctness review

## Review identity and result

Reviewed on December 10, 2026. Final source binding verified at `2026-12-10T13:12:29+00:00`.

Final reviewed implementation and test fixture commit: **`767e573896cd13cc3c125768126e58ff5791c345`**.

Complete source tree: **`cfb8c6c895449514b5f8c567e98be9c7ceaca399`**.

All 35 focal file fingerprints below were checked against both the working files and their exact contents in that commit. Production source and compiler settings are unchanged from `8375bbb6723ed99058da12f068fad133ab262106`; the latest revision changes the test deployment helper. The initial review began on a working tree headed by documentation commit `78e09e37614b734d47234ef803b6541ff4a0dc6e`, followed by implementation checkpoint `e43fd6d328f737092e004c7a2030cdc4af901b36` and the separate StructuralMetadata deployment correction in `8375bbb6723ed99058da12f068fad133ab262106`. The earlier Foundry 1.7.1 executions, later Foundry 1.10.1 construction execution and artifact helper fidelity check are distinguished below. Any production source change after the final reviewed commit requires a review of that change and corresponding updated validation.

**No additional defect in the core ledger, authority boundary or ETH accounting was confirmed by this pass.** The review closed a meaningful batch callback coverage gap with six passing local regression tests and added two passing Series income collection cases. It also identified and closed an example target revenue recovery omission, then checked the final construction correction with four passing deployment tests, as recorded below.

This is an internal defensive source and correctness review. It is not an external audit or a certification of arbitrary modules, targets or wallets. No network targets were exercised and no public deployment was performed.

## Scope and method

Read the repository guidance, owner requirement R40, the new ERC1155 factory and ledger, unique and quantity account transitions, public integration interfaces, fixed deployers and hash generator, structural metadata and renderer changes, fee rights and native receipt delivery changes, quantity modules, and the concrete execution profiles. Read the existing receiver, settlement, metadata and fee tests alongside the new quantity tests and independent accounting model.

The central questions were whether a standard transfer can desynchronize ownership or supply; whether a receiver sees partially updated state; whether quantity use can spend another holder's reserve; whether native purchases and execution remain atomic; whether the new deployment graph adds mutable authority; and whether the standards claims match the callable interfaces.

This reviewer wrote `test/market/ERC1155Batch.t.sol` and `test/market/Deployment.t.sol`, added two cases and their fixture to `test/market/FeeRights.t.sol`, and wrote this report. Production source was not changed by this reviewer.

## Results by boundary

| Boundary | Review result and relevant source |
| --- | --- |
| ERC1155 transport | `Market._update` delegates the canonical balance changes and standard transfer events to the inherited ERC1155 implementation. Record hooks and owner/supply caches finish before the inherited receiver acceptance call. The inherited single and batch entry points retain operator authorization, recipient checks, exact callback data and receiver rejection rollback. |
| Unique rights | `TokenKind.Unique`, `OfferReceipt` and `UseReceipt` accept at most one positive unit per entry. Ordinary unique transfers require the cached owner to match the sender; ledger subtraction prevents a repeated positive ID from moving a second nonexistent unit. The new duplicate unique test confirms rejection leaves the owner, asks and revisions intact. |
| Batch and zero values | Zero amounts still reach the standard event and receiver machinery, while deliberately skipping economic ownership hooks. They therefore cannot invalidate a valid ask. Duplicate Series entries preserve their submitted order and conserve balances and supply. A mixed batch receiver now directly checks the completed state for every represented position. |
| Fixed issuance | Unique supply is minted only in the creation transition. Series supply is minted once from the immutable initial supply, during the activation transition. There is no public top up, mode conversion or reissuance function. Terminal unique cancellation/expiry burns remove the owner cache; completed unique receipts keep their one unit. |
| Quantity accounting | `SeriesAccount.refundLiability` is outstanding units multiplied by the immutable reserve per unit. `availableCapital` excludes that reserve, all allocated credits and any acquisition budget. Creation rejects reserve multiplication overflow and underfunding. Per holder orders reject aggregate price overflow and fills outside the remaining ask quantity. |
| Unit consumption and claims | Consumable use burns only the authenticated holder's requested units before the module operates; a revert restores the burn and all associated effects. Cancellation and expiry claims record a credit for the actual claimant without invoking the module. `claimedUnitsOf` preserves that claimant attribution after later transfers. Reusable units remain outstanding and retain their reserve. |
| Execution funding | `_refundExecutionBudget` gives supplied execution value spending priority, then the consumed reserve, then preexisting available capital. Any remaining invocation budget returns reserve to the holder and supplied value to the actual payer. Native purchase premiums, seller proceeds and purchase refunds are already protected credits and are unavailable to the execution module. |
| Terminal surplus | The revised terminal withdrawal path is bounded by `availableCapital`. It can release surplus after expiry while inactive holders retain their entire reserve. It no longer waits for every holder to submit a claim. The amount cannot consume protected credits or the outstanding unit floor. |
| Atomic native acquisition | Unique and Series purchase paths enter `Acquiring` before external policy reads and receiver callbacks. Pending sender, recipient and quantity must match the ledger transition. Combined purchase and execution stays within one transaction; an execution or receipt receiver failure restores the purchase, ownership, ask, credits and target effects. |
| Authority | ERC1155 operator approval authorizes transport. OwnerOnly execution still checks the actual current holder. An operator can obtain authority by using its transport permission to transfer the right to itself, which is inherent in a transferable ownership token and is explicitly represented in the tests. ModuleControlled execution remains a separately chosen policy whose committed module must authenticate the public fulfillment condition. |
| Receipt separation | Series use receipts have a separate ID range above the account address range and immutable holder, actor, beneficiary, quantity and ordinal snapshots. Their transfer does not move remaining units, refund claims, allocated credits or execution authority. Each receipt is minted once after a successful consumable invocation. |
| Rate and Income rights | `NFTFeeRights` retains its once only issuance to fixed initial owners, perpetual reusable unique rights, current holder execution and 100 basis point maximum. Existing accepted fee terms are unchanged. The new Series source branch permits collection only of credit already assigned to the fixed Income account. It does not grant authority over a Series reserve or another beneficiary's credit. |
| Native receipt delivery | `NFTDeliveryAction` now uses ERC1155 safe transport for the current Market's completed receipts, while retaining ERC721 transport for external ERC721 assets. Live unique rights and Series units cannot become the module's native receipt backing. The post transfer owner checks remain. |
| Deployment authority | Market verifies all three deployer runtime hashes and the separate StructuralMetadata runtime hash before construction calls. Each fixed deployer creates only its corresponding kernel, using a CREATE2 salt and constructor arguments bound to the actual caller and relay. The resulting kernel addresses, relay, metadata helper and renderer are immutable. The fixed helper is stateless, and the deployers receive no future administrative authority. |
| Hash generation | `kernel_hashes.py` compiles the current three deployer sources and StructuralMetadata in a separate output/cache, checks the exact compiler and settings, rejects unresolved references and component immutables, enforces each fixed runtime size limit, and derives runtime hashes. `--check` fails rather than rewriting stale constants. The separate release evidence process must still bind final deployment bytecode and compiler output to the published implementation commit. |
| Metadata isolation | `BoundedCall` checks return size before copying. `StructuralMetadata.render` caps optional renderer gas and bytes and retains a fallback allowance. Its fallback reads fixed kernel fields and the config hash, rather than copying arbitrary activation terms. A malformed or unavailable royalty response remains an explicit failure instead of becoming an invented zero royalty. |
| Concrete quantity limits | The generic Series kernel bounds use by the holder's current balance and the immutable total supply. `ReservedMintTarget` additionally caps each mint batch at 128 and reserves aggregate capacity before issuance succeeds. `ReusableLicenseSeries` requires quantity one for an individual update. Target policy remains separate from protocol admission. |

## Standards assessment

The [ERC1155 specification](https://eips.ethereum.org/EIPS/eip-1155) requires standard interfaces, transfer events and receiver acceptance behavior, including zero transfers. The inherited transport plus the reviewed hook ordering implements those requirements. Dynamic metadata is permitted without a URI change event for each computed value. Market advertises ERC1155 and its metadata extension, and does not claim ERC721 or ERC4906 conformance. `ownerOf` and `tokenURI` are additional convenience methods; their presence does not make the ledger ERC721. `ownerOf` deliberately rejects a quantity Series.

The [ERC165 specification](https://eips.ethereum.org/EIPS/eip-165) defines interface discovery. The reviewed interface identifiers are backed by the corresponding callable functions, with ERC1155 and metadata discovery inherited from OpenZeppelin. The additional public interfaces distinguish creation/provenance, unique account functions and quantity account functions.

The new tests also preserve the behavior of the pinned ERC1155 dependency for empty batches and one element batches: both invoke the batch receiver hook. The standard permits the relevant compliant hook arrangements; these tests bind the project's actual integration behavior rather than asserting that every ERC1155 implementation must make the same choice for a one element batch.

## New validation performed by this reviewer

The initial test review found coverage for a unique single receiver and for duplicate Series entries to an EOA, but no receiver that observed a mixed unique and quantity batch. That left the new cross record ordering without direct regression coverage.

Added `test/market/ERC1155Batch.t.sol` with six cases:

1. A mixed batch contains a unique unit, duplicate positive Series entries and a zero unique entry. Inside the receiver hook it checks all sender/recipient balances, the unique owner cache and controller, both supply views, ownership epoch, revisions and both invalidated asks. It also checks the authorized operator, original sender, unchanged data and ordered item arrays.
2. The same receiver rejects after checking that state. The test verifies all balances, ownership, supplies, asks and revisions roll back, including the receiver's own writes.
3. An empty batch emits the standard event and invokes the batch hook without changing either position or its ask.
4. A one element batch invokes the batch hook and transfers the quantity correctly.
5. A zero unique transfer emits the standard single event and calls the receiver while preserving ownership and the ask.
6. A duplicate positive unique ID overdraw fails in the inherited ledger before the receiver and restores the original state.

Executed locally with Foundry 1.7.1 and exact Solc 0.8.30, against the earlier construction design before StructuralMetadata was deployed separately:

```sh
FOUNDRY_TEST=test/market/ERC1155Batch.t.sol \
FOUNDRY_OUT=out/erc1155-batch-review \
FOUNDRY_CACHE_PATH=cache/erc1155-batch-review \
/workspace/scratch/74396c375a31/market-tools/bin/forge test \
  --match-path test/market/ERC1155Batch.t.sol \
  --skip script \
  --use /workspace/scratch/74396c375a31/market-tools/bin/solc-0.8.30 -vv
```

Result: **6 passed, 0 failed, 0 skipped.** Compilation used Solc 0.8.30 and completed successfully. Each test fixture also successfully constructed Market with the fixed deployers and hash constants applicable to that earlier source. This reviewer did not rerun this suite after the construction correction; final candidate reruns belong to the coordinating validation evidence.

### Series income collection followup

Added two cases to `test/market/FeeRights.t.sol` for the new canonical Series income source branch. The fixture makes an ordinary funded Series sale and lets the buyer cancel two units. The source then holds 9.8 ETH backing 98 outstanding units, 4.95 ETH of seller proceeds, 0.4 ETH of the buyer's purchase refund and cancellation claim, and a 0.05 ETH allocation to the fixed Income account.

The functional case collects exactly that 0.05 ETH allocation and preserves the full reserve, other beneficiaries' credits, holder balances and claimed unit attribution. A repeated collection returns zero, and the Income owner can withdraw its new credit. The negative case lists a valid Series first and its noncanonical module address second. The exact `InvalidSource` failure rolls back the preceding Series collection and leaves all balances and claims unchanged.

Executed the complete focused FeeRights suite locally with Foundry 1.7.1 and exact Solc 0.8.30, against the earlier construction design before StructuralMetadata was deployed separately:

```sh
FOUNDRY_TEST=test/market/FeeRights.t.sol \
FOUNDRY_OUT=out/fee-series-review \
FOUNDRY_CACHE_PATH=cache/fee-series-review \
/workspace/scratch/74396c375a31/market-tools/bin/forge test \
  --match-path test/market/FeeRights.t.sol \
  --skip script \
  --use /workspace/scratch/74396c375a31/market-tools/bin/solc-0.8.30 -vv
```

Result: **20 passed, 0 failed, 0 skipped**, including both new cases. Compilation used Solc 0.8.30 and completed successfully. No production changes were needed. This reviewer did not rerun this suite after the construction correction; final candidate reruns belong to the coordinating validation evidence.

### Final construction correction

The implementation coordinator moved the stateless StructuralMetadata helper into a separate deployment transaction to increase the Market creation transaction's gas margin. The constructor now takes `(renderer, structuralMetadata, actionDeployer, offerDeployer, seriesDeployer)`. It accepts the helper only when its runtime code hash equals the generated `KernelCodehashes.METADATA` constant and stores that address immutably. The helper exposes read operations and has no persistent mutable state or administrative role. The separate deployment therefore does not add authority over Market or its accounts.

The hash generator now validates all four fixed components under the same exact compiler, optimizer, EVM and metadata settings. The helper remains unchanged at the source level. Market itself creates only the payout relay during construction; the relay is at its CREATE nonce 1, and its first subsequent cloned account is at nonce 2. The three kernel implementations continue to use the bound CREATE2 formulas in their fixed deployers.

Added `test/market/Deployment.t.sol` with four cases:

1. Construct Market with the actual generated helper and deployers, verify their runtime hashes, the immutable helper address, all three kernels' Market, relay and self implementation bindings, and the complete CREATE/CREATE2 address graph. Create a genuine active unique position at the new expected nonce and verify its metadata through the actual helper.
2. Reject zero, no code and wrong runtime metadata addresses with `InvalidStructuralMetadata`.
3. Reject missing and wrong factory code in each of the three factory slots with `InvalidKernelDeployer`.
4. Use each public factory for an earlier caller, then construct Market and verify its exact kernel address derivation and bindings remain independent of that factory history. Existing products retain their original binding.

Executed locally with Foundry 1.10.1 and exact Solc 0.8.30 on the construction source subsequently published in `8375bbb6723ed99058da12f068fad133ab262106`, unchanged in the final reviewed revision:

```sh
FOUNDRY_TEST=test/market/Deployment.t.sol \
FOUNDRY_OUT=out/deployment-review \
FOUNDRY_CACHE_PATH=cache/deployment-review \
/workspace/scratch/74396c375a31/market-tools/foundry-v1.10.1/forge test \
  --match-path test/market/Deployment.t.sol \
  --skip script \
  --use /workspace/scratch/74396c375a31/market-tools/bin/solc-0.8.30 -vv
```

Result: **4 passed, 0 failed, 0 skipped**. No production or test correction was needed after this run. These tests establish functional construction behavior; the gas of an entire unit test, which can create several contracts, is not the gas of the standalone Market creation transaction. The coordinating toolchain workflow measures that transaction separately.

### Test deployment helper fidelity

After complete builds were terminated by resource limits, the implementation workflow changed only `test/market/helpers/MarketDeploy.sol` to load compiled creation bytes rather than embed each dependency's creation code in every caller. This correction is published in `767e573896cd13cc3c125768126e58ff5791c345`. Production source and `foundry.toml` have no differences from `8375bbb6723ed99058da12f068fad133ab262106`.

The reviewer independently read the helper and confirmed these properties:

1. Every artifact is identified by its exact source path and contract name. StructuralMetadata and the three deployers take no constructor arguments. Market receives the exact five address ABI encoding in constructor order.
2. All helper functions remain internal or private library functions. The assembly CREATE therefore executes in the original caller's frame, with zero value, the original creator address and ordinary creation nonce behavior. There is no external deployment proxy, code injection or skipped constructor.
3. The helper appends constructor arguments to creation code and performs ordinary CREATE. A failed CREATE copies and bubbles its entire return data, including empty failure data, rather than replacing the error or continuing with a zero address.
4. `vm.getCode` is a cheatcode read before the actual creation. Foundry documents that intervening cheatcodes are ignored by `expectRevert`, so the relevant expected failure remains the constructor. The explicit failed CREATE branch also avoids silently accepting a failed low level creation. The review used the [official getCode documentation](https://www.getfoundry.sh/reference/cheatcodes/get-code/) and [expectRevert documentation](https://www.getfoundry.sh/reference/cheatcodes/expect-revert/).

A read only artifact comparison then checked the new focused helper build against this reviewer's previously verified construction build. The compared components were **Market, StructuralMetadata, ActionKernelDeployer, OfferKernelDeployer, SeriesKernelDeployer, ActionAccount, OfferAccount, SeriesAccount and PayoutRelay**. For all nine, the creation bytecode and runtime template were byte for byte identical. The compiler metadata, compiler settings and complete source dependency metadata were also identical. This establishes that the new helper deploys the same production contract code for the reviewed zero value constructors.

Comparison inputs were `/workspace/scratch/74396c375a31/market-tools/helper-focused/out` and `/workspace/scratch/74396c375a31/market-implementation/out/deployment-review`. Helper SHA256 is `9d4c1a70ea9ba621d3d88b97a02ad26f0aa9f8583eed86aa8f0d424d1e837afe`.

The toolchain reviewer separately reported **Deployment 4/4, Core 41/41 and the MarketLedger renderer constructor rejection check passing** with the revised helper and dynamic test linking disabled. Those repeat tests were performed by the toolchain reviewer; this reviewer performed the source and byte identity checks, without rerunning tests. No fidelity issue was found. The final complete linked build and suite remain separate coordinating validation evidence.

The remaining broader suites and final deployment evidence were being run by the coordinating implementation workflow. Their outcomes are not represented as independently executed tests in this report.

## Other findings and accepted limits

### Resolved: example target lacked earned revenue recovery

The initial review found that `examples/market/ProfiledOperationTarget.sol` accepted a nonzero committed execution price through `perform`, but exposed no method to withdraw or pay out that revenue. That stranded earned revenue in the example target even after a successful operation.

The execution profile implementer added `withdrawRevenue(address payable recipient, uint256 amount)`. Only the immutable resource controller can call it; zero recipients fail; the payment uses an empty calldata ETH call; a rejected payment reverts. The method does not edit permissions, capacity, counters or operation receipts. This is resource revenue, separate from native account backing and allocated credits.

This reviewer reread the change and the new `testResourceControllerWithdrawsEarnedRevenueWithoutChangingPermission`. That test covers unauthorized and rejected payments, successful recovery, unchanged exhausted grants and operation records, and refusal of another exercise after capacity is exhausted. The execution profile implementer reported **20 of 20 profile tests passing** under the specified compiler settings. That run was performed by the implementation agent, not independently rerun by this reviewer. The narrow source change resolves the finding.

### Previously identified revisions checked

The wallet now has narrow owner controlled paths for its frozen unallocated ETH entitlement, cancellation and release. Its recovery entitlement remains independent of later receipt ownership. The resource target's permission and execution records now include the actual native account as well as the operation and executor, and the shared executor forwards that account from its authenticated callback. These revisions address issues identified by the separate architecture review; they are not counted as new findings here.

### Limits that remain part of the design

The immutable kernel protects native ETH reserves and allocated credits. A module still defines the intended target effect and any external asset settlement. A module runtime code hash does not attest to every dependency or to the storage behavior of a proxy target. Receipt metadata and ERC165 declarations are discoverability, not certification of an arbitrary action's economic promise.

A requested beneficiary in the unique kernel is authenticated context. An older module may continue to use its own typed recipient input; integrations must read the selected module's output policy. The new concrete profiles explicitly use and verify their beneficiary.

The local regression suite is finite, and the independent Series model uses a defined scenario family. Passing results support the tested properties; they do not prove arbitrary module correctness or replace final source freezing and release verification.

## Final candidate source fingerprints

SHA256 of the exact manifest text below, with one trailing newline per entry: `c7fa648bd736ff46f0e399dc7e5da27f0247c201b9f7ef471d20bd8a2b7477d2`. These fingerprints cover the focal reviewed files. The complete source tree is `cfb8c6c895449514b5f8c567e98be9c7ceaca399` at implementation and fixture commit `767e573896cd13cc3c125768126e58ff5791c345`, including the repository dependency commitments.

```text
cf590c751bf9406a2feeea233d485e96ba739b83cc686652192f1bae7d83ef0a  contracts/Market.sol
74b88e9d6a482c6dde3760118697ef876ea7bc431980ef36d775166b26489a88  contracts/ActionAccount.sol
60f911b05e260bef76e8a4220bd52c450d9697eefff5df3f84d2adcecef5fd87  contracts/SeriesAccount.sol
c71bf332b810e31b1c83c61fcc6fbc3161394faad6d60b44d622f990f019c06f  contracts/TokenTypes.sol
7f9bd8af1b2b5a78cf40a8f2fee69047262a4b18d3ae8ca1067cb114991bf35e  contracts/SeriesTypes.sol
026a0f49a144f5d0e4ed6692d7a0d5c441bf96df218d39297471d10aa625e99f  contracts/ISeriesMarket.sol
addb6d70199e2b7a8109c3884e0e912bb2e608a5ecf6327028442c34a6a133c9  contracts/ISeriesModule.sol
10f2fceb761c08088e5ca757de4fda53ad3fb8dfff7dede5418e7f4371fa586e  contracts/interfaces/IMarketPublic.sol
5a6d62c181dd32e0949b3b810ed9bff18affbb08782261411d20b8646efd109b  contracts/interfaces/IActionAccount.sol
48e9a2b7c3038b4c36ad2d35962983202b8312cd6e852eaa4afd8e9912f10e15  contracts/interfaces/ISeriesAccount.sol
ac08a008598e161577ba4a7962fdbbd1263eabd76019ebd3e27cc845114c6208  contracts/interfaces/INativeMarketAccount.sol
c31183d080b9cfe609f109c5244d638266d60f0592e5173531eb8ee2e27ee915  contracts/metadata/StructuralMetadata.sol
2c52571edfd1a74aabe791ef0c5cd70dd04c4138e5a9d05b055dbf7a9ad5e6e6  contracts/metadata/ActionsRenderer.sol
b4d31c563e01ea75a94f007016207a7b82f61b439d3fbf6aadee1339239507d5  contracts/BoundedCall.sol
ce251bb08d1c3a8d9beaf59543fbb3643a3a01850185d04a8408420edd4595ae  contracts/actions/NFTFeeRights.sol
2137f8dfb427209e30cabc4ee0b10626f7599521d4746878a7d2651c200fef34  contracts/actions/NFTDeliveryAction.sol
70198721f6520a01b72149609dde167801e160cb7d4ceb01a5d48ce41744eb7e  contracts/actions/SeriesBase.sol
4348259d1a85444552b981394685a3528263f180d30341b6597a470820701cfd  contracts/deployment/ActionKernelDeployer.sol
0eb218dab250358ffc69c4b9e0fdd69b7385af02b094b9431bd38258e46d14be  contracts/deployment/OfferKernelDeployer.sol
c2ddc5b9a0b0229c99d98d54369358ea9458fc10b060bbda6be82dfeae8cd6e0  contracts/deployment/SeriesKernelDeployer.sol
0cb33c50a47d477d7c6cc68c807c8a96a0393b65babc494c9be5b41cca0ac3e5  contracts/deployment/KernelCodehashes.sol
4cb6cf143d905b3a99b99a1cab4424cd7f162cdf0baea5487c01d98a32fa062e  contracts/execution/ProfiledAction.sol
6f96fbc0ab3e92db53336b990818bb50686b45bce006f968e1071fa1569d8108  contracts/execution/SharedActionExecutor.sol
f9bcc4f723aa43db7dc13dc59ffc1ae5c9ad39c3fcda99d08e1d7361c8b44fc8  contracts/series/ReservedMintSeries.sol
cee3cd2b9330936f6ae8e295d14eba1686a59f26cb05d39448d6ba1e1f05d53f  contracts/series/ReusableLicenseSeries.sol
8e193d8ba0563f90cef7fead663c2339d30e0edeea60791902f009619d546406  examples/market/ScopedActionWallet.sol
1324d8caa30273e87ac2bf0b7d1e7fc3df8b55a5d8571a6bc0cf2017650d2cb3  examples/market/ProfiledOperationTarget.sol
9145a3460bde218c0b6ac99e64a7ea418b02c30f275075879fdfe85cd328d194  examples/market/ReservedMintTarget.sol
47c2f6f49032289640f7801be516d589f65602ab2c39fb96d90a7988e65a7e4f  examples/market/LicensedArtworkTarget.sol
72870665c6d3f11c8354c9f941d37fbaed3ec04befcc711e5cfbecce7d54080b  script/market/kernel_hashes.py
eb3f1b0b6bd8f457b78b35fe3443ddeaef7cb620c053bf2a16abaab5bea200d9  test/market/ERC1155Batch.t.sol
fe60a87a2eaefefa61cfe0657d216407860b386773ce01f110e3406c9d745904  test/market/ExecutionProfiles.t.sol
6e12b8fb6ef2ef54da24c6664e58db7923d1095e682768f2b9134bf90da4b2d7  test/market/FeeRights.t.sol
9d4c1a70ea9ba621d3d88b97a02ad26f0aa9f8583eed86aa8f0d424d1e837afe  test/market/helpers/MarketDeploy.sol
4a36c408403f1fa1d7c21172d4b9064a6884dc1c325d8380cfc11c559e986340  test/market/Deployment.t.sol
```
