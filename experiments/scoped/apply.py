"""Apply one controlled alternative to the exact baseline sources. Research only.
Run in a clean checkout of the experiment branch. Do not deploy these prototypes."""
from pathlib import Path
import re, shutil, sys

variant = sys.argv[1]
assert variant in ("baseline", "immutable", "uncapped", "combined")
root = Path("contracts/scoped")
if variant in ("immutable", "combined"):
    for name in ("Action", "ScopedMarket"):
        shutil.copyfile(Path("experiments/scoped") / (name + ".immutable.sol"), root / (name + ".sol"))
if variant in ("uncapped", "combined"):
    p = root / "Types.sol"
    s = p.read_text()
    assert s.count("    uint32 gasLimit;\n") == 1
    p.write_text(s.replace("    uint32 gasLimit;\n", ""))
    p = root / "Action.sol"
    s = p.read_text()
    assert s.count("|| s.gasLimit < 10_000 || s.gasLimit > 2_000_000") == 1
    s = s.replace("            || s.gasLimit < 10_000 || s.gasLimit > 2_000_000\n", "")
    old = "Bounded.invoke(terms.target, c.units * terms.valuePerUnit, data, terms.gasLimit)"
    assert s.count(old) == 1
    p.write_text(s.replace(old, "Bounded.invokeUncapped(terms.target, c.units * terms.valuePerUnit, data)"))
    p = root / "Bounded.sol"
    s = p.read_text()
    old = "        bool ok;\n        uint256 n;\n        assembly (\"memory-safe\") {\n            ok := call(gasLimit, target, value, add(data, 32), mload(data), 0, 0)"
    new = """        return _invoke(target, value, data, gasLimit);
    }
    function invokeUncapped(address target, uint256 value, bytes memory data)
        internal returns (bytes32)
    {
        return _invoke(target, value, data, gasleft());
    }
    function _invoke(address target, uint256 value, bytes memory data, uint256 gasLimit)
        private returns (bytes32 resultHash)
    {
        bool ok;
        uint256 n;
        assembly ("memory-safe") {
            ok := call(gasLimit, target, value, add(data, 32), mload(data), 0, 0)"""
    assert s.count(old) == 1
    p.write_text(s.replace(old, new))
    # Remove only the now nonexistent Spec field assignments. Keep explicit periphery
    # helper/policy gas budgets, and preserve every lifecycle and accounting test.
    for directory in (root, Path("test/scoped"), Path("test/scoped-fork"), Path("examples/scoped"), Path("script/scoped")):
        for p in directory.glob("*.sol"):
            s = p.read_text()
            n = re.sub(r"\b\w+\.gasLimit\s*=\s*[\d_]+\s*;", "", s)
            if n != s: p.write_text(n)
print("Applied variant:", variant)
