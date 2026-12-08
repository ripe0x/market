# Neutral renderer implementation specification

## 1. Source of truth

The current visual reference is `score.py` version `reprise-02.6-neutral`. It is supported by `geometry.py`, `development.py` and the static palette in `palette.py`.

The final decision is neutral grayscale for every action. There is no creator color assignment, hue selection, saturation control, per account palette or owner dependent appearance. An action address is the sole identity input. The renderer should accept any twenty byte seed at the pure rendering layer. The NFT layer remains responsible for token validity and resolving its action address.

The source is a Python visual reference. It is not a completed Solidity implementation. The current Market repository and deployment configuration were not present in the handoff workspace.

## 2. Exact image specification

| Property | Value |
| --- | --- |
| Canvas | `viewBox="0 0 300 420"` |
| Aspect ratio | 5:7 portrait |
| Internal field | 120 columns by 104 rows |
| Placement | `translate(30 48) scale(2 3)` |
| Visible art field | 240 by 312 SVG units |
| Margins | 30 left, 30 right, 48 top, 60 bottom |
| Background | `#ededed` |
| Main ink | `#3f3f3f` |
| Secondary ink | `#777777` |
| Edges | Axis aligned integer geometry with `shape-rendering="crispEdges"` |

The slightly larger bottom margin is deliberate. Preserve these dimensions while optimizing serialization. Use a background rectangle and compact paths for foreground runs. Equivalent serialization is acceptable if it renders identically. The image contains no labels, border, gradients, texture, filters, fonts, JavaScript, external images or animation.

Black on white uses black for both ink roles and white paper. White on black reverses them. Those modes remain useful for local review. The production default is the gray palette above.

## 3. Generative grammar

The system creates a field with a small set of related motif words. A word combines one broad interval with a group of fine subdivisions. Density changes how much of each interval is ink. Very open words can retain a stem, and very dense words can retain an incision. They use the same word construction rules.

The field has five to eight primary columns with unequal widths, and five to eight primary rows with a repeating but varied meter. The widths use a stable largest remainder partition with a minimum width. Three motif words recur across the composition. The action seed chooses a phrase, then creates related B and C phrases by moving a bounded range of words, changing local weight, reversing selected arrangements and transferring a small amount of width between neighbors.

Rows use a bounded sequence of A, B and C, often returning to A near the end. Some rows have a second subbeat. Broad intervals may align across adjacent columns and form larger regions. The result should read as recurring structure with development, rather than a grid of unrelated random marks.

`develop_field()` is part of the approved system. It can release density in a returning phrase, transfer width and preserve some sustained dense pieces. Quiet and exceptional outputs emerge from the same grammar. Keep the actual branch conditions and relationships in the source when translating, or document numeric equivalents explicitly.

`punctuate()` selects complete existing runs or compact neighboring groups. It changes their ink role to the secondary gray without introducing or removing occupied cells. Preserve its eligibility and placement mechanism independently of palette selection. Removing creator colors must not disable punctuation.

## 4. Determinism and portability

### Existing Python mapping

The composition seed is SHA256 of the raw twenty address bytes followed by the ASCII suffix `phrase-block-04`. Its digest becomes a big endian integer passed to Python's `random.Random`. The current visual reference was generated with Python 3.12.16.

Additional fixed streams hash the raw address bytes with `reprise-development-01` and `reprise-sustain-01`. Preserve the distinction between raw bytes and hexadecimal strings. Changing a hash function, suffix, byte order or draw order changes the address mapping.

The reference relies on Python's random sampling behavior, including `betavariate(2.4, 2.1)`, `choices`, `choice`, `randrange`, `shuffle` and `random`. The beta sample controls visual weight. Replacing it with a uniform sample changes the collection's density distribution.

Numeric details also matter. Python `round` uses ties to even. Signed floor division and modulo differ from Solidity behavior for negative inputs. Largest remainder partitioning breaks ties by original index. Ordered tuples, stable sorting and candidate ordering affect which run receives punctuation. Floating ratio thresholds must receive documented fixed point equivalents.

### Contract mapping decision

The implementation agent should first measure whether exact mapping is practical on the target chain and toolchain. Exact mapping requires reproducing the Python random and numeric behavior, including rejection and sampling behavior. Simply reusing a seed hash is insufficient.

If an integer mapping is needed, build its matching host reference first and give it a distinct mapping identifier such as `reprise-neutral-solidity-v1`. Specify the PRNG, stream domains, draw order, weight sampler, integer scale, tie breaking and signed arithmetic. Keep the approved composition grammar and visual range. Preserve a beta shaped weight distribution using a documented bounded sampler or fixed lookup method rather than a uniform substitute.

For such a port, two forms of verification are required:

1. Exact parity between Solidity and its matching integer reference, using SVG bytes or normalized integer rectangles or masks.
2. Visual and distribution comparison between the contract outputs and the supplied Python artwork.

The original Python address fixtures remain reference material even if a new mapping changes the exact per address image. Record that change plainly. Generate review grids from the same address cohorts, with complete unsorted results. A visual difference or incomplete port must be reported as such.

## 5. Contract integration

Inspect the actual Market repository. Identify the NFT's `tokenURI`, renderer interface, action address lookup, metadata helpers, configuration permissions and deploy scripts. The action token ID may or may not directly encode the action address. Follow the real mapping.

A suitable conceptual separation is a pure `render(actionAddress)` function and an adapter that obtains the action address and packages existing metadata. Adapt names and signatures to the existing code. A pure renderer should not read the action contract, ownership, creator, caller, block state, action type or action state to obtain visual parameters.

The artwork remains stable when a token is transferred or an action expires. Preserve the repository's actual execution and burn behavior. Preserve token existence checks, current metadata fields and renderer permission rules. No new storage per action should be needed solely to retain artwork parameters when the action address is already available.

Return complete SVG bytes through the current metadata path. A conventional fully onchain route is an `image` value with a `data:image/svg+xml;base64,` prefix inside JSON returned by `tokenURI` with a `data:application/json;base64,` prefix. Reuse existing encoding helpers and retain valid JSON escaping. Do not add a new metadata standard merely for this renderer.

OpenSea documents the `tokenURI` JSON route and onchain Base64 JSON in its official [metadata standards](https://docs.opensea.io/docs/metadata-standards) and [metadata storage](https://docs.opensea.io/docs/metadata-storage) documentation. Actual marketplace ingestion still needs to be verified against the deployed or test deployment output; local SVG rendering does not prove ingestion.

## 6. EVM implementation considerations

The internal field is 120 bits wide. Compact row masks or repeated band descriptions can represent it much more economically than a full Solidity memory word per cell. Use separate occupancy and secondary ink masks, or equivalent interval structures. Preserve ordering and geometry when coalescing runs.

The serializer should merge identical horizontal runs across contiguous rows. Build the output with bounded buffers or established repository string utilities. Avoid repeatedly copying a growing string inside nested loops. Keep hash expansion and sampling bounded. Never bake the two hundred demo SVGs into a production lookup table.

Measure actual deployed bytecode size, render gas, full `tokenURI` gas and output size. Confirm compatibility with the target chain's limits and the RPC path used by callers. Do not describe view execution as cost free or infer worst case bounds from a small sample.

## 7. Fixtures and validation

`svg/index.json` contains the parameters for two hundred outputs. `fixtures.json` adds hashes, sizes and representative seeds. A001 through A100 preserve the approved composition seeds. B001 through B100 use the next hundred action seeds. They are generated examples and do not claim real minting activity.

For these two hundred Python examples, occupied field coverage ranges from about 4.5 percent to 86.4 percent. The median is about 54.9 percent. SVGs range from 443 to 2775 bytes. There are fourteen gray accented outputs, seventeen developed outputs and seven sustained outputs. These are sample observations, not guaranteed collection frequencies or maximum sizes.

Use the supplied comparisons to inspect ordinary, quiet, dense, developed, sustained and accented cases. Include zero and maximum twenty byte addresses when testing the pure renderer. At the NFT level, test only valid minted action tokens and assert the repository's existing behavior for nonexistent or burned tokens.

Verify repeatability, neutrality of every fill, canvas and margins, stable image bytes across callers and ownership changes, action address resolution, decoded metadata and SVG data URIs, and preserved lifecycle tests. Hold the action address constant when checking independence from other account or state values. A different action address legitimately seeds a different image. Render actual contract output at full size and at thumbnail scale. Use a separate larger deterministic stress cohort for loop bounds, output size and distribution inspection.

`tools/compare_svgs.py` compares rasterized images by filename. It can detect geometry, placement and palette drift even when SVG serialization differs. It supplements byte or normalized geometry parity checks and does not replace them. Different mapping versions require a separate visual comparison rather than a claim that all original addresses match.

## 8. Deliverables from the implementation

Provide the integrated renderer, meaningful contract tests, matching implementation reference, local rendering commands, actual contract SVGs and review grids, and a report with mapping choice and measured costs. Preserve the repeating GIF export at a minimum width of 1600 pixels and a default duration of 200 milliseconds per frame. Update its input to use actual contract output once the port is implemented.

The image integration does not include wallet minting, a second collectible token after execution, music playback or changes to the Market protocol. The generic address renderer can support future address artwork without adding those mechanics now. Finish repository work and local verification before a live deployment is considered.
