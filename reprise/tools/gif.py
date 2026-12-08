"""A repeating GIF of the contract's SVGs (script/ReprisePreviews.s.sol output), in filename order.

  python3 -I reprise/tools/gif.py                         # A001-A100, 1600 px, 200 ms
  python3 -I reprise/tools/gif.py --input-dir reprise/previews/custom --count 3

Every frame is the exact contract output rasterized; nothing is regenerated in Python.
"""
import argparse
import sys
from pathlib import Path
from PIL import Image, ImageChops

ROOT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(ROOT / 'reprise' / 'handoff')]
from make_study import render  # noqa: E402


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--input-dir', type=Path, default=ROOT / 'reprise' / 'previews' / 'contract')
    p.add_argument('--glob', default='A*.svg')
    p.add_argument('--count', type=int, default=100)
    p.add_argument('--width', type=int, default=1600)
    p.add_argument('--duration-ms', type=int, default=200)
    p.add_argument('--output', type=Path, default=ROOT / 'reprise' / 'previews' / 'contract-loop.gif')
    a = p.parse_args()
    if a.width < 1600:
        p.error('width must be at least 1600 pixels')
    if a.duration_ms < 10 or a.duration_ms % 10:
        p.error('GIF duration must be a positive multiple of 10 milliseconds')
    pattern = a.glob if a.input_dir.name == 'contract' else '*.svg'
    sources = sorted(a.input_dir.glob(pattern))[:a.count]
    if not sources:
        p.error('no SVGs found')
    swatch = Image.new('P', (1, 1))
    swatch.putpalette([v for v in range(256) for _ in range(3)])
    frames = []
    for i, src in enumerate(sources):
        rgb = render(src.read_text(), a.width)
        r, g, b = rgb.split()
        if ImageChops.difference(r, g).getbbox() or ImageChops.difference(r, b).getbbox():
            raise ValueError(f'{src.name}: every color must be neutral')
        frames.append(rgb.quantize(palette=swatch, dither=Image.Dither.NONE))
        if (i + 1) % 10 == 0 or i + 1 == len(sources):
            print(f'Rendered {i + 1} of {len(sources)}', flush=True)
    a.output.parent.mkdir(parents=True, exist_ok=True)
    frames[0].save(a.output, save_all=True, append_images=frames[1:], loop=0, duration=a.duration_ms,
                   disposal=2, optimize=False)
    print(f'Saved {a.output}: {len(frames)} frames, {a.width} x {round(a.width * 1.4)}, {a.duration_ms} ms, repeating')


if __name__ == '__main__':
    main()
