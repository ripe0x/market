# Execution authority and target identity

The implemented ERC1155 design separates what is owned from who submits the execution and which address the target sees. New compatible modules remain permissionless to create. Their operations still require real authority over the resources they affect.

## Roles

| Role | Meaning |
| --- | --- |
| Holder | Owner of the unique position or selected quantity balance |
| Actor | Actual caller invoking execution |
| Payer | Direct native caller supplying the invocation's ETH; not a claim about the transaction gas payer or an upstream wallet owner |
| Beneficiary | Requested output destination, constrained by the bound module's policy |
| Market account | Stable commitment, native trading, settlement and custody address |
| Target caller | Address making the final ordinary target call |

OwnerOnly is a kernel check. A module cannot authorize a different caller to use a holder controlled position through that native path. ModuleControlled explicitly allows a counterparty to satisfy committed conditions without buying the position first. It is useful for publicly fulfillable positions and must not silently replace exclusive holder control.

ERC1155 operator approval is transfer authority, not direct exercise permission. A transfer operator can nevertheless transfer the token to itself and become its holder. The protocol does not portray broad transfer approval as harmless.

Unique `executeTo(beneficiary,input)` and the common `buyUnitsAndExecute` preserve the requested beneficiary in authenticated context. The retained unique `execute(bytes)` and `buyAndExecute` methods request the actual actor as beneficiary. Existing NFT, reservation and income module input formats retain their declared recipient and recovery semantics. A consumer must use that module's typed policy; a generic context field does not prove that arbitrary code delivered a particular result. `ProfiledAction` explicitly enforces its authenticated beneficiary and verifies the target's result.

Quantity `execute(holder, quantity, beneficiary, input)` carries the selected balance and complete execution context. A zero requested beneficiary resolves to the holder; unique `executeTo` rejects zero. OwnerOnly checks the selected holder. A public fulfillment module must authenticate consumption of that holder's units and constrain output choices to its committed conditions. Both direct kernels record the actual caller as actor and payer, with no universal signature delegation or independent payer parameter. These transient fields clear after the invocation. For consumable quantities, the historical use receipt belongs to the consumed holder even when the output beneficiary differs.

## Three concrete profiles

`ProfiledAction` implements a narrow typed operation with immutable target, operation identifier, exact exercise value, maximum choice, completion policy and execution identity. It supports unique positions. Quantity modules can use the same architectural choices but are not automatically supported by this particular wallet example.

| Profile | Final target caller | Entitlement check |
| --- | --- | --- |
| Account | The stable ActionAccount | Native holder authority and a target grant for this account and caller |
| SharedExecutor | A fixed executor created with ProfiledAction | Genuine active callback plus a target grant for the specific account, operation and actual executor |
| HolderWallet | The current holder's supported wallet | Wallet owner consent for this invocation, local module authorization and a separate target grant for that account and wallet |

The target grant is specific to `(account, operation, executor)`. Merely authorizing a shared executor address would let independently created action recipes compete for the same scarce permission. The implemented target instead checks the native account context and consumes that account's own fixed grant.

Each grant is issued once by the controller of that target resource. Its capacity, price and maximum choice are fixed. Remaining capacity only decreases. Capacity is per account, operation and executor; this example does not impose a global cap on all grants. A new compatible action type needs no protocol approval; a new right to somebody else's resource still needs that resource's authorization. The resource controller is not a Market admission administrator.

Target counts and records are scoped by native account, operation and actual executor. The result hash additionally binds the beneficiary, choice, sequence, value, target and chain. `ProfiledAction` checks the returned value and the target's recorded result after execution. This establishes the concrete example's outcome without claiming that every arbitrary module or dishonest target is certified.

The resource controller can withdraw earned exercise payments from its own target through `withdrawRevenue(recipient, amount)`. This narrowly transfers ETH with empty calldata. It cannot change a grant or execution record, and a rejected payment reverts. The target holds no native Market credits or refund reserves.

Activation of a typed profile records its operation terms. It does not by itself reserve target capacity. That target grant is established separately. The mint quantity example differs: its activation reserves aggregate inventory atomically, as described in [QUANTITIES.md](QUANTITIES.md).

## Supported wallet

`ScopedActionWallet` is a concrete integration for the typed HolderWallet profile. It is a deliberately limited example, with an immutable owner and Market. It is not a claim of ERC7579 conformance or compatibility with every smart wallet.

The owner explicitly authorizes a module locally, then initiates each invocation. The wallet records transient authorization for the account, module, ownership epoch, exact input, beneficiary and value. Its callback verifies that full live context, consumes the one invocation authorization, and makes an ordinary target call. No arbitrary module code is delegated into wallet storage.

Receiving or purchasing an action does not install a module or grant wallet authority. Transferring the position invalidates the old holder's native authority. The new wallet needs its own local consent and any target authorization required for its own address. The previous wallet's balances, approvals and identity do not travel with the token.

The wallet provides native acquisition plus execution, asks, transfers and narrow withdrawal methods. Native purchase refunds and sale credits remain assigned to the wallet after it transfers the position. A completed position's frozen residual entitlement likewise remains with the wallet, which can redirect its own residual through `withdrawAccountUnallocated`. Owner authorized cancellation and module cleanup have explicit methods. There is no general arbitrary target execution or universal recovery for donated assets.

## Permissionless creation and ERC7513

There is no central module approval role, type registration step or verification status required to create compatible Market accounts. Factory records establish where an account came from and authenticate callbacks. Mechanical module code, policy, funding, ownership and lifecycle checks remain necessary.

ERC7513 could be implemented without central administrators or arbitrary delegatecall. Those features in a reference architecture are not universal requirements of the standard. Market deliberately omits its core conformance and verification lifecycle, and instead publishes the native ownership, acquisition, execution, completion and claim interfaces implemented here. The detailed rationale and primary references remain in [STANDARDS.md](STANDARDS.md).

## Review corrections

The internal review added scoped wallet residual recovery and lifecycle exits, replaced shared address capacity with account specific target grants, and supplied a narrow withdrawal path for earned target revenue. The tests check those corrected behaviors, including rejected sibling accounts, transfer to another wallet, fixed grants, receipt transfer, recipient payment failure and unchanged permissions after revenue withdrawal. [INTERNAL-REVIEW.md](INTERNAL-REVIEW.md) and the source bound verification record distinguish these local checks from an external audit or public deployment.
