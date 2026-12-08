"""Compare rasterized SVG outputs by matching filename.

Use this for exact visual parity with a matching mapping version. It does not
establish fidelity between generators that deliberately use different seeds.
"""
import argparse
import io
import json
from pathlib import Path
from PIL import Image, ImageChops
import cairosvg


def raster(path, width):
    raw = cairosvg.svg2png(bytestring=path.read_bytes(), output_width=width,
                          output_height=round(width*1.4))
    return Image.open(io.BytesIO(raw)).convert('RGBA')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--reference', type=Path, required=True)
    parser.add_argument('--candidate', type=Path, required=True)
    parser.add_argument('--width', type=int, default=600)
    parser.add_argument('--report', type=Path, default=Path('svg-comparison.json'))
    args = parser.parse_args()
    if args.width < 1:
        parser.error('width must be positive')
    refs = sorted(args.reference.glob('*.svg'))
    if not refs:
        parser.error('no reference SVGs found')
    rows = []
    for ref in refs:
        candidate = args.candidate/ref.name
        if not candidate.exists():
            rows.append({'file': ref.name, 'status': 'missing'}); continue
        try:
            left, right = raster(ref, args.width), raster(candidate, args.width)
            diff = ImageChops.difference(left, right)
            # RGB may differ while alpha is identical; inspect every band.
            same = all(band.getbbox() is None for band in diff.split())
            rows.append({'file': ref.name, 'status': 'match' if same else 'different'})
        except Exception as error:
            rows.append({'file': ref.name, 'status': 'error', 'message': str(error)})
    passed = sum(x['status']=='match' for x in rows)
    result = {'width': args.width, 'compared': len(rows), 'matched': passed,
              'passed': passed == len(rows), 'results': rows}
    args.report.parent.mkdir(parents=True, exist_ok=True)
    args.report.write_text(json.dumps(result, indent=2)+'\n')
    print(f'{passed} of {len(rows)} SVGs match. Report: {args.report}')
    raise SystemExit(0 if result['passed'] else 1)


if __name__ == '__main__':
    main()
