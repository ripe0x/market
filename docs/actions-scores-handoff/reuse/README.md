# Historical code for selective reuse

`OriginalScoreRenderer.sol` contains the earlier `ActionsScoreRenderer` contract. Its original encoded row math, vertical run tone classification and bounded buffer helpers can inform the new port. The file is copied without changes so its historical validation remains attributable to that source.

This contract renders the saved original image. It does not implement the approved shared phrase grammar, fixed 3.2 bar widths, interior rests, canonical accents or current path ordering. Its original treatment enum also differs from the suggested current enum. Do not deploy it as the new renderer.

`original-port-validation.json` records only the historical port's completed tests and gas measurements. `original-foundry.toml` records its compiler setup. The new implementation needs its own executed EVM parity and cost report using the target project's conventions.

The Python files and corpus provide further historical encoding references. They are deliberately outside the current generator and package test path. The approved current oracle remains `reference/phrase-engine.js`.
