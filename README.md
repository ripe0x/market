# Market

Market is an onchain marketplace for authorized contract actions. A transferable right gives its holder access to a committed operation. A funded offer pays someone who satisfies its conditions. Both have isolated accounts, readable terms and onchain settlement.

An action can deliver an NFT, exercise a permission reserved by another contract, collect assigned module income, or set the bounded fee offered to future NFT accounts. An ordinary NFT bid commits capital to buying matching tokens for a fixed recipient. The bound module defines the operation and its validation rules. Contracts can discover supported opportunities, read their terms, and transact directly.

**This is the first canonical Market release candidate, `1.0.0`.** The candidate includes the authorized addition of native NFT fee rights and activation fee commitments. Earlier reports retain their named snapshots and do not establish review coverage for these changes. Current verification and remaining deployment boundaries are recorded in [STATUS.md](docs/market/STATUS.md); the [architecture reference](docs/market/README.md), [specification](docs/market/SPEC.md), [offer semantics](docs/market/OFFERS.md) and [fee rights reference](docs/market/FEE_RIGHTS.md) describe the system. The canonical release has not been publicly deployed. Earlier experiments and their deployment records remain [historical](docs/market/HISTORY.md).

## What this version provides

1. **Readable commitments.** Every account exposes its issuer, module and code hash, complete configuration, activation terms and deadline. Rights additionally expose execution, cancellation and recovery policy. Ordinary offers expose an immutable maker and recipient. Core structural reads do not call a renderer or arbitrary module.
2. **Native ownership offers.** Every live right can have one fixed ETH ask. The account exposes its seller, price, seller constraints, expiry and versioned offer identity. Offers invalidate on ownership changes, execution and closure.
3. **Atomic acquisition and execution.** `buy` acquires the position for its caller. `buyAndExecute` acquires it and dispatches the operation with that same actor. Acquisition price, execution value and refund credit are separate amounts.
4. **Protected payments.** Settlement records credits. Modules can spend only capital remaining after credits and any reserved purchase budget. Beneficiaries withdraw through an immutable payout relay, independently of later ownership.
5. **Useful onchain discovery.** NFT delivery uses authoritative token custody. Reserved operations use the target's scope mapping. Funded bids expose bounded candidate pages. These paths need no offchain order payload or event scan.
6. **Fixed rules with explicit new versions.** The core has no administrator, upgrade pointer, fee switch or mutable metadata source. New modules get new addresses. Changes to common rules get a new core and ownership collection.
7. **Ordinary funded offers.** A maker can create, fund and cancel an offer without managing a live ownership NFT. Counterparties fill through the committed module. Completion mints one historical receipt to the maker; its transfer never moves capital or payment claims.
8. **Native module permissions.** The income and rate permissions of the default NFT modules are ordinary Market rights. Their holders can list, sell and exercise them through the same account APIs as other rights. The rate permission changes only the default offered to new accounts; every existing account retains its accepted fee terms.

## Contracts

| Component | Role |
| --- | --- |
| `Market` | Factories, separate right and offer provenance, and ERC721 rights and receipt ledger |
| `ActionAccount` | Fixed clone implementation; lifecycle, native asks, acquisition, execution, credits and recovery |
| `OfferAccount` | Fixed maker and recipient; fills, cancellation, credits and maker recovery |
| `PayoutRelay` | Forwards exactly the current withdrawal amount, with empty calldata |
| `NFTDeliveryAction` | Escrows and delivers one issuer owned NFT; native sale policy applies NFT fees and royalties |
| `NFTBidOffer` | Default funded bid; purchases matching NFTs from authenticated sellers for the fixed recipient |
| `NFTBidAction` | Optional transferable bid position; its holder controls future deliveries and terminal capital |
| `NFTFeeRights` | Two ordinary rights: collecting assigned income and setting the bounded default for future NFT activations |
| `ReservedAction` | Exercises a committed operation through a target enforced reservation |
| `ActionsRenderer` | Immutable canonical metadata with address-derived artwork; the Market deployment binds Reprise |

The core charges **no protocol fee**. The canonical NFT fee policy starts at **100 basis points** and gives the Rate NFT holder authority to set the default for future activations anywhere from zero through 100. A creator supplies the exact accepted rate as `expectedFeeBps`; activation records that rate and the fixed income account once. Existing accounts retain those terms for their entire lifetime, including partial fills and later ownership sales. NFT delivery charges its committed fee on native ownership purchase; an NFT bid charges it on a fill. Ownership resale of a bid position, reserved action or fee right has no module deduction. Required NFT royalties use strict bounded queries, capped by the amount remaining after the committed NFT fee.

The Income NFT holder can collect credits assigned to its fixed account and allocate the resulting available capital to a beneficiary. Pending and future income follows the right, while credits already allocated to a beneficiary remain theirs. Neither trading volume nor future income is guaranteed: the Rate NFT holder may set future fees to zero, and other modules can offer different economics on the same permissionless core. See [FEE_RIGHTS.md](docs/market/FEE_RIGHTS.md) for the precise authority and collection boundaries.

## Build and test

Dependencies are pinned submodules. The build configuration uses Solidity 0.8.30, Prague EVM, optimizer 200 and via IR. Use Foundry 1.10.1 for the recorded test environment.

```bash
git submodule update --init --recursive
forge build --sizes --no-dynamic-test-linking
forge test --no-dynamic-test-linking --match-path 'test/market/*.t.sol'
CANDIDATE_RUN=1 forge test --no-dynamic-test-linking --no-match-path 'test/fork/*'
forge script script/market/LocalLifecycle.s.sol:LocalLifecycle --no-dynamic-test-linking
```

The final command simulates locally. Public deployment requires a separate decision and the documented signer and readback process. See [Market deployment](docs/market/DEPLOYMENT.md). Historical fork tests remain in `test/fork`; they exercise the previous generation.

## Source layout

| Path | Contents |
| --- | --- |
| `contracts`, `contracts/actions`, `contracts/offers` | Market core, right modules and ordinary offer modules |
| `contracts/interfaces`, `contracts/nft` | Public integration interfaces and shared NFT economic rules |
| `contracts/metadata`, `contracts/reservations` | Immutable metadata, executor consent, reservation bookkeeping and discovery |
| `examples/market`, `test/market` | A non-NFT resource and independent consumer, kernel tests and integration coverage |
| `script/market`, `docs/market` | Market deployment and lifecycle scripts, specification and verification evidence |
| `src/`, `actions/`, `reservations/`, older periphery and tests | Historical experiments and regression coverage; excluded from the canonical deployment graph |
| `scores/`, `docs/actions-scores-handoff/` | Existing approved artwork; the source handoff is unchanged |
| `reprise/`, `periphery/RepriseRenderer.sol` | Neutral Reprise mapping, matching reference and previews; the original handoff is unchanged |

Completed rights retain their original NFT as a transferable receipt. Ordinary offers mint a receipt only on completion. A receipt's new owner gains no live execution authority, old credits or recovery entitlement. Cancellation and finalized expiry burn a right's token; an ordinary offer has no token to burn. Both keep their commitments and withdrawals inspectable.

## License

MIT. See [LICENSE](LICENSE).
