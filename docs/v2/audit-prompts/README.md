# Independent Daybreak Blue audit prompts

Use [ECONOMIC.md](ECONOMIC.md) and [SECURITY.md](SECURITY.md) in two separate, fresh Daybreak Blue sessions. Each file is a complete prompt. Both review this exact source commit:

```text
43e38b72bf512df61396408407c2bb0145fcc877
```

Repository: https://github.com/ripe0x/market

Branch: `codex/immutable-market-v2`. The pinned commit is authoritative if the branch later moves. It contains the complete V2 implementation, Reprise integration, current deployment manifest, tests, build inputs and release documentation. The manifest correctly names implementation commit `a96d222797aef107594dd97e744b83b8be23a21c`, from which this snapshot differs only in documentation. The updated prompts are published after the snapshot; follow the commit in the supplied prompt.

## Keep the reviews independent

Start each session without the implementation conversation, previous findings, or the other auditor's report. Use a separate checkout of the pinned commit for each review. Keep the reports separate until both are complete. The prompts request review and reporting; implementation changes belong to a later task.

Each auditor first derives the system from production source and records its own provisional model, invariants and concerns. Current technical tests and documentation come afterward for coverage and consistency checks. Historical audits, PR discussions, status records and decision logs stay excluded until the final independent reports are complete. Any unavoidable exposure must be disclosed.

This sequence gives both auditors the opportunity to find problems independently. Neither prompt includes previous findings, claims of a clean review, or existing test totals.

## Scope and deliverables

The economic audit concentrates on participant rights, value conservation, settlement, liabilities, custody, recovery and composition. The security audit concentrates on authority, isolation, external trust, lifecycle integrity, resource limits and deployment provenance. Both cover the current production graph and the shared dependencies it actually uses, including operations beyond NFTs.

Both prompts require a dedicated review of code structure, variable and parameter names, units, interfaces, events, errors, comments, NatSpec, temporary scaffolding, notes to self and obsolete references. Current release claims must describe the implemented system. Clearly identified historical archives and original artwork handoffs remain preserved; their historical terminology alone is not an error.

Each report must identify the reviewed source, scope, evidence, assumptions, severity, confidence, remediation direction, validation results and limitations. Code clarity findings stay distinguishable from economic or security defects. Passing tests and an absence of findings do not establish complete correctness.

Consolidate the reports only after both are final. Reconcile overlapping findings against the pinned source, retain disagreements and uncertainty, and prepare a separate change plan for confirmed issues.
