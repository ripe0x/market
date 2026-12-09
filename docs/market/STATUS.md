# Market verification status

This is the first canonical Market release candidate, `1.0.0`. The canonical implementation is under `contracts/`. The release has not been publicly deployed.

The supplied independent reports informed the corrections described in [AUDIT-REMEDIATION.md](AUDIT-REMEDIATION.md). The canonical naming pass then changed source paths, public names, release and schema identifiers, domain strings and deployment salt. A normalized source comparison confirmed that the naming pass preserves the corrected economic and authority logic. The earlier reviewed snapshots and their evidence remain in [HISTORY.md](HISTORY.md).

## Toolchain and complete build

| Input | Verified value |
| --- | --- |
| Solidity | `0.8.30+commit.73712a01` |
| Compiler binary SHA256 | `f3e987dc6ecebd4bd350c48edcbc320b46cf9e3109bd3fc3d88f1acaf4c428f7` |
| Foundry | `1.10.1`, commit `7c15a1dd0ca75f2b4d6d7961ac55aacbe5cf6378` |
| EVM and optimizer | Prague, 200 runs, via IR |
| OpenZeppelin | `cab19933c33c2ad1d4c7a84864a3601dddfd16f3` |
| forge-std | `f3dae6e6ee381f25eb6a246f7da9b85c91a68219` |
| Complete build ID | `7727998fcb7b70c7` |
| Canonical JSON compiler input SHA256 | `7008a3c05f4d4b5b45ec858d30e6fa5b95b4aaed6af5034938db9607d7121c53` |

The clean complete build compiled 183 repository source files in 494.07 seconds. Its compiler input contains five additional Foundry generated deployment helpers. Foundry preprocessing changes three test inputs: `test/market/Integration.t.sol`, `test/market/Modules.t.sol` and `test/market/RepriseMetadata.t.sol`. Every production source input matches its repository file. Compiler source inventory and preprocessing records are part of the release evidence.

The build passed with warnings, principally existing source and test warnings. Local scripts also emitted Foundry source trace parser warnings while their assertions and execution completed successfully. No script or measurement triggered a further compilation after the clean build.

## Local validation

| Check | Result |
| --- | --- |
| Complete nonfork suite | 584 passed, zero failures or skips, 69 suites |
| Canonical Market subset | 123 passed across seven suites |
| Canonical accounting and authority invariant | 128 runs, 8,192 calls, zero handler reverts |
| Fuzz configuration | 1,000 runs |
| Canonical metadata integration | Five tests passed, including 24 real account render checks |
| Reprise reference and mapping regression | Passed in the complete suite |
| Local NFT lifecycle | Passed; acquisition, execution, credit payouts and receipt transfer checked |
| Operation measurements | Passed; cold access measurements and state/accounting assertions checked |
| Production runtime and initcode limits | All deployment contracts fit |
| Account implementation opcode scan | No DELEGATECALL or SELFDESTRUCT outside metadata and PUSH data |
| Scoped Solidity formatting and patch whitespace | Passed |

The seven current suites contain 41 core, 36 module, 15 integration, 16 ledger, five metadata, nine reservation consent and one invariant test. The remaining tests preserve historical regression and shared artwork coverage. Historical mainnet fork tests under `test/fork/` were excluded from the local run and are not canonical integration coverage.

Commands used the local pinned Solidity binary with `--use /path/to/solc-0.8.30 --offline`:

```bash
forge build --force --build-info
CANDIDATE_RUN=1 forge test --no-match-path 'test/fork/*' --summary
forge script script/market/Measure.s.sol:Measure
forge script script/market/LocalLifecycle.s.sol:LocalLifecycle
forge build --sizes
forge test --match-path test/market/RepriseMetadata.t.sol -vv
forge fmt --check contracts examples/market test/market script/market
git diff --check
```

[MEASUREMENTS.md](MEASUREMENTS.md) records current sizes, gas, renderer samples and their limits. The kernel runtime is 15,655 bytes; the Market runtime is 18,409 bytes. Historical and canonical types share some names, so artifacts and scripts are selected by complete source and contract.

## Deployment evidence

The canonical source and all compiled inputs are frozen at commit [`88a84ab66c12b39d7f8225c46c30dfbd6f8c15d6`](https://github.com/ripe0x/market/tree/88a84ab66c12b39d7f8225c46c30dfbd6f8c15d6), tree `312b9c84806ed823774b21e82bb1e4b7b449ae72`. The deployment simulation ran from that exact clean checkout against the complete build recorded above. Later evidence and audit handoff commits change documentation only.

```bash
forge script script/market/Deploy.s.sol:Deploy \
  --sig 'run(address,string)' \
  0x0000000000000000000000000000000000000fee \
  88a84ab66c12b39d7f8225c46c30dfbd6f8c15d6
```

The local run used the pinned compiler with `--offline`, no RPC, no signing account and no broadcast flag. The manifest identifies local chain 31337 and the test fee recipient above. It recorded 21,787,467 gas including the complete deployment graph. All constructor, module, fee, metadata, interface and schema binding readbacks passed.

| Evidence | Result |
| --- | --- |
| [Local simulation and complete manifest](verification/local-deployment.json) | Version `1.0.0`; all binding readbacks passed |
| [Complete build inventory and artifact digests](verification/release-build.json) | Exact compiler inputs, settings, preprocessing, source hashes, ABI hashes and bytecode sizes recorded |
| [Independent address and runtime comparison](verification/runtime-comparison.json) | Eight of eight addresses and eight of eight runtime hashes matched |

The independent comparison selects compiler artifacts by full source and contract. It patches runtime immutable references using compiler AST variable identities, hashes the resulting bytecode with Ethereum Keccak256, and compares the emitted runtime hashes. It separately derives CREATE2 addresses from the pinned factory, `market.actions.1.0.0` salt and complete initcode, plus the relay and implementation constructor CREATE addresses. The core interface ID is `0x0a75cc48`; module, royalty and canonical schema IDs are recorded in the manifest.

These are local predictions and checks, not public deployment or explorer verification. [DEPLOYMENT.md](DEPLOYMENT.md) defines the production release requirements. Previous manifests remain historical and do not predict canonical deployment identities.

## Review and release limits

The implementation and normalized naming comparisons received a separate agent review. These checks and passing tests are evidence about the candidate; they do not establish independent audit closure or certify the system. The [audit handoff](audit-prompts/README.md) identifies the complete frozen snapshot and the clean source revision used by its deployment evidence.

External collection implementations, royalty policies, reservation targets, recipient usability and consumer trust decisions retain the documented assumptions in [SECURITY.md](SECURITY.md). A module runtime hash does not freeze its external dependencies. The generic NFT bid module excludes its bound Market collection; native asks remain the supported market for those live positions.

Public deployment, funded signing, production cutover, source verification and live readbacks have not been performed for this canonical release. The reviewed production fee recipient and deployment configuration remain part of the separate release decision.
