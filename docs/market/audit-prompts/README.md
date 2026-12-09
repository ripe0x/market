# Market independent review handoff

**Scope notice:** These prompts retain their exact earlier frozen source targets. They do not cover the subsequent ordinary offer implementation. Current development and verification status is in [STATUS.md](../STATUS.md). A new full release review must pin the new implementation and evidence explicitly.

These prompts cover the first canonical Market release, `1.0.0`, in [ripe0x/market](https://github.com/ripe0x/market). They request defensive source assessment and ordinary local correctness validation. They do not authorize implementation changes, live testing, signing, deployment or broadcasting.

## Publication identity

Audit snapshot: `0a33221f986c96d1e70847baf6399226d17fecc5`

Audit root tree: `d3d72324501779c24397284e60a0421d9c682c87`

Implementation source commit: `58a03e808a9b6e256af3f72f6f89f3083e8f51d1`

Implementation root tree: `b8764717da16c512148ad2c7a73b45b131d181b7`

The frozen audit snapshot contains protocol source, tests, current technical documentation and the complete build and deployment evidence. Its fourteen changed files from the implementation source commit are documentation and verification records only. The compiled source, build configuration and dependency inputs match. These prompts are published in a subsequent documentation commit and target the frozen snapshot above. Verify the identities and report any mismatch. The exact commits and trees take precedence over branch names and historical prompts. Prompt files inside the frozen audit snapshot belong to the preceding handoff; use the current supplied prompt and its explicit pins.

For the completed correction pass, [FIX-CLOSURE.md](FIX-CLOSURE.md) is the focused external review assignment. The other prompts remain available for a separate fresh review of this same frozen candidate.

## Choose a review

1. [ASTRA.md](ASTRA.md) requests an independent economic, architectural and code quality review suitable for Astra.
2. [SECURITY.md](SECURITY.md) requests an independent security and code quality review suitable for Daybreak Blue.
3. [ECONOMIC.md](ECONOMIC.md) provides a separate economic review suitable for Daybreak Blue or another independent reviewer.
4. [FIX-CLOSURE.md](FIX-CLOSURE.md) checks the supplied prior reports and implemented corrections. It is a distinct assignment with deliberate access to prior findings.

Start each fresh review in a separate session and isolated checkout, without the implementation conversation or another reviewer's report. Fresh reviewers first derive their model from production source. Tests and current technical documentation follow. Remediation records, `AUDIT-CLOSURE.md`, `verification/closure-review.md`, `verification/validation.json`, `verification/validation-logs.json.gz`, status, decisions, history, archives and prior findings remain withheld until the final independent report is complete and frozen. Any later comparison is a separate addendum. Disclose any earlier exposure.

Run fix closure separately. Keep its report out of the fresh reviews until their final independent reports are complete and frozen. Consolidating reviews afterward can identify agreement and disagreement; it does not establish complete coverage.

## Build and evidence

Use Foundry `1.10.1`, Solidity `0.8.30`, Prague, optimizer `200` and via IR. OpenZeppelin is pinned to `cab19933c33c2ad1d4c7a84864a3601dddfd16f3`; forge std is pinned to `f3dae6e6ee381f25eb6a246f7da9b85c91a68219`.

The compiler inventory in `docs/market/verification/release-build.json` distinguishes repository sources, Foundry generated sources and preprocessed test inputs. Verify the final counts and detailed input identities. Select artifacts by complete source and contract, such as `contracts/Market.sol:Market`, because historical contracts retain some of the same names.

The [reproducibility procedure](../REPRODUCIBILITY.md) and checked-in generator define the retained standard JSON, complete Forge envelope, portable digest and canonical ABI declaration ordering. Distinguish source content, artifact identity, local simulation and public deployment evidence.

Each report should identify its exact source, scope, evidence, assumptions, material risks, recommended corrections and verification limits. Findings should explain relevant source relationships without operational misuse instructions or exploit code. Passing checks and an absence of findings do not establish universal correctness or deployment approval.
