# Market audit remediation

The subsequent review of the canonical snapshot is tracked in [AUDIT-CLOSURE.md](AUDIT-CLOSURE.md), including the current source corrections, retained boundaries and verification limits. This document preserves the earlier remediation record.

## Scope and disposition

The initial corrections were published at `a69e8380792eb6922eaf85a3700f26b6b8267704` before canonical naming. The current source uses the plain Market contract names under `contracts/` and release identity `1.0.0`. [STATUS.md](STATUS.md) records the current source revision and regenerated evidence; [history](HISTORY.md) preserves the earlier snapshot.

The owner supplied independent Astra economic and architectural review and corrected Daybreak security review reports for snapshot `43e38b72bf512df61396408407c2bb0145fcc877`, then authorized the agreed corrections. This record maps those decisions to the new Market candidate. It is an implementation and verification record, not an independent audit conclusion.

| Report item | Decision | Implementation |
| --- | --- | --- |
| Astra 1: generic bids cannot express a live position's remaining economic value | Narrow the initial module | `NFTBidAction` rejects its bound Market's entire ownership collection, including completed receipts. External ERC721 bids remain supported. Native asks remain the common action trading path. |
| Astra 2: standalone NFT delivery purchase lacked a current custody check | Require custody in the sale policy | `NFTDeliveryAction.ownershipSalePayouts` performs a bounded ownership read before computing deductions. Both quote and settlement fail if custody is unknown or absent. |
| Astra 3: resource authorization did not establish executor consent | Require both authorizations | The canonical target consumes the executor's approval of the exact request before recording the resource-authorized reservation. Activation submits consent through the account and reserves through the issuer's approved module. |
| Astra 4 and Daybreak beneficiary concern: the canonical relay cannot claim a liability | Reject the known incompatible beneficiary | Core positive credits and fixed recovery admission exclude the relay. First party positive fee configuration and payout quotes enforce the same boundary. |
| Astra 5: descriptions implied live rights after expiry or completion | Make descriptions reflect lifecycle | Rendered and fallback metadata share one helper. Completed tokens are historical receipts; unfinalized expired positions are unavailable for transfer and execution. |
| Integration clarity | Correct the current reference and comments | Document when actor context is set, the raw return encoding of reserved execution, repeat cleanup if the same NFT returns, and the exact bid and purchase guarantees. |

The corrected Daybreak report withdrew its renderer right padding claim. No decoder change was made for that withdrawn claim. General recipient usability and external dependency assumptions remain explicit limitations rather than reasons to add an administrator or a universal recovery mechanism.

## Authority and economic decisions

### Payout destinations

All positive account credits use one admission rule: the beneficiary cannot be zero, the paying account or that Market's canonical payout relay. Native sale quotations validate computed deductions and positive seller proceeds under the same rule used by settlement. Zero amount entries create no liability.

The factory rejects the relay as a fixed ETH recovery beneficiary even when creation carries no ETH, because the position could receive capital later. An NFT module with a positive immutable fee rejects zero and the relay during construction. Its cached relay address is derived from the bound immutable Market.

Other action accounts remain valid beneficiaries. The tests cover releasing a protected credit and fixed recovery to another account. This is not a general proof that every contract recipient can manage an ownership token or recover assets; supported custody remains an integration responsibility.

### Reservation consent

`IReservedActionConsent` defines a typed approval for owner, operator, operation hash, deadline and value. `ReservedActionTarget` stores the request hash under the approving executor in the target's own storage. The target matches the actual reserve caller as operator, independently verifies resource authority, and consumes the approval with the successful grant.

Executors can replace or clear pending approval. A failed grant rolls back its changes. The approval does not allow replacing or revoking an existing reservation. The one reservation ever limit, scope exclusivity, perpetual grants, deadline behavior, resource ownership changes and protection against old cleanup clearing a newer scope remain intact.

The helper has no Market dependency. `ReservedAction` uses the ordinary authenticated activation call path to submit the account's consent. The historical reservation helper remains unchanged at its original path.

### Buyer promises

A delivery ownership purchase confirms the configured NFT is currently held by the account. It cannot freeze a collection's subsequent behavior. `buyAndExecute` also requires the actual delivery to succeed atomically.

A general live action can change in ways that token identity and remaining lifetime do not describe. The initial NFT bid module therefore excludes its bound Market collection. This is an explicit release boundary, not a valuation oracle. It does not recognize or certify capability tokens issued by other collections. Future capability bids need criteria appropriate to the backing, remaining uses or target permission being purchased.

### Lifecycle presentation

The shared metadata helper describes active execution as conditional on current account, module and target state. Unfinalized expiry disables transfer and execution. Completed ownership remains transferable as a historical receipt and grants no live authority, earlier credits or frozen recovery rights.

Completed state takes precedence over the former execution deadline. Reprise and Score artwork source, address mappings and original handoffs are unchanged. Rendering limits remain outside the economic path.

## ABI and integration changes

| Surface | Required integration update |
| --- | --- |
| `IMarket` | Its interface now includes `payoutRelay()`. Use the current ERC165 ID from the verified manifest. |
| `NFTBidAction.Config` | Remove `minActionTimeLeft`. The canonical encoding uses schema `market.nft-bid.config.1`. |
| Reserved targets | Implement the executor consent extension in addition to the reservation execution interface. The action config encoding itself is unchanged. |
| Native delivery sale policy | An unavailable or noncustodial ownership read makes quotation and purchase unavailable. |
| Metadata | Descriptions vary with lifecycle; status names and artwork identity remain consistent. |

The obsolete special royalty gas allowance for live action bidding was removed. Supported NFT collection reads use 200,000 gas; Market's separate module royalty advertisement retains its 500,000 allowance.

## Canonical release identity

The owner confirmed that this deployment is Market's first canonical release. Public contracts use names such as `Market` and `ActionAccount`, and release and interface versions are `1.0.0`. The current implementation is under `contracts/`, with scripts, tests and examples under their `market/` paths.

A normalized source comparison found the declared path, identifier, version and domain changes in this naming pass. The copied reservation interface also uses current canonical documentation. Schema, commitment and offer identifiers, candidate scope keys and deployment identities change accordingly. The artwork mapping stays unchanged, while artwork for new account addresses may differ because its input address changes. Fresh compiler inputs, measurements, addresses and runtime hashes are required for the canonical snapshot.

## Verification and independent closure

The focused suites were run before and after the changes with the pinned Foundry 1.10.1 and Solidity 0.8.30 toolchain. New checks exercise beneficiary admission, ordinary payments to another account, exact consent and resource authority, consent consumption and rollback, current custody, atomic delivery, the declared bid scope, returned NFT cleanup and decoded lifecycle metadata.

A separate reader reviewed the remediation diff without editing it. The review found no blocking source issue and confirmed that the changes remain within their declared boundaries. This is agent-assisted review, not a new independent audit certification.

[STATUS.md](STATUS.md) records the final candidate test results, build evidence and local simulation. [MEASUREMENTS.md](MEASUREMENTS.md) records current sizes and gas. [The audit handoff](audit-prompts/README.md) identifies the exact snapshot for independent closure and optional fresh reviews.

Independent reviewers should assess the final snapshot and distinguish implemented fixes, accepted design boundaries and properties still depending on external collections or targets. Public deployment requires the separate release decision and readbacks described in [DEPLOYMENT.md](DEPLOYMENT.md).
