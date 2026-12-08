"""Develop one returning motif with the original pulse renderer.

No new shape vocabulary, no independent sparse renderer, and no correction
toward a target average. Open pieces keep the frozen reference geometry.
"""
import hashlib
from geometry import W, H, runs

def develop_field(address, field, specs, motif, change, change_end, enabled=True):
    before = sum(v != 0 for row in field for v in row) / (W * H)
    digest = hashlib.sha256(address + b'reprise-development-01').digest()
    # Dense scores can release a returning interval. A small independent tail
    # lets the same transformation operate in otherwise ordinary scores.
    pressure = min(1, max(0, (before - .76) / .16,
                         max(0, (digest[0] / 255 - .90) / .10) * .90))
    # Some dense scores sustain their original phrase. Independent from both
    # the development amplitude and palette, this preserves the dark extreme.
    sustain_word = hashlib.sha256(address + b'reprise-sustain-01').digest()
    sustained = enabled and before > .80 and int.from_bytes(sustain_word[:4], 'big') % 3 == 0
    if not enabled or before < .27 or sustained:
        pressure = 0
    focus = []
    if pressure >= .16:
        n = len(specs[0]['words'])
        count = len(specs)
        heavy = before >= .53
        first = specs[0]['words']
        order = sorted(range(n), key=lambda i: (
            -(first[i][0] + (first[i][2] if heavy else -first[i][2]) * 2
              + (7 if i not in (0, n - 1) else 0)),
            (i + digest[1]) % n))
        target = order[digest[2] % min(2, n)]
        signature = (first[target][1], first[target][3], first[target][4])
        original_center = sum(w[0] for w in first[:target]) + first[target][0] / 2
        for r, st in enumerate(specs):
            ws = [tuple(w) for w in st['words']]
            ph = st['phrase']
            options = []
            xx = 0
            for g, (w, m, v, f, o) in enumerate(ws):
                if m == signature[0]:
                    options.append((int(f != signature[1]) + int(o != signature[2]),
                                    abs(xx + w / 2 - original_center), g))
                xx += w
            if not options:
                continue
            g = min(options)[2]
            w, m, v, f, o = ws[g]
            envelope = [.35, 1, .78][ph] if r not in (0, count - 1) else .25
            if before > .80:
                envelope = max(envelope, .65 if ph == 0 else .90)
            amount = pressure * envelope
            steps = min(4, int(amount * 4 + .38))
            if steps == 0:
                continue
            side = 1 if digest[3] & 1 else -1
            j = g + side
            if not 0 <= j < n:
                j = g - side
            ww, mm, vv, ff, oo = ws[j]
            transfer = min(max(0, ww - 8), int(amount * 7 + .25))
            if transfer:
                ws[j] = (ww - transfer, mm, vv, ff, oo)
                w += transfer
            new_v = max(-3, min(3, v + (-steps if heavy else steps)))
            ws[g] = (w, m, new_v, f, o)
            if heavy and before > .83 and ph != 0 and amount > .56 and digest[5] % 3 != 0:
                ww, mm, vv, ff, oo = ws[j]
                ws[j] = (ww, mm, max(-3, vv - 1), ff, oo)
            st['words'] = ws
            top, bottom = [], []
            for k, word in enumerate(ws):
                top += motif(word)
                shade, inverse = 0, False
                if change <= k < change_end:
                    shade = 1 if word[2] <= 0 else -1
                    inverse = k == change and (address[6] & 3) == 0
                bottom += motif(word, shade, inverse)
            for t in range(st['h']):
                field[st['y'] + t] = (top if t < st['split'] else bottom)[:]
            focus.append({'row': r, 'word': g, 'steps': steps, 'width_transfer': transfer})
    return field, {
        'original_coverage': before,
        'development_pressure': pressure,
        'developed': bool(focus),
        'sustained': sustained,
        'focus': focus,
    }

def punctuate(address, field, enabled=True):
    """Assign secondary gray to complete existing runs or a compact group.

    A candidate never clips a rectangle to satisfy an area target. Its four
    edges are already in the score. Changing tone preserves occupied cells.
    """
    digest = hashlib.sha256(address + b'reprise-development-01').digest()
    eligible = enabled and int.from_bytes(digest[12:14], 'big') < 6554
    if not eligible:
        return field, None
    rects = runs(field)
    ink_area = sum(w * h for x, y, w, h, c in rects)
    candidates = set()
    grouped = {}
    for rect in rects:
        x, y, w, h, c = rect
        grouped.setdefault((y, h), []).append(rect)
    for (y, h), row in grouped.items():
        row.sort()
        for i in range(len(row)):
            for length in (1, 2, 3):
                group = row[i:i + length]
                if len(group) != length:
                    continue
                # A local rhythmic group, rather than distant marks selected together.
                if any(b[0] - (a[0] + a[2]) > 4 for a, b in zip(group, group[1:])):
                    continue
                area = sum(q[2] * q[3] for q in group)
                span = group[-1][0] + group[-1][2] - group[0][0]
                if not (.006 <= area / (W * H) <= .024 and area <= ink_area * .13):
                    continue
                if span > W * .24:
                    continue
                candidates.add(tuple(group))
    if not candidates:
        return field, None
    candidates = sorted(candidates)
    group = candidates[int.from_bytes(digest[14:18], 'big') % len(candidates)]
    area = sum(q[2] * q[3] for q in group)
    for x, y, w, h, c in group:
        for yy in range(y, y + h):
            for xx in range(x, x + w):
                assert field[yy][xx] == 1
                field[yy][xx] = 3
    return field, {'rectangles': [list(q[:4]) for q in group],
                   'area': area / (W * H), 'ink_fraction': area / ink_area}
