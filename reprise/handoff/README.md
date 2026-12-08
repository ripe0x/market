# Market action artwork handoff

This package is the current neutral visual reference for the Market action NFT renderer. Start with `CLAUDE_CODE_PROMPT.md`, then read `HANDOFF.md` alongside the existing Market repository.

## Approved direction

The action address seeds the composition. The palette is shared across every action. Creator accounts and owners have no visual role.

| Role | Default color |
| --- | --- |
| Main ink | `#3f3f3f` |
| Occasional secondary ink | `#777777` |
| Background | `#ededed` |

All colors have equal RGB channels. The artwork is a portrait SVG with crisp rectangular geometry, variable rows and columns, recurring phrases and occasional gray punctuation. It has no text or frame. Black on white and white on black remain preview options. The default contract image should use the gray palette.

Open `dark-gray-explorer.html` for the original hundred outputs, a fresh hundred, and eight composition details. The second batch uses new action seeds because the former creator comparison would now contain duplicates.

## What is included

| File | Purpose |
| --- | --- |
| `CLAUDE_CODE_PROMPT.md` | Prompt to paste into Claude Code in the Market repository |
| `HANDOFF.md` | Visual rules, porting decisions, integration scope and acceptance requirements |
| `score.py` | Authoritative Python visual reference |
| `geometry.py`, `development.py`, `palette.py` | Geometry, compositional development and static neutral colors |
| `svg/` | Two hundred SVG references and their parameters |
| `fixtures.json` | Addresses, hashes, output sizes and representative cases |
| `review-data.json` | Exact artwork embedded by the explorer |
| `make_study.py`, `build_explorer.py` | Regenerate previews and the offline explorer |
| `make_gif.py` | Export a repeating sequence at 1600 pixels wide or greater |
| `tools/compare_svgs.py` | Compare rendered candidate SVGs with reference SVGs |
| `validation.json` | Results from the neutral Python revision |

## Reproduce

Reference outputs were generated with Python 3.12.16. The SVG generator uses the standard library. PNG and GIF exports also require Pillow, CairoSVG and the system Cairo library.

```sh
python -m pip install -r requirements.txt
python make_study.py
python build_explorer.py
python export_fixtures.py
python score.py 0xcf4bd68bf3f0d7dcbb82b9c35b484754efef4e2f --output example.svg
python score.py 0xcf4bd68bf3f0d7dcbb82b9c35b484754efef4e2f --tone wb --output example-inverse.svg
python make_gif.py --count 100 --width 1600 --duration-ms 200 --output neutral-loop.gif
```

The neutral revision preserves the geometry and gray punctuation placement of the original hundred compositions. Both batches are generated without filtering or rearrangement. The eight detail examples are explicitly selected across ink coverage.

## Implementation status

This is a working Python renderer and an implementation handoff. It contains no Solidity deployment, measured EVM gas results or verified integration with the current Market repository. The repository was not available in this workspace. Claude Code should inspect its actual renderer interface and action lookup before integrating.

Python random sampling and numeric behavior require deliberate handling when porting. `HANDOFF.md` separates visual fidelity from exact seed parity and defines the required contract reference checks. The artwork is address seeded; it does not provide reversible address encoding or musical playback.
