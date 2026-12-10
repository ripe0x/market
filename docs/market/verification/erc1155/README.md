# ERC1155 release verification

The frozen production source is `767e573896cd13cc3c125768126e58ff5791c345`, tree `cfb8c6c895449514b5f8c567e98be9c7ceaca399`. The [reproducibility guide](../../REPRODUCIBILITY.md) describes compiler inputs and the procedure. [STATUS.md](../../STATUS.md) lists the completed checks and their limits.

| Source | Evidence checked in here |
| --- | --- |
| [Original recovery run](https://github.com/ripe0x/market/actions/runs/48574513741), `eca56eb` | Complete [nonfork summary](nonfork-summary.json.gz) with exact commands, statuses and case inventory, [lifecycle log](LocalLifecycle.log) and [cold gas measurements](Measure.log). Its release job passed native compilation and preflight, then failed on filesystem access. |
| [Corrected release run](https://github.com/ripe0x/market/actions/runs/48588935611), `3321250` | [Native standard JSON input](compiler-input.json.gz), [exact invocation input](invocation-input.json.gz), [build record](release-build.json), [local manifest](local-deployment.json), [runtime comparison](runtime-comparison.json) and [Osaka dry-run gas plan](gas-plan.json). |

GitHub Actions archives hold the full native compiler output, staged artifacts, before and after checks, analyzed dry-run transactions, tamper rejection trace, and per-batch test logs. The files here preserve the exact release inputs, manifest and evidence summaries. The archived run at `c69f1fc` first verified the restored artifact path. The later `3321250` job also checked each proposed gas limit against EIP-7825, with all 15 transactions simulated on chain 31337 and block number remaining zero. Fixture owner addresses come from the workflow.

Use the uncompressed native input from this bundle and the matching compiler to reproduce the output. `release_evidence.py verify` cross-checks the 26 artifacts and 21 manifest bindings. The gas fields describe planned limits and the archived measurements describe local test operations. Production receipts, explorer verification and chain-specific approval are separate.
