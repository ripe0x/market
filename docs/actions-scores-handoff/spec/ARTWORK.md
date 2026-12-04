# Approved artwork specification

## Identity

The approved renderer is `shared-phrases-0.1.0`. Its exact source is `reference/phrase-engine.js`, with the frozen `reference/score-engine.js` dependency. Use raw address bytes, most significant byte first. The same address and renderer version produce the same SVG in every context.

For an Action, the subject is its unique action contract address. For a permanent Score, it is the claimed subject address. Collection address, NFT token ID, holder, action kind, expiration, chain ID and timestamps do not modify this version's artwork. The image contains no text or frame.

All 160 address bits remain encoded in visible score states. Recovery is defined for native SVG exports; optical recovery from a thumbnail is outside the contract.

## Fixed geometry

| Property | Approved value |
| --- | --- |
| SVG width and height | 300 and 420 |
| View box | `0 0 300 420` |
| Source field | 64 lanes by 300 time units |
| Source lane pitch | 4 |
| Source bar inset | 0.4 |
| Source bar width | 3.2 |
| Source bar x | `4 * lane + 0.4` |
| Common transform | `translate(30 48) scale(0.9375 1.04)` |
| Visible field envelope | x 30, y 48, width 240, height 312 |
| Page margins | left 30, right 30, top 48, bottom 60 |
| Direction | Vertical bars throughout |

Use the exact decimal strings in the reference. For integer serialization, the x coordinate can be expressed as the integer `4 * lane` followed by `.4`; widths are the literal `3.2`. No floating point coordinate calculations are needed for bar serialization.

## Encoded score

The frozen score dependency supplies eight voices, each containing eight lanes. Forty address nibbles determine two differential states per voice per measure. The recurring measures are A B A B A. The opening nibble selects the structural theme and density; the first byte also selects the later measure heights. Five measures cover exactly 300 source time units.

Port the exact theme arrays, state alphabets, density lookup, lane order and bit order. Reuse the historical contract's encoded row construction only after proving parity against the frozen dependency. Do not hash the address into an unrelated seed.

First classify each complete occupied vertical run in the original score. A run lasting at least 60 source units is dark; a shorter run is middle gray. This classification crosses measure boundaries and happens before any rest is introduced. Splitting a sustained run with a rest must not turn its surviving fragments gray.

## Rests

The raw address controls a continuous rest construction shared by every piece. It does not choose a quiet renderer or a separate layout.

For zero based address bytes `b`, silence begins as `(255-b[4]) * (255-b[12]) / 65025`. The engine combines this with an alignment amount, three neighborhood centers, per voice timing and a four value contour. A repeats its roles and B shifts those roles in the same direction as the underlying score. See the reference code and numeric specification for exact evaluation and rounding.

The anchor is the first voice with the greatest original occupied area. It receives no rest. The bridge voice is `(anchor + 3 + (b[15] & 1)) % 8`; it receives a 0.35 rest multiplier. Ordinary immediate neighbors of the anchor receive a 0.45 multiplier. Neighbor distance is the ordinary absolute difference, without wrapping. Anchor and bridge rules take precedence.

Each voice has at most one interior rest window per measure. Base rest depth is clamped to 0.64 before the voice multiplier. Length is floored; lengths below 4 become zero. Entry and exit edges are bounded by `max(6, ceil(measureHeight * 0.14))`. Rest placement uses the approved rounding behavior and then clamps to those edges.

Every measure's original opening and closing states remain visible. The decoder reads those states to recover the complete address, then reproduces every path and color before accepting the SVG.

## Palette

| Treatment | Paper | Short runs | Sustained runs | Punctuation |
| --- | --- | --- | --- | --- |
| Canonical | `#dedede` | `#999999` | `#2b2b2b` | Conditional |
| Neutral | `#dedede` | `#999999` | `#2b2b2b` | None |
| Black on white | `#ffffff` | `#000000` | `#000000` | None |
| White on black | `#000000` | `#ffffff` | `#ffffff` | None |

Canonical punctuation is allowed when `b[7] < 26`. Recolor only the existing surviving marks in voice `b[14] % 8` during the final A measure. Ink is selected by `b[8] % 3` from `#ba4938`, `#3756a4`, `#947025`. Add no new geometry. An accent region that has no surviving mark contributes no colored path.

Canonical is the production metadata treatment. The other treatments remain available in the explorer and should be supported by the pure rendering API or its exact local test adapter. Enum positions for the suggested adapter are canonical 0, neutral 1, black on white 2, white on black 3.

## Serialization is part of parity

After rests, scan lanes from 0 through 63 and time upward. A rectangle continues only while occupancy, original tone and the accent region flag remain unchanged. The accent flag still splits rectangles when its ink is disabled or the chosen treatment is monochrome. Preserve those boundaries.

Derive fill colors for those rectangles, then list paths in order of first encountered color. Within each path, keep the original lane and time order. Do not sort colors by a fixed palette order. Do not merge neighboring lanes or coalesce rectangles after removing color distinctions.

Each rectangle uses `M{x} {y}h3.2v{height}h-3.2z`. Preserve the exact shell, quotes, transform and order from the oracle. The SVG has a background rectangle, one transformed group and at most three ink paths. A successful implementation reproduces complete UTF8 SVG bytes. This also preserves native SVG recovery.

## Onchain implementation approach

Generate the ten encoded row masks and their heights. Compute original run tones from those row intervals. Construct the forty rest windows. Scan each lane using the combined ordered boundaries of source rows, rest windows and the final accent measure. Produce the same rectangles as the JavaScript scan, then serialize them by first encountered color.

This permits a bounded interval implementation without allocating or iterating over a 64 by 300 pixel matrix in Solidity. Derive actual capacity bounds and loop bounds from the implementation. Fixture maxima are observed measurements rather than a proof for all addresses.

The old `_path` implementation under `reuse/` merges horizontal spans and produces a different image. Its rendering loop cannot be used unchanged. The score math and bounded append routines can be reused after review.

## What remains offchain

The browser event mapping in `ActionsPhrases.events` is approved. Playback follows the same visible rests. Keep playback behind a user gesture and preserve it when adapting the explorer. The SVG contains no JavaScript, audio data, external fonts or images.

PNG and GIF exports render the same geometry. Their raster edges can differ because the browser antialiases SVG while the GIF encoder samples palette colors. The delivered GIF contains 100 outputs at 1600 by 2240, 200 milliseconds per frame, repeating indefinitely.
