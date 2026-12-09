# Publication and source identity

The original local implementation and continuation commits were published to `codex/market-native-fee-rights` through the connected ripe0x account after the owner authorized pushing ongoing work. Command line write credentials were unavailable. GitHub assigned different commit metadata; each published commit has the exact same complete Git tree as its original local counterpart.

| Role | Original local commit | Published commit | Complete tree |
| --- | --- | --- | --- |
| Implementation | `1ea401ff58dfb1fa558adeac7a24e1bf470f9fab` | `cd285bd99e5b248246a61783df9bbe0ff0d9ec08` | `623e181af53a5ffca1a2c8098612205a683bcc34` |
| Verification and continuation | `a311bf867fd314a917ed425de2ee88c48cbb6fab` | `071742ac06dcee575365701bacfdc10b0e1df505` | `91a09e1cc60ccf4ca3608e5364008a18edb5c624` |

Both tree matches were verified with Git. The original commits remain on the local recovery branch and in [original-local-commits.bundle](original-local-commits.bundle). The bundle requires parent `cfd1bdc10f188a8b47be823570a73ff2778b020e`; `git bundle verify` passed. [publication.json](publication.json) records the bundle fingerprint and exact mapping.

The original build, 643-test suite, local lifecycle, measurements and independent fee reviews retain their original source attribution. Publication changed no file in their implementation tree, including tests, compiler settings or dependencies. It does not constitute a second compilation or a second full test run.

The local deployment simulation and release evidence were subsequently repeated with published source `cd285bd99e5b248246a61783df9bbe0ff0d9ec08`. The simulation used chain ID 31337, explicit fixture owners, no RPC and no broadcast. It consumed 28,158,378 harness gas. The original simulation consumed 28,158,828 with its original source reference. Both invocations and logs remain preserved. Thirteen artifacts, twelve addresses and twelve bound runtimes matched; exact invocation evidence verification passed. The portable compiler input fingerprint is unchanged.

[command-results.json](command-results.json) identifies each actual invocation and its archived log. [log-integrity.json](log-integrity.json) covers current and original local logs. Original source review reports remain unchanged.

Standing publication authorization is OWNER-REQUIREMENTS.md R36. The owner's subsequent direction is to confirm the design and complete another full internal review before deployment preparation. Publication alone grants no merge or public chain authorization.
