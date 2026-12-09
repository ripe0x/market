# Native fee permission reviews

December 9, 2026

Implementation source: `1ea401ff58dfb1fa558adeac7a24e1bf470f9fab`.

Source tree: `623e181af53a5ffca1a2c8098612205a683bcc34`.

Comparison baseline: `cfd1bdc10f188a8b47be823570a73ff2778b020e`.

The native fee permissions were already implemented and committed when the continuation session recovered the original worktree. The original economics review was present as untracked files. The continuation preserved that report, obtained another independent source inspection, and completed the separate local validation record.

## Source inspections

| Review | Scope and result |
| --- | --- |
| [Economics and authority](economics/report.md) | 29 inventoried files; no confirmed implementation defect in the inspected scope. The report distinguishes future default changes from income still due under existing accounts. |
| [Independent source correctness](source/independent-source-review.md) | 20 inventoried files with explicit inspection scopes; no confirmed correctness defect in the inspected change. Covers initialization, ongoing authority, accepted fee terms, income accounting, deployment and evidence boundaries. |

Both reviewers formed their source models before comparing project documentation and the other report. These are independent AI source inspections. Neither report is a complete audit, formal proof, public transaction record or deployment approval. The reports do not claim that their reviewers ran the coordinating test suite.

The [source equivalence record](published-source-equivalence.json) compares every hash from both inventories against the exact Git blob at the implementation source above. All 20 source review entries and all 29 economics review entries match. Later documentation publication does not change those inspection identities.

## Separate execution evidence

The [current validation record](../../verification/native-fee-rights/validation.json) records the recovered full build, the continuation's full nonfork test run, local lifecycle and deployment simulations, and exact release evidence verification. Its raw logs and command receipts are preserved alongside it. Historical rights and offers evidence remains in its own directory and is not relabeled as evidence for this changed source.

The two permission clone addresses depend on Market's creation nonce at initialization. Equal CREATE2 component inputs alone do not guarantee equal permission account addresses across chains. Deployment and comparison evidence retains the observed initialization nonce, both actual accounts and their immutable runtime bindings.
