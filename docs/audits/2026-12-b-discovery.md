# Audit B discovery record (Phase 1)

This record captures discovery before opening audit A, D521, prior verification, or prior tests. It is not a safety or release conclusion.

## Target and procedure

- Target: `claude/scores` at `20d3b62214698c9b5520822f26e4a5efb6b6a31c`.
- Branch and worktree: `codex/full-audit-2026-12-b`, `/Users/dd/CascadeProjects/market-audit-2026-12-b`.
- Started: 2026-12-07 20:40:11 UTC. Time cap: 2026-12-07 22:40:11 UTC.
- Three fresh-context lanes examined security, technical/composability, and economics using production code, `docs/SPEC.md`, `docs/ACTIONS.md`, and a pre-D521 decisions snapshot (`20d3b622^:docs/DECISIONS.md`, SHA-256 `664e74aafc1710a20443501c3453d4dd1758cdc16eba41363aafa23d52ef897b`). They did not open audit A, current D521 text, prior tests, or each other's notes before this record was sealed.
- The initial lane start accidentally exposed D521. Those contexts were interrupted and excluded from blind evidence; new contexts restarted. The boundary is procedural within a shared worktree, not enforced isolation. The lead has prior audit A context and does not count as a blind discovery lane.

## Empty-cache build and bytecode

- `forge build --cache-path /tmp/market-b-build.jGdYZz/cache --out /tmp/market-b-build.jGdYZz/out --sizes` exited 0 after 72.29 seconds, compiling 110 files with Forge 1.8.1. `foundry.toml`: solc 0.8.30, via-IR, optimizer 200, Prague.
- Runtime bytes: Market 1,967; Order 6,961; Actions 9,677; ExchangeAction 16,352; FeeConfig 924; ReservedAction 5,310; FillVerifier 1,058; ActionsMetadata 1,198; ActionsRenderer 2,640; ScoreRenderer 8,787; Scores 8,698; Artwork 6,085. Every listed runtime is under 24,576 bytes.
- A PUSH-aware disassembly of Order runtime found zero `DELEGATECALL` and zero `SELFDESTRUCT` instructions. Runtime was 6,961 bytes including 53 bytes of compiler metadata.

## Independent lane notes

- Economic lane: [economic discovery](2026-12-b-economic-discovery.md). Measured bid-donor capture, sale surplus transfer to buyer residual, unrelated NFT lock, refusing Artwork artist, 100 collection-bid fills, a nested sale round trip and local 20 gwei gas spans. The scorecard covers 1 wei through 100 ETH, 0–1% fees, and 0–200% requested royalties.
- Security lane: [security discovery](2026-12-b-security-discovery.md). Executed a nested bid/sale asset lock, self-owned sale proceeds returning to the buyer, gas-capped external royalty divergence, an ETH fee callback during execution, ERC-1271 and local EIP-7702 Scores signatures and replay controls, and buyer/royalty/fee role overlap.
- Technical/composability lane: [technical discovery](2026-12-b-technical-discovery.md). Executed the ordinary depth-seven royalty mismatch, metadata fallback exhaustion, misleading advisory quote cases and pinned-fork collection lifecycles. Source review of the client `origin/main` at `c118da3f7649f0471ed3edee07ce8ed95c921c82` found residual-owner and nested-recovery integration gaps.

These notes include source-path bounds and untested domains. The lead's single focused integration pass, `forge test --match-path 'test/audit-b/*.t.sol' --cache-path /tmp/market-b-build.jGdYZz/cache --out /tmp/market-b-build.jGdYZz/out`, exited **0: 26 passed, 0 failed, 0 skipped** across eight suites. This was not the required final fresh-cache whole-suite pass. The pinned Tenderly fork at block 26,580,874 (hash `0x0aa5002b0eb41086d0b5879a707d4ddc4c87d01a7f07223d4c884fc1f3bcc053`) was re-read before use and passed 4/4 selected-collection tests. A no-broadcast `Deploy.run` simulation against that same re-read block exited 0 and estimated 20,231,397 gas for the script; `useScoreArt` remains a distinct step. No live transaction or real-key signature occurred.

## Things that do not make sense

- **Confirmed process anomaly:** The first lane briefs allowed current `docs/DECISIONS.md`, where D521 is first. Those contexts cannot serve as blind evidence; only the restarted contexts are used.
