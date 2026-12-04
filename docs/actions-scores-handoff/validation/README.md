# Validation evidence

`reference-validation.json` records the current handoff fixture checks. Run `npm test` to reproduce it. Its fixtures include deliberately unusual addresses and numeric boundary cases, so measured feature counts do not estimate rarity in a future collection.

`numeric-validation.json` records the rest arithmetic audit. Reproduce its contents with `npm run test:numerics`. It verifies the portable integer helper against the approved JavaScript and identifies the compatibility adjustments needed by a Solidity port.

`package-validation.json` records release packaging checks, including fresh extraction, standalone source paths and export checks. These are checks of the supplied implementation materials.

`validation.json`, `browser-check.md` and `exports.json` are the earlier approved reference and browser export evidence from source commit `72254b5e713e298e51b01885e37f0285c483845c`. They retain their original sample counts and scope. The larger handoff corpus supplements them without changing the artwork.

The three generated reports are excluded from file hash verification so that rerunning checks can update them. The reference code, expected fixtures, specifications and verification scripts remain pinned in `MANIFEST.json`.

No report in this directory establishes compiled Solidity parity, production protocol integration, current contract gas costs, marketplace ingestion or chain deployment for the new renderer. The implementer must run and report those checks against the actual target repository.
