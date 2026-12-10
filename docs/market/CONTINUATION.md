# Market continuation record

December 9, 2026

**Historical record for the ERC721 checkpoint.** The ERC1155 implementation and fresh deployment direction supersede the architecture and remaining work below. See [current status](STATUS.md) and [owner review](reviews/2026-12-10-erc1155/owner-review.md).

This record continues the conversation titled **Write Market Tweet**. The latest implementation and original worktree were recovered directly. This record captures the operative decisions, exact source and remaining work; it does not claim to reproduce every message of the original transcript.

## December 9 source

| Item | Value |
| --- | --- |
| Repository | `ripe0x/market` |
| Branch | `codex/market-native-fee-rights` |
| Published implementation commit | `cd285bd99e5b248246a61783df9bbe0ff0d9ec08` |
| Original local implementation commit | `1ea401ff58dfb1fa558adeac7a24e1bf470f9fab` |
| Implementation tree | `623e181af53a5ffca1a2c8098612205a683bcc34` |
| Preceding rights and offers head | `cfd1bdc10f188a8b47be823570a73ff2778b020e` |
| Original worktree | `/workspace/scratch/246ae0077e80/market-native-fee-rights` |
| Release name | Market `1.0.0`, the first canonical release |

The fee permission implementation was already committed when recovered. The continuation changed documentation and preserved fresh validation and independent review evidence. It did not change production Solidity, tests, deployment scripts, pinned dependencies or compiler settings.

The remote state has the older `main`, draft PR #29 for the immutable canonical system, and draft PR #31 for the rights and offers separation. The fee permission branch was local with no upstream when recovered and has now been published to GitHub. Implementation publication `cd285bd99e5b248246a61783df9bbe0ff0d9ec08` and evidence publication `071742ac06dcee575365701bacfdc10b0e1df505` have exactly the same file trees as the corresponding original local commits. The [publication record](verification/native-fee-rights/PUBLICATION.md) preserves the mapping and original commit bundle. None of these observations establishes a public deployment.

## Governing product decisions

1. Market began from the useful experience of interacting directly with the CryptoPunks market while building Permanent Collection. Supported opportunities should be discoverable, inspectable and executable by another contract using onchain state.
2. A right is an owned entitlement to a defined operation. Its holder can acquire, retain, transfer, sell or exercise it. Buying does not inherently execute it; atomic acquisition and execution is also supported.
3. An ordinary funded offer is a separate economic object. A qualifying seller can fulfill a bid without acquiring the bidder's position. Default offers have fixed makers and recipients and no live ownership NFT.
4. A transferable bid position remains an explicit optional module. It is not mandatory for ordinary bids.
5. Individualized rights use ERC721. A committed operation can allow one, repeated or staged uses. Completed rights retain the original token as a receipt. Completed ordinary offers mint one receipt to the maker. Receipt ownership does not reassign previous credits or recovery claims.
6. ERC1155 quantity profiles and ERC7513 integration remain optional future scope. The earlier consumable only ERC1155 recommendation was superseded.
7. The core remains immutable, permissionless and fee free. Modules and targets define their own operation economics. The canonical NFT modules initially charge 100 basis points, with the latest Rate permission described below.
8. Existing commitments remain fixed. New modules or cores require new deployments and voluntary adoption. The current artwork uses the approved Reprise renderer through immutable bindings. Earlier suggestions of a renderer installation or freeze permission are not part of this candidate.

## Last permission discussion

The user asked that Market embody its own tradable permissions, approved implementing fee income rights, and explicitly included changing the fee percentage. The selected implementation gives those two permissions to ordinary native Market rights.

Both NFTs mint once during deployment setup. The policy constructor fixes their initial owners; its one time initialization creates both action accounts and mints directly to those owners. Any caller can submit initialization, but cannot choose the owners or issue additional roles. The deployment script initializes them before deploying the NFT trading modules. They start unlisted. Their holders decide later whether to retain, transfer, list or sell them.

The Income NFT controls collection of credits assigned to a permanently bound income account. Pending source credits, unallocated ETH in that account and future assigned income follow its current owner. Previously allocated beneficiary claims, sale proceeds and acquisition refunds remain independently owed to their beneficiaries.

The Rate NFT controls a default between zero and 100 basis points for newly activated NFT trading accounts. Creation requires exact `expectedFeeBps` consent. Existing accounts keep their saved rate and recipient through later resales, remaining fills and additional funding. Selecting zero for new accounts does not remove fees still due under existing commitments.

Both permissions remain active after use. They have no cancellation, expiry or ordinary completion. Owning one conveys no authority over the other. Their resale has no module deduction. Exercising either clears its existing ask, so selling afterward requires a fresh listing.

The [fee rights reference](FEE_RIGHTS.md) specifies the source list limit, exact ABI, account policy, credit allocation and authority boundaries.

## Other administration

The canonical deployment has no other ongoing protocol administrator. There is no privileged deployer power, pause switch, upgrade mechanism, configurable renderer, module allowlist, blacklist, arbitrary administrative mint, fee recipient setter, fee ceiling setter or general asset rescue.

Ordinary holders, makers and beneficiaries retain permissions over their own rights, offers and claims. A target or custom module can have its own authority model. That external authority is not a global Market administration role.

The repository still contains historical configurable systems, including the old `FeeConfig` and ownership collection. They are excluded from the canonical deployment graph. `refreshMetadata()` only emits a permissionless refresh event and changes no rendering rule.

If the initial owner sells both protocol permission NFTs, it retains no separate authority over those deployed contracts merely because it deployed them. Any credits already allocated to it remain its own claims.

## Validation completed during continuation

The recovered complete build contained 205 compiler sources and succeeded with the pinned compiler. The complete compiler input was checked against the frozen Git source and dependency pins. The continuation reused that build instead of recompiling identical sources. The original build log was recovered, but its exact original shell invocation receipt was not.

Fresh continuation results:

| Check | Result |
| --- | --- |
| Full nonfork regression suite | 643 passed across 75 suites; zero failed or skipped |
| Canonical subset within that run | 182 passed across 13 suites |
| Focused fee suites within that run | 18 fee rights tests and six snapshot tests passed |
| Canonical accounting invariants | Each completed 128 runs and 8,192 calls with zero handler reverts |
| Local lifecycle simulation | Bought and used both permissions; preserved existing rates and claims; withdrawals completed |
| Measurement simulation | Completed with its explicitly documented static fee policy fixture |
| Local deployment simulation | Completed on local chain ID 31337 with two distinct fixture owners |
| Release evidence | 13 artifacts, 12 addresses and 12 bound runtimes matched |
| Exact invocation evidence verification | Passed |
| Review source equivalence | All 20 source review entries and 29 economics review entries matched the implementation commit |

The [validation record](verification/native-fee-rights/validation.json), command receipts, compressed logs and compiler archives preserve those results. The [review index](reviews/2026-12-09-native-fee-rights/README.md) distinguishes source inspection from execution evidence. Neither independent AI source review found a confirmed implementation defect in its inspected scope. No public chain, real assets, signer or broadcast was used. A separate native compiler replay was not repeated.

## Remaining work at that checkpoint

The owner subsequently authorized pushing all commits as work proceeds. OWNER-REQUIREMENTS.md R36 records that standing permission and supersedes R20's separate push gate. Continue publishing project commits without asking again. Merge and public deployment remain separate decisions.

The owner then corrected the proposed deployment sequence: confirm the design and complete another full internal review first. The [renewed internal design review](INTERNAL-REVIEW.md) is now complete and includes the posted tweet, the EIP decisions and the ERC721 versus ERC1155 rationale. Its architecture, correctness and economics passes found no confirmed implementation defect in their declared scope. The recommendation is to retain the current architecture, with lifetime accepted fees and separate Income and Rate ownership explicit for owner confirmation. [STANDARDS.md](STANDARDS.md) records the standards boundary.

Owner design confirmation is the next internal decision. No production, test or deployment script change was made during the review. The [full review index](reviews/2026-12-09-full/README.md) preserves the independent reports, inventories and root adjudication. Do not implement the proposed Sepolia runner or advance public deployment preparation while those design questions remain open.

After design confirmation and review closure, the later release work still includes selecting the exact source and initial Income and Rate holders, preparing the canonical public acceptance runner, and obtaining chain evidence under the existing authorization process. This later sequence is recorded for continuity, not selected as the current task.

Base remains optional and outside the UI. Equal CREATE2 inputs alone do not guarantee equal permission account addresses: those two clones also depend on Market's creation nonce at initialization. Future deployment planning must retain actual account addresses, recipient bindings and runtime comparisons.

Use [STATUS.md](STATUS.md) and [REPRODUCIBILITY.md](REPRODUCIBILITY.md) for the current evidence. Older saved deployment handoffs and architecture reviews name earlier candidates and must not replace the later fee permission decisions or this implementation.
