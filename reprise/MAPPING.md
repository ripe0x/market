# Reprise neutral onchain: mapping `reprise-neutral-solidity-v1`

`periphery/RepriseRenderer.sol` draws the approved neutral Reprise artwork (`handoff/`, Python `reprise-02.6-neutral`) onchain for any 20-byte address. For an Actions token the address is the order's address (`Actions.orderOf(id)` is `address(uint160(id))`, checked against `Market.isOrder`). Decision record: `docs/DECISIONS.md` D525. Test record: `docs/STATUS.md`.

## Why a new mapping

Exact Python parity was assessed first and rejected. The weight is `random.Random.betavariate(2.4, 2.1)`, which runs Cheng's rejection sampler on `log`, `exp` and `sqrt` of IEEE doubles; reproducing it needs the platform libm's exact results (not portable even between Python builds) and an MT19937 state of 624 words. Gas was not the blocker; bit-exact transcendental floats are. So the contract has its own named mapping, `reprise-neutral-solidity-v1`, and its own reference, `reference_v1.py`. **Per-address images differ from the supplied fixtures** (0 of the 200 supplied SVGs are reproduced, as expected); the supplied fixtures stay in `handoff/` unchanged as the visual reference.

## What changed and what did not

`reference_v1.py` is `handoff/score.py` + `development.py` + `geometry.py` with these substitutions only. Grammar, branch conditions, constants, draw order and the use of raw address bytes (`a[6]`, `a[7]`, `a[8]`, `a[11]`, `a[12]`, `a[13]`) and of the `reprise-development-01` and `reprise-sustain-01` SHA-256 digests are unchanged.

| Python | v1 | Effect |
| --- | --- | --- |
| `random.Random(int(sha256(a ‖ "phrase-block-04")))` | Draw k = `sha256(seed ‖ k as 32 bytes)`, big-endian integer, same seed | Different per-address mapping |
| `choice(xs)`, `randrange(n)` | `xs[draw % len]`, `draw % n` | Same distribution (bias below 2^-240) |
| `random() < p` | `draw % 10^6 < p · 10^6` | Same |
| `shuffle` | Python's Fisher-Yates order, `j = draw % (i + 1)` | Same |
| `choices(values, weights)` | Weights in ppm, floored; `r = draw % total`, first cumulative weight above r | Same up to 10^-6 |
| `betavariate(2.4, 2.1)` | One draw `u = draw % 65536`; linear interpolation in a 257-entry Beta(2.4, 2.1) quantile table (scipy `beta.ppf` at k/256, ppm) | Same distribution: below .17 239 vs 241, above .87 264 vs 268 of 5,000 |
| Heights multipliers 1.4, .75 | Weights × 100 (140, 75) | Identical heights on all 252 inputs |
| `partition` float remainders | Integer weights; remainder order emulates Python's doubles: `q / s` rounded to 53 bits (ties to even), fraction compared exactly, then index | Identical on all 2,013,984 width, 252 height and 1,712,160 motif inputs |
| `round(k·duty + bias)`, `round(k·.83 / .96)` | `n / 100` with n integer: up when the remainder > 50; on an exact tie down, except three tie cases where the float lands above .5 | Identical on all 2,145 reachable cases (k ≤ 120) |
| `develop_field` floats (`before`, pressure, envelope, `int(amount·4 + .38)`, `int(amount·7 + .25)`, `amount > .56`) | Exact rationals: `before = cells / 12480` cross-multiplied; pressure over denominator 199,680 · 510 | Identical decisions for every distinct pressure value (773,908 checks) |
| `punctuate` thresholds `.006`, `.024`, `.13`, `.24` | Cross-multiplied exactly | No float boundary is reachable with integer areas |
| `delta // 2` | Floor division kept (`-1 // 2 = -1`) | Same |

`reprise/tools/numeric_check.py` runs the exhaustive checks above. So, given the same random draws, v1 computes what the Python computes; the random source and the Beta sampler are the only intended differences.

Unchanged: canvas `viewBox 0 0 300 420`, field 120 × 104 at `translate(30 48) scale(2 3)` (margins 30, 30, 48, 60), `shape-rendering="crispEdges"`, background `#ededed`, ink `#3f3f3f`, secondary `#777777`, path serialization `M{x} {y}h{w}v{h}h-{w}z` in `(y, x)` order per color, ink path always present, accent path only when punctuated. No text, frame, filter, font, script, external asset or animation.

## Contract structure

- The field is never stored as cells. Each primary row is two 120-bit masks (top and optional sub-beat), so at most 16 horizontal segments. Runs are maximal 1-bit spans per segment, merged down consecutive segments while the same span stays maximal: the same rectangles as `runs()`.
- `punctuate` uses those rectangles: groups of 1 to 3 rects with the same top and height in x order, ordered by (x, y, length) through a per-column count, then sets accent masks per segment. Occupied cells never change.
- A per-render memo (64 entries) keeps each distinct (word, shade, inverse) drawing; rows repeat the same few words.
- Bounds: 16 segments × 60 spans = 960 rectangles of at most 22 bytes; buffer 21,504 bytes plus 32 bytes of slack for the one-word store per rectangle (the only assembly besides setting the buffer length).
- Integration: the deployed `ActionsRenderer` source is reused unchanged, constructed with `RepriseRenderer` in the place of `ScoreRenderer` (both answer `svg(address)`). Names, description and traits are byte for byte the current card; only the image differs. `Actions`, `Order`, `Market`, `ActionsMetadata` are unchanged.

## Results

| Check | Result |
| --- | --- |
| Contract vs `reference_v1.py` | 1,202 of 1,202 byte-identical (A001-A100, B001-B100, ZERO, MAX, S0001-S1000), in Foundry by SHA-256 and length and offchain by bytes; 202 of 202 raster-identical at 300 px |
| Fuzz | 1,000 random addresses: fixed head and tail, only the three fills, only path geometry, within 21,504 bytes |
| Runtime bytecode | 18,860 bytes (limit 24,576); initcode 18,886 |
| `svg()` gas, 1,202 fixture addresses | mean 1.35M, worst 3.24M (call from a test, includes call overhead) |
| `Actions.tokenURI` gas | 0.98M to 1.87M for three local orders; 2.0M for a real bid order on a mainnet fork |
| SVG bytes | 656 to 3,343 over the 1,202 fixtures; bound 21,504 |
| Deploy (mainnet dry run, 2026-12-08) | 2 transactions, 6,583,541 gas estimated, about 0.0025 ETH at 0.19 gwei |

Distribution, original Python vs v1 (`reprise/report.json`, `tools/tails.py`). These are sample observations, not guaranteed frequencies or bounds:

| Sample | Coverage p01 / median / p99 | < 0.15 | > 0.80 | Accented | Developed | Sustained |
| --- | --- | --- | --- | --- | --- | --- |
| A+B, 200, original | 0.150 / 0.549 / 0.842 | 3 | 9 | 14 | 17 | 7 |
| A+B, 200, v1 contract | 0.174 / 0.531 / 0.823 | 0 | 6 | 14 | 19 | 5 |
| 5,000, original | 0.161 / 0.541 / 0.827 | 38 | 146 | 517 | 672 | 90 |
| 5,000, v1 | 0.173 / 0.538 / 0.835 | 21 | 143 | 517 | 643 | 87 |
| 20,000, original | median 0.537 | 137 | 546 (> .85: 115) | | | |
| 20,000, v1 | median 0.542 | 160 | 557 (> .85: 127) | | | |

The quiet extreme moves with the sample (fewer below 0.15 at 5,000, more at 20,000), consistent with sampling noise. Visual review of `previews/contract-A100.png` against `handoff/neutral-100.png` and the paired `compare-A100.png` / `compare-B100.png`: the same column and row rhythm, broad intervals, fine stripes, incisions, stems, returning phrases, quiet and dense pieces and small secondary-gray groups. No visible deviation in grammar was found; individual addresses differ, as the mapping does.

## Commands

```bash
forge test --match-path test/RepriseRenderer.t.sol                 # parity, canvas, palette, fuzz, Actions integration
forge test --match-path test/fork/RepriseMainnet.t.sol -vv         # script addresses and tokenURI on a mainnet fork
python3 -I reprise/tools/fixtures.py                               # rewrite test/fixtures/reprise/v1.bin from the reference
forge script script/ReprisePreviews.s.sol --gas-limit 18446744073709551615   # contract SVGs for all cohorts
python3 -I reprise/tools/compare.py                                # parity and distribution, writes reprise/report.json
python3 -I reprise/tools/numeric_check.py                          # exhaustive float-equivalence checks
python3 -I reprise/tools/sheets.py                                 # grids, representative PNGs, tone previews
python3 -I reprise/tools/gif.py                                    # 100 frames, 1600 x 2240, 200 ms, repeating (gitignored)
reprise/tools/review.sh 0xabc… 0xdef…                              # any address through the contract, SVG and PNG
```

Python tools need Pillow and CairoSVG (`handoff/requirements.txt`). Black on white and white on black are preview palettes in `sheets.py` only; the contract returns gray.

## Limitations

- Per-address images differ from the supplied Python fixtures (different random source); this is a separate mapping, not parity with them.
- Gas is measured in Foundry and on one fork call, not against any particular RPC's `eth_call` cap or a marketplace indexer. Marketplace ingestion is not verified.
- The 21,504-byte and 960-rectangle bounds are proven from the structure; the largest observed SVG is 3,343 bytes.
- With the switch, an executed order's Actions record shows the Reprise image while its Scores archive keeps the `ScoreRenderer` score: the two tokens no longer share an image (D518 assumed they do).
- `ActionsMetadata` stays replaceable until its admin freezes it; switching the live image is the owner's decision and broadcast.
