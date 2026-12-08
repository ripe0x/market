"""Record the visual reference outputs without implying Solidity parity."""
import hashlib
import json
import platform
import statistics
from pathlib import Path
from score import generate

ROOT = Path(__file__).parent


def main():
    index = json.loads((ROOT/'svg'/'index.json').read_text())
    vectors = []
    for item in index:
        p = ROOT/'svg'/f"{item['id']}.svg"
        raw = p.read_bytes()
        vectors.append({'id': item['id'], 'address': item['address'],
            'svg': str(p.relative_to(ROOT)), 'sha256': hashlib.sha256(raw).hexdigest(),
            'bytes': len(raw), 'coverage': item['info']['coverage'],
            'runs': item['info']['rects'], 'developed': item['info']['developed'],
            'sustained': item['info']['sustained'], 'gray_accent': bool(item['info']['accent'])})
    (ROOT/'fixtures').mkdir(exist_ok=True)
    edges = []
    for label, a in [('ZERO', '0x'+'00'*20), ('MAX', '0x'+'ff'*20)]:
        svg, info = generate(a)
        path = ROOT/'fixtures'/f'{label}.svg'; path.write_text(svg)
        edges.append({'id': label, 'address': a, 'svg': str(path.relative_to(ROOT)),
            'sha256': hashlib.sha256(svg.encode()).hexdigest(), 'bytes': len(svg.encode()),
            'info': info})
    coverage = sorted(x['coverage'] for x in vectors)
    selected = {
        'quiet': min(vectors, key=lambda x: x['coverage'])['id'],
        'dense': max(vectors, key=lambda x: x['coverage'])['id'],
        'ordinary': min(vectors, key=lambda x: abs(x['coverage']-.55))['id'],
    }
    for key in ('developed', 'sustained', 'gray_accent'):
        selected[key] = next(x['id'] for x in vectors if x[key])
    report = {'version': 'reprise-02.6-neutral', 'role': 'Python visual reference',
        'python_version': platform.python_version(), 'identity_input': 'raw 20 byte action address',
        'mapping_note': 'A Solidity port with a different PRNG requires a separately named mapping and its own exact parity fixtures.',
        'representative_ids': selected, 'samples': vectors, 'pure_renderer_boundary_cases': edges,
        'sample_statistics': {'count': len(vectors), 'coverage_min_max': [coverage[0], coverage[-1]],
            'coverage_median': statistics.median(coverage),
            'svg_bytes_min_max': [min(x['bytes'] for x in vectors), max(x['bytes'] for x in vectors)],
            'run_count_min_max': [min(x['runs'] for x in vectors), max(x['runs'] for x in vectors)]}}
    (ROOT/'fixtures.json').write_text(json.dumps(report, indent=2)+'\n')
    print(json.dumps({'sample_count': len(vectors), 'boundary_cases': len(edges), 'representative_ids': selected}))


if __name__ == '__main__':
    main()
