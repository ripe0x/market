# Comparing the actual contract with the reference

The supplied oracle emits approved SVG bytes from the frozen reference. It can be called from any working directory. It does not require npm installation, a server, an RPC endpoint or a browser.

```sh
node docs/actions-scores-handoff/tools/oracle.cjs 0xd8c4e28b775ce7556b59f628a2f6928fa8d93dd6 canonical hex
```

The hexadecimal result contains UTF8 SVG bytes with no trailing newline. This format can be decoded by Foundry `vm.ffi`. The following is a test helper to adapt inside the repository's existing test suite. It is not a contract implementation or evidence that a Solidity port already passes.

```solidity
function expectedSVG(address subject, string memory treatment)
    internal returns (bytes memory)
{
    string[] memory command = new string[](5);
    command[0] = "node";
    command[1] = "docs/actions-scores-handoff/tools/oracle.cjs";
    command[2] = vm.toString(subject);
    command[3] = treatment;
    command[4] = "hex";
    return vm.ffi(command);
}
```

Enable FFI only in the appropriate local test configuration. Use trusted local paths. Compare `bytes(actualSVG)` from a deployed local EVM renderer with the oracle bytes. Assert the full bytes or their hashes, and report the first differing byte when diagnosing a failure.

For bulk verification, read `fixtures/golden.jsonl` once rather than launching Node for every assertion. Each line represents one address. Its `outputs` map contains complete SVG strings, byte sizes and SHA256 digests for `canonical`, `neutral`, `bw` and `wb`. The same row also supplies expected structure and music evidence. `fixtures/addresses.json` records the corpus and coverage groups.

Use all fixtures for the final contract gate, plus deterministic additional addresses and fuzzed addresses. Preserve every leading zero. Pay particular attention to `fixtures/numeric-regressions.json` and `reference/integer-rests.cjs`; a rational conversion can otherwise be visually almost identical while producing different bytes.

Tests must execute the compiled Solidity renderer. Comparing two JavaScript wrappers or a Solidity stub returning fixtures does not verify a port. Never change fixture output to accommodate a mismatch. Any discovered need to change the approved art is a separate version decision.

Decode complete token URIs from the actual metadata adapters as well. Parse JSON, decode the image data URI and compare its SVG with the same canonical oracle. This catches incorrect subject selection, encoding, truncation or metadata integration even when a standalone renderer passes.
