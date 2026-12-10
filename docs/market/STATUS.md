# Market verification status

## Current candidate: native ERC1155 and scoped execution

December 10, 2026. The owner approved the redesign in R40 and D638 through D642 and requested implementation followed by internal review, verification and revision. The implementation checkpoint is published at [`e43fd6d328f737092e004c7a2030cdc4af901b36`](https://github.com/ripe0x/market/commit/e43fd6d328f737092e004c7a2030cdc4af901b36) on `codex/market-native-fee-rights`.

The candidate implements unique and quantity ERC1155 ownership, partial native trading, fixed unit claims, use receipts and concrete scoped execution profiles. Permissionless module creation and the bounded unique Income and Rate permissions remain. Internal review produced corrections to shared target entitlement, wallet recovery, terminal series surplus, target revenue withdrawal and metadata return gas budgeting.

A subsequent deployment refinement moves the fixed structural metadata helper into a separate transaction, with exact runtime hash validation. The first graph passed the EIP7825 cap but had insufficient estimation margin. Final combined validation and source binding are in progress. No public deployment or merge has occurred.

## Validation attribution

Focused implementation checks used exact Solidity 0.8.30, Prague, optimizer 200 and via IR. Those early checks used Foundry 1.7.1. The final complete build and regression run use Foundry 1.10.1, matching CI. Their executed results and frozen source will be recorded here when complete; partial runs are not summed into a fictional complete run.

The internal [architecture review](reviews/2026-12-10-erc1155/architecture-review.md) and [correctness review](reviews/2026-12-10-erc1155/correctness-review.md) identify the source they read and distinguish their own tests from reported results. [INTERNAL-REVIEW.md](INTERNAL-REVIEW.md) records decisions, revisions, tweet alignment and material integration boundaries.

## Historical verification

The prior ERC721 implementation was `cd285bd99e5b248246a61783df9bbe0ff0d9ec08`, with source tree `623e181af53a5ffca1a2c8098612205a683bcc34`. Its 643 nonfork tests and 182 canonical tests belong to that source. They do not validate this redesign. The [previous status](https://github.com/ripe0x/market/blob/78e09e37614b734d47234ef803b6541ff4a0dc6e/docs/market/STATUS.md), [native fee evidence](verification/native-fee-rights/PUBLICATION.md) and [December 9 reviews](reviews/2026-12-09-full/README.md) preserve their original identities and limits.

Earlier [rights and offers evidence](verification/rights-offers/README.md) and [original canonical reviews](reviews/2026-12-09/README.md) also remain historical. Compiler inputs, bytecode, addresses, test counts and reviews are never reassigned between these versions.

## Remaining release boundary

This is the first canonical release candidate, Market 1.0.0. Internal review and local verification do not constitute an external audit or public chain evidence. The next release stage uses the frozen source for external review and explicitly authorized Sepolia acceptance transactions, source verification and deployed binding readbacks. Mainnet deployment remains separately authorized. Actual Income and Rate owners and chain specific addresses must be selected and verified then.
