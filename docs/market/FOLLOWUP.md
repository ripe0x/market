# Follow-up qualification

Date: December 11, 2026. Qualified protocol source: [a543c3c](https://github.com/ripe0x/market/commit/a543c3ca644e4f1ec5a49f9492d327bb47becd84). [Complete successful run 102](https://github.com/ripe0x/market/actions/runs/48831150702). This supersedes the outstanding implementation and assurance items in the earlier [traceability review](TRACEABILITY.md); historical results remain attached to their original revisions.

## Decisions and changes

- Rename the transitional metadata interface to IMarketMetadata and remove transitional source wording. No public ABI change.
- Consolidate Market's live-supply predicate and Action's expiry predicate, preserving rejection semantics and lock checks.
- Read only the necessary immutable ABI head words for issuer, expired, consumable, maySurrender and funding. The same ordinary ABI encoding, pinned OpenZeppelin clone layout, full spec decoder, validation, commitment and creation interface remain authoritative. Bounded EXTCODECOPY rejects the implementation and insufficient code length. Review the fixed-prefix and ABI-offset assumptions independently. No custom packed configuration format.
- Retain full uint256 production order fields. The compiler-packed uint128 price/minimum-net experiment would introduce an additional domain restriction, and its savings are not uniform. Keep the benchmark and equivalence fixture in tests only.
- Run bounded symbolic checks against actual compiled Payments in CI (Halmos 0.3.3). The abstract arithmetic proofs remain separate. The initial unsupported dynamic-test-linking setup was corrected; a nested-success assertion timed out and was decomposed using an initial balance parameterized as both withdrawals plus remaining credit. The final nine properties pass without timeout.

## Measured reads

Same warm clone, maximum supported configuration, full decode versus bounded read.

| Read | Full decode gas | Bounded read gas |
| --- | ---: | ---: |
| Expiry | 12423 | 6902 |
| Consumability | 12606 | 7108 |
| Surrender eligibility | 12306 | 7043 |
| Funding | 12812 | 7386 |

The 1,000-case equivalence fuzz test covers bounded word/config lengths, deadline, cancelability/consumability and quantity. Exact expiry boundaries and direct implementation guards also tested.

## Packing experiment

| Operation | Current gas | Packed gas |
| --- | ---: | ---: |
| 64 inserts | 14363392 | 12977788 |
| Best read | 14607 | 17355 |
| Partial fill | 30032 | 32206 |
| Remove best | 176552 | 169924 |

Identical tested in-domain ordering behavior with randomized sequences; the extra uint128 ceiling intentionally fails an out-of-domain test. These results justify retaining the simpler unrestricted representation, not adopting a new limit.

## Verification

All four qualification jobs succeeded. 63 Solidity tests, 128,000 deep invariant calls without reverts, three historical fork tests, 1,202 artwork golden comparisons, 11 abstract SMT obligations and nine implementation-level bounded symbolic properties passed. Seven signed deployment and fourteen signed lifecycle transactions on private Anvil passed. Exact ten-runtime readback, role identities, gas limits, unsigned plan comparison and read-only preflight passed.

Market runtime 20,496 bytes; Action runtime 9,135 bytes; Payments runtime 850 bytes. Market is smaller than the run-97 candidate (20,587 bytes); Action is larger (8,551 bytes previously). Market deployment uses 6,743,231 gas versus 6,637,362 previously, trading one-time deployment cost for cheaper repeated reads. Maximum signed local gas limit 8,766,200. Local fixture measurements only.

The symbolic suite uses fixed fixture addresses, symbolic uint96 amounts and explicit bounded callback scenarios. It proves the specified properties for those models, not all possible sequences, external receivers or the whole protocol. Exact deposit and debit accounting, unaffected unrelated balances, insufficient credit, invalid recipients, positive nested withdrawal and whole-call rollback on recipient rejection are covered. No claim of an unrestricted Solidity/EVM proof.

## Evidence

- [Core build and signed lifecycle](https://github.com/ripe0x/market/actions/runs/48831150702/artifacts/16546309352), GitHub reported SHA-256 34ab3d46c94107d08226f7eaa2ffd3872c652b0445a4eb1803fc74e81ddd5267.
- [Fork](https://github.com/ripe0x/market/actions/runs/48831150702/artifacts/16547466309), 8a35ae0102fa702fd21b9cf302c3b765d0e3abdb280950d5d2117a316f1d0f11.
- [Artwork](https://github.com/ripe0x/market/actions/runs/48831150702/artifacts/16545979682), 553f7a0f86dfe51055f322199bb9cb4b11d63337a341661b0fd63d8cc24a7425.
- [Symbolic](https://github.com/ripe0x/market/actions/runs/48831150702/artifacts/16547448674), e9aa02b591961f3df05346ce59426da288e683039187b7ca21531561a59f368d.

Artifact digests are those reported by GitHub, not independently recomputed ZIP hashes.

## Native client follow-up

The separate native inspector now implements read-only exact simulations for all supported native operation types, named and paginated orders, receipts, credits, configured NFT discovery and listing, and gross/net/deduction disclosure. Plans bind the actual account, chain, target, calldata, transaction value, relevant order ID and observed block. Fee and royalty labels require the verified canonical policy identity.

Evidence: [qualified client cf1c0dc](https://github.com/ripe0x/market-client/commit/cf1c0dcdccbc302b07a3e6b1fda60206b1517b96), [successful run](https://github.com/ripe0x/market-client/actions/runs/48832136429). Both TypeScript checks, six unit/compiled ABI tests and two full private-deployment integration tests passed against the qualified core above. The first integration run exposed stale cached block reads following explicit fixture transactions. Native preparation reads now bypass the block-number cache; the regression and full integration suite pass. The NFT fixture verifies a 1 ETH gross, 0.94 ETH seller net, 0.01 ETH native fee and 0.05 ETH royalty.

The preview never broadcasts transactions. Local fixture transactions are separately confined to disposable Anvil. Full legacy app/indexer migration and real-wallet launch qualification remain outside this implementation follow-up.

## Remaining release gates

Independent qualified security/economic audit, exact reviewed release freeze, production role and signer configuration, full legacy client/indexer migration and separately authorized public-chain qualification remain separate gates. No main merge, public deployment, production signing or real asset movement occurred.
