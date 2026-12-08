"""Contact sheets and full-size PNGs from the contract's SVGs (script/ReprisePreviews.s.sol).

  python3 -I reprise/tools/sheets.py            # needs reprise/report.json from compare.py

reprise/previews/contract-A100.png    A001-A100 as the contract draws them, unsorted
reprise/previews/contract-B100.png    B001-B100, unsorted
reprise/previews/compare-A100.png     each A address: supplied Python artwork, then contract v1
reprise/previews/compare-B100.png     the same for B
reprise/previews/representative.png  quiet, ordinary, dense, developed, sustained, accented (v1)
reprise/previews/full/<label>.png     those six at 1200 px wide
reprise/previews/tones.png            one address in gray (the contract), black on white, white on black
"""
import json
import sys
from pathlib import Path
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
REPRISE = ROOT / 'reprise'
sys.path[:0] = [str(REPRISE / 'handoff')]
from make_study import render, sheet, font  # noqa: E402  (handoff helpers, unchanged)

PREVIEWS = REPRISE / 'previews'
CONTRACT = PREVIEWS / 'contract'
SUPPLIED = REPRISE / 'handoff' / 'svg'


def tone(svg, name):
    """Preview palettes only. Geometry is unchanged; the contract always returns gray."""
    ink, accent, paper = {'bw': ('#000000', '#000000', '#ffffff'), 'wb': ('#ffffff', '#ffffff', '#000000')}[name]
    return svg.replace('#3f3f3f', ink).replace('#777777', accent).replace('#ededed', paper)


def main():
    rep = json.loads((REPRISE / 'report.json').read_text())
    for c in 'AB':
        items = [{'id': f'{c}{i:03}', 'svg': (CONTRACT / f'{c}{i:03}.svg').read_text()} for i in range(1, 101)]
        sheet(items, PREVIEWS / f'contract-{c}100.png')
        pairs = []
        for it in items:
            pairs.append({'id': f"{it['id']} py", 'svg': (SUPPLIED / f"{it['id']}.svg").read_text()})
            pairs.append({'id': f"{it['id']} sol", 'svg': it['svg']})
        sheet(pairs, PREVIEWS / f'compare-{c}100.png', columns=20, width=120)
    reps = rep['representative_v1']
    items = [{'id': f'{k}: {v}', 'svg': (CONTRACT / f'{v}.svg').read_text()} for k, v in reps.items() if v]
    sheet(items, PREVIEWS / 'representative.png', columns=6, width=300)
    (PREVIEWS / 'full').mkdir(exist_ok=True)
    for k, v in reps.items():
        if v:
            render((CONTRACT / f'{v}.svg').read_text(), 1200).save(PREVIEWS / 'full' / f'{v}-{k}.png')
    svg = (CONTRACT / f"{reps['accented']}.svg").read_text()
    sheet([{'id': 'gray (contract)', 'svg': svg}, {'id': 'bw preview', 'svg': tone(svg, 'bw')},
           {'id': 'wb preview', 'svg': tone(svg, 'wb')}], PREVIEWS / 'tones.png', columns=3, width=300)
    print('sheets written to', PREVIEWS)


if __name__ == '__main__':
    main()
