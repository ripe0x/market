"""Decode every contract-rendered preview back to its address from its visible paths alone.

    python3 -I scores/reference/check_contract_previews.py scores/previews/contract
"""
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
import render
from validate_exports import recover

root = Path(sys.argv[1])
checked = 0
for f in sorted(root.glob('*.svg')):
    address, mode = f.stem.rsplit('-', 1)
    svg = f.read_text()
    assert svg == render.render(address, mode), f.name
    assert recover(svg) == address, f.name
    checked += 1
for line in (root / 'random.tsv').read_text().splitlines():
    address, svg = line.split('\t')
    assert svg == render.render(address, 'neutral'), address
    assert recover(svg) == address, address
    checked += 1
print(f'{checked} contract SVGs: identical to the reference and decoded back to their addresses')
