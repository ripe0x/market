# Deployment preparation

Status: Market 1.0.0 release candidate. No public deployment authorization. The original pre-cutover instructions and source remain available at [the archived checkout](https://github.com/ripe0x/market/tree/378901aa3ffa42ea50960521c2558f42e30a92a7).

## Source and artifacts

The current canonical source is contracts/Market.sol:Market. The release package is produced from an isolated clean build using the pinned Foundry and Solidity configuration. The package binds Git revision/tree, dependency gitlinks, source hashes, ABIs, creation bytecode, runtime templates and immutable reference ranges. Its unsigned plan derives every top-level CREATE address and the two factory-created implementation addresses from the supplied deployer and nonce. No signing or RPC access occurs in that tool.

For the existing private Anvil rehearsal, run the canonical CI. It uses disposable chain 31337, exact constructor and immutable payload readback, independent transaction gas-limit checks and separate compilation outputs. The local scripts explicitly reject other chains.

The unsigned-plan tool is script/market/prepare_release.py. A nonsecret configuration template is script/market/release-config.example.json. It intentionally omits real deployer, nonce and role-owner values. The 100 bps example is the approved default limit for the optional NFT application; confirm the actual initial rate. Use the prior owner instructions on signer/account and Tenderly endpoints only after confirming they still apply to the new deployment. Do not use the local fixture configuration or key on a public chain.

## Plan and approval

Before public deployment:

1. Freeze a clean reviewed revision, dependency commits, compiler settings, ABI and release-package digest. Obtain independent qualified security/economic review and close material findings. Requalify any source changes.
2. Obtain explicit owner confirmation of target chain, deployer, Income owner, Rate owner, initial fee and signing procedure. Confirm role wallets can receive ERC1155 and control their rights. The release configuration is public data only; never put keys or secrets in it.
3. Using the approved chain's read-only RPC, verify chain identity, current deployer nonce and balance, and absence of code/nonces at every planned deployment address. Recompute the unsigned plan from that state. Address predictions expire when the deployer nonce changes. Review the exact constructor terms, planned action-role commitments, and estimated gas against the applicable transaction and code-size limits.
4. Independently compare the dry-run deployment and lifecycle against the frozen package and expected immutable bindings. Rehearse with the actual approved role configuration before public signing. The prior private fixture is evidence for its own configuration only.
5. Obtain separate authorization to sign and publish on a public test chain. Review each unsigned transaction against the plan; after each authorized transaction verify its receipt, exact code and intended binding. Do not skip or reorder transactions. If any step fails or the nonce changes, stop and reconcile the plan and state. Do not reuse a failed or stale plan.
6. Obtain separate mainnet approval after successful public testnet qualification, current preflight, reviewed economic outcomes and exact artifact freeze. Deploy only the explicitly approved artifact set. No production signer choice or public broadcast is made by this repository preparation.

The sequence is RepriseRenderer, Metadata, Market (which creates Payments and Action), FeePolicy, its one-time role initialization, NFTPolicy and NFTListings. Income and Rate are ordinary reusable actions with immutable committed operations; role initialization must complete before NFTPolicy deployment. After binding, no bootstrap administrator remains.

This is an engineering runbook and offline planning capability. Public-chain preflight, final production configuration, signature approval, independent audit and public deployment remain release gates.
