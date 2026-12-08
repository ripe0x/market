"""Write test/fixtures/reprise/v1.bin: per address, 20 address bytes, the SHA-256 of the
reference SVG and its length as 2 bytes, for test/RepriseRenderer.t.sol.

python3 -I reprise/tools/fixtures.py
"""
import hashlib
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(ROOT / 'reprise'), str(ROOT / 'reprise' / 'tools')]
from cohorts import labelled  # noqa: E402
from reference_v1 import generate  # noqa: E402

out = bytearray()
for label, a in labelled():
    svg = generate(a)[0].encode()
    out += bytes.fromhex(a[2:]) + hashlib.sha256(svg).digest() + len(svg).to_bytes(2, 'big')
path = ROOT / 'test' / 'fixtures' / 'reprise' / 'v1.bin'
path.write_bytes(out)
print(f'{len(out) // 54} records, {len(out)} bytes, sha256 {hashlib.sha256(out).hexdigest()}')
