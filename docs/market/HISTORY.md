# Development history

Market is preparing its first canonical release, identified as `1.0.0`. Earlier experiments and development candidates remain available for provenance and regression checks. Their names, version strings and deployment addresses describe those snapshots only.

## Retained records

| Record | Snapshot or location |
| --- | --- |
| Original independent model reviews | `43e38b72bf512df61396408407c2bb0145fcc877` |
| Implemented audit corrections before canonical naming | `a69e8380792eb6922eaf85a3700f26b6b8267704` |
| Complete corrected development snapshot and local evidence | [1cc4497](https://github.com/ripe0x/market/tree/1cc4497f1495b5a281e5c666cf327658210c951b) |
| First frozen canonical audit snapshot | [aee9aab](https://github.com/ripe0x/market/tree/aee9aab8fbf23087b9d1496d0dcbaeee105a798b) |
| Canonical review correction source | [58a03e8](https://github.com/ripe0x/market/tree/58a03e808a9b6e256af3f72f6f89f3083e8f51d1) |
| Archived development documentation | [Source and verification record](history/precanonical/STATUS.md) |
| Archived local manifests and build comparisons | [Verification files](history/precanonical/verification) |
| Earlier deployed experiments | [Historical deployment record](../DEPLOYMENT.md) |

The old source under `src/`, `actions/`, `reservations/` and the older periphery remains unchanged for its historical tests and records. The canonical implementation is under `contracts/`, with examples and tests under `examples/market/` and `test/market/`.

Shared artwork remains at `periphery/RepriseRenderer.sol` and `scores/ScoreRenderer.sol`. The `reprise-neutral-solidity-v1` artwork mapping has its own identity and is independent of the protocol's release number. Its rendering algorithm, reference, original handoff and the original Score handoff remain unchanged.

The existing review branch retains its original git name for continuity with the open pull request. That branch name is not the protocol's public release identity. Public deployment, merge and production cutover remain separate decisions.
