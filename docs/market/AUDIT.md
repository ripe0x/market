# Independent pre-release review instructions

Review the exact replacement candidate independently. Begin with the purpose, the compiled implementation and its actual behavior. Read the integration reference and source, but defer prior internal review conclusions and qualification status until after writing an initial threat model and findings.

Scope: `contracts/`, the relevant pinned OpenZeppelin ERC1155/Clones/Math utilities, `periphery/RepriseRenderer.sol`, `examples/market/`, `test/market/`, `test/fork/`, and the private qualification scripts under `script/market/`. Do not confuse retained old Market generation contracts with the replacement graph. Prior test results do not constitute independent audit clearance.

## Mandatory properties

1. No unrestricted external invocation from Market or Action, including issuance, recovery, callbacks, settlement and validation. The exact committed target, selector, derived words, amount, ownership and use count are enforced. Review the actual EVM behavior rather than assuming a static template proves the external ABI.
2. No impersonation of users or unrelated accounts, including targets/policies with their own authority, CREATE2 pre-grants, listed/unlisted substitution, ERC1155 operator permissions, mint/transfer receiver callbacks and cross-ID composition.
3. Prove supply, reserve, bid escrow and credit conservation across all authorized operations and rejected operations. Challenge arithmetic bounds, unsolicited deposits, fixed refund recipients, payer/output separation, optional receipt claims, independent withdrawals, reentrancy and shared vault custody.
4. Verify every order update and arbitrary heap deletion against an independent model, including equal prices, zero-price asks, partial fills, duplicates, canceled/expired states and hostile top receivers. Quantify manipulation cost and liveness; distinguish best gross from best fillable.
5. Analyze external authority and semantic failures, including malicious or revocable targets, proxies, dishonest owner/royalty reads, returndata bombs, gas forwarding, cross-target dependencies and backing changes in callbacks. No required failed validation becomes success or silently zero royalty. Native ETH exits remain independent of external failure.
6. Inspect deterministic issuance, atomic NFT listing, custody recovery, fee snapshot, immutable bootstrap roles and receipt semantics, including supply-derived one-time claims and direct Income withdrawal. Challenge the initial-listing authorization boundary and predicted addresses; only fresh issuance is affected. Check external ERC2981 compatibility and native fee/royalty separation.
7. Inspect actual bytecode, size and gas limits, ABI/creation/runtime provenance, immutable bindings and exact fixed clone prefix and immutable ABI-encoded suffix, including creation chain ID. Review every public endpoint. Separate execution gas from minimum safe transaction allowance. Test standard ERC1155 single/batch callback semantics with pinned dependencies.
8. Evaluate simplification opportunities based on total trust, security and integration burden. Do not add general-purpose modules, arbitrary calls or a global execution lock to resolve narrow issues.

Review the bounded reads of immutable clone ABI head words against the pinned clone layout and full ABI decode, including malformed length and exact expiry. Production order fields remain full-width; the packed comparison fixture is not deployed.

## Evidence and reproduction

Use the pinned compiler, dependencies, and branch workflow. Reproduce source and artifact hashes and compile from a clean checkout. Run the scoped Foundry suite, deep invariant profile, pinned historical mainnet fork tests (read-only RPC with local simulation), Reprise golden fixture tests, and the signed private Anvil deployment/lifecycle with disposable wallets only. Also run the Halmos compiled-contract property suite in test/symbolic/PaymentsSymbolic.t.sol with the pinned CI setup; its bounded callback and amount models supplement rather than replace the independent review. No public deployment, real asset movement or production credentials.

For each confirmed finding record exact revision/file/line, violated property, preconditions, traceable local reproduction, impact and severity, proposed smallest fix and regression test. Keep hypotheses separate from confirmed findings. Include economic and integration limitations even if not conventional exploit findings. Try to falsify the proposed fix and check equivalent paths. No critical/high findings may remain unresolved at release; residual limitations require explicit owner acceptance. If a dependency, tool or run cannot be verified, state that gap.

After writing independent initial conclusions, compare with SPEC.md, DECISIONS.md, STATUS.md and the new qualification record. Explain disagreements and identify missing coverage. Do not declare the system airtight from successful tests or automated review alone. Public testnet and mainnet require separate authorization, approved role wallet configuration, exact artifact freeze, reproducible release evidence and qualified independent security approval.
