# Reprise neutral onchain: mapping `reprise-neutral-solidity-v1`

`periphery/RepriseRenderer.sol` implements the approved neutral Reprise composition rules (`handoff/`, Python `reprise-02.6-neutral`) onchain for any address of 20 bytes, using the separately named mapping below. Canonical Market `1.0.0` uses `contracts/Market.sol` to authenticate the account and `contracts/metadata/ActionsRenderer.sol` to call the renderer through its immutable artwork binding. The historical Actions integration uses an order's address (`Actions.orderOf(id)` is `address(uint160(id))`, checked against its historical `Market.isOrder`). Decisions: `docs/DECISIONS.md` D525, D617 and D623. Current verification: [Market status](../docs/market/STATUS.md). Original PR30 verification: `docs/STATUS.md`.

## Why a new mapping

Exact parity with the supplied Python was considered and was not selected for this port. The weight is `random.Random.betavariate(2.4, 2.1)`, which uses Cheng's rejection sampler with `log`, `exp` and `sqrt` on IEEE doubles, alongside an MT19937 state of 624 words. Exact reproduction would require emulating the chosen Python runtime's sampling and floating point behavior, including its libm results. This implementation uses its own named mapping, `reprise-neutral-solidity-v1`, and its own reference, `reference_v1.py`. **Images for individual addresses differ from the supplied fixtures** (0 of the 200 supplied SVGs are reproduced, as expected); the supplied fixtures stay in `handoff/` unchanged as the visual reference.

## What changed and what did not

`reference_v1.py` translates `handoff/score.py`, `development.py` and `geometry.py` with the sampling and numeric substitutions below. The composition grammar, branching structure, constants and order of composition sampling calls are preserved. The use of raw address bytes (`a[6]`, `a[7]`, `a[8]`, `a[11]`, `a[12]`, `a[13]`) and of the `reprise-development-01` and `reprise-sustain-01` SHA-256 digests is unchanged. Sampled parameter values change under the new stream.

| Python | v1 | Effect |
| --- | --- | --- |
| `random.Random(int(sha256(a ‖ "phrase-block-04")))` | Draw k = `sha256(seed ‖ k as 32 bytes)`, big-endian integer, same seed | Different per-address mapping |
| `choice(xs)`, `randrange(n)` | `xs[draw % len]`, `draw % n` | Preserves option frequencies up to negligible modulo bias (below 2^-240 for these choices) |
| `random() < p` | `draw % 10^6 < p · 10^6` | Uses the same stated probabilities with discrete integer draws |
| `shuffle` | Python's Fisher-Yates order, `j = draw % (i + 1)` | Same shuffle order, using the new integer bounded draws |
| `choices(values, weights)` | Weights in ppm, floored; `r = draw % total`, first cumulative weight above r | Integer approximation; each scaled weight is rounded down to a whole ppm |
| `betavariate(2.4, 2.1)` | One draw `u = draw % 65536`; linear interpolation in a table of 257 Beta(2.4, 2.1) quantiles (scipy `beta.ppf` at k/256, ppm) | Discrete approximation; observed tails in the original comparison: below .17 239 vs 241, above .87 264 vs 268 of 5,000 |
| Heights multipliers 1.4, .75 | Weights × 100 (140, 75) | Identical heights on all 252 inputs |
| `partition` float remainders | Integer weights; remainder order emulates Python's doubles: `q / s` rounded to 53 bits (ties to even), fraction compared exactly, then index | Identical on all 2,013,984 width, 252 height and 1,712,160 motif inputs |
| `round(k·duty + bias)`, `round(k·.83 / .96)` | `n / 100` with n integer: up when the remainder > 50; on an exact tie down, except three tie cases where the float lands above .5 | Identical on all 2,145 reachable cases (k ≤ 120) |
| `develop_field` floats (`before`, pressure, envelope, `int(amount·4 + .38)`, `int(amount·7 + .25)`, `amount > .56`) | Exact rationals: `before = cells / 12480` cross-multiplied; pressure over denominator 199,680 · 510 | Identical decisions for every distinct pressure value (773,908 checks) |
| `punctuate` thresholds `.006`, `.024`, `.13`, `.24` | Cross multiplication with integer areas | Equivalent threshold inequalities; equality at 13% of occupied area remains eligible |
| `delta // 2` | Floor division kept (`-1 // 2 = -1`) | Same |

`reprise/tools/numeric_check.py` exhaustively checks the rounding, width and height partitions, motif partitions and development decisions listed above. These checked geometry and development operations reproduce the supplied Python's decisions for matching sampled parameters. The new random stream, quantile sampler and integer sampling rules define the separate v1 address mapping. These checks do not establish identical sampling distributions or identical images for the original addresses.

Unchanged: canvas `viewBox 0 0 300 420`, field 120 × 104 at `translate(30 48) scale(2 3)` (margins 30, 30, 48, 60), `shape-rendering="crispEdges"`, background `#ededed`, ink `#3f3f3f`, secondary `#777777`, path serialization `M{x} {y}h{w}v{h}h-{w}z` in `(y, x)` order per color, ink path always present, accent path only when punctuated. No text, frame, filter, font, script, external asset or animation.

## Contract structure

- The field is never stored as cells. Each primary row is two 120-bit masks (top and optional sub-beat), so at most 16 horizontal segments. Runs are maximal 1-bit spans per segment, merged down consecutive segments while the same span stays maximal: the same rectangles as `runs()`.
- `punctuate` uses those rectangles: groups of 1 to 3 rects with the same top and height in x order, ordered by (x, y, length) through a per-column count, then sets accent masks per segment. Occupied cells never change.
- A per-render memo (64 entries) keeps each distinct (word, shade, inverse) drawing; rows repeat the same few words.
- Bounds: 16 segments × 60 spans = 960 rectangles of at most 22 bytes; buffer 21,504 bytes plus 32 bytes of slack for the one-word store per rectangle (the only assembly besides setting the buffer length).
- Canonical integration: `contracts/Market.sol:Market` binds `contracts/metadata/ActionsRenderer.sol:ActionsRenderer`, which binds `periphery/RepriseRenderer.sol:RepriseRenderer`. The adapter calls `svg(address)` with the authenticated action account. Both bindings are immutable; canonical lifecycle descriptions and traits come from the current metadata contracts.
- Historical PR30 integration: `periphery/ActionsRenderer.sol:ActionsRenderer` was reused with `RepriseRenderer` in place of `ScoreRenderer` (both answer `svg(address)`). That integration preserved its existing card names, description and traits and changed only the image. Historical `Actions`, `Order`, `Market` and `ActionsMetadata` remained unchanged.

## Results

The figures below record the renderer validation supplied with PR30. Current integration verification is recorded in [Market status](../docs/market/STATUS.md); release bytecode sizes and `tokenURI` measurements are in [Market measurements](../docs/market/MEASUREMENTS.md). The original measurements are retained as history and are not substituted for the current branch's results.

| Check | Result |
| --- | --- |
| Contract vs `reference_v1.py` | 1,202 of 1,202 byte-identical (A001-A100, B001-B100, ZERO, MAX, S0001-S1000), in Foundry by SHA-256 and length and offchain by bytes; 202 of 202 raster-identical at 300 px |
| Fuzz | 1,000 random addresses: fixed head and tail, only the three fills, only path geometry, within 21,504 bytes |
| Runtime bytecode | 18,860 bytes (limit 24,576); initcode 18,886 |
| `svg()` gas, 1,202 fixture addresses | mean 1.35M, worst 3.24M (call from a test, includes call overhead) |
| `Actions.tokenURI` gas | 0.98M to 1.87M for three local orders; 2.0M for a real bid order on a mainnet fork |
| SVG bytes | 656 to 3,343 over the 1,202 fixtures; bound 21,504 |
| Deploy (mainnet dry run, 2026-12-08) | 2 transactions, 6,583,541 gas estimated, about 0.0025 ETH at 0.19 gwei |

Distribution, original Python vs v1 (`reprise/report.json`, `tools/tails.py`). The A+B v1 statistics describe contract outputs whose bytes match the v1 reference. Coverage, rectangle counts and composition flags are computed by that matching reference. The samples of 5,000 and 20,000 compare the two Python implementations. All figures are descriptive observations, with no statistical acceptance cutoff, guaranteed frequency or bound:

| Sample | Coverage p01 / median / p99 | < 0.15 | > 0.80 | Accented | Developed | Sustained |
| --- | --- | --- | --- | --- | --- | --- |
| A+B, 200, original | 0.150 / 0.549 / 0.842 | 3 | 9 | 14 | 17 | 7 |
| A+B, 200, v1 contract | 0.174 / 0.531 / 0.823 | 0 | 6 | 14 | 19 | 5 |
| 5,000, original | 0.161 / 0.541 / 0.827 | 38 | 146 | 517 | 672 | 90 |
| 5,000, v1 | 0.173 / 0.538 / 0.835 | 21 | 143 | 517 | 643 | 87 |
| 20,000, original | median 0.537 | 137 | 546 (> .85: 115) | | | |
| 20,000, v1 | median 0.542 | 160 | 557 (> .85: 127) | | | |

The quiet extreme moves with the sample (fewer below 0.15 at 5,000, more at 20,000). These observations are consistent with sampling variation; they do not prove that the distributions are identical. Visual review of `previews/contract-A100.png` against `handoff/neutral-100.png` and the paired `compare-A100.png` / `compare-B100.png` found the same column and row rhythm, broad intervals, fine stripes, incisions, stems, returning phrases, quiet and dense pieces and small secondary gray groups. No visible deviation in grammar was found in those sheets; individual addresses differ, as the mapping does.

## Commands

Run these commands from the repository root. Run `ReprisePreviews` before `compare.py`: the preview script writes the 202 cohort SVGs and `previews/contract/stress.tsv`, whose 1,000 records are intentionally excluded from git. The comparison requires the complete expected labels and addresses. It exits unsuccessfully for any v1 byte mismatch, any v1 raster mismatch among A, B, ZERO and MAX, or any supplied Python SVG that fails regeneration, including the two boundary fixtures. The report identifies failed labels. The distribution summaries remain descriptive.

```bash
forge test --match-path test/RepriseRenderer.t.sol                 # parity, canvas, palette, fuzz, Actions integration
forge test --match-path test/fork/RepriseMainnet.t.sol -vv         # script addresses and tokenURI on a mainnet fork
python3 -I reprise/tools/fixtures.py                               # rewrite test/fixtures/reprise/v1.bin from the reference
forge script script/ReprisePreviews.s.sol --gas-limit 18446744073709551615   # contract SVGs for all cohorts
python3 -I reprise/tools/compare.py                                # parity and distribution, writes reprise/report.json
python3 -I reprise/tools/numeric_check.py                          # checked geometry and development numerics
python3 -I reprise/tools/tails.py 20000                            # larger descriptive comparison of both references
python3 -I reprise/tools/sheets.py                                 # grids, representative PNGs, tone previews
python3 -I reprise/tools/gif.py                                    # 100 frames, 1600 x 2240, 200 ms, repeating (gitignored)
reprise/tools/review.sh 0xabc… 0xdef…                              # any address through the contract, SVG and PNG
```

Python tools need Pillow and CairoSVG (`handoff/requirements.txt`). The `-I` commands require those packages in the chosen interpreter's environment; isolated mode excludes Python's user package directory. Use a virtual environment with the requirements installed there, or omit `-I` when using an existing installation in the user package directory. Black on white and white on black are preview palettes in `sheets.py` only; the contract returns gray.

## Limitations

- Images for individual addresses differ from the supplied Python fixtures. Exact parity applies to Solidity and `reference_v1.py`; the original handoff remains the visual reference.
- The quantile table and integer sampling rules approximate the supplied Python's sampling. The distribution comparisons do not establish identical probabilities across all possible addresses.
- Gas is measured in Foundry and on one fork call, not against any particular RPC's `eth_call` cap or a marketplace indexer. Marketplace ingestion is not verified.
- The 21,504-byte and 960-rectangle bounds are proven from the structure; the largest observed SVG is 3,343 bytes.
- In V1, switching an executed order's Actions record to Reprise leaves its Scores archive using `ScoreRenderer`: the two tokens no longer share an image (D518 assumed they do).
- V1 `ActionsMetadata` stays replaceable until its admin freezes it; switching the live image is the owner's decision and broadcast. Market `1.0.0` fixes both metadata and artwork bindings during deployment and has no replacement mechanism.
