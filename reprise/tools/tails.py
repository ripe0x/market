"""Quiet and dense tails of the approved Python and reference_v1 on a large deterministic sample.

  python3 -I reprise/tools/tails.py [N]     # default 20000, about 2 minutes
"""
import hashlib
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(ROOT / 'reprise'), str(ROOT / 'reprise' / 'handoff')]
import reference_v1  # noqa: E402
import score  # noqa: E402

n = int(sys.argv[1]) if len(sys.argv) > 1 else 20000
for name, gen in (('original', score.generate), ('v1', reference_v1.generate)):
    cov = sorted(gen('0x' + hashlib.sha256(f'tail-check:{i}'.encode()).hexdigest()[:40])[1]['coverage'] for i in range(n))
    print(name, n, ' '.join(f'<{t}: {sum(c < t for c in cov)}' for t in (.10, .15, .20)),
          ' '.join(f'>{t}: {sum(c > t for c in cov)}' for t in (.80, .85)), f'median {cov[n // 2]:.3f}')
