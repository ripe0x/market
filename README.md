# Market

Market is an onchain marketplace for authorized contract actions. Each action has an isolated account, readable terms and an ownership token. Its holder can list that position for ETH, and another contract can discover it, acquire it and execute the underlying operation in one transaction.

An action can deliver an NFT, purchase an NFT with committed capital, or exercise a permission reserved by another contract. The account and trading rules are shared. A bound module defines the actual operation and its validation rules.

**This is the first canonical Market release candidate, `1.0.0`.** Independent model review reports informed the implementation and its corrections. The [finding closure record](docs/market/AUDIT-CLOSURE.md) maps the current corrections and accepted boundaries. Current verification is recorded in [STATUS.md](docs/market/STATUS.md); the [architecture reference](docs/market/README.md) and [specification](docs/market/SPEC.md) describe the system. The canonical release has not been publicly deployed. Earlier experiments and their deployment records remain [historical](docs/market/HISTORY.md).

## What this version provides

1. **Readable commitments.** Every account exposes its issuer, module and code hash, complete configuration, activation terms, deadline, execution access, cancellation policy and ETH recovery policy. Core structural reads do not call a renderer or arbitrary module.
2. **Native ownership offers.** Every live action can have one fixed ETH ask. The account exposes its seller, price, seller constraints, expiry and versioned offer identity. Offers invalidate on ownership changes, execution and closure.
3. **Atomic acquisition and execution.** `buy` acquires the position for its caller. `buyAndExecute` acquires it and dispatches the operation with that same actor. Acquisition price, execution value and refund credit are separate amounts.
4. **Protected payments.** Settlement records credits. Modules can spend only capital remaining after credits and any reserved purchase budget. Beneficiaries withdraw through an immutable payout relay, independently of later ownership.
5. **Useful onchain discovery.** NFT delivery uses authoritative token custody. Reserved operations use the target's scope mapping. Funded bids expose bounded candidate pages. These paths need no offchain order payload or event scan.
6. **Fixed rules with explicit new versions.** The core has no administrator, upgrade pointer, fee switch or mutable metadata source. New modules get new addresses. Changes to common rules get a new core and ownership collection.

## Contracts

| Component | Role |
| --- | --- |
| `Market` | Factory, canonical account membership and ERC721 ownership ledger |
| `ActionAccount` | Fixed clone implementation; lifecycle, native asks, acquisition, execution, credits and recovery |
| `PayoutRelay` | Forwards exactly the current withdrawal amount, with empty calldata |
| `NFTDeliveryAction` | Escrows and delivers one issuer owned NFT; native sale policy applies NFT fees and royalties |
| `NFTBidAction` | Purchases matching NFTs from authenticated executing sellers using available capital |
| `ReservedAction` | Exercises a committed operation through a target enforced reservation |
| `ActionsRenderer` | Immutable canonical metadata with address-derived artwork; the Market deployment binds Reprise |

The core charges **no protocol fee**. The default NFT modules have an immutable **100 basis point trading fee**, capped at 100 basis points by their constructors. NFT delivery charges that fee on native ownership purchase; an NFT bid charges it on a fill. Ownership resale of a bid or reserved action has no module deduction. Required NFT royalties use strict bounded queries, capped by the amount remaining after the NFT fee. These are module terms, not a generic charge on every action.

## Build and test

Dependencies are pinned submodules. The candidate is verified with Solidity 0.8.30, Prague EVM, optimizer 200 and via IR. Use Foundry 1.10.1 for the recorded test environment.

```bash
git submodule update --init --recursive
forge build --sizes
forge test --match-path 'test/market/*.t.sol'
CANDIDATE_RUN=1 forge test --no-match-path 'test/fork/*'
forge script script/market/LocalLifecycle.s.sol:LocalLifecycle
```

The final command simulates locally. Public deployment requires a separate decision and the documented signer and readback process. See [Market deployment](docs/market/DEPLOYMENT.md). Historical fork tests remain in `test/fork`; they exercise the previous generation.

## Source layout

| Path | Contents |
| --- | --- |
| `contracts`, `contracts/actions` | Market core, interfaces and first party modules |
| `contracts/metadata`, `contracts/reservations` | Immutable metadata, executor consent, reservation bookkeeping and discovery |
| `examples/market`, `test/market` | A non-NFT resource and independent consumer, kernel tests and integration coverage |
| `script/market`, `docs/market` | Market deployment and lifecycle scripts, specification and verification evidence |
| `src/`, `actions/`, `reservations/`, older periphery and tests | Historical experiments and regression coverage; excluded from the canonical deployment graph |
| `scores/`, `docs/actions-scores-handoff/` | Existing approved artwork; the source handoff is unchanged |
| `reprise/`, `periphery/RepriseRenderer.sol` | Neutral Reprise mapping, matching reference and previews; the original handoff is unchanged |

Completed ownership tokens remain transferable receipts. Their new owners gain no live execution authority, old credits or frozen recovery entitlement. Cancellation and finalized expiry burn the token while keeping account commitments and withdrawals inspectable.

## License

MIT. See [LICENSE](LICENSE).
