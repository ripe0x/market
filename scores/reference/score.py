"""Actions score: one motif and its shifted answer, in an A B A B A sequence.

The raw 20 byte address is carried by differential two bit states. Six lanes
per group provide structure; two independently readable lanes carry data.
All variable decoding rules depend only on an already recovered prefix.
"""
from __future__ import annotations
import re

W, H = 64, 300
THEMES = (
    (0,0,1,2,0,0,1,2), (0,1,0,2,0,1,0,2),
    (0,0,1,0,2,1,0,0), (1,0,2,0,1,0,2,0),
    (0,3,1,0,0,3,1,0), (1,0,0,2,1,0,0,2),
    (0,0,3,1,0,0,3,1), (0,1,2,0,3,1,2,0),
)
METERS = (
    (60,60,60,60), (48,72,48,72), (72,48,72,48), (36,84,84,36),
    (84,36,36,84), (48,48,96,48), (36,60,84,60), (84,60,60,36),
)
BASE = (0b10101010, 0b11111111, 0b00010001, 0b11001100)
TOGGLES = ((16,1), (128,1), (128,4), (32,1))
ORDERS = ((7,5,3,1,6,2), (6,5,4,3,2,1),
          (4,0,6,3,5,1), (7,6,3,2,4,1))
# Heavy stripes become broad ribbons separated by thin intervals. Open and
# paired motifs retain their distinct spacing even in the heaviest scores.
LEVELS = ((2,3,4,6), (3,4,5,6), (0,1,1,2), (2,3,4,4))
FAMILY_NAMES = ('stripe', 'mass', 'open', 'pulse')


def addr(address: str) -> bytes:
    if not isinstance(address, str):
        raise ValueError('Expected a 20 byte hexadecimal address')
    value = address.lower().removeprefix('0x')
    if not re.fullmatch('[0-9a-f]{40}', value):
        raise ValueError('Expected a 20 byte hexadecimal address')
    return bytes.fromhex(value)


def rotate(mask: int, phase: int) -> int:
    phase %= 8
    return ((mask << phase) | (mask >> ((8-phase) % 8))) & 255


def alphabet(family: int, phase: int, density: int, anchor=False) -> tuple:
    structural = (BASE[family] if anchor else
                  sum(1 << bit for bit in ORDERS[family][:LEVELS[family][density]]))
    a, b = TOGGLES[family]
    return tuple(rotate(structural ^ (a if state & 2 else 0)
                        ^ (b if state & 1 else 0), phase) for state in range(4))


def structure(opening: int) -> dict:
    theme = list(THEMES[opening & 7])
    theme[0] = 0
    if opening & 8:
        theme = theme[:1] + theme[:0:-1]
    phases = [0] + [((g//2 + (opening >> 2)) & 1)
                    if theme[g] in (0,3) else 0 for g in range(1,8)]
    return {'theme': tuple(theme), 'phases': tuple(phases), 'density': opening >> 2}


def arrangement(measure: int, theme: tuple) -> tuple:
    """B is the same motif rotated one group left; phases stay in place."""
    return theme[1:]+theme[:1] if measure % 2 else theme


def trace(address: str) -> dict:
    data = addr(address)
    opening = data[0] >> 4
    s = structure(opening)
    theme, phases, density = s['theme'], s['phases'], s['density']
    heights = (60,) + METERS[data[0] & 7]
    states, rows, measures, y = [0]*8, [], [], 0
    for r, height in enumerate(heights):
        families = arrangement(r, theme)
        low, high = [], []
        for g in range(8):
            nibble = (data[r*4+g//2] >> (4 if g%2 == 0 else 0)) & 15
            p = states[g] ^ (nibble >> 2)
            q = p ^ (nibble & 3)
            states[g] = q
            low.append(alphabet(families[g], phases[g], density, r == 0 and g == 0)[p])
            high.append(alphabet(families[g], phases[g], density, r == 0 and g == 0)[q])
        half = height//2
        rows.extend(({'y': y, 'h': half, 'masks': low, 'families': list(families), 'measure': r, 'half': 0},
                     {'y': y+half, 'h': height-half, 'masks': high, 'families': list(families), 'measure': r, 'half': 1}))
        measures.append({'index': r, 'y': y, 'h': height,
                         'phrase': 'B' if r % 2 else 'A', 'families': list(families)})
        y += height
    assert y == H
    occupied = sum(row['h']*sum(mask.bit_count() for mask in row['masks']) for row in rows)
    return {'rows': rows, 'measures': measures, 'opening': opening,
            'themes': {'A': list(theme), 'B': list(arrangement(1,theme))},
            'sequence': ['A','B','A','B','A'], 'meter': list(heights),
            'phases': list(phases), 'density': density, 'coverage': occupied/(W*H)}


def score(address: str) -> list:
    return [(row['y'],row['h'],row['masks']) for row in trace(address)['rows']]


def grid(rows: list) -> list:
    pixels = []
    for y, height, masks in rows:
        if y != len(pixels):
            raise ValueError('Score rows must be contiguous')
        line = [(mask >> (7-j)) & 1 for mask in masks for j in range(8)]
        pixels.extend([line.copy() for _ in range(height)])
    return pixels


def decode(pixels: list) -> str:
    """Recover the full address, then verify every cell against its score."""
    if len(pixels) != H or any(len(row) != W for row in pixels):
        raise ValueError('Expected a 64 by 300 binary field')
    if any(value not in (0,1) for row in pixels for value in row):
        raise ValueError('Expected binary cells')
    def mask(y,g):
        return sum(int(pixels[y][g*8+j]) << (7-j) for j in range(8))
    def state(value,family,phase,density,anchor=False):
        try:
            return alphabet(family,phase,density,anchor).index(value)
        except ValueError as exc:
            raise ValueError('Field contains an invalid motif state') from exc
    p = state(mask(0,0),0,0,0,True)
    q = state(mask(59,0),0,0,0,True)
    opening = (p << 2) | (q ^ p)
    s = structure(opening)
    theme, phases, density = s['theme'], s['phases'], s['density']
    data, states, y = bytearray(), [0]*8, 0
    for r in range(5):
        height = METERS[data[0] & 7][r-1] if r else 60
        families = arrangement(r,theme)
        nibbles = []
        for g in range(8):
            anchor = r == 0 and g == 0
            p = state(mask(y,g),families[g],phases[g],density,anchor)
            q = state(mask(y+height-1,g),families[g],phases[g],density,anchor)
            nibbles.append(((p ^ states[g]) << 2) | (q ^ p))
            states[g] = q
        data.extend((nibbles[g] << 4) | nibbles[g+1] for g in range(0,8,2))
        y += height
    address = '0x'+data.hex()
    if grid(score(address)) != [list(row) for row in pixels]:
        raise ValueError('Decoded address does not reproduce the complete field')
    return address


def rectangles(rows: list) -> list:
    """Merge identical horizontal spans across adjacent score rows."""
    out, active = [], {}
    for y, height, masks in rows:
        line = [(mask >> (7-j)) & 1 for mask in masks for j in range(8)]
        spans, x = [], 0
        while x < W:
            if not line[x]:
                x += 1
                continue
            start = x
            while x < W and line[x]:
                x += 1
            spans.append((start*4,(x-start)*4))
        following = {}
        for key in spans:
            if key in active:
                index = active[key]
                out[index][3] += height
            else:
                index = len(out)
                out.append([key[0],y,key[1],height])
            following[key] = index
        active = following
    return out


if __name__ == '__main__':
    import json, random, sys, time
    from pathlib import Path
    rng = random.Random(43061)
    addresses = ['00'*20,'ff'*20,'aa'*20,'55'*20,'01'*20,'80'*20]
    addresses += [f'{n:x}'+'0'*39 for n in range(16)]
    addresses += [rng.randbytes(20).hex() for _ in range(128)]
    corpus_count = 0
    if len(sys.argv) > 1:
        corpus = json.loads(Path(sys.argv[1]).read_text())
        addresses += [addr(sample['address'] if isinstance(sample,dict) else sample).hex()
                      for sample in corpus]
        corpus_count = len(corpus)
    coverage, segments = [], []
    decode_seconds = 0
    started = time.perf_counter()
    for address in addresses:
        rows = score(address)
        pixels = grid(rows)
        began_decode = time.perf_counter()
        assert decode(pixels) == '0x'+address
        decode_seconds += time.perf_counter()-began_decode
        reconstructed = [[0]*W for _ in range(H)]
        boxes = rectangles(rows)
        for x,y,w,h in boxes:
            for row in reconstructed[y:y+h]:
                row[x//4:(x+w)//4] = [1]*(w//4)
        assert pixels == reconstructed
        t = trace(address)
        a, b = t['themes']['A'], t['themes']['B']
        assert b == a[1:]+a[:1]
        assert len({i for i,f in enumerate(a) if f == 1}
                   ^ {i for i,f in enumerate(b) if f == 1}) >= 2
        assert t['sequence'] == ['A','B','A','B','A']
        for r, phrase in enumerate(t['sequence']):
            assert t['rows'][r*2]['families'] == t['themes'][phrase]
            assert t['rows'][r*2+1]['families'] == t['themes'][phrase]
        coverage.append(t['coverage'])
        segments.append(len(boxes))
    damaged = grid(score(addresses[0]))
    damaged[1][0] ^= 1
    try:
        decode(damaged)
    except ValueError:
        pass
    else:
        raise AssertionError('Interior corruption was accepted')
    for family in range(4):
        assert len(set(ORDERS[family])) == 6
        assert sum(1 << bit for bit in ORDERS[family]) & (TOGGLES[family][0] | TOGGLES[family][1]) == 0
        lower, upper = ((2,6),(3,6),(0,2),(2,4))[family]
        assert all(lower <= level <= upper for level in LEVELS[family])
        for density in range(4):
            for phase in (0,1):
                assert len(set(alphabet(family,phase,density))) == 4
    for malformed in ('','0x12','g'*40,'a'*39,'a'*41,' '+'a'*40):
        try:
            score(malformed)
        except ValueError:
            pass
        else:
            raise AssertionError('Malformed address was accepted')
    assert score('0X'+'AB'*20) == score('ab'*20)
    print(json.dumps({'cases':len(addresses),'distinctAddresses':len(set(addresses)),'recovery':'passed',
                      'additionalCorpusCases':corpus_count,'ABRecurrence':'passed',
                      'rectangleReconstruction':'passed','interiorCorruption':'rejected',
                      'coverage':[round(min(coverage),4),round(max(coverage),4)],
                      'rectangles':[min(segments),max(segments)],
                      'strictDecodeMeanMs':round(decode_seconds*1000/len(addresses),3),
                      'validationSeconds':round(time.perf_counter()-started,3)},indent=2))
