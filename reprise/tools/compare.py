"""Check the contract's SVGs against reference_v1 and against the approved Python artwork.

Reads what script/ReprisePreviews.s.sol wrote. Writes reprise/report.json.

  python3 -I reprise/tools/compare.py
"""
import hashlib
import io
import json
import statistics
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
REPRISE = ROOT / 'reprise'
sys.path[:0] = [str(REPRISE), str(REPRISE / 'tools'), str(REPRISE / 'handoff')]
import cohorts  # noqa: E402
import reference_v1  # noqa: E402
import score as original  # noqa: E402  (handoff/score.py, reprise-02.6-neutral)

CONTRACT = REPRISE / 'previews' / 'contract'


def contract_svgs():
    out = {}
    for label, a in cohorts.labelled()[:202]:
        out[label] = (a, (CONTRACT / f'{label}.svg').read_text())
    for line in (CONTRACT / 'stress.tsv').read_text().splitlines():
        label, a, svg = line.split('\t')
        out[label] = (a, svg)
    return out


def raster_equal(a, b, width=300):
    import cairosvg
    from PIL import Image, ImageChops
    ra = Image.open(io.BytesIO(cairosvg.svg2png(bytestring=a.encode(), output_width=width, output_height=round(width * 1.4))))
    rb = Image.open(io.BytesIO(cairosvg.svg2png(bytestring=b.encode(), output_width=width, output_height=round(width * 1.4))))
    return all(band.getbbox() is None for band in ImageChops.difference(ra.convert('RGBA'), rb.convert('RGBA')).split())


def stats(rows):
    cov = sorted(r['coverage'] for r in rows)
    q = lambda p: round(cov[min(len(cov) - 1, int(p * len(cov)))], 4)
    return {
        'count': len(rows),
        'coverage': {'min': round(cov[0], 4), 'p01': q(.01), 'p05': q(.05), 'p10': q(.10), 'median': round(statistics.median(cov), 4),
                     'p90': q(.90), 'p95': q(.95), 'p99': q(.99), 'max': round(cov[-1], 4)},
        'below_0.15': sum(c < .15 for c in cov), 'above_0.80': sum(c > .80 for c in cov),
        'accented': sum(r['accent'] for r in rows), 'developed': sum(r['developed'] for r in rows),
        'sustained': sum(r['sustained'] for r in rows),
        'svg_bytes': [min(r['bytes'] for r in rows), max(r['bytes'] for r in rows)],
        'rects': [min(r['rects'] for r in rows), max(r['rects'] for r in rows)],
    }


def main():
    got = contract_svgs()
    parity_fail, v1_rows, orig_rows = [], {}, {}
    for label, (a, svg) in got.items():
        ref, info = reference_v1.generate(a)
        if ref != svg:
            parity_fail.append(label)
        v1_rows[label] = {'label': label, 'address': a, 'coverage': info['coverage'], 'accent': bool(info['accent']),
                          'developed': info['developed'], 'sustained': info['sustained'], 'bytes': len(svg.encode()),
                          'rects': info['rects'], 'weight_ppm': info['weight_ppm'], 'sha256': hashlib.sha256(svg.encode()).hexdigest()}
        osvg, oinfo = original.generate(a)
        orig_rows[label] = {'coverage': oinfo['coverage'], 'accent': bool(oinfo['accent']), 'developed': oinfo['developed'],
                            'sustained': oinfo['sustained'], 'bytes': len(osvg.encode()), 'rects': oinfo['rects']}
    # The supplied reference SVGs stay the comparison base for A and B.
    supplied_same = sum((REPRISE / 'handoff' / 'svg' / f'{l}.svg').read_text() == original.generate(got[l][0])[0]
                        for l in got if l[0] in 'AB')
    same_as_original = [l for l in got if l[0] in 'AB' and got[l][1] == (REPRISE / 'handoff' / 'svg' / f'{l}.svg').read_text()]
    raster = sum(raster_equal(got[l][1], reference_v1.generate(got[l][0])[0]) for l in got if not l.startswith('S'))
    ab = [l for l in got if l[0] in 'AB']
    st = [l for l in got if l[0] == 'S']
    pick = lambda rows, key: min(rows, key=key)['label']
    abv = [v1_rows[l] for l in ab]
    representative = {
        'quiet': pick(abv, lambda r: r['coverage']),
        'ordinary': pick(abv, lambda r: abs(r['coverage'] - .55)),
        'dense': pick(abv, lambda r: -r['coverage']),
        'developed': next(r['label'] for r in abv if r['developed']),
        'sustained': next((r['label'] for r in abv if r['sustained']), None),
        'accented': next(r['label'] for r in abv if r['accent']),
    }
    # A larger deterministic sample for the distribution only (reference implementations).
    dist = {'sample': "sha256('dist-check:{i}')[:20], i < 5000", 'original': [], 'v1': []}
    for i in range(5000):
        a = '0x' + hashlib.sha256(f'dist-check:{i}'.encode()).hexdigest()[:40]
        o, v = original.generate(a)[1], reference_v1.generate(a)[1]
        dist['original'].append({'coverage': o['coverage'], 'accent': bool(o['accent']), 'developed': o['developed'],
                                 'sustained': o['sustained'], 'bytes': 0, 'rects': o['rects']})
        dist['v1'].append({'coverage': v['coverage'], 'accent': bool(v['accent']), 'developed': v['developed'],
                           'sustained': v['sustained'], 'bytes': 0, 'rects': v['rects']})
    report = {
        'mapping': reference_v1.VERSION,
        'contract_vs_reference_v1': {'compared': len(got), 'byte_identical': len(got) - len(parity_fail), 'failures': parity_fail,
                                     'raster_identical_A_B_edges': f'{raster} of 202 at 300 px'},
        'handoff_svgs_regenerated_by_handoff_score_py': f'{supplied_same} of 200 byte-identical (Python {sys.version.split()[0]})',
        'contract_equal_to_supplied_artwork': f'{len(same_as_original)} of 200 (expected near 0: v1 is a different address mapping)',
        'distribution': {
            'original_A_B': stats([orig_rows[l] for l in ab]), 'contract_v1_A_B': stats(abv),
            'original_stress': stats([orig_rows[l] for l in st]), 'contract_v1_stress': stats([v1_rows[l] for l in st]),
            'reference_sample_5000': {'sample': dist['sample'], 'original': stats(dist['original']), 'v1': stats(dist['v1'])},
        },
        'representative_v1': representative,
        'samples': [v1_rows[l] for l in got if not l.startswith('S')],
    }
    (REPRISE / 'report.json').write_text(json.dumps(report, indent=2) + '\n')
    print(json.dumps({k: report[k] for k in report if k != 'samples'}, indent=2))
    raise SystemExit(1 if parity_fail else 0)


if __name__ == '__main__':
    main()
