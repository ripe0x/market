# Market 1.0.0 specification

The [current API reference](API.md) defines the public contract semantics. [DECISIONS.md](DECISIONS.md) records the approved architecture and later simplifications. [Decision reconciliation](scoped-actions/DECISION-RECONCILIATION.md) maps prior requirements, intentional exclusions and completion gates. The [original proposal](scoped-actions/SPEC.md) remains historical and is superseded wherever it differs.

Core invariants: canonical ERC1155 ownership controls use; each isolated Action has an immutable invocation and exact protected reserve; bids are independently funded; Payments holds settled credits only; required external validation is read-only; failures revert atomically. The core has no fee, administrator, upgrade path, generalized execution authority or global execution lock. See API.md for precise scope, limits, fees in the optional NFT application, and recovery semantics.
