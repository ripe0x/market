# Implement the neutral action renderer in Market

Implement the artwork in this handoff package as the onchain SVG renderer for the existing Market action NFTs. Work in the current Market repository. Complete the code, integration, tests, local rendering tools and implementation report. Make routine implementation decisions autonomously.

Read this package's `README.md`, `HANDOFF.md`, `score.py`, `geometry.py`, `development.py`, `palette.py` and `fixtures.json`. Inspect the explorer and both hundred output grids to understand the approved visual system. Read the repository's existing instructions and renderer code before editing.

## Final art direction

Use one shared neutral palette: main ink `#3f3f3f`, secondary ink `#777777`, background `#ededed`. Creator based color has been removed. Use the immutable action address as the sole artwork identity seed. Creator, owner, caller, collection, underlying token ID, action kind, action state, block time and chain ID must not change this image.

Preserve the portrait composition, exact margins and scale, variable row and column widths, recurring A/B/C phrase structure, broad filled intervals, fine stripes, incisions, stems and development behavior. Quiet, ordinary and dense pieces must use the same renderer and grammar. Preserve occasional punctuation as secondary gray within existing geometry.

The SVG has no text, frame, texture, filter, font, script, external asset or animation. Gray is the default contract output. Black on white and white on black are preview options and do not require new onchain user controls.

## Inspect and integrate the real contracts

Locate the action NFT, its `tokenURI`, the current renderer interface or renderer hook, action address lookup, metadata encoding helpers and deployment configuration. Identify the authoritative action address for a token. Do not assume the token ID can be cast to an address unless the repository proves that relationship.

Keep the pure artwork renderer separate from the adapter that obtains the action address and packages metadata. Follow the repository's established interfaces, compiler version, libraries and access controls. Preserve existing names, descriptions, traits, token existence checks, ownership, transfers, execution and burn semantics. Use the existing renderer configuration path. Any needed wiring change should be small and explained.

The result must generate complete SVG bytes onchain for arbitrary supported action addresses. The explorer's embedded SVGs and the supplied fixtures are review assets, not a production lookup table. Runtime rendering must not depend on a server, Python process, API, IPFS asset or hosted image.

## Port the algorithm deliberately

The supplied Python renderer is the approved visual reference. It uses `random.Random`, `betavariate(2.4, 2.1)`, floating arithmetic, stable tie breaking and Python rounding. A different PRNG will change the address mapping. Read the porting section in `HANDOFF.md` before choosing an implementation.

First assess whether exact Python mapping can meet the actual deployment and view call limits. If it can, preserve it. If it cannot, implement a bounded integer contract mapping and its matching offchain reference as a separate named mapping version. Preserve the composition grammar and intended distribution, including the weight bias and the quiet and dense tails. Document each numeric or random sampling substitution. Do not replace the renderer with independent random rectangles or separate templates for rare pieces.

For an integer mapping, require exact contract parity with its own offchain reference using SVG bytes or normalized integer rectangles or masks. Raster comparisons are additional visual checks. Separately compare its outputs with the supplied Python artwork for visual fidelity. Do not present a changed mapping as exact parity with the supplied address fixtures. Keep the supplied reference fixtures intact. Generate original and fresh address comparison grids and explain any visible deviation that remains.

Use compact row masks or repeated band descriptions rather than allocating one EVM memory word for every cell. Merge matching runs before SVG serialization. Bound loops and output size. Use existing safe string and Base64 utilities where suitable. Measure costs before making claims about them.

## Required verification

Test deterministic output for fixed addresses, all neutral fills, canvas geometry, token address resolution, decoded `tokenURI` JSON and embedded SVG, nonexistence behavior, and unchanged NFT lifecycle behavior. Holding the action address constant, verify that callers, owners and creator accounts cannot affect the image. A different action address can legitimately produce different artwork even if the change arose from a different creator. Exercise ordinary, quiet, dense, sustained, developed and gray accented examples, plus zero and maximum addresses at the pure renderer level.

Render the actual Solidity output. Compare it against the matching implementation reference and inspect both full size examples and an unsorted hundred output grid. Keep the original and fresh reference cohorts. Include a larger deterministic stress sample for bounds and distribution checks. Report the sample definition, results, maximum output size, runtime gas and deployment bytecode size. Treat the observed Python sample statistics as reference observations rather than promised rarity percentages or worst case bounds.

Provide a local review command that renders arbitrary action addresses through the contract, and a repeating GIF export using that actual output. Retain at least 1600 pixel width and a 200 millisecond default frame duration. The included Python GIF tool is a visual reference; wire the implementation's export path to contract output.

## Deliver

Deliver the renderer and integration code, meaningful tests, updated local deployment or configuration scripts, the matching contract reference, actual contract SVG examples and contact sheets, and a concise implementation report with commands and measured results. State the mapping version and any remaining limitations. Leave the repository ready for review and deployment; do not submit a live deployment transaction as part of this task.

Keep this implementation focused on the existing Market action NFT renderer. A wallet mint collection, post execution collectible token, music playback and protocol redesign are outside this integration.
