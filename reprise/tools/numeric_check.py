"""Exhaustive check that reference_v1's integer numerics equal the float expressions of the
approved Python (handoff/score.py, development.py, geometry.py) on every reachable input. The
only intended differences in mapping v1 are the random source and the Beta sampler.

  python3 -I reprise/tools/numeric_check.py      # about 40 s
"""
import itertools
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(ROOT / 'reprise'), str(ROOT / 'reprise' / 'handoff')]
import reference_v1 as v1  # noqa: E402
from geometry import partition as float_partition  # noqa: E402

results = {}

# 1. Rounding in motif(): part widths k are at most W = 120.
duty = {-2: (.18, 18), -1: (.35, 35), 0: (.50, 50), 1: (.68, 68), 2: (.84, 84)}
bad = total = 0
for v, (df, di) in duty.items():
    for i in range(3):
        for k in range(2, 121):
            total += 1
            bias_f, bias_i = (.45, 45) if i % 3 == 0 else (-.2, -20)
            up = i % 3 != 0 and ((di == 18 and k == 65) or (di == 35 and k == 62))
            bad += round(k * df + bias_f) != v1.rnd(k * di + bias_i, up)
for vabs in (0, 1, 2):
    for k in range(1, 121):
        total += 1
        f, fi = (.83, 83) if vabs < 2 else (.96, 96)
        bad += round(k * f) != v1.rnd(k * fi, vabs < 2 and k == 50)
results['rounding'] = (bad, total)

# 2. partition(): widths, heights and every motif subdivision.
bad = total = 0
for n in range(5, 9):
    for ws in itertools.product([2, 3, 4, 5, 6, 8], repeat=n):
        total += 1
        bad += float_partition(120, list(ws), 9) != v1.partition(120, list(ws), 9)
results['widths'] = (bad, total)
bad = total = 0
for count in range(5, 9):
    for pulse in [[3, 3], [2, 3], [3, 4], [2, 2, 3], [2, 3, 4], [3, 3, 5], [2, 4]]:
        for m0, m1 in itertools.product((1, 1.4, .75), repeat=2):
            mult = lambda i: m0 if i == 0 else m1 if i == count - 2 else 1
            fw = [pulse[i % len(pulse)] * mult(i) for i in range(count)]
            iw = [pulse[i % len(pulse)] * round(mult(i) * 100) for i in range(count)]
            total += 1
            bad += float_partition(104, fw, 6) != v1.partition(104, iw, 6)
results['heights'] = (bad, total)
bad = total = 0
for L in range(2, 10):
    for small in itertools.product([1, 2], repeat=L - 1):
        for big in (6, 7, 8, 10):
            for pos in range(L):
                ps = list(small[:pos]) + [big] + list(small[pos:])
                for w in range(2 * L, 121):
                    total += 1
                    bad += float_partition(w, ps, 2) != v1.partition(w, ps, 2)
results['motif_partition'] = (bad, total)

# 3. develop_field(): every decision the pressure feeds, for every ink count and digest byte.
DEN, CELLS = v1.DEN, v1.CELLS
pressures = {}
for cells in range(CELLS + 1):
    for d0 in (0, 230, 255) if cells % 997 else range(256):
        before = cells / CELLS
        pf = min(1, max(0, (before - .76) / .16, max(0, (d0 / 255 - .90) / .10) * .90))
        pi = min(DEN, max(max(0, 100 * cells - 948480) * 510, max(0, 2 * d0 - 459) * 9 * 199680))
        pressures[(cells, d0)] = (pf, pi)
for d0 in range(256):
    before = 0
    pf = min(1, max(0, (before - .76) / .16, max(0, (d0 / 255 - .90) / .10) * .90))
    pressures[(0, d0)] = (pf, min(DEN, max(0, 2 * d0 - 459) * 9 * 199680))
bad = total = 0
for (cells, d0), (pf, pi) in pressures.items():
    total += 1
    bad += (pf >= .16) != (100 * pi >= 16 * DEN)
    for ef, ei in ((.35, 35), (1, 100), (.78, 78), (.25, 25), (.65, 65), (.90, 90)):
        af, ai = pf * ef, pi * ei
        total += 3
        bad += min(4, int(af * 4 + .38)) != min(4, (4 * ai + 38 * DEN) // (100 * DEN))
        bad += int(af * 7 + .25) != (7 * ai + 25 * DEN) // (100 * DEN)
        bad += (af > .56) != (ai > 56 * DEN)
results['development'] = (bad, total)

for k, (b, t) in results.items():
    print(f'{k:16} {t - b} of {t} equal')
raise SystemExit(1 if any(b for b, _ in results.values()) else 0)
