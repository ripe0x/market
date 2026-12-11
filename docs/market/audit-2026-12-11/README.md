# Market 1.0.0 audit intake

**Frozen source:** [`b092bb4`](https://github.com/ripe0x/market/commit/b092bb410aaff4a32f579669ec006b7314cae1f0)  
**Tree:** `d1015f72476935963879fa3be22a498e3ad99e23`  
**Canonical development base:** main  
**Qualification:** [main run 105](https://github.com/ripe0x/market/actions/runs/48844502386), all four jobs successful.

The owner authorized promotion of the qualified implementation to main as the home base. Main advanced without a force update from c10daa7db68b8c4a9fa30fb02b052ed11141e0c6, which is preserved on archive/main-before-market-v1-audit. This is a source-control promotion only, not public deployment or release authorization. The pinned audit commit is immutable as an evidence reference; later documentation changes do not replace it. Future remediation branches start from main and return to main after review and qualification. No public signing or deployment without separate approval.

## Separate review briefs

- [Security](SECURITY.md)
- [Economic and mechanism review](ECONOMIC.md)
- [Design integrity](DESIGN-INTEGRITY.md)

For the first pass, give each reviewer only their brief, active source, compiler configuration and pinned dependencies. Do not provide previous conclusions or other reviewers' reports until their initial report is saved. Then provide the qualification evidence, decision ledger and historical constraints. Prior audit prompts refer to older candidates and do not supersede these new briefs.

Clone the repository, checkout the exact pinned commit in detached mode, and initialize recursive submodules. Source identity, dependencies and compiler configuration are bound by the Git tree and the candidate manifest in the core qualification archive. Solidity 0.8.30, optimizer 200, viaIR, Prague; Foundry 1.10.1. The explicit release source hash list has 46 entries; the full tree additionally binds symbolic tests and artwork fixtures. Use only chain 31337 disposable fixtures and read-only historical forks.

## Exact evidence

| Main run 105 archive | Independently recomputed SHA-256 |
| --- | --- |
| [Core 16554908976](https://github.com/ripe0x/market/actions/runs/48844502386/artifacts/16554908976) | ccaff940b2647786f70307992b8e3c1809f6522f21ee54aee5a6f1dbe1389545 |
| [Fork 16554639017](https://github.com/ripe0x/market/actions/runs/48844502386/artifacts/16554639017) | a3e53c15ea0d40827d9c4e3e9845bb5725ad672229b590db7b056298bb0118ae |
| [Artwork 16554923599](https://github.com/ripe0x/market/actions/runs/48844502386/artifacts/16554923599) | 6dd126347e03def9b075264434387e97ca055f6790c821c8f904a21b5811977a |
| [Symbolic 16555341267](https://github.com/ripe0x/market/actions/runs/48844502386/artifacts/16555341267) | 2696d3877d51de35ee164315c6bde5cacb0c14be36e95cb00acd5a7fb9aa4968 |

All archive bytes were downloaded and SHA-256 verified. The run's candidate revision/tree match the frozen main source. The eight ABI, creation-bytecode and runtime-template digest sets match the earlier qualified code candidate a543c3c and were recomputed from the actual artifact bytes. A separate offline Python verifier independently reconstructed all ten private runtime identities and CREATE/CREATE2 role addresses from the template bytes and immutable bindings, checked the seven planned calldata hashes, and checked all 21 recorded receipt statuses and declared gas limits. This was an archive and reconstruction verification, not a fresh compiler build or independent RPC readback. The downloaded audit packet contains the exact four ZIPs, source/artifact manifest, verification script, review briefs and internal intake notes. Packet SHA-256: 92828640e2d1a800499de3812ff55d6c4c17361ace638fa579f5d0773588a10b. Source is obtained from the pinned checkout, not duplicated in the packet.

Main run 105 passed 63 Solidity tests, 128,000 deep invariant calls, 11 abstract SMT obligations, nine compiled-contract bounded symbolic checks, three historical fork tests, 1,202 artwork comparisons and 21 signed private-chain transactions. Evidence does not constitute independent audit approval.

## Review status

| Track | Status |
| --- | --- |
| Security | Internal intake and artifact cross-check complete. Independent report outstanding. |
| Economics | Internal finite arithmetic check complete: 155,742 fee/royalty and 11,907 reserve/funding/refund combinations. Independent report outstanding. |
| Design integrity | Internal source/ABI capability inventory complete. Independent unfamiliar-integrator report outstanding. |

The internal checks were conducted by the implementation assistant, not independent reviewers. No independent reviewer session or external provider was launched in this environment. Do not count these internal notes as blind reviews. Do not publish detailed vulnerability findings before remediation and owner-authorized disclosure.

## Closure

Collect all three reports, adjudicate confirmed issues, smallest necessary fixes and regression tests, independently re-review material changes, requalify the final source, and obtain qualified external security approval. Keep full client/indexer migration, production configuration, final release freeze and public-chain approval separate. The existing market-client review branch remains separate and read-only; this promotion covers the protocol repository.
