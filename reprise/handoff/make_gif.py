"""Export a repeating full size sequence of neutral scores or contract SVGs."""
import argparse
from pathlib import Path
from PIL import Image, ImageChops
from make_study import address, render
from palette import PALETTES
from score import generate


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--count', type=int, default=100)
    parser.add_argument('--start', type=int, default=0)
    parser.add_argument('--width', type=int, default=1600)
    parser.add_argument('--duration-ms', type=int, default=200)
    parser.add_argument('--tone', choices=tuple(PALETTES), default='gray')
    parser.add_argument('--input-dir', type=Path, help='Use actual contract SVGs in filename order')
    parser.add_argument('--output', type=Path, default=Path('neutral-loop.gif'))
    args = parser.parse_args()
    if args.width < 1600:
        parser.error('width must be at least 1600 pixels')
    if args.count < 1 or args.start < 0:
        parser.error('count must be positive and start must be nonnegative')
    if args.duration_ms < 10 or args.duration_ms % 10:
        parser.error('GIF duration must be a positive multiple of 10 milliseconds')
    sources = None
    if args.input_dir:
        sources = sorted(args.input_dir.glob('*.svg'))[args.start:args.start+args.count]
        if len(sources) != args.count:
            parser.error('input directory does not contain enough SVGs for this range')
    # One neutral palette preserves every gray exactly without color dithering.
    swatch = Image.new('P', (1, 1))
    swatch.putpalette([v for v in range(256) for _ in range(3)])
    frames = []
    for i in range(args.count):
        svg = sources[i].read_text() if sources else generate(address(args.start+i), tone=args.tone)[0]
        rgb = render(svg, args.width)
        r, g, b = rgb.split()
        if ImageChops.difference(r, g).getbbox() or ImageChops.difference(r, b).getbbox():
            raise ValueError('every input color must be neutral')
        frames.append(rgb.quantize(palette=swatch, dither=Image.Dither.NONE))
        if (i+1) % 10 == 0 or i+1 == args.count:
            print(f'Rendered {i+1} of {args.count}', flush=True)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    frames[0].save(args.output, save_all=True, append_images=frames[1:],
        loop=0, duration=args.duration_ms, disposal=2, optimize=False)
    print(f'Saved {args.output} at {args.width} by {round(args.width*1.4)} pixels', flush=True)


if __name__ == '__main__':
    main()
