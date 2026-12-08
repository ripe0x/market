"""Reprise neutral, contract mapping reprise-neutral-solidity-v1.

The matching reference for periphery/RepriseRenderer.sol. It is handoff/score.py,
handoff/development.py and handoff/geometry.py (reprise-02.6-neutral) with every
random draw and every float replaced by the integer rule MAPPING.md documents.
The grammar, branch conditions and draw order are kept line for line, so a diff
against the handoff source shows only the numeric substitutions.

Standard library only. `python3 -I reprise/reference_v1.py 0x... --output x.svg`.
"""
import argparse
import hashlib
import json
from pathlib import Path

VERSION = 'reprise-neutral-solidity-v1'
W, H = 120, 104
CELLS = W * H
PPM = 10**6
DEN = 199680 * 510  # development pressure denominator
INK, ACCENT, PAPER = '#3f3f3f', '#777777', '#ededed'

# Beta(2.4, 2.1) quantiles at k/256, k = 0..256, in parts per million (scipy.stats.beta.ppf,
# rounded to nearest). The contract stores the same 257 integers.
BETA_Q = [
    0, 58455, 78563, 93502, 105863, 116617, 126251, 135048, 143192, 150809, 157987, 164796,
    171288, 177503, 183474, 189230, 194792, 200179, 205408, 210493, 215445, 220275, 224993,
    229606, 234122, 238547, 242886, 247147, 251332, 255446, 259494, 263479, 267404, 271273,
    275087, 278850, 282565, 286232, 289855, 293436, 296976, 300477, 303940, 307368, 310761,
    314120, 317448, 320746, 324013, 327252, 330464, 333649, 336809, 339943, 343054, 346142,
    349207, 352251, 355274, 358276, 361259, 364223, 367168, 370095, 373006, 375899, 378776,
    381637, 384483, 387313, 390130, 392932, 395720, 398496, 401258, 404008, 406745, 409471,
    412185, 414888, 417580, 420262, 422933, 425594, 428246, 430888, 433521, 436145, 438761,
    441368, 443967, 446558, 449141, 451717, 454286, 456847, 459402, 461950, 464492, 467028,
    469558, 472082, 474600, 477113, 479620, 482123, 484621, 487114, 489602, 492086, 494566,
    497042, 499514, 501983, 504447, 506909, 509367, 511822, 514275, 516724, 519171, 521616,
    524058, 526498, 528936, 531372, 533807, 536240, 538671, 541102, 543531, 545959, 548386,
    550813, 553239, 555665, 558090, 560516, 562941, 565366, 567792, 570219, 572646, 575073,
    577502, 579932, 582362, 584795, 587228, 589664, 592101, 594540, 596982, 599425, 601871,
    604320, 606772, 609226, 611683, 614144, 616609, 619077, 621548, 624024, 626504, 628988,
    631477, 633971, 636470, 638973, 641483, 643997, 646518, 649045, 651577, 654117, 656663,
    659216, 661776, 664344, 666919, 669503, 672095, 674695, 677304, 679922, 682550, 685188,
    687836, 690494, 693163, 695843, 698535, 701239, 703955, 706684, 709427, 712182, 714953,
    717737, 720537, 723353, 726185, 729034, 731900, 734784, 737688, 740610, 743553, 746517,
    749503, 752511, 755543, 758599, 761681, 764790, 767926, 771091, 774287, 777514, 780774,
    784069, 787400, 790770, 794179, 797631, 801127, 804669, 808262, 811906, 815607, 819366,
    823189, 827079, 831041, 835080, 839202, 843414, 847723, 852139, 856670, 861329, 866130,
    871087, 876221, 881555, 887117, 892944, 899084, 905598, 912572, 920131, 928466, 937901,
    949072, 963636, 1000000,
]
assert len(BETA_Q) == 257


class Stream:
    """Draw k is sha256(seed || k as 32 byte big endian), read as a big endian integer."""

    def __init__(self, seed):
        self.seed, self.k = seed, 0

    def word(self):
        d = hashlib.sha256(self.seed + self.k.to_bytes(32, 'big')).digest()
        self.k += 1
        return int.from_bytes(d, 'big')

    def below(self, n):
        return self.word() % n

    def choice(self, seq):
        return seq[self.below(len(seq))]

    def chance(self, ppm):
        """random() < p, with p in parts per million."""
        return self.below(PPM) < ppm

    def shuffle(self, x):
        # Fisher-Yates in Python's order: i from len-1 down to 1, j below i+1.
        for i in reversed(range(1, len(x))):
            j = self.below(i + 1)
            x[i], x[j] = x[j], x[i]

    def choices(self, values, weights):
        r, acc = self.below(sum(weights)), 0
        for v, w in zip(values, weights):
            acc += w
            if r < acc:
                return v
        raise AssertionError

    def beta(self):
        """Beta(2.4, 2.1) by linear interpolation in the quantile table, in ppm."""
        u = self.below(1 << 16)
        s, f = u >> 8, u & 255
        return BETA_Q[s] + (BETA_Q[s + 1] - BETA_Q[s]) * f // 256


def rnd(n, up=False):
    """Python's round(x) where x = n / 100 is what the float expression computes exactly.
    Off a tie the float result is at least 0.01 from .5, so exact and float agree. On an exact
    tie the float product lands just below .5 for every reachable case except three, where it
    lands above: the caller passes `up` for those (reprise/tools/numeric_check.py, k <= 120)."""
    q, r = divmod(n, 100)
    return q + 1 if r > 50 or (r == 50 and up) else q


def frac53(q, s):
    """(q / s) % 1 as Python computes it: q / s rounded to the nearest double (ties to even),
    then its exact fraction, returned as numerator / 2**shift."""
    if q == 0:
        return 0, 0
    e = q.bit_length() - s.bit_length()
    if (q << max(0, -e)) < (s << max(0, e)):
        e -= 1
    t = 52 - e
    n, r = divmod(q << t, s)
    if 2 * r > s or (2 * r == s and n & 1):
        n += 1
    return n & ((1 << t) - 1), t


def partition(total, weights, floor):
    """handoff/geometry.py partition() with integer weights: largest remainder, remainders
    ordered as Python's doubles order them, then by index. Equal to the float original on every
    reachable input (reprise/tools/numeric_check.py)."""
    rem = total - floor * len(weights)
    s = sum(weights)
    q = [rem * x for x in weights]
    a = [floor + x // s for x in q]
    fr = [frac53(x, s) for x in q]
    top = max(t for _, t in fr)
    key = [f << (top - t) for f, t in fr]
    for i in sorted(range(len(a)), key=lambda i: (-key[i], i))[:total - sum(a)]:
        a[i] += 1
    return a


def runs(field):
    """handoff/geometry.py runs(), unchanged."""
    out = []; active = {}
    for y in range(H + 1):
        spans = set(); x = 0
        while y < H and x < W:
            c = field[y][x]
            if c == 0: x += 1; continue
            k = x + 1
            while k < W and field[y][k] == c: k += 1
            spans.add((x, k, c)); x = k
        for k, start in list(active.items()):
            if k not in spans:
                x, e, c = k; out.append((x, start, e - x, y - start, c)); del active[k]
        for k in spans: active.setdefault(k, y)
    return sorted(out, key=lambda r: (r[4], r[1], r[0], r[3], r[2]))


def clamp(v):
    return max(-3, min(3, v))


def generate(address):
    a = bytes.fromhex(address.removeprefix('0x'))
    if len(a) != 20: raise ValueError('20-byte address required')
    rng = Stream(hashlib.sha256(a + b'phrase-block-04').digest())
    weight = rng.beta()
    n = rng.choice([5, 5, 6, 6, 6, 7, 8])
    widths = partition(W, [rng.choice([2, 3, 4, 4, 5, 6, 8]) for i in range(n)], 9)
    count = rng.choice([5, 6, 6, 7, 7, 8]); pulse = rng.choice([[3, 3], [2, 3], [3, 4], [2, 2, 3], [2, 3, 4], [3, 3, 5], [2, 4]])
    # 1.4 and .75 become 140 and 75 hundredths; partition is scale free.
    heights = partition(H, [pulse[i % len(pulse)] * (rng.choice([100, 100, 100, 140, 75]) if i == 0 or i == count - 2 else 100) for i in range(count)], 6)
    motifs = []
    pbase = rng.choice([3, 4, 4, 5, 5, 6])
    for k in range(3):
        p = max(2, pbase + rng.choice([-1, 0, 0, 1])); broad = rng.below(p)
        p = max(2, p + [-2, 0, 2][k]); broad = broad % p
        units = [rng.choice([1, 1, 1, 2]) for i in range(p)]; units[broad] = rng.choice([6, 7, 8, 10])
        broad_polarity = rng.choice([0, 1]); alignment = rng.choice([0, 0, 1])
        motifs.append((units, broad, broad_polarity, alignment))
    values = list(range(-3, 4))
    # Weights in ppm: .035+.15(1-w)^3, .08+.11(1-w), .10+.09(1-w), .30, .23, .12+.15w, .04+.05w^2, floored.
    om = PPM - weight
    weights = [35000 + 15 * om**3 // (100 * PPM * PPM), 80000 + 11 * om // 100, 100000 + 9 * om // 100,
               300000, 230000, 120000 + 15 * weight // 100, 40000 + 5 * weight * weight // (100 * PPM)]
    if weight < 170000: weights = [120000, 240000, 280000, 200000, 110000, 40000, 10000]
    if weight > 870000: weights = [10000, 20000, 70000, 170000, 260000, 320000, 150000]
    words = []
    perm = list(range(3)); rng.shuffle(perm)
    period = rng.choice([3, 3, 4])
    phrase = []
    for i in range(period):
        v = rng.choices(values, weights); f = rng.below(2); o = rng.choice([-1, 0, 0, 0, 1])
        phrase.append((perm[i % 3], v, f, o))
    if all(abs(q[1]) >= 2 for q in phrase):
        v = phrase[1]; phrase[1] = (v[0], 0, v[2], v[3])
    for i, w in enumerate(widths):
        m, v, flip, offset = phrase[i % period]
        if i >= period and rng.chance(500000): v = clamp(v + rng.choice([-1, 1]))
        words.append((w, m, v, flip, offset))
    start = rng.choice([0, 0, 0, 1]); end = n - rng.choice([0, 0, 0, 1]); end = max(start + 3, min(n, end))
    if start == 0 and end == n and a[11] % 4 != 0:
        if a[12] & 1: start = 1
        else: end = n - 1
    span = end - start; shift = rng.choice([1, 1, 2, span - 1]) % span or 1
    direction = rng.choice([-1, 1]); shift = (direction * shift) % span
    B = words[:]; sub = words[start:end]; B[start:end] = sub[shift:] + sub[:shift]
    change = rng.below(n); change_span = rng.choice([1, 2, 2, 3]); change_end = min(n, change + change_span)
    delta = rng.choice([-2, -1, 1, 2])
    for i in range(change, change_end):
        w, m, v, f, o = B[i]; B[i] = (w, m, clamp(v + delta), f, o)
    C = B[:]; cstart = max(0, min(n - 2, change + direction))
    for i in range(cstart, min(n, cstart + change_span)):
        w, m, v, f, o = C[i]
        # delta // 2 is floor division: -1 // 2 == -1.
        C[i] = (w, m, clamp(v + delta // 2), 1 - f if rng.chance(450000) else f, o)
    sequences = [[0, 1, 0, 1, 0, 2, 0, 1], [0, 1, 2, 0, 1, 2, 0, 1], [0, 1, 1, 0, 2, 0, 1, 0], [0, 1, 0, 2, 1, 0, 2, 0], [0, 0, 1, 2, 1, 0, 1, 0]]
    seq = rng.choice(sequences)[:count]
    if count >= 6 and rng.chance(700000): seq[-1] = 0
    field = []; specs = []; y = 0

    def motif(word, shade=0, inverse=False):
        w, m, v, f, o = word; units, broad, pola, align = motifs[m]
        v = clamp(v + shade)
        if v == 3 or v == -3:
            out = [1 if v == 3 else 0] * w
            if (m + f + o) % 3 != 0: out[max(1, w // 3)] = 0 if v == 3 else 1
            return out if not inverse else [1 - x for x in out]
        ps = units[:]
        while len(ps) * 2 > w:
            ii = min((i for i in range(len(ps)) if i != ps.index(max(ps))), key=lambda i: ps[i]); ps.pop(ii)
        bi = ps.index(max(ps)); parts = partition(w, ps, 2)
        duty = {-2: 18, -1: 35, 0: 50, 1: 68, 2: 84}[v]; out = []
        for i, k in enumerate(parts):
            if i == bi:
                dom = 1 if v >= 1 else 0 if v <= -1 else pola
                amount = max(1, min(k, rnd(k * (83 if abs(v) < 2 else 96), abs(v) < 2 and k == 50)))
                ink_n = amount if dom else k - amount
                if abs(v) == 2 and (m + f) % 3 == 0: ink_n = k if v > 0 else 0
                if abs(v) >= 1 and m == 0 and k >= 4 and (f + align) % 2 == 0: ink_n = k if v > 0 else 0
            else:
                up = i % 3 != 0 and ((duty == 18 and k == 65) or (duty == 35 and k == 62))
                ink_n = max(1, min(k - 1, rnd(k * duty + (45 if i % 3 == 0 else -20), up)))
                if abs(v) == 2 and k >= 3 and (i + m) % 4 == 0: ink_n = k if v > 0 else 0
                if abs(v) >= 2 and m == 0 and i % 2 == 0: ink_n = k if v > 0 else 0
            part = [1] * ink_n + [0] * (k - ink_n)
            if (i + align) % 3 == 2: part = part[::-1]
            out += part
        if f: out = out[::-1]
        if o: out = out[o % w:] + out[:o % w]
        return out if not inverse else [1 - x for x in out]

    for r, h in enumerate(heights):
        ws = [words, B, C][seq[r]][:]
        if seq[r] == 0 and r > 0 and r != count - 1:
            i = change % n; j = (i + 1) % n
            w, m, v, f, o = ws[i]; u, mm, vv, ff, oo = ws[j]; q = min(3, max(0, u - 8))
            d = 1 if (a[13] & 1) else -1
            ws[i] = (w + q, m, clamp(v + d), f, o); ws[j] = (u - q, mm, vv, ff, oo)
        if r > 1 and seq[r] == 2:
            i = change % n; j = (i + 1) % n
            w, m, v, f, o = ws[i]; u, mm, vv, ff, oo = ws[j]; q = min(4, max(0, u - 8))
            ws[i] = (w + q, m, v, f, o); ws[j] = (u - q, mm, vv, ff, oo)

        def build(local=False):
            bits = []
            for g, word in enumerate(ws):
                shade = 0; inv = False
                if local and (change <= g < change_end):
                    shade = 1 if word[2] <= 0 else -1
                    inv = (g == change and (a[6] & 3) == 0)
                bits += motif(word, shade, inv)
            return bits
        top = build(); bottom = build(True)
        split = h if h < 12 or (r + int(a[7])) % 3 != 0 else (h // 2 if (a[8] & 1) else 2 * h // 3)
        for j in range(h): field.append((top if j < split else bottom)[:])
        specs.append({'y': y, 'h': h, 'words': ws, 'split': split, 'phrase': seq[r]}); y += h
    field, development = develop_field(a, field, specs, motif, change, change_end)
    field, accent_info = punctuate(a, field)
    assert len(field) == H and all(len(row) == W for row in field)
    rs = runs(field); paths = ['', '', '']
    for x, y, w, h, c in rs: paths[c - 1] += f'M{x} {y}h{w}v{h}h-{w}z'
    svg = f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 300 420" shape-rendering="crispEdges"><rect width="300" height="420" fill="{PAPER}"/><g transform="translate(30 48) scale(2 3)"><path fill="{INK}" d="{paths[0]}"/>'
    if paths[2]: svg += f'<path fill="{ACCENT}" d="{paths[2]}"/>'
    svg += '</g></svg>'
    cells = sum(sum(x != 0 for x in row) for row in field)
    return svg, {'version': VERSION, 'cells': cells, 'coverage': cells / CELLS, 'weight_ppm': weight,
                 'widths': widths, 'heights': heights, 'rows': specs, 'motifs': motifs, 'rects': len(rs),
                 'sequence': seq, **development, 'accent': accent_info}


def develop_field(address, field, specs, motif, change, change_end):
    # `before` is the exact fraction cells / CELLS; every threshold is cross multiplied.
    cells = sum(v != 0 for row in field for v in row)
    digest = hashlib.sha256(address + b'reprise-development-01').digest()
    # pressure = min(1, max(0, (before - .76) / .16, max(0, (d0/255 - .90) / .10) * .90)), exactly:
    # (before - .76) / .16 = (100 cells - 948480) / 199680 and the tail is (2 d0 - 459) 9 / 510.
    # pressure is the fraction pressure / DEN.
    p_cov = max(0, 100 * cells - 948480) * 510
    p_tail = max(0, 2 * digest[0] - 459) * 9 * 199680
    pressure = min(DEN, max(p_cov, p_tail))
    sustain_word = hashlib.sha256(address + b'reprise-sustain-01').digest()
    sustained = cells * 100 > 80 * CELLS and int.from_bytes(sustain_word[:4], 'big') % 3 == 0
    if cells * 100 < 27 * CELLS or sustained:
        pressure = 0
    focus = []
    if 100 * pressure >= 16 * DEN:
        n = len(specs[0]['words'])
        count = len(specs)
        heavy = cells * 100 >= 53 * CELLS
        first = specs[0]['words']
        order = sorted(range(n), key=lambda i: (
            -(first[i][0] + (first[i][2] if heavy else -first[i][2]) * 2
              + (7 if i not in (0, n - 1) else 0)),
            (i + digest[1]) % n))
        target = order[digest[2] % min(2, n)]
        signature = (first[target][1], first[target][3], first[target][4])
        # Distances are doubled so the centre stays an integer.
        center2 = 2 * sum(w[0] for w in first[:target]) + first[target][0]
        for r, st in enumerate(specs):
            ws = [tuple(w) for w in st['words']]
            ph = st['phrase']
            options = []
            xx = 0
            for g, (w, m, v, f, o) in enumerate(ws):
                if m == signature[0]:
                    options.append((int(f != signature[1]) + int(o != signature[2]),
                                    abs(2 * xx + w - center2), g))
                xx += w
            if not options:
                continue
            g = min(options)[2]
            w, m, v, f, o = ws[g]
            envelope = [35, 100, 78][ph] if r not in (0, count - 1) else 25
            if cells * 100 > 80 * CELLS:
                envelope = max(envelope, 65 if ph == 0 else 90)
            # amount = pressure * envelope, as the fraction amount / (100 DEN)
            amount = pressure * envelope
            steps = min(4, (4 * amount + 38 * DEN) // (100 * DEN))
            if steps == 0:
                continue
            side = 1 if digest[3] & 1 else -1
            j = g + side
            if not 0 <= j < n:
                j = g - side
            ww, mm, vv, ff, oo = ws[j]
            transfer = min(max(0, ww - 8), (7 * amount + 25 * DEN) // (100 * DEN))
            if transfer:
                ws[j] = (ww - transfer, mm, vv, ff, oo)
                w += transfer
            new_v = clamp(v + (-steps if heavy else steps))
            ws[g] = (w, m, new_v, f, o)
            if heavy and cells * 100 > 83 * CELLS and ph != 0 and amount > 56 * DEN and digest[5] % 3 != 0:
                ww, mm, vv, ff, oo = ws[j]
                ws[j] = (ww, mm, clamp(vv - 1), ff, oo)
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
    return field, {'original_cells': cells, 'development_pressure': pressure / DEN,
                   'developed': bool(focus), 'sustained': sustained, 'focus': focus}


def punctuate(address, field):
    digest = hashlib.sha256(address + b'reprise-development-01').digest()
    if int.from_bytes(digest[12:14], 'big') >= 6554:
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
                if any(b[0] - (a[0] + a[2]) > 4 for a, b in zip(group, group[1:])):
                    continue
                area = sum(q[2] * q[3] for q in group)
                span = group[-1][0] + group[-1][2] - group[0][0]
                # .006 <= area / CELLS <= .024, area <= .13 ink, span <= .24 W, exactly.
                if not (6 * CELLS <= area * 1000 <= 24 * CELLS and area * 100 <= ink_area * 13):
                    continue
                if span * 100 > W * 24:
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
    return field, {'rectangles': [list(q[:4]) for q in group], 'area_cells': area, 'candidates': len(candidates)}


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description='Render one address with mapping ' + VERSION)
    parser.add_argument('address')
    parser.add_argument('--output', default='score.svg')
    args = parser.parse_args()
    svg, info = generate(args.address)
    Path(args.output).write_text(svg)
    print(json.dumps(info, indent=2))
