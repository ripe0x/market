"""Generate two consecutive batches of one hundred neutral action scores."""
import hashlib
import io
import json
import math
import xml.etree.ElementTree as ET
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont
import cairosvg
from score import generate

ROOT = Path(__file__).parent


def address(i):
    return '0x' + hashlib.sha256(f'reprise-02-fresh:{i}'.encode()).hexdigest()[:40]


def render(svg, width=300):
    return Image.open(io.BytesIO(cairosvg.svg2png(bytestring=svg.encode(),
        output_width=width, output_height=round(width * 1.4)))).convert('RGB')


def font(size):
    try:
        return ImageFont.truetype('DejaVuSans.ttf', size)
    except OSError:
        return ImageFont.load_default()


def sheet(items, path, columns=10, width=180):
    pad, gap, footer = 24, 20, 26
    height = round(width * 1.4)
    rows = math.ceil(len(items) / columns)
    out = Image.new('RGB', (2*pad + width*columns + gap*(columns-1),
                            2*pad + rows*(height+footer) + gap*(rows-1)), '#dddddd')
    draw = ImageDraw.Draw(out)
    for i, item in enumerate(items):
        x = pad + i % columns * (width+gap)
        y = pad + i // columns * (height+footer+gap)
        out.paste(render(item['svg'], width), (x, y))
        draw.text((x, y+height+7), item['id'], font=font(13), fill='#454545')
    out.save(path)


def geometry(svg):
    return [(n.tag, {k: v for k, v in n.attrib.items() if k not in ('fill', 'stroke')})
            for n in ET.fromstring(svg).iter()]


def make_record(index, label):
    a = address(index)
    svg, info = generate(a)
    bw, _ = generate(a, tone='bw')
    wb, _ = generate(a, tone='wb')
    assert generate(a)[0] == svg
    assert geometry(svg) == geometry(bw) == geometry(wb)
    for source in (svg, bw, wb):
        for node in ET.fromstring(source).iter():
            fill = node.attrib.get('fill')
            if fill:
                assert fill[1:3] == fill[3:5] == fill[5:7]
    return {'id': label, 'address': a, 'svg': svg, 'bw_svg': bw,
            'wb_svg': wb, 'info': info}


def main():
    (ROOT/'svg').mkdir(exist_ok=True)
    first = [make_record(i, f'A{i+1:03}') for i in range(100)]
    second = [make_record(i+100, f'B{i+1:03}') for i in range(100)]
    records = first + second
    assert len({x['address'] for x in records}) == 200
    assert len({x['svg'] for x in records}) == 200
    for item in records:
        (ROOT/'svg'/f"{item['id']}.svg").write_text(item['svg'])
    ordered = sorted(first, key=lambda x: x['info']['coverage'])
    details = [ordered[i] for i in (0, 14, 28, 42, 56, 70, 84, 99)]
    sheet(first, ROOT/'neutral-100.png')
    sheet(second, ROOT/'neutral-fresh-100.png')
    sheet(details, ROOT/'neutral-details.png', 4, 340)
    sets = [
        {'id': 'original100', 'title': 'Original 100 actions',
         'description': 'The original action seeds, rendered with one shared neutral palette.', 'items': first},
        {'id': 'fresh100', 'title': 'Fresh 100 actions',
         'description': 'The next one hundred consecutive action seeds, without selection or rearrangement.', 'items': second},
        {'id': 'details', 'title': 'Eight composition details',
         'description': 'Examples from the original hundred, selected across the range of ink coverage.', 'items': details},
    ]
    data = {'version': 'Reprise 02.6 · Neutral', 'default_set': 'original100', 'sets': sets}
    (ROOT/'review-data.json').write_text(json.dumps(data, separators=(',', ':')))
    index = [{k: v for k, v in x.items() if k not in ('svg', 'bw_svg', 'wb_svg')} for x in records]
    (ROOT/'svg'/'index.json').write_text(json.dumps(index, indent=2)+'\n')
    report = {
        'sample_count': 200, 'distinct_action_addresses': 200,
        'identity_input': 'action address only', 'palette': {'ink': '#3f3f3f', 'secondary': '#777777', 'paper': '#ededed'},
        'neutral_color_checks_passed': 600, 'determinism_checks_passed': 200,
        'palette_geometry_checks_passed': 200,
        'coverage_min_max': [min(x['info']['coverage'] for x in records), max(x['info']['coverage'] for x in records)],
        'secondary_gray_ids': [x['id'] for x in records if x['info']['accent']],
        'details': [x['id'] for x in details],
        'demo_seed_rule': 'sha256(reprise-02-fresh:{index}), first 20 bytes; indices 0 through 199',
    }
    (ROOT/'validation.json').write_text(json.dumps(report, indent=2)+'\n')
    print(json.dumps(report, indent=2))


if __name__ == '__main__':
    main()
