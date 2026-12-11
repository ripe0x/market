# Client integration

The canonical ABI set is generated in the release package's abi/ directory. Use the exact revision and deployment addresses, rather than older Market or action ABIs. This repository contains contracts and integration examples, not the production web application.

## Action inspection

Read Market.isAction and Market.actionOf, then Action.spec, commitment and issuer. Show the target, selector and committed words, original supply, current supply, holder balance, consumable/reusable behavior, expiry, exact execution contribution, refund rule and fixed surplus recipient. Explain that canonical provenance and pinned runtime code do not establish honesty or permanence of external authority. Optional policy checks can succeed, fail or be unavailable; no-policy backing is unknown, never automatically certified. A successful external call is not proof of an arbitrary application outcome.

Read native order records and quote the named order with the actual buyer and seller addresses. Show order ID, quantity, gross unit price, total gross, seller minimum proceeds and quoted net. Clearly distinguish the best gross record from guaranteed fillability. Standing asks and bids purchase the right in its current external state; reusable exercise does not cancel an ask. External marketplace royalties are voluntary. Native NFT fee is a separate application deduction; it is not a core protocol fee.

## Exact transaction simulation

Use the standard RPC eth_call or the client library's simulation of the actual intended transaction with exact chain, account, contract address, ABI, parameters and ETH value. Use eth_estimateGas for that same transaction and preserve required policy forwarding headroom. Do not substitute a hypothetical caller or use gas consumed in a previous receipt as the gas limit. Show simulation success, revert information or unavailable result, with the block/state observed. If a wallet submits a different transaction, re-estimate it. Do not claim a successful simulation guarantees future execution.

- Native buy: buy(id,seller,quantity,orderId,validUntil) with exact quoted gross.
- Buy and execute: buyAndExecute(id,seller,quantity,orderId,validUntil,useUnits,beneficiary,number) with exact gross plus Action.funding(useUnits).callerValue.
- Execution: execute(id,quantity,beneficiary,number) with exact funding. Read Action.preview for the actual committed calldata. No new onchain simulator.
- Sell to bid: sell(id,bidder,quantity,orderId,minNet,validUntil). Explicit seller proceeds floor.
- Surrender: surrender(id,quantity), only when eligible. Show whether reserve refund belongs to holder or a fixed recipient.
- Income: read Payments.creditOf(Income address), choose the exact withdrawal amount and beneficiary, simulate execute on Income. No moveAllCredit or automatic sweep. Receiver refusal reverts.
- Receipt: successful consumable execution exposes a receipt ID and claim entitlement; claimReceipt is optional. A failed claim does not undo the earlier execution. Supply one is claimed; receipts cannot be burned or traded natively.

The API reference documents the precise fee snapshot and policy semantics. The reference applications demonstrate direct ordinary target authorization without a special policy, NFT custody, reserved mint and reusable rights. No wallet-specific adapter is needed for standard accounts that accept ERC1155.

## Application handoff

The production frontend must adopt the exported ABI and these semantics, show clear seller/issuer responsibilities, and run end-to-end integration against the approved deployment. The native read-only inspector and exact transaction simulation are implemented and qualified in the separate market-client review branch at cf1c0dcdccbc302b07a3e6b1fda60206b1517b96. Both TypeScript checks, six unit/compiled ABI tests and two actual private-deployment integration tests passed. The inspector now covers named and paginated orders, exact creation, trading, execution, surrender, surplus, claims, transfers, approvals, credit deposits and withdrawals, and configured NFT listing/discovery. It discloses exact gross, net, funding, credit and verified policy deductions, using fresh observed block numbers. See the [qualified client cf1c0dc](https://github.com/ripe0x/market-client/commit/cf1c0dcdccbc302b07a3e6b1fda60206b1517b96), [successful run](https://github.com/ripe0x/market-client/actions/runs/48832136429). The existing complete web trading flows and indexer still target the historical API and require migration before launch. No live frontend deployment was performed.
