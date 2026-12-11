# Market project instructions

The canonical candidate is Market 1.0.0; `main` is the home base. Read docs/market/audit-2026-12-11/README.md for the frozen audit revision and new independent review briefs. Start future remediation from main; preserve the frozen audit pin and qualify any changed source. Read README.md, OWNER-REQUIREMENTS.md (including later superseding decisions), docs/market/API.md, DECISIONS.md, STATUS.md, DEPLOYMENT.md and AUDIT.md. The original scoped design and review remain historical under docs/market/scoped-actions/. Prior active code and tools are preserved at 378901aa3ffa42ea50960521c2558f42e30a92a7 on archive/market-before-canonical-cutover.

Use contracts/Market.sol:Market, contracts/Action.sol:Action and contracts/Payments.sol:Payments. Optional NFT policy, fee application, issuance helper and Metadata are ordinary supporting contracts. Core guarantees ownership, exact committed invocation, protected reserves, independent bid escrow and settled credit accounting. External target authority and semantics belong to external applications and issuers.

Keep the core small. No open calls, privileged modules, upgrade pointers, administrator, protocol fees, global lock, custom proxy format, wallet-specific logic or generic recovery. Fixed clone delegation to its immutable implementation is allowed. Preserve required read-only policies, exact funding, stable order IDs and standard ERC1155 receiver behavior. Do not introduce new functionality solely to claim universal external safety.

Retain artwork source and original handoffs. Do not modify docs/actions-scores-handoff/ or reprise/handoff/. Any authority or accounting change needs focused tests and new evidence. Use exact source revisions; no prior test or runtime claim transfers to changed artifacts.

The owner authorized the canonical main promotion on December 11, 2026. Publish review work under standing R36 authorization; integrate reviewed and qualified remediation with owner approval. Never sign publicly, use real assets or deploy without separate owner approval. Local scripts must reject nonlocal chains. Preserve confirmed historical signer instructions as historical until the owner confirms the fresh production role and signer configuration.

Qualification: forge build contracts --sizes; forge test --match-path 'test/market/*.t.sol'; FOUNDRY_PROFILE=invariant forge test --match-path test/market/Invariant.t.sol; fork and renderer cases through the canonical workflow. No claim of formal Solidity proof or independent audit based on automated tests.
