# Actions and Scores implementation handoff

The artwork in this package is approved. Implement it in the existing protocol without redesigning it.

## Use this package

1. Put this folder at `docs/actions-scores-handoff` inside the actual Actions repository. Keep the repository's existing instructions, dependencies and project structure.
2. Start Claude Code in that repository and paste `CLAUDE_PROMPT.md`.
3. Let Claude inspect the real action lifecycle, metadata path, account support and frontend before choosing integration points. The package does not assume those APIs exist under particular names.

The implementation scope includes the exact onchain renderer, Actions metadata integration, a permanent Scores collection for subject addresses, an optional archive claim after successful action execution, frontend support, verification and deployment preparation. The archive feature is part of the requested implementation; claiming an archive is optional for the collector.

## What is authoritative

`reference/phrase-engine.js` is the approved generator, version `shared-phrases-0.1.0`. It depends on the frozen encoded score in `reference/score-engine.js`. Their SHA256 digests are pinned in `RELEASE.json` and in the verification tools. Every subject address uses this one grammar.

`fixtures/golden.jsonl` contains actual expected SVG bytes for every address and treatment in the fixture corpus. `tools/oracle.cjs` produces the exact expected result for additional addresses. These files settle rendering questions. Screenshots are visual references and do not replace byte comparison.

The old score contract in `reuse/` may supply useful bit encoding and string buffer routines. It renders an earlier image. It is not the implementation of the approved renderer. No interval renderer, exception routing or continuity stages are included as implementation choices.

## Read in this order

1. `RELEASE.json`: approved identity, immutable source digests and verification status.
2. `spec/ARTWORK.md`: rendering rules, geometry, colors, serialization and portability requirements.
3. `spec/NUMERIC_PORT.md`: JavaScript rounding compatibility. Ordinary rational arithmetic alone can change individual rest boundaries.
4. `spec/INTEGRATION.md`: Actions, wallet claims, archive entitlement, metadata and frontend decisions.
5. `spec/ACCEPTANCE.md`: required tests and the concrete completion standard.
6. `spec/SOURCES.md`: primary standards and marketplace documentation.

`spec/PARITY.md` shows how to call the supplied oracle from contract tests and read the bulk fixtures.

## What is supplied

The package includes the approved browser generator and decoder, a standalone explorer, editable frontend source, exact SVG fixtures, visual examples, the 1600 pixel GIF, a streaming GIF exporter, a reference oracle, portable verification and an implementation brief. No wallet connection is needed to inspect the artwork.

Open `explorer/index.html` for the standalone explorer. Open `explorer/development.html` when editing the supplied frontend source. Both render the approved artwork. The supplied interface is a prototype to adapt to the target app, with wallet and transaction flows still to be implemented there.

## Run the supplied checks

Use Node 20 or newer. The oracle, fixture generator, verifier and GIF encoder require no npm dependencies.

```sh
npm test
node tools/oracle.cjs 0xd8c4e28b775ce7556b59f628a2f6928fa8d93dd6 canonical svg
node tools/export-gif.cjs --out output/scores.gif
```

`npm test` checks package integrity and the approved reference outputs. Read `package.json` for the optional fixture and numeric audit commands. Regenerating fixtures is a deliberate maintenance action; tests do not rewrite expected outputs.

`npm run test:numerics` audits integer rest arithmetic against the approved JavaScript rounding behavior. The GIF command defaults to 100 canonical outputs at 1600 by 2240, 200 milliseconds each, looping forever. Use `--batch 1` for another deterministic group, `--treatment wb` for white on black, or `--help` for all options. The command writes a new file only after generation finishes and supports cancellation with Ctrl+C.

## Status and boundaries

The artwork and JavaScript SVG reference are approved. Reference checks and browser exports have passed, with their exact scope recorded in `validation/`. This package does not contain an implemented Solidity version of the new grammar, deployed Scores contracts or an integration into the user's actual Actions repository. Historical contract measurements apply only to their older renderer.

Claude should complete the implementation, local tests, deployment scripts and a reviewable release report autonomously. Onchain broadcasts and migrations of existing token artwork require the target repository's established authorization. Existing fees, permissions and economic behavior are outside this artwork integration scope.
