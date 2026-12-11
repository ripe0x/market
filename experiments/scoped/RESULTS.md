# Comparative simplification results

Recommendation: adopt both alternatives, subject to normal implementation review and release qualification. Keep the current automatic issuer nonce; do not add a caller-selected salt. No canonical candidate modification, public deployment, signed transaction or release approval in this research pass.

## Reproducible evidence

- Baseline candidate: e2edf076e7de0e889403052580b4a0ee572dcf5c.
- First comparison: c84e5d470e3d9bec1f2f5b73e9463813ab6f3fb7; [workflow run 48776150340](https://github.com/ripe0x/market/actions/runs/48776150340), all four variants passed. Each ran 49 scoped tests, 8,192 standard and 128,000 deep invariant handler calls without unexpected revert, two historical NFT fork tests, and four isolated benchmarks. Toolchain matches qualified baseline (Solidity 0.8.30, Foundry 1.10.1, pinned OpenZeppelin/forge-std).
- Follow-up: 2ed2ecdfee196ab7b493cc934d6ee8e6497b2d18; [workflow run 48776702901](https://github.com/ripe0x/market/actions/runs/48776702901). Observed job state when writing: compare (immutable): completed (success); compare (uncapped): completed (success); compare (combined): completed (success); compare (baseline): completed (success). Confirmed baseline, uncapped-only and combined jobs each pass 51 scoped tests, both fork tests, standard/deep invariant runs (zero unexpected reverts) and isolated benchmarks. Combined code is the same variant implementation as the first run; the follow-up changes tests only.

Each job materializes source alternatives in a disposable checkout via apply.py, with the diff and source hashes retained in its evidence artifact. The actual canonical contracts in the experiment branch remain the baseline; alternate immutable source is in this directory. Measurements below come from run 1's BENCH logs, matched Foundry calls, also repeated in isolated benchmark pass. They are not actual signed transaction receipts or final mainnet costs.

| Benchmark (gas) | Baseline | Immutable only | Uncapped only | Combined | Combined vs baseline |
| --- | ---: | ---: | ---: | ---: | ---: |
| simple.create | 443722 | 384120 | 442864 | 377160 | -15.0% |
| simple.spec | 44153 | 13322 | 43996 | 13123 | -70.3% |
| simple.ask | 284713 | 284267 | 284713 | 284069 | -0.2% |
| simple.quote | 52966 | 56436 | 52966 | 56138 | 6.0% |
| simple.buy | 234333 | 241495 | 234310 | 241075 | 2.9% |
| simple.execute | 158517 | 134438 | 158034 | 133701 | -15.7% |
| simple.executeAgain | 141411 | 117332 | 140928 | 116595 | -17.5% |
| quantity.createAndAsk | 864508 | 660350 | 863373 | 652915 | -24.5% |
| quantity.buyAndExecute | 488480 | 473380 | 488003 | 472242 | -3.3% |
| quantity.claimReceipt | 130221 | 130221 | 130221 | 130221 | 0.0% |
| quantity.cancel | 196014 | 159576 | 195782 | 159125 | -18.8% |
| nft.list | 998412 | 810591 | 996601 | 802124 | -19.7% |
| nft.discovery | 84819 | 39369 | 84660 | 39068 | -53.9% |
| nft.quote | 155603 | 119110 | 155250 | 118373 | -23.9% |
| nft.buyAndExecute | 642897 | 622491 | 641713 | 620476 | -3.5% |
| max.create | 1141251 | 618860 | 1140383 | 611895 | -46.4% |
| max.spec | 118922 | 19834 | 118764 | 19633 | -83.5% |
| max.backed | 21670 | 19791 | 21669 | 19690 | -9.1% |

| Deployed runtime bytes | Baseline | Immutable only | Uncapped only | Combined |
| --- | ---: | ---: | ---: | ---: |
| Market | 22423 | 22617 | 22338 | 22532 |
| Action implementation | 9668 | 8727 | 10125 | 7882 |
| Simple clone | 45 | 845 | 45 | 813 |
| Quantity clone | 45 | 1037 | 45 | 1005 |
| NFT clone | 45 | 1101 | 45 | 1069 |
| Maximum tested clone | 45 | 1869 | 45 | 1837 |

Combined Market headroom under EIP170: 2044 bytes. All variants compile within runtime/initcode limits in forge build --sizes.

## Why adopt immutable configuration

The factory commits the issuer, original chain ID and ordinary ABI-encoded Spec in clone runtime bytes using the existing pinned Clones library. Factory still validates before mint, checks exact msg.value and preserves the listed/unlisted CREATE2 salt domain and nonce. No caller-selected salt, custom compression or local configuration storage. The mutating initializer is replaced by a non-writing creation validation entry point. Existing spec, issuer and commitment reads stay available. Test proves zero writes to clone storage at creation, original chain-bound commitment unchanged after chain ID change, and identical decoded terms. Follow-up verifies no writes during execution and unchanged runtime hash.

Full configuration reads and creation save substantially; the simple purchase and quote cost slightly more, and per-account deployed code grows. These measurements justify standard ABI encoding rather than more custom packing. Immutable arguments are public code data, not confidential. Only factory provenance establishes canonical status; external clones must not be regarded as Market actions simply because they decode. Original external target trust boundaries remain.

## Why remove target gas cap

Removing the Spec gasLimit field and forwarding normal available gas removes an artificial workload ceiling. No change to target, selector, words, holder, amount, quantity, reserve accounting, code identity or lock checks. Preserve bounded returndata and the existing separate bounded policy/metadata calls; the optional NFT issuer helper retains its explicit external call limits.

A synthetic legitimate 100-record storage workload requiring more than the old two-million-gas cap succeeds in the uncapped variants with a sufficient caller budget; insufficient gas reverts with unit and reserve balances unchanged. Follow-up compares a simple reusable operation at an explicit 250,000-gas nested call allowance: baseline rejects, uncapped succeeds. With a required policy, both reject that allowance and succeed at the larger tested allowance. These are not estimates of the minimum transaction gas limit. Gas-sensitive external semantics are still an issuer/buyer concern; policy verification or final accounting failure reverts the entire transaction. EIP150 forwarding is not a guarantee of enough gas to finish all required subsequent work. Removing the target cap does not eliminate the need for policy gas headroom.

## Before adoption / release

Materialize the combined change as ordinary reviewed source, with the remaining independently approved reductions separately. Requalify the final code. Adapt the private signed deployment readback: immutable-argument clones are not 45-byte-only EIP1167 runtimes; compare the fixed implementation binding and exact appended configuration. Check canonical provenance, direct implementation rejection, full maximum configuration, malformed configuration, pre-grant and listed-address identity, callback/rollback and exact backing behavior. Update integration documentation and ABI and signed local lifecycle scripts for removed gasLimit; preserve original creation chain ID commitment. Re-run original Reprise golden artwork suite, signed private deployment and lifecycle, and independent security review before any public deployment. The comparative runs did not execute those signed lifecycle or golden-image jobs, and are neither a formal proof nor an independent audit.

The recommended combined alternative is supported by two executed full EVM qualifications, historical NFT fork tests, and matched measurements, not a claim of airtight security.
