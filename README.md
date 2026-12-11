# Market

Market creates and trades ownable, committed onchain operations. Each action has an isolated address, immutable scoped invocation encoded in its account bytecode, and a fixed supply of unique or interchangeable permission units. Holders can trade or exercise units.

**Market 1.0.0 release candidate. Main is the canonical development base.** No public deployment or independent audit clearance. The core is `contracts/Market.sol:Market`. Active examples, tests, scripts and documentation live in `examples/market`, `test/market`, `script/market` and `docs/market`.

Market handles ownership and native exchange. Action handles the committed operation and backing. Payments holds settled ETH credits. Optional read-only policies and external targets supply application-specific semantics. No privileged execution module, arbitrary call path, upgrade authority, wallet adapter, or protocol fee.

- [Current specification and API](docs/market/API.md)
- [Approved decisions](docs/market/DECISIONS.md)
- [Qualification status](docs/market/STATUS.md)
- [Completion checklist and evidence](docs/market/COMPLETION.md)
- [Native client integration](docs/market/INTEGRATION.md)
- [Release and deployment gates](docs/market/DEPLOYMENT.md)
- [Frozen audit candidate and independent review briefs](docs/market/audit-2026-12-11/README.md)
- [Independent review requirements](docs/market/AUDIT.md)
- [Historical reconciliation](docs/market/scoped-actions/DECISION-RECONCILIATION.md)

Prior implementations and their original tools are preserved at [the archival snapshot](https://github.com/ripe0x/market/tree/378901aa3ffa42ea50960521c2558f42e30a92a7). Do not use them as current instructions. The Reprise renderer and original reference handoffs are unchanged.

The canonical CI workflow qualifies the candidate. Signed rehearsal scripts are restricted to disposable chain 31337. Public signing, merge, and deployment require separate approval.
