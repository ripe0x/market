# Numeric compatibility and contract port

## Release boundary

The approved renderer is `shared-phrases-0.1.0`. Its SVG bytes are the compatibility target. The files in `reference/phrase-engine.js` and `reference/score-engine.js` remain unchanged. Their SHA256 values are pinned in `tools/audit-numerics.cjs`.

Solidity integer arithmetic can reproduce this release exactly, including a few places where the original JavaScript falls just below an integer or half integer boundary. Replacing the formulas with ordinary rational arithmetic alone changes some approved drawings by one source unit. `reference/integer-rests.cjs` and `reference/corrections.json` provide a portable integer implementation and a compact compatibility table.

This document concerns exact rendering. Deployment, marketplace metadata and protocol integration have their own acceptance gates elsewhere in this package.

## Inputs and conventions

1. Read the address as twenty bytes in hexadecimal display order. Byte zero is the most significant byte. Preserve leading zero bytes.
2. Use the frozen `Score.trace` grammar. It produces ten rows, eight masks per row, and five measures in the order A B A B A.
3. Possible measure heights are 36, 48, 60, 72, 84 and 96. The opening measure always has height 60. The total height is 300.
4. The rest formulas below use integer arithmetic. Division means floor division of nonnegative integers. Use sufficiently wide intermediate types before multiplying. `uint256` is a straightforward choice.
5. The contour numerator can be negative before clamping. Use a signed intermediate or an explicit comparison before subtraction. Do not let an unsigned subtraction revert.

## Anchor, bridge and roles

For each physical voice, sum `rowHeight * popcount(rowMask)` over all ten rows. The anchor is the first voice with the largest sum. This means the lowest index wins a tie. A strength can reach 2400, so an eight bit accumulator is too small.

The bridge is `(anchor + 3 + (byte15 & 1)) % 8`. The multiplier percentage for a physical voice is selected in this order:

| Condition | Percentage |
| :--- | ---: |
| Voice is the anchor | 0 |
| Voice is the bridge | 35 |
| Ordinary absolute difference from the anchor is 1 | 45 |
| Otherwise | 100 |

The adjacency test does not wrap between voices zero and seven. On a B measure, the compositional role is `(voice + 1) % 8`. On an A measure it is `voice`. Anchor and bridge identity stay attached to physical voices.

Let `phase = byte10 % 3`. For each measure and voice:

```text
role         = (voice + (measureIndex % 2)) % 8
centerIndex  = floor(((role + phase) % 8) / 3)
contourIndex = (role + phase) % 4
personalByte = bytes[(11 + role) % 20]
```

## Exact rest length

Define `D = 65025` and `N = (255 - byte4) * (255 - byte12)`. Use contour offsets `[4, -6, -20, -4]`.

```text
A      = clamp(135 * N + contourOffset * D, 0, 64 * D)
length = floor(height * A * multiplierPercent / (10000 * D))
```

Apply one compatibility correction before the minimum length threshold:

```text
if N == 14450
and contourIndex == 2
and multiplierPercent == 100
and height == 60:
    length = length - 1

if length < 4:
    length = 0
```

The original JavaScript evaluates the affected product as `5.999999999999998` and therefore floors it to 5. The rational value is 6. The relevant byte pairs are `(85, 170)` and `(170, 85)`. The correction preserves the approved output.

The audit enumerates all 65,536 byte pairs, four contours, three nonzero multipliers and six heights. Across 4,718,592 cases, the naïve rational formula disagrees twice. The compatibility implementation disagrees zero times. An anchor multiplier of zero trivially produces zero.

## Exact rest start

If the corrected length is zero, the start is zero. Otherwise define:

```text
Q = 52020 + N + 51 * byte9
C = [5100, 7650, 6120][centerIndex]
P = 4335 + 16 * personalByte
M = Q * C + (130050 - Q) * P
F = 1658137500
T = 2 * height * M - length * F

start = floor((T + F) / (2 * F))
```

The exact rational middle is `M / F`. The expression for `start` implements rounding toward the larger integer on a half tie. All reachable `T` values are nonnegative.

An exact half tie occurs when `T % (2 * F) == F`. At such a tie, find the row in `reference/corrections.json` matching `Q`, `centerIndex`, `personalByte` and `height`. Subtract one from the start if bit `byte9` of that row's bitmap is set:

```solidity
((bitmap >> byte9) & 1) != 0
```

The least significant bit corresponds to byte value zero. There are five rows. Their keys are:

| Q | Center index | Personal byte | Heights |
| ---: | ---: | ---: | :--- |
| 56355 | 2 | 210 | 60 |
| 65025 | 2 | 170 | 60 |
| 86700 | 2 | 0 | 60 |
| 98175 | 1 | 153 | All six |
| 115311 | 1 | 90 | All six |

Copy the bitmap constants from the supplied JSON. The executable audit regenerates all five from the frozen arithmetic and checks exact equality. These entries describe a superset of reachable role combinations. Keeping the complete scalar table makes the port easier to verify.

Finally apply the edge constraint and add the measure's absolute origin:

```text
edge        = max(6, floor((14 * height + 99) / 100))
start       = clamp(start, edge, height - edge - length)
absoluteY   = measureY + start
```

Apply the compatibility correction before clamping. Do not clamp the rational start first and then subtract one.

## Why the start audit covers every relevant boundary

The exact start position is `T / (2 * F)`. Away from a half tie, its distance from a half integer is at least `1 / (2 * F)`, approximately `3.0154e-10`.

The approved JavaScript uses binary64 arithmetic. A conservative absolute error bound for its position expression is `2e-12`. One way to bound the operations is to let `u = 2^-53`, bound each decimal constant's absolute error by `u`, and propagate errors through the bounded inputs:

| Quantity | Conservative absolute error bound |
| :--- | :--- |
| Silence and each normalized byte | `u` |
| Alignment | `8u` |
| Personal position | `6u` |
| Mixed middle | `32u` |
| Position after multiplying by a height and subtracting half the length | `4096u` |

The largest height is 96. All normalized operands lie between zero and one. Subtracting half an integer length introduces no error in that operand. `4096u` is approximately `4.55e-13`, below the deliberately looser `2e-12` bound. Thus a non tie cannot cross a rounding boundary. This is an analytical error bound, rather than an exhaustive evaluation of every non tie combination or a formal proof assistant result.

It remains to enumerate exact ties. A necessary condition is that `2 * height * M` be divisible by `F`. Reducing by the greatest common divisor gives:

| Heights | Required divisor of M |
| :--- | ---: |
| 48, 84, 96 | 138178125 |
| 36, 72 | 46059375 |
| 60 | 27635625 |

The audit visits every integer Q from 52020 through 130050, all three centers and all 256 personal bytes. This yields 579 candidate height shapes at 20 Q values. It then visits every one of the 17,578 attainable silence numerators and all 256 byte9 values. For each candidate, it checks every integer rest length from 4 through the 64 percent cap, plus zero. This deliberately includes lengths that some roles cannot produce.

That process checks 310,013 starts. The naïve rational result differs 18,445 times within this scalar superset. The compatibility implementation differs zero times. The five bitmaps encode 1,157 undershoot flags before compression. The audit also checks complete rest structures for the address corpus and the thirteen explicit whole address regressions.

The helper's integer valued JavaScript intermediates remain below `2^53`. Its divisions are followed by floor, with denominator and quotient bounds far enough from a neighboring integer that the division itself cannot change the integer result. In Solidity, wide integer multiplication followed by ordinary unsigned division reproduces those floors directly.

## Reachable regression examples

`fixtures/numeric-regressions.json` contains thirteen distinct addresses with expected absolute rest positions. It covers both byte pair orientations of the length correction and every correction height class that can change an actual visible rest under the current grammar. The fixture generator merges these addresses into the full four treatment SVG corpus.

Four scalar correction shapes have no visible whole address regression for a mathematical reason:

1. At Q 56355, center index 2 requires a contour that produces a rest shorter than four units. The minimum length rule removes it.
2. At Q 115311 and height 72, the permitted nonzero lengths are all even. The exact product of height and middle is the integer 42, so none creates a half tie.
3. At Q 115311 and heights 36 or 84, only the full multiplier creates an odd length. Both rounded starts then clamp to the same upper edge.

These scalar cases remain in the exhaustive audit and the compact table.

## Preserve these rendering details

1. Determine tone from each original continuous occupied run before subtracting any rest. A run of at least 60 units receives the dark tone. Every surviving fragment retains that original tone.
2. Preserve a separate mark for every lane. The mark pitch is 4, the width is 3.2 and the inset is 0.4. Merging adjacent occupied lanes changes the approved drawing.
3. Visit lanes zero through 63, then segments in ascending vertical order within each lane.
4. Split a visible segment at the beginning of the last A measure when it belongs to voice `byte14 % 8`. This split occurs in the approved geometry even when the selected treatment has no accent. It therefore matters for exact SVG equality in every treatment.
5. Emit color paths in first encounter order among the final lane ordered segments. The approved renderer uses insertion order from `new Set`. A fixed order such as gray, dark, accent is incorrect for some addresses. Omit unused paths.
6. Within each path, keep the segment traversal order. Use the exact command form `M{x} {y}h3.2v{height}h-3.2z`. X coordinates are the integer lane origin followed by `.4`, from `0.4` through `252.4`. Y and height are integers.
7. Preserve the literal transform `translate(30 48) scale(0.9375 1.04)`, the SVG shell, path attributes and exact color strings from the reference.
8. Canonical color is eligible only when `byte7 < 26`. Select the ink using `byte8 % 3`. Color can only replace visible marks in the selected voice within the last A measure. An eligible address can still have no visible colored mark.

## Suggested bounded contract implementation

Derive the ten rows and forty rest windows directly. For each lane, scan the ten mask states to find original continuous runs. Assign their original tones, subtract that voice's five ordered rest intervals, and split at the accent boundary where applicable. Append each remaining segment to the correct color buffer while recording the first encounter order of colors.

This avoids materializing a 64 by 300 pixel grid in EVM memory. The browser's grid, cache, decoder and audio synthesis are not required inside the renderer contract.

A conservative geometric bound can be derived from the grammar:

1. Ten binary row states permit at most five original occupied runs per lane.
2. Removing one interval increases the number of connected runs by at most one. Five rest intervals therefore give at most ten visible runs per lane.
3. The accent boundary can split at most one additional run in each of its eight lanes.
4. The total is bounded by `64 * (5 + 5) + 8 = 648` serialized mark commands.

Each mark command uses at most 24 ASCII bytes. The approved SVG shell uses 195 bytes and each path wrapper uses 27 bytes. With at most three colors, raw SVG length is therefore bounded by `648 * 24 + 195 + 3 * 27 = 15828` bytes for this exact release. This bound concerns the raw SVG only. JSON and base64 metadata require separate buffer calculations.

Historical renderer code may offer useful trace or string helpers. Its old rectangle merging, output capacity and gas measurements do not establish correctness or cost for this release.

## Verification command and remaining gates

Run from the package root:

```sh
node tools/audit-numerics.cjs
```

The command verifies source hashes, exhaustive scalar length cases, the complete candidate tie enumeration, regenerated compatibility bitmaps and whole address rest regressions. It does not modify files.

The contract implementation must still pass exact SVG fixture comparisons against the deployed EVM code, including all four treatments and all numeric regression addresses. Measure compiled runtime bytecode, deployment size, representative rendering gas and a conservative maximum workload on the actual target toolchain. This package makes no claim that a complete Solidity renderer has already passed those gates.
