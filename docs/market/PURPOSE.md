# What Market is for

Market gives contracts a way to find, buy and exercise an authorized capability on Ethereum. The benchmark comes from Permanent Collection. Given a Punk ID, its contract could check the traits it needed, read the Punk's current ask, apply its own price limit and buy directly. Market extends that interaction to a future state change. An application can acquire an escrowed NFT, a slot in a reserved mint, an artwork modification or a permission granted to a particular account. It can use the right immediately or hold and transfer it according to the commitment. [Public framing and design alignment](INTERNAL-REVIEW.md#alignment-with-the-posted-tweet)

## What an integrating contract should be able to do

Start with the subject the application cares about, such as a collection and token ID, a resource key, or an operation on a trusted target. Find the relevant record and current offer from contract state. Verify the Market generation, account kind, supported module, scope and backing. Read the purchase price, exercise terms, deadlines and limits. Acquire or fill under those bounds, then verify the application-level outcome before the transaction succeeds. The reference switchboard consumer performs this journey from a resource key and checks the target change atomically. D11 requires useful discovery and typed reads for each shipped module. D12 leaves universal search and best-price routing outside the core. [Independent consumer](../../examples/market/ReservedSwitchConsumer.sol) · [R27](../../OWNER-REQUIREMENTS.md#v2-implementation-direction-2026-12-08) · [Discovery and release scope](SPEC.md#12-onchain-discovery)

## What Market makes durable

| Object | What the holder or participant gets |
| --- | --- |
| Unique position | One transferable ERC1155 unit for a particular committed account. The module defines its use conditions and whether successful exercise ends the right. |
| Quantity series | A stable account for a fixed supply of equivalent units, with separate holder balances, partial fills and committed use or reserve-claim rules. |
| Ordinary funded offer | A commitment with a fixed maker and recipient. A qualifying counterparty can fill it. Its completed receipt records history. |
| Completed receipt | Historical ownership whose transfer leaves prior proceeds, credits and recovery entitlements with their designated parties. |

The record's address is stable. A committed operation can make its target call from the record itself, a scoped executor or an explicitly consenting wallet. When these are different roles, identify who owns the position, who can exercise it, who pays and who receives the result. The target must actually grant the necessary authority. Core provenance proves how a record was created. Application code should also verify the target, grant and result it depends on. [Specification](SPEC.md#2-terms-and-identities) · [Quantities](QUANTITIES.md) · [Execution profiles](EXECUTION-PROFILES.md) · [Ordinary and transferable offers](OFFERS.md)

## What the design protects

The core is immutable, asset-agnostic and fee-free, with permissionless creation of compatible modules and no privileged module-admission step. Open creation leaves target permissions in the target's control. Fixed phases and segregated accounting preserve protected reserves, committed recovery rules and already allocated credits. Native asks can trade ERC1155 ownership without collection-wide approval. An external operator approval can transfer any covered ID, including the valuable unique fee rights. [Core authority and recovery](SECURITY.md) · [Standards and approvals](STANDARDS.md)

Market's own Income and Rate permissions exercise the same model. Both are transferable, perpetual, supply-one rights. Income claims ETH designated for its fixed receiving account. Rate sets only the future NFT-module fee default, between zero and 100 basis points. Existing commitments retain their accepted fee terms. These permissions demonstrate a market in real authority while keeping the general core independent of that revenue policy. [Fee rights](FEE_RIGHTS.md)

## Which generation embodies this purpose

The December 7 deployment is historical. The December 8 rebuild made contract-first discovery, immutable rules and separate financial entitlements central. The December 9 decisions separated ordinary offers from transferable positions and represented fee permissions as native rights. The December 10 design adopted ERC1155 for unique positions and native quantity trading, made the execution and beneficiary roles explicit, and kept ERC7513's verification and accessibility lifecycle outside the core. R41 calls for a fresh deployment of the accepted graph. [Owner requirements R27–R41](../../OWNER-REQUIREMENTS.md#v2-implementation-direction-2026-12-08) · [Decision history](../DECISIONS.md)

Local tests demonstrate the complete contract-first journey for selected profiles. Known-record quantity purchases and exercises work in local tests. Some shipped profiles still require a caller to bring a series, account or seller address, and a price quote alone does not establish present execution authority. These distinctions set the launch acceptance criteria. [Current architecture and readiness review](reviews/2026-12-10-erc1155/release-readiness.md)

## Things that don't make sense

- An onchain market should let a contract begin with its subject. Some current quantity and profiled paths still begin after an external party has supplied a key.
- A buyer can acquire a profiled position whose target grant is missing or exhausted. Ownership, active status and exercise readiness need distinct reads and language.
