# Market verification status

Market 1.0.0 canonical pre-audit candidate. Exact qualified revision: [a543c3c](https://github.com/ripe0x/market/commit/a543c3ca644e4f1ec5a49f9492d327bb47becd84). [Full green run 102](https://github.com/ripe0x/market/actions/runs/48831150702).

Read [FOLLOWUP.md](FOLLOWUP.md) for the new implementation, benchmarks and symbolic verification. Read [COMPLETION.md](COMPLETION.md) for the reconciled completion ledger, exact evidence and remaining release gates. Read [API.md](API.md), [DECISIONS.md](DECISIONS.md), [DEPLOYMENT.md](DEPLOYMENT.md) and [AUDIT.md](AUDIT.md) for the current graph. The preceding scoped source qualification and all earlier design/evidence records remain historical under scoped-actions/ or the archived checkout.

**63 scoped Solidity tests, 128,000 deep invariant calls, 11 abstract SMT obligations, nine bounded compiled-contract symbolic properties, three fork tests, 1,202 Reprise golden comparisons and 21 signed local transactions passed.** Exact readback of ten expected runtimes, unsigned-plan comparison and read-only preflight passed. Native client inspection/simulation has separate successful ABI, typecheck and local integration evidence.

Independent qualified audit, full legacy client/indexer migration, actual production role/signer configuration, exact reviewed release freeze and separately authorized public-chain qualification remain outstanding. No public deployment or main merge occurred.
