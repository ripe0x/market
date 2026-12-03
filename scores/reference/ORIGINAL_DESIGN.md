# Actions: refined score

The refinement returns to the original striped field. Its depth comes from
recognizable recurrence, stateful local changes and a tonal hierarchy derived
from the marks themselves.

## Review of the earlier studies

The two supplied reference images combine fine stripes, broad masses and open
intervals. Their patterns recur across distinct horizontal bands. Large quiet
areas make the small changes legible, and some gaps continue through several
bands.

The later score engine introduced independent changes to theme, transposition,
density, gravity, local timing and spatial emphasis. The combined result could
be lively but fragmented. The gray studies changed the surface treatment
without addressing those competing compositional decisions.

This version retains the score vocabulary and its literal address encoding.
It simplifies the relationships governing the larger composition.

## Three rules

### 1. One phrase and its answer

An opening phrase arranges the existing stripe, mass, open and paired motifs
across eight voices. Its answer moves that arrangement one voice to the left.
The five measures follow A B A B A.

The answer is derived from the opening phrase. It does not introduce a second
independently selected theme. A broad region in one band becomes a differently
occupied region in the next, creating an interlock at shared boundaries.

Measure lengths can differ, so the recurrence is not forced into five equal
boxes. Most changes share a boundary. There is no separate disturbance layer,
randomized local delay, gravity profile or alternating contrast control.

### 2. The address changes the phrase from within

The complete 20 byte address becomes 40 four bit instructions. Eight
instructions act in each of the five measures. Each instruction changes a
persistent two bit state twice, once in each half of its measure.

This means returning phrases remain recognizable while their details differ.
The state carries forward through the score. The address is not merely a
random seed, and it is not hidden in comments, labels, IDs or metadata.

### 3. Tone follows duration

Each uninterrupted vertical run is printed dark if it lasts at least 60 of the
field's 300 vertical units. Shorter runs use a lighter gray. Both tones occupy
existing score cells exactly. No ghost marks or extra texture occupy empty
cells.

The dark impression establishes the sustained structure. The lighter
impression gives brief entries and small changes a quieter role. This creates
two visual scales using the same marks.

## Visual language

The portrait remains 300 by 420. The score field is 256 by 300, centered with
equal top and bottom margins. Images contain no text, border, labels, fonts,
images or external resources.

| Element | Rule |
| :--- | :--- |
| Vocabulary | Existing stripes, masses, open intervals and paired pulses |
| Structure | A phrase, its shifted answer, and recurrence |
| Pace | Five measures with address dependent relative lengths |
| Detail | Literal address instructions acting on persistent states |
| Weight | A bounded progression from sparse lines to broad ribbons |
| Neutral print | Ground #dedede, sustained ink #2b2b2b, brief ink #999999 |
| Monochrome controls | Identical geometry in black on white and white on black |

At the heaviest level, stripes become broad ribbons separated by narrow
intervals. Open and paired motifs retain their spacing. The existing 64 sample
corpus spans approximately 33% to 83% occupied field area. This is geometric
coverage, not a perceptual density score or a proposed rarity distribution.

The rules are shared by all action types. The involved NFT, action kind and
expiry do not select another artistic style in this prototype. Protocol
metadata has not been modified.

## Why this is a refinement

The recognizable phrase returns across bands, instead of holding all its
structural bars in the same columns for the whole card. This distinction is
important: the first attempted refinement overemphasized uninterrupted
vertical rails and became more barcode like.

The final prototype uses fewer independent composition decisions than v4.
Depth comes from noticing the answer, recognizing a return, and discovering
the smaller changes inside it. The tonal distinction reinforces those
relationships.

The strongest remaining limitation is the number of narrow vertical rails in
some specimens. The barcode association has not disappeared. Further art
direction can stay within this system by adjusting motif width, the balance
of open and solid passages, and measure duration. It does not need more motif
families, palette categories or decorative overlays.

## Address recovery

The field has 64 lanes, divided into eight groups. Six lanes in each group
carry structural material. Two independently readable positions carry the
four possible data states.

For a nibble n and previous state s, the first state is s XOR (n >> 2) and the
second is first XOR (n & 3). A known first anchor allows the opening nibble to
be read before it is used to establish the remaining vocabulary. The first
byte establishes the meter before later measures are decoded.

The decoder reads the field from top to bottom and then regenerates the entire
score. It rejects a field that does not match, including changes in interior
rows that endpoint sampling alone could miss.

All 160 bits remain recoverable from the exact visible SVG geometry. The two
tonal paths form a disjoint partition of the occupied cells. Flattening those
paths to occupancy reproduces the original binary score.

## Verification and production limits

The core passed 214 checks covering 213 distinct addresses, including all
opening nibbles, deterministic random examples, boundary patterns and the
existing 64 specimen corpus. Checks include recovery, rectangle reconstruction,
recurrence, state alphabet injectivity and rejection of altered interior cells.

An independent export check recovered all 64 addresses from the generated SVG
paths in each of the three print treatments, for 192 SVG recoveries. It does
not consult an address stored in the SVG. Outputs in that corpus range from
about 1.5 to 2.4 KB. Exact results are in the validation JSON files.

The exported artwork is pure static SVG. The reference renderer uses integer
arithmetic and bit operations. A Solidity port can operate on the ten score
rows and vertical runs instead of building the expanded reference pixel grid.
This package is not a Solidity renderer. Gas costs and marketplace rendering
have not been benchmarked. Recovery from marketplace thumbnails or compressed
screenshots has not been established.

The earlier audio player was a separate, many to one interpretation of the
score. This prototype does not add a new musical mapping or claim that the
audio reversibly encodes the address.

## Files

`score.py` is the self contained reversible core. `render.py` applies the
duration based tonal partition. `generate.py` exports the same twelve example
addresses in neutral, black on white and white on black treatments.

`samples.json` contains those twelve unchanged synthetic addresses.
`corpus.json` contains the earlier 64 address verification corpus.
`proofs/earlier` holds frozen earlier score geometry reprinted with the new
tonal rule, so the geometry comparison uses consistent color and emphasis.

`actions-score-selected.png` shows six representative specimens.
`actions-score-neutral.png`, `actions-score-bw.png` and `actions-score-wb.png`
show the complete twelve in their original order. `actions-score-comparison.png`
compares three matching addresses. `actions-score-print-control.png` isolates
the three tonal treatments on one score.

## Reproduce

The core and SVG generator need only the Python standard library.

```sh
python3 score.py corpus.json
python3 generate.py
python3 validate_exports.py
```

The presentation sheets use the Sharp Node package, Pillow and Open Sans at
the font path configured in `make_boards.py`. These are presentation
dependencies only; the NFT SVG files have no font dependency.

```sh
node render_studies.js
python3 make_boards.py
```

API examples:

```python
import score
import render

address = '0x5fa643273120aeba3445ef690db6222fde97a7c2'
svg = render.render(address, 'neutral')
recovered = score.decode(score.grid(score.score(address)))
assert recovered == address
```
