# Market

Market creates and trades ownable, committed onchain operations. Each action has one isolated address, an immutable scoped invocation encoded in its account bytecode and a fixed supply of unique or interchangeable permission units. Holders can trade or exercise those units. Contracts can discover supported resources, read native asks and bids, and settle without offchain order payloads.

**Replacement review branch, not a public deployment release.** This branch's active candidate lives in [contracts/scoped](contracts/scoped). The previous generation's sources, docs and scripts remain for comparison. Their release evidence and deployment tooling must not be used as evidence or instructions for this candidate.

## Read first

- [Approved architecture decisions](docs/market/scoped-actions/DECISIONS.md)
- [Integration and actual API reference](docs/market/scoped-actions/API.md)
- [Qualification history and release gates](docs/market/scoped-actions/STATUS.md)
- [Independent review instructions](docs/market/scoped-actions/AUDIT.md)

## Components

| Component | Responsibility |
| --- | --- |
| Market | ERC1155, provenance, initial issuance, native asks and funded bids, settlement and authorization |
| Action | One immutable invocation from an isolated address, exact ETH funding and native reserve recovery, no writable configuration |
| Payments | Settled ETH deposits and withdrawals only; no access to bid escrow or action backing |
| NFTPolicy | Optional read-only custody/royalty/fee policy, never execution authority |
| NFTListings | Optional exact owner-authorized NFT deposit and initial listing helper |
| FeePolicy | Ordinary Income and Rate actions; future NFT fee capped at 1% |
| ScopedMetadata and RepriseRenderer | Bounded metadata and approved address-derived artwork, independent of execution |

One action primitive for supply one or many, consumable or reusable. Only existing native action IDs trade. Independent bids preserve lower liquidity. Stable order IDs survive partial fills. No committed execution gas ceiling or caller-selected creation salt. No separate series/offer kernel, privileged modules or open calls. Market's own Income and Rate are ordinary scoped actions.

The active contract is `contracts/scoped/Market.sol:Market`; the root `contracts/Market.sol` and its scripts are historical. Always use a fully qualified artifact path. The previous candidate is preserved at [7975940](https://github.com/ripe0x/market/tree/7975940bc56bb6c048991c9a6962cb9b7ab681e8) on codex/market-native-fee-rights. Do not run its deployment scripts for the replacement.

## Qualification

The replacement workflow is [.github/workflows/scoped-market.yml](.github/workflows/scoped-market.yml). It compiles scoped contracts, runs focused and invariant tests, pinned historical NFT fork cases, Reprise golden fixtures and private Anvil qualification. The scripts under script/scoped are local-chain-only. No public signing or deployment is authorized.

Run the current scoped tests with the repository's pinned Solidity and Foundry configuration. For production cutover the canonical source-qualified artifact `contracts/scoped/Market.sol:Market`, release ABI, production signer configuration and exact deployment artifacts must be frozen and independently reviewed.
