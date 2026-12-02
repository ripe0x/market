#!/usr/bin/env python3
"""Mock generator for Actions token card directions.

Writes the exact SVG strings (and metadata JSON) a Solidity renderer would return for each
direction and state. Every value is built the way Solidity would build it: integer math only,
fixed text fragments, numbers through toString-style helpers, colors through integer HSL to hex,
identity from keccak256 of addresses. No floats reach an SVG.

Usage: python3 design/actions-cards/render.py   (writes design/actions-cards/out/)
"""

import json
import os
import sys
from collections import Counter

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "out")

# ---------------------------------------------------------------------------------------------
# keccak256 (pure Python, Ethereum padding)
# ---------------------------------------------------------------------------------------------

_RC = [
    0x0000000000000001, 0x0000000000008082, 0x800000000000808A, 0x8000000080008000,
    0x000000000000808B, 0x0000000080000001, 0x8000000080008081, 0x8000000000008009,
    0x000000000000008A, 0x0000000000000088, 0x0000000080008009, 0x000000008000000A,
    0x000000008000808B, 0x800000000000008B, 0x8000000000008089, 0x8000000000008003,
    0x8000000000008002, 0x8000000000000080, 0x000000000000800A, 0x800000008000000A,
    0x8000000080008081, 0x8000000000008080, 0x0000000080000001, 0x8000000080008008,
]
_ROT = [[0, 36, 3, 41, 18], [1, 44, 10, 45, 2], [62, 6, 43, 15, 61], [28, 55, 25, 21, 56], [27, 20, 39, 8, 14]]
_M = (1 << 64) - 1


def _f(a):
    for rc in _RC:
        c = [a[x][0] ^ a[x][1] ^ a[x][2] ^ a[x][3] ^ a[x][4] for x in range(5)]
        d = [c[(x - 1) % 5] ^ (((c[(x + 1) % 5] << 1) | (c[(x + 1) % 5] >> 63)) & _M) for x in range(5)]
        a = [[a[x][y] ^ d[x] for y in range(5)] for x in range(5)]
        b = [[0] * 5 for _ in range(5)]
        for x in range(5):
            for y in range(5):
                r = _ROT[x][y]
                b[y][(2 * x + 3 * y) % 5] = ((a[x][y] << r) | (a[x][y] >> (64 - r))) & _M if r else a[x][y]
        a = [[b[x][y] ^ ((~b[(x + 1) % 5][y]) & b[(x + 2) % 5][y]) for y in range(5)] for x in range(5)]
        a[0][0] ^= rc
    return a


def keccak(data: bytes) -> bytes:
    rate = 136
    p = bytearray(data) + b"\x01" + b"\x00" * ((-len(data) - 2) % rate) + b"\x80"
    if len(p) % rate:
        raise AssertionError
    a = [[0] * 5 for _ in range(5)]
    for off in range(0, len(p), rate):
        for i in range(rate // 8):
            x, y = i % 5, i // 5
            a[x][y] ^= int.from_bytes(p[off + 8 * i: off + 8 * i + 8], "little")
        a = _f(a)
    out = b"".join(a[i % 5][i // 5].to_bytes(8, "little") for i in range(4))
    return out


assert keccak(b"").hex() == "c5d2460186f7233c927e7db2dcc703c0e500b653ca82273b7bfad8045d85a470"

# ---------------------------------------------------------------------------------------------
# Cost counters (feed the gas model) and contrast records (feed the accessibility check)
# ---------------------------------------------------------------------------------------------

C = Counter()
PAIRS = []  # (fill, ground, size_px, text) for every text element drawn
FORCE_HUE = None  # set by the contrast sweep


def reset():
    C.clear()
    PAIRS.clear()


# ---------------------------------------------------------------------------------------------
# Solidity-mirroring helpers
# ---------------------------------------------------------------------------------------------


def s(n: int) -> str:
    """Strings.toString."""
    C["num"] += 1
    return str(int(n))


def hexaddr(a: str) -> str:
    """Strings.toHexString(address): lowercase."""
    C["num"] += 1
    return "0x" + a[2:].lower()


def short(a: str) -> str:
    """'0xdfdb…fa81' (unicode ellipsis literal)."""
    h = hexaddr(a)
    return h[:6] + "…" + h[-4:]


def eth(wei: int) -> str:
    """ActionsRenderer._eth: up to four decimals, rounded down, trailing zeros dropped (no unit)."""
    C["num"] += 1
    whole = wei // 10**18
    frac = (wei % 10**18) // 10**14
    if frac == 0:
        return str(whole)
    d = str(frac).rjust(4, "0").rstrip("0")
    return f"{whole}.{d}"


def left(sec: int) -> str:
    """ActionsRenderer._left."""
    C["num"] += 1
    d, h, m = sec // 86400, (sec % 86400) // 3600, (sec % 3600) // 60
    if d:
        return f"{d}d {h}h"
    if h:
        return f"{h}h {m}m"
    return f"{m}m"


def dur(sec: int) -> str:
    """A span: '7d', '5d 6h', '9h'."""
    C["num"] += 1
    d, h = sec // 86400, (sec % 86400) // 3600
    if d and h:
        return f"{d}d {h}h"
    if d:
        return f"{d}d"
    return f"{h}h"


MONTHS = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]


def date(ts: int) -> str:
    """'14 Dec 2026' via Hinnant's civil_from_days, integer only."""
    C["num"] += 3
    z = ts // 86400 + 719468
    era = z // 146097
    doe = z - era * 146097
    yoe = (doe - doe // 1460 + doe // 36524 - doe // 146096) // 365
    y = yoe + era * 400
    doy = doe - (365 * yoe + yoe // 4 - yoe // 100)
    mp = (5 * doy + 2) // 153
    d = doy - (153 * mp + 2) // 5 + 1
    m = mp + 3 if mp < 10 else mp - 9
    if m <= 2:
        y += 1
    return f"{d} {MONTHS[m - 1]} {y}"


NAME_MAX = 32  # proposed: sanitize to 32 (today 24); each layout truncates further with an ellipsis


def coll_name(raw: str) -> str:
    """ActionsRenderer._collection: keep [A-Za-z0-9 ._-], cap at NAME_MAX."""
    ok = [ch for ch in raw if ch.isascii() and (ch.isalnum() or ch in " ._-")]
    return "".join(ok)[:NAME_MAX]


def fit(text: str, n: int) -> str:
    """Layout truncation: at most n characters, ellipsis when cut (byte-safe: input is ASCII)."""
    if len(text) <= n:
        return text
    return text[: n - 1].rstrip() + "…"


def hsl(h: int, sat: int, lig: int) -> str:
    """Integer HSL -> '#rrggbb'. h 0..359, sat/lig 0..100. Mirrors a ~40-line Solidity function."""
    C["hsl"] += 1
    if FORCE_HUE is not None:
        h = FORCE_HUE % 360
    c = (100 * 1000 - abs(2 * lig * 1000 - 100 * 1000)) * sat // 100  # chroma x1000, 0..100k
    hp = h % 120
    x = c * (60 - abs(hp - 60)) // 60
    m = lig * 1000 - c // 2
    sector = h // 60
    r, g, b = [(c, x, 0), (x, c, 0), (0, c, x), (0, x, c), (x, 0, c), (c, 0, x)][sector]
    to = lambda v: (v + m) * 255 // 100000
    return "#" + "".join(f"{to(v):02x}" for v in (r, g, b))


def seed(addr: str) -> bytes:
    """keccak256(abi.encodePacked(address))."""
    C["hash"] += 1
    return keccak(bytes.fromhex(addr[2:]))


def hue(sd: bytes, i: int = 0) -> int:
    return (sd[i] << 8 | sd[i + 1]) % 360


# ---- schedule math (ExchangeAction.priceAt) ----


def price_at(sc, t):
    sp, ep, st, et = sc
    if t >= et:
        return ep
    if t <= st:
        return sp
    el, du = t - st, et - st
    return sp - (sp - ep) * el // du if ep < sp else sp + (ep - sp) * el // du


def curve(sc, now, x0, y0, w, h):
    """Polyline of a price schedule in a box, plus the 'now' marker.

    Window: [startTime, endTime + span/4] so the flat tail after the end is visible. A fixed price
    is a flat line at mid-height with the marker at the middle. Integer math only.
    Returns (points[(x,y)], marker(x,y), flat).
    """
    sp, ep, st, et = sc
    if sp == ep or st == et:
        ym = y0 + h // 2
        return [(x0, ym), (x0 + w, ym)], (x0 + w // 2, ym), True
    span = et - st
    tw = et + span // 4
    hi, lo = max(sp, ep), min(sp, ep)
    X = lambda t: x0 + (min(max(t, st), tw) - st) * w // (tw - st)
    Y = lambda p: y0 + (hi - p) * h // (hi - lo)
    pts = [(X(st), Y(sp)), (X(et), Y(ep)), (x0 + w, Y(ep))]
    return pts, (X(now), Y(price_at(sc, now))), False


def pts_attr(pts):
    return " ".join(s(x) + "," + s(y) for x, y in pts)


# ---- SVG fragments ----

SANS = "ui-sans-serif,system-ui,-apple-system,'Segoe UI',Helvetica,Arial,sans-serif"
MONO = "ui-monospace,SFMono-Regular,Menlo,Consolas,'Liberation Mono',monospace"


def T(x, y, size, fill, body, ground, extra=""):
    """<text>. Records the (fill, ground) pair for the contrast check."""
    C["pieces"] += 9
    PAIRS.append((fill, ground, size, body))
    ex = (" " + extra) if extra else ""
    return f'<text x="{s(x)}" y="{s(y)}" font-size="{s(size)}" fill="{fill}"{ex}>{body}</text>'


def R(x, y, w, h, fill, extra=""):
    C["pieces"] += 9
    ex = (" " + extra) if extra else ""
    return f'<rect x="{s(x)}" y="{s(y)}" width="{s(w)}" height="{s(h)}" fill="{fill}"{ex}/>'


# ---------------------------------------------------------------------------------------------
# Chain reads -> one model shared by every direction (what the renderer would compute once)
# ---------------------------------------------------------------------------------------------

STATUS_LABEL = {"live": "Live", "nfs": "Not for sale", "expired": "Expired", "busy": "Busy"}


def model(st):
    k = st["kind"]
    now = st["now"]
    m = {"kind": k, "order": st["order"], "now": now}
    m["oseed"] = seed(st["order"])
    m["ohue"] = hue(m["oseed"])
    dl = st["deadline"]
    expired = dl != 0 and now >= dl
    m["expires"] = "Never" if dl == 0 else ("Ended " + date(dl) if expired else "in " + left(dl - now))
    m["left"] = None if dl == 0 or expired else left(dl - now)
    m["fee"] = s(st.get("fee_bps", 0) // 100) + "% (" + s(st.get("fee_bps", 0)) + " bps)" if "fee_bps" in st else None

    if k in ("listing", "offer"):
        m["coll"] = st["nft"]
        m["cseed"] = seed(st["nft"])
        m["chue"] = hue(m["cseed"])
        m["cname"] = coll_name(st["nft_name"])
    elif k == "reserved":
        m["coll"] = st["target"]
        m["cseed"] = seed(st["target"])
        m["chue"] = hue(m["cseed"])
        m["cname"] = coll_name(st["target_name"])
    else:
        m["coll"] = st["action"]
        m["cseed"] = seed(st["action"])
        m["chue"] = hue(m["cseed"])
        m["cname"] = None

    sched, active, price = None, True, None
    if k == "listing":
        m["label"] = "Listing"
        m["token"] = "#" + s(st["token_id"])
        sched = st["ask"]
        active = st["ask_active"] and not expired
        price = price_at(sched, now) if active else None
        m["price_label"] = "Asking price"
        m["line"] = "Owner may claim the NFT. Anyone may buy this Actions token."
        m["line_short"] = "Owner claims · anyone buys"
        rl = st.get("max_royalty_bps")
        m["facts"] = [
            ("Schedule", sched_text(sched) if active else "—"),
            ("Fee", m["fee"]),
            ("Royalty limit", (s(rl // 100) + "%") if active and rl is not None else "—"),
            ("Owner", short(st["owner"])),
            ("Issuer", short(st["issuer"])),
            ("Expires", m["expires"]),
        ]
    elif k == "offer":
        m["label"] = "Offer"
        m["token"] = "any token" if st["any_token"] else "#" + s(st["token_id"])
        sched = st["schedule"]
        price = price_at(sched, now) if not expired else None
        m["price_label"] = "Offer price"
        n_left = st["max_exec"] - st["done"]
        m["exec"] = (st["done"], st["max_exec"], n_left)
        m["line"] = "Anyone may execute with a matching NFT; it goes to this token's owner."
        m["line_short"] = "Anyone with a match"
        m["facts"] = [
            ("Schedule", sched_text(sched)),
            ("Left", s(n_left) + " of " + s(st["max_exec"])),
            ("Funding", eth(st["funding"]) + " ETH"),
            ("Fee", m["fee"]),
            ("Issuer", short(st["issuer"])),
            ("Expires", m["expires"]),
        ]
    elif k == "reserved":
        m["label"] = "Reserved action"
        m["token"] = None
        price = st["price"] if not expired else None
        sched = (st["price"], st["price"], 0, 0)
        m["price_label"] = "Price"
        who = "Owner only" if st["owner_only"] else "Anyone"
        m["line"] = ("The owner of this Actions token may execute." if st["owner_only"] else "Anyone may execute.")
        m["line_short"] = who
        m["facts"] = [
            ("Target", short(st["target"])),
            ("Executes", who),
            ("Price", eth(st["price"]) + " ETH"),
            ("Owner", short(st["owner"])),
            ("Issuer", short(st["issuer"])),
            ("Expires", m["expires"]),
        ]
    else:
        m["label"] = "Unrecognized action"
        m["token"] = None
        m["price_label"] = None
        m["line"] = "Not a Market action. Check before trading."
        m["line_short"] = "Check before trading"
        m["facts"] = [
            ("Action", short(st["action"])),
            ("Owner", short(st["owner"])),
            ("Issuer", short(st["issuer"])),
            ("Expires", m["expires"]),
        ]

    m["sched"] = sched
    m["price"] = price
    m["price_text"] = eth(price) if price is not None else "—"

    if expired:
        status = "expired"
    elif st.get("busy"):
        status = "busy"
    elif k == "listing" and not active:
        status = "nfs"
    else:
        status = "live"
    m["status"] = status
    txt = STATUS_LABEL[status]
    if status == "live" and m["left"]:
        txt = "Live, " + m["left"] + " left"
    m["status_text"] = txt
    return m


def sched_text(sc):
    sp, ep, st, et = sc
    if sp == ep or st == et:
        return "Fixed " + eth(sp) + " ETH"
    arrow = " → "
    return eth(sp) + arrow + eth(ep) + " / " + dur(et - st)


def subject(m, n):
    """'Shapes #1135' fitted to n characters, cutting the collection name, never the token id."""
    if m["kind"] == "unknown":
        return "Unknown action"
    tok = m["token"]
    name = m["cname"] or short(m["coll"])
    if tok is None:
        return fit(name, n)
    room = n - len(tok) - 1
    return fit(name, room) + " " + tok


# ---------------------------------------------------------------------------------------------
# Directions. Each takes the model and returns the SVG string.
# ---------------------------------------------------------------------------------------------


def svg_open(w, h, extra=""):
    return f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="0 0 {w} {h}"{extra}>'


# ---- Today (port of the deployed ActionsRenderer, for reference and calibration) ----


def d_today(m):
    g = "#0b0d0e"
    k = m["kind"]
    if k == "listing":
        l1 = "Holds " + fit(m["cname"], 24) + " " + m["token"]
        l2 = ("Price " + m["price_text"] + " ETH") if m["price"] is not None else "Not for sale"
        l3 = "Owner may claim the NFT"
    elif k == "offer":
        l1 = fit(m["cname"], 24) + " " + m["token"]
        l2 = "Price " + m["price_text"] + " ETH"
        d, mx, n = m["exec"]
        l3 = s(n) + " of " + s(mx) + " left"
    elif k == "reserved":
        l1 = fit(m["cname"], 24)
        l2 = "Price " + eth(m["sched"][0]) + " ETH"
        l3 = "Owner may execute" if m["line_short"] == "Owner only" else "Anyone may execute"
    else:
        l1 = short(m["coll"]).replace("…", "...")
        l2 = "Not a Market action"
        l3 = "Check before trading"
    st = {"expired": "Expired", "busy": "Busy"}.get(m["status"]) or (
        "Live, " + m["left"] + " left" if m["left"] else "Live")
    return "".join([
        svg_open(350, 350),
        '<rect width="350" height="350" fill="#0b0d0e"/><rect x="12" y="12" width="326" height="326" fill="none" stroke="#2a3136"/>',
        '<g font-family="monospace" fill="#e6eef1">',
        T(28, 52, 13, "#8ea0a8", "MARKET ORDER", g),
        T(28, 96, 22, "#e6eef1", m["label"], g),
        T(28, 150, 15, "#e6eef1", l1, g),
        T(28, 180, 15, "#e6eef1", l2, g),
        T(28, 210, 13, "#8ea0a8", l3, g),
        T(28, 290, 13, "#35d07f", st, g),
        T(28, 316, 11, "#8ea0a8", short(m["order"]).replace("…", "..."), g),
        "</g></svg>",
    ])


# ---- 1. Instrument: Swiss ledger on paper, hash fingerprint strip, hairline price chart ----

LIGHT_STATUS = {"live": "#1b6b33", "nfs": "#4f4f4f", "expired": "#a12a1e", "busy": "#8a4b00"}


def chip_w(text, px_per_char_x10, pad):
    return pad * 2 + len(text) * px_per_char_x10 // 10


def d_instrument(m):
    W, H = 360, 480
    g, ink, mute, rule = "#f3f1ec", "#141414", "#595650", "#d7d2c7"
    acc = hsl(m["ohue"], 62, 36)
    o = [svg_open(W, H), R(0, 0, W, H, g)]
    # fingerprint strip: 12 cells, hue drift and lightness from the order hash
    sd = m["oseed"]
    for i in range(12):
        hh = (m["ohue"] + (sd[2 + i] % 72) + 324) % 360
        ll = 28 + (sd[14 + i] % 5) * 9
        o.append(R(i * 30, 0, 30, 12, hsl(hh, 58, ll)))
    o.append(f'<g font-family="{SANS}">')
    o.append(T(24, 38, 10, mute, "MARKET ORDER", g, 'letter-spacing="2" font-weight="600"'))
    o.append(T(336, 38, 10, mute, short(m["order"]), g, f'text-anchor="end" font-family="{MONO}"'))
    o.append(T(24, 78, 32, ink, m["label"] if m["kind"] != "unknown" else "Unrecognized", g, 'font-weight="700" letter-spacing="-1"'))
    o.append(T(24, 102, 15, ink, subject(m, 34), g))
    # chart
    cx, cy, cw, chh = 24, 116, 312, 112
    o.append(R(cx, cy, cw, chh, "#ffffff", f'stroke="{rule}"'))
    for i in (1, 2, 3):
        o.append(f'<path d="M{s(cx + cw * i // 4)} {s(cy)}v{s(chh)}" stroke="#ece8df"/>')
    if m["kind"] == "unknown":
        o.append(T(180, 177, 13, ink, "Not a Market action", "#ffffff", 'text-anchor="middle" font-weight="600"'))
    elif m["price"] is None:
        o.append(T(180, 177, 13, mute, "No asking price" if m["status"] == "nfs" else "Ended", "#ffffff", 'text-anchor="middle"'))
    else:
        pts, (mx, my), flat = curve(m["sched"], m["now"], cx + 12, cy + 18, cw - 24, chh - 40)
        o.append(f'<polyline points="{pts_attr(pts)}" fill="none" stroke="{acc}" stroke-width="2.5"/>')
        o.append(f'<path d="M{s(mx)} {s(cy)}v{s(chh)}" stroke="{ink}" stroke-dasharray="2 3"/>')
        o.append(f'<circle cx="{s(mx)}" cy="{s(my)}" r="5" fill="{acc}" stroke="#ffffff" stroke-width="2"/>')
        if flat:
            o.append(T(cx + 10, cy + chh - 9, 10, mute, "Fixed price", "#ffffff", f'font-family="{MONO}"'))
        else:
            o.append(T(cx + 10, cy + chh - 9, 10, mute, eth(m["sched"][0]) + " → " + eth(m["sched"][1]) + " ETH", "#ffffff", f'font-family="{MONO}"'))
        o.append(T(cx + cw - 10, cy + chh - 9, 10, mute, "now", "#ffffff", f'text-anchor="end" font-family="{MONO}"'))
    # price
    if m["price_label"]:
        o.append(T(24, 250, 10, mute, m["price_label"].upper() + " · NOW", g, 'letter-spacing="1.5" font-weight="600"'))
        o.append(T(24, 282, 28, ink, m["price_text"] + (" ETH" if m["price"] is not None else ""), g, f'font-family="{MONO}" font-weight="700"'))
    else:
        o.append(T(24, 250, 10, mute, "CHECK BEFORE TRADING", g, 'letter-spacing="1.5" font-weight="600"'))
        o.append(T(24, 280, 15, ink, "Action " + short(m["coll"]), g, f'font-family="{MONO}"'))
    o.append(T(336, 282, 10, mute, m["line_short"], g, 'text-anchor="end"'))
    # facts
    y = 300
    for lab, val in m["facts"]:
        o.append(f'<path d="M24 {s(y)}h312" stroke="{rule}"/>')
        o.append(T(24, y + 15, 11, mute, lab, g))
        o.append(T(336, y + 15, 11, ink, val, g, f'text-anchor="end" font-family="{MONO}"'))
        y += 21
    o.append(f'<path d="M24 {s(y)}h312" stroke="{rule}"/>')
    # status
    stt = m["status_text"]
    sc = LIGHT_STATUS[m["status"]]
    o.append(R(24, 444, chip_w(stt, 70, 9), 22, sc, 'rx="3"'))
    o.append(T(33, 459, 11, "#ffffff", stt, sc, f'font-family="{MONO}" font-weight="700"'))
    o.append(T(336, 459, 9, mute, "this order's Actions token", g, 'text-anchor="end"'))
    o.append("</g></svg>")
    return "".join(o)


# ---- 2. Aurora: dark field of two generated glows, LP-style pills on scrims ----

DARK_STATUS = {"live": "#5ee38c", "nfs": "#cfcfcf", "expired": "#ff8f85", "busy": "#ffc24a"}


def blend(fg, bg, a100):
    f = [int(fg[i:i + 2], 16) for i in (1, 3, 5)]
    b = [int(bg[i:i + 2], 16) for i in (1, 3, 5)]
    return "#" + "".join(f"{(fv * a100 + bv * (100 - a100)) // 100:02x}" for fv, bv in zip(f, b))


def lum(hx):
    def ch(v):
        v /= 255
        return v / 12.92 if v <= 0.03928 else ((v + 0.055) / 1.055) ** 2.4
    r, g, b = [int(hx[i:i + 2], 16) for i in (1, 3, 5)]
    return 0.2126 * ch(r) + 0.7152 * ch(g) + 0.0722 * ch(b)


def d_aurora(m):
    W, H = 360, 480
    base = "#08080a"
    c1 = hsl(m["chue"], 72, 52)
    c2 = hsl(m["ohue"], 78, 50)
    sd = m["oseed"]
    # worst case under a scrim: the brighter glow at full strength, then the scrim (black, 62%)
    peak = c1 if lum(c1) > lum(c2) else c2
    scr = blend("#000000", peak, 62)
    x1, y1 = 15 + sd[4] % 30, 10 + sd[5] % 30
    x2, y2 = 55 + sd[6] % 35, 45 + sd[7] % 35
    o = [svg_open(W, H)]
    o.append("<defs>")
    o.append(f'<radialGradient id="a" cx="{s(x1)}%" cy="{s(y1)}%" r="75%"><stop offset="0" stop-color="{c1}"/><stop offset="1" stop-color="{c1}" stop-opacity="0"/></radialGradient>')
    o.append(f'<radialGradient id="b" cx="{s(x2)}%" cy="{s(y2)}%" r="70%"><stop offset="0" stop-color="{c2}"/><stop offset="1" stop-color="{c2}" stop-opacity="0"/></radialGradient>')
    o.append("</defs>")
    o.append(R(0, 0, W, H, base))
    o.append(R(0, 0, W, H, "url(#a)"))
    o.append(R(0, 0, W, H, "url(#b)"))
    o.append(R(12, 12, 336, 456, "none", 'rx="18" stroke="#ffffff" stroke-opacity="0.28"'))
    o.append(f'<g font-family="{SANS}">')
    # head scrim
    o.append(R(24, 24, 312, 88, "#000000", 'rx="12" fill-opacity="0.62"'))
    o.append(T(38, 48, 11, "#e6e6e6", m["label"].upper(), scr, 'letter-spacing="2" font-weight="600"'))
    o.append(T(38, 78, 22, "#ffffff", subject(m, 24), scr, 'font-weight="700"'))
    o.append(T(38, 99, 11, "#d0d0d0", short(m["coll"]), scr, f'font-family="{MONO}"'))
    # status pill (right of head)
    stt = m["status_text"]
    pw = chip_w(stt, 66, 10)
    o.append(R(336 - pw, 122, pw, 24, "#000000", 'rx="12" fill-opacity="0.62"'))
    o.append(T(336 - pw + 10, 138, 11, DARK_STATUS[m["status"]], stt, scr, f'font-family="{MONO}" font-weight="700"'))
    # curve
    if m["kind"] == "unknown":
        o.append(R(24, 156, 312, 130, "#000000", 'rx="12" fill-opacity="0.62"'))
        o.append(T(180, 216, 15, "#ffffff", "Not a Market action", scr, 'text-anchor="middle" font-weight="700"'))
        o.append(T(180, 238, 11, "#e6e6e6", "Check before trading", scr, 'text-anchor="middle"'))
    elif m["price"] is None:
        o.append('<path d="M36 222H324" stroke="#ffffff" stroke-opacity="0.5" stroke-width="2" stroke-dasharray="4 6"/>')
    else:
        pts, (mx, my), flat = curve(m["sched"], m["now"], 36, 170, 288, 104)
        pa = pts_attr(pts)
        o.append(f'<polyline points="{pa}" fill="none" stroke="#ffffff" stroke-opacity="0.22" stroke-width="12" stroke-linecap="round" stroke-linejoin="round"/>')
        o.append(f'<polyline points="{pa}" fill="none" stroke="#ffffff" stroke-width="3" stroke-linecap="round" stroke-linejoin="round"/>')
        o.append(f'<circle cx="{s(mx)}" cy="{s(my)}" r="11" fill="none" stroke="#ffffff" stroke-opacity="0.6"/>')
        o.append(f'<circle cx="{s(mx)}" cy="{s(my)}" r="5" fill="#ffffff"/>')
    # pills
    pills = []
    if m["price_label"]:
        if m["price"] is not None:
            pills.append(m["price_label"] + ": " + m["price_text"] + " ETH")
        else:
            pills.append(m["price_label"] + ": none")
    for lab, val in m["facts"][:4]:
        if val != "—":
            pills.append(lab + ": " + val)
    pills.append("Order: " + short(m["order"]))
    pills = pills[:5]
    y = 468 - 30 * len(pills) - 6
    for i, p in enumerate(pills):
        w = chip_w(p, 66, 10)
        o.append(R(24, y, w, 24, "#000000", 'rx="8" fill-opacity="0.62"'))
        o.append(T(34, y + 16, 11, "#ffffff" if i == 0 else "#e6e6e6", p, scr, f'font-family="{MONO}"' + (' font-weight="700"' if i == 0 else "")))
        y += 30
    o.append("</g></svg>")
    return "".join(o)


# ---- 3. Seal: circular stamp, text on a ring, schedule as a dial ----


def d_seal(m):
    W, H = 360, 480
    g = "#f2ebdc"
    ink = hsl(m["ohue"], 55, 24)
    mute = hsl(m["ohue"], 18, 34)
    dot = hsl(m["ohue"], 72, 46)
    cx, cy = 180, 166
    sd = m["oseed"]
    o = [svg_open(W, H, ' xmlns:xlink="http://www.w3.org/1999/xlink"'), R(0, 0, W, H, g)]
    o.append(f'<defs><path id="r" d="M{s(cx)} {s(cy)}m-120 0a120 120 0 1 1 240 0a120 120 0 1 1-240 0"/></defs>')
    o.append(f'<g fill="none" stroke="{ink}">')
    o.append(f'<circle cx="{s(cx)}" cy="{s(cy)}" r="136" stroke-width="2"/>')
    o.append(f'<circle cx="{s(cx)}" cy="{s(cy)}" r="106"/>')
    rings = 2 + sd[8] % 4
    for i in range(rings):
        rr = 58 + i * (40 // rings)
        o.append(f'<circle cx="{s(cx)}" cy="{s(cy)}" r="{s(rr)}" stroke-opacity="0.3" stroke-dasharray="{s(1 + sd[9 + i] % 4)} {s(2 + sd[13 + i] % 6)}"/>')
    o.append("</g>")
    ring = "MARKET ORDER · " + m["label"].upper() + " · " + subject(m, 26).upper() + " · " + short(m["order"]) + " ·"
    C["pieces"] += 6
    PAIRS.append((ink, g, 11, ring))
    o.append(f'<text font-family="{MONO}" font-size="11" letter-spacing="1.6" fill="{ink}"><textPath href="#r" xlink:href="#r">{ring}</textPath></text>')
    # dial: track + elapsed arc (dash of the 578px circumference, no trig) + rotated marker
    o.append(f'<circle cx="{s(cx)}" cy="{s(cy)}" r="92" fill="none" stroke="#ddd3bf" stroke-width="7"/>')
    if m["price"] is not None and m["sched"] is not None:
        sp, ep, st, et = m["sched"]
        if sp == ep or st == et:
            pct = 100
        else:
            t = min(max(m["now"], st), et)
            pct = (t - st) * 100 // (et - st)
        o.append(f'<circle cx="{s(cx)}" cy="{s(cy)}" r="92" fill="none" stroke="{ink}" stroke-width="7" stroke-dasharray="{s(pct * 578 // 100)} 578" transform="rotate(-90 {s(cx)} {s(cy)})"/>')
        o.append(f'<g transform="rotate({s(pct * 36 // 10)} {s(cx)} {s(cy)})"><circle cx="{s(cx)}" cy="{s(cy - 92)}" r="8" fill="{dot}" stroke="{g}" stroke-width="3"/></g>')
    f = f'font-family="{SANS}" text-anchor="middle"'
    if m["kind"] == "unknown":
        o.append(T(cx, cy - 4, 20, ink, "Unrecognized", g, f + ' font-weight="700"'))
        o.append(T(cx, cy + 18, 11, ink, "Check before trading", g, f))
    else:
        o.append(T(cx, cy - 30, 10, ink, m["price_label"].upper() + " · NOW", g, f + ' letter-spacing="1.5" font-weight="600"'))
        o.append(T(cx, cy + 8, 32 if m["price"] is not None else 26, ink, m["price_text"], g, f + ' font-weight="700"'))
        if m["price"] is not None:
            o.append(T(cx, cy + 28, 11, ink, "ETH", g, f + ' letter-spacing="2"'))
            sp, ep, st, et = m["sched"]
            note = "fixed" if (sp == ep or st == et) else eth(sp) + " → " + eth(ep) + " over " + dur(et - st)
            o.append(T(cx, cy + 46, 10, mute, note, g, f))
        else:
            o.append(T(cx, cy + 28, 11, ink, "Not for sale" if m["status"] == "nfs" else "Ended", g, f))
    # below the seal
    o.append(T(cx, 336, 17, ink, subject(m, 30), g, f'font-family="{SANS}" text-anchor="middle" font-weight="700"'))
    o.append(T(cx, 354, 10, mute, m["line"] if len(m["line"]) <= 62 else m["line_short"], g, f'font-family="{SANS}" text-anchor="middle"'))
    facts = [ff for ff in m["facts"] if ff[1] != "—"][:4]
    for i, (lab, val) in enumerate(facts):
        x = 36 if i % 2 == 0 else 196
        y = 382 + (i // 2) * 30
        o.append(T(x, y, 9, mute, lab.upper(), g, f'font-family="{SANS}" letter-spacing="1.2" font-weight="600"'))
        o.append(T(x, y + 14, 11, ink, val, g, f'font-family="{MONO}"'))
    stt = m["status_text"]
    sc = LIGHT_STATUS[m["status"]]
    w = chip_w(stt, 70, 12)
    o.append(R(cx - w // 2, 446, w, 22, sc, 'rx="11"'))
    o.append(T(cx, 461, 11, "#ffffff", stt, sc, f'font-family="{MONO}" font-weight="700" text-anchor="middle"'))
    o.append("</svg>")
    return "".join(o)


# ---- 4. Terminal: black spec sheet, mirrored 8x8 identicon, price bars ----


def d_terminal(m):
    W, H = 360, 480
    g, fg, dim = "#0b0b0b", "#d6d6d6", "#9a9a9a"
    acc = hsl(m["ohue"], 85, 72)
    sd = m["oseed"]
    o = [svg_open(W, H), R(0, 0, W, H, g)]
    # identicon: 8 rows x 4 bits, mirrored; coordinates are single digits (no toString)
    cells = []
    for r in range(8):
        byte = sd[16 + r]
        for c in range(4):
            if byte >> c & 1:
                for cc in (c, 7 - c):
                    cells.append(f"M{cc} {r}h1v1h-1z")
                    C["pieces"] += 1
    o.append(f'<path transform="translate(264 24) scale(9)" fill="{acc}" d="{"".join(cells)}"/>')
    o.append(R(262, 22, 76, 76, "none", f'stroke="{dim}" stroke-opacity="0.5"'))
    o.append(f'<g font-family="{MONO}">')
    o.append(T(24, 38, 12, acc, "MARKET/ORDER", g, 'font-weight="700"'))
    o.append(T(24, 56, 11, dim, short(m["order"]), g))
    o.append(T(24, 96, 24, "#f2f2f2", (m["label"] if m["kind"] != "unknown" else "UNRECOGNIZED").upper(), g, 'font-weight="700"'))
    o.append(T(24, 118, 13, fg, subject(m, 32), g))
    # bars
    bx, by, bw, bh = 24, 134, 312, 96
    if m["kind"] == "unknown":
        o.append(R(bx, by, bw, bh, "none", f'stroke="{dim}" stroke-dasharray="3 3"'))
        o.append(T(180, by + 44, 12, fg, "?? NOT A MARKET ACTION", g, 'text-anchor="middle" font-weight="700"'))
        o.append(T(180, by + 62, 11, dim, "check before trading", g, 'text-anchor="middle"'))
    elif m["price"] is None:
        o.append(R(bx, by, bw, bh, "none", f'stroke="{dim}" stroke-dasharray="3 3"'))
        o.append(T(180, by + 52, 12, fg, "NO ASKING PRICE" if m["status"] == "nfs" else "ENDED", g, 'text-anchor="middle" font-weight="700"'))
    else:
        sp, ep, st, et = m["sched"]
        n = 24
        flat = sp == ep or st == et
        hi, lo = max(sp, ep), min(sp, ep)
        span = (et - st) if not flat else 1
        tw = et + span // 4
        bars = []
        for i in range(n):
            if flat:
                t, hgt = m["now"], bh * 6 // 10
                state = 1 if i == n // 2 else (0 if i < n // 2 else 2)
            else:
                t = st + (tw - st) * i // (n - 1)
                p = price_at(m["sched"], t)
                hgt = 10 + (p - lo) * (bh - 10) // (hi - lo)
                tn = st + (tw - st) * (i + 1) // (n - 1)
                state = 1 if t <= m["now"] < tn else (0 if t < m["now"] else 2)
            col = ["#4a4a4a", acc, "#8c8c8c"][state]
            bars.append(f'<rect x="{s(bx + i * 13)}" y="{s(by + bh - hgt)}" width="11" height="{s(hgt)}" fill="{col}"/>')
            C["pieces"] += 7
        o.append("".join(bars))
        lab = ("FIXED " + eth(sp)) if flat else (eth(sp) + " → " + eth(ep))
        o.append(T(bx, by + bh + 16, 10, dim, lab + " ETH", g))
        o.append(T(bx + bw, by + bh + 16, 10, dim, "▲ now", g, 'text-anchor="end"'))
    # data
    rows = []
    if m["price_label"]:
        rows.append((m["price_label"].split(" ")[0].upper(), m["price_text"] + (" ETH" if m["price"] is not None else ""), True))
    for lab, val in m["facts"]:
        rows.append((lab.upper(), val, False))
    y = 270
    for lab, val, hl in rows[:7]:
        o.append(T(24, y, 11, dim, lab, g))
        o.append(T(132, y, 12 if hl else 11, acc if hl else fg, val, g, 'font-weight="700"' if hl else ""))
        y += 19
    # status bar
    sc = DARK_STATUS[m["status"]]
    o.append(R(24, 412, 312, 28, sc))
    o.append(T(34, 431, 12, g, "■ " + m["status_text"].upper(), sc, 'font-weight="700"'))
    o.append(T(24, 462, 10, dim, "ERC721 · this order's Actions token · id = order", g))
    o.append("</g></svg>")
    return "".join(o)


# ---- 5. Poster: collection color field, order shape, giant numerals ----


def d_poster(m):
    W, H = 360, 480
    g = hsl(m["chue"], 58, 26)
    shc = hsl(m["ohue"], 70, 58)
    sd = m["oseed"]
    o = [svg_open(W, H), R(0, 0, W, H, g)]
    # order shape, confined to x 196..360, y 140..300 (no text there)
    kind = sd[10] % 4
    r = 54 + sd[11] % 22
    cx = 276 + sd[12] % 20
    cy = 214 + sd[13] % 16
    if kind == 0:
        o.append(f'<circle cx="{s(cx)}" cy="{s(cy)}" r="{s(r)}" fill="{shc}"/>')
    elif kind == 1:
        o.append(f'<rect x="{s(cx - r)}" y="{s(cy - r)}" width="{s(2 * r)}" height="{s(2 * r)}" fill="{shc}" transform="rotate(45 {s(cx)} {s(cy)})"/>')
    elif kind == 2:
        o.append(f'<path d="M{s(cx)} {s(cy - r)}L{s(cx + r)} {s(cy + r * 7 // 8)}H{s(cx - r)}Z" fill="{shc}"/>')
    else:
        o.append(f'<path d="M{s(cx - r)} {s(cy + r // 3)}a{s(r)} {s(r)} 0 0 1 {s(2 * r)} 0Z" fill="{shc}"/>')
    o.append(f'<g font-family="{SANS}" fill="#ffffff">')
    o.append(T(24, 38, 10, "#ffffff", "MARKET ORDER · " + short(m["order"]), g, 'letter-spacing="1.5" font-weight="600"'))
    lab = m["label"] if m["kind"] not in ("reserved", "unknown") else ("Reserved" if m["kind"] == "reserved" else "Unknown")
    o.append(T(20, 100, 60, "#ffffff", lab, g, 'font-weight="800" letter-spacing="-3"'))
    o.append(T(24, 130, 18, "#ffffff", subject(m, 30), g, 'font-weight="600"'))
    if m["kind"] == "unknown":
        o.append(T(24, 210, 22, "#ffffff", "Not a Market", g, 'font-weight="800"'))
        o.append(T(24, 238, 22, "#ffffff", "action.", g, 'font-weight="800"'))
        o.append(T(24, 262, 12, "#ffffff", "Check before trading.", g))
    else:
        big = m["price_text"]
        o.append(T(22, 236, 58 if len(big) <= 5 else 46, "#ffffff", big, g, f'font-family="{MONO}" font-weight="700" letter-spacing="-2"'))
        o.append(T(24, 262, 12, "#ffffff", ("ETH · " + m["price_label"].lower() + " now") if m["price"] is not None else ("not for sale" if m["status"] == "nfs" else "no price"), g, 'font-weight="600"'))
    # sparkline across the band under the shape
    if m["price"] is not None:
        pts, (mx, my), flat = curve(m["sched"], m["now"], 24, 300, 312, 36)
        o.append(f'<polyline points="{pts_attr(pts)}" fill="none" stroke="#ffffff" stroke-width="2.5"/>')
        o.append(f'<circle cx="{s(mx)}" cy="{s(my)}" r="5" fill="{g}" stroke="#ffffff" stroke-width="2.5"/>')
    else:
        o.append('<path d="M24 318H336" stroke="#ffffff" stroke-width="2" stroke-dasharray="2 6"/>')
    facts = [ff for ff in m["facts"] if ff[1] != "—"][:3]
    for i, (lab, val) in enumerate(facts):
        x = 24 + i * 108
        o.append(T(x, 368, 9, "#ffffff", lab.upper(), g, 'letter-spacing="1.2" font-weight="700"'))
        o.append(T(x, 384, 11, "#ffffff", fit(val, 15), g, f'font-family="{MONO}"'))
    o.append(T(24, 412, 10, "#ffffff", m["line"] if len(m["line"]) <= 62 else m["line_short"], g))
    o.append(R(0, 432, 360, 48, "#000000"))
    o.append(T(24, 461, 14, DARK_STATUS[m["status"]], m["status_text"], "#000000", f'font-family="{MONO}" font-weight="700"'))
    o.append(T(336, 461, 9, "#d6d6d6", "Actions token", "#000000", 'text-anchor="end" letter-spacing="1"'))
    o.append("</g></svg>")
    return "".join(o)


DIRECTIONS = [
    ("today", "Today (deployed)", d_today),
    ("instrument", "1 Instrument", d_instrument),
    ("aurora", "2 Aurora", d_aurora),
    ("seal", "3 Seal", d_seal),
    ("terminal", "4 Terminal", d_terminal),
    ("poster", "5 Poster", d_poster),
]

# ---------------------------------------------------------------------------------------------
# Proposed metadata JSON (shared by every direction)
# ---------------------------------------------------------------------------------------------


def metadata(st, m, image_b64_len):
    k = m["kind"]
    name = m["label"] + ": " + subject(m, 40) if k != "unknown" else "Unrecognized action " + short(st["action"])
    attrs = [("Kind", m["label"]), ("Status", STATUS_LABEL[m["status"]])]
    num = []
    if k in ("listing", "offer", "reserved"):
        attrs.append(("Collection" if k != "reserved" else "Target", m["cname"] or hexaddr(m["coll"])))
    if k in ("listing", "offer") and m["token"] and m["token"].startswith("#"):
        num.append(("Token ID", st["token_id"], None))
    if k == "offer" and st["any_token"]:
        attrs.append(("Token", "Any"))
    if m["price"] is not None:
        num.append((m["price_label"] + " (ETH)", eth(m["price"]), None))
    if k in ("listing", "offer"):
        sp, ep, s0, s1 = m["sched"]
        attrs.append(("Price schedule", "Fixed" if (sp == ep or s0 == s1) else ("Declining" if ep < sp else "Rising")))
        num.append(("Fee (bps)", st["fee_bps"], None))
    if k == "listing" and m["price"] is not None and st["max_royalty_bps"] is not None:
        num.append(("Royalty limit (bps)", st["max_royalty_bps"], None))
    if k == "offer":
        num.append(("Executions left", st["max_exec"] - st["done"], st["max_exec"]))
    if k == "reserved":
        attrs.append(("Executes", "Owner only" if st["owner_only"] else "Anyone"))
    if st["deadline"]:
        dates = [("Deadline", st["deadline"])]
    else:
        dates = []
        attrs.append(("Deadline", "None"))
    attrs.append(("Action", "ExchangeAction" if k in ("listing", "offer") else ("ReservedAction" if k == "reserved" else "Unrecognized")))
    out = []
    for t, v in attrs:
        out.append({"trait_type": t, "value": v})
    for t, v, mx in num:
        a = {"display_type": "number", "trait_type": t, "value": (float(v) if isinstance(v, str) else v)}
        if mx:
            a["max_value"] = mx
        out.append(a)
    for t, v in dates:
        out.append({"display_type": "date", "trait_type": t, "value": v})
    desc = (
        "A Market order, owned through this Actions token (token id = order address "
        + hexaddr(st["order"]) + "). " + m["line"]
        + " Issuer " + hexaddr(st["issuer"]) + ". Read from the chain at "
        + date(m["now"]) + "; prices and status change."
    )
    return {"name": name, "description": desc, "image": f"data:image/svg+xml;base64,<{image_b64_len} chars>", "attributes": out}


# ---------------------------------------------------------------------------------------------
# Samples. Listing states use the real Sepolia order; the rest are labelled synthetic.
# ---------------------------------------------------------------------------------------------

DAY, HOUR = 86400, 3600
NOW = 1796178600  # 2026-12-02 02:30:00 UTC

ORDER = "0xDfDbeDCF44bc1E69fb4FD9Bd892bdEb66394fA81"   # Sepolia, sales-v1 Market 0x3232...9f3A
SHAPES = "0x6C2F9c00F44FBBF141dD166979903004b80D5f99"
ISSUER = "0x4fa58fFc00D973fD222d573C256Eb3Cc81A8569c"   # Activated(owner) at block 12,252,982
OWNER = "0xCB43078C32423F5348Cab5885911C3B5faE217F9"    # bought with Buy at block 12,253,039
EXCHANGE = "0xcCc28C9978F26b3fEA2Fe3af92A1755f90662cD3"
ARTWORK = "0x4B5fd42434f16198f6F2fDd0916E99150FB87a36"


def synth(tag):
    return "0x" + keccak(tag.encode()).hex()[-40:]


REAL_LISTING = dict(
    kind="listing", order=ORDER, issuer=ISSUER, owner=OWNER, action=EXCHANGE, deadline=0,
    nft=SHAPES, nft_name="Shapes", token_id=1135, fee_bps=100, max_royalty_bps=None,
    ask=(10**16, 10**16, 0, 0), ask_active=False, now=NOW,
)

STATES = [
    ("listing_decay", "Listing for sale, declining price", "synthetic ask on the real order: owner set 0.05 → 0.01 ETH over 7d, 12d 4h to the deadline",
     dict(REAL_LISTING, ask=(5 * 10**16, 10**16, NOW - 2 * DAY - 19 * HOUR, NOW + 4 * DAY + 5 * HOUR), ask_active=True,
          max_royalty_bps=500, deadline=NOW + 12 * DAY + 4 * HOUR + 7 * 60)),
    ("listing_fixed", "Listing for sale, fixed price", "real order as created: config price 0.01 ETH, issuer owned (block 12,252,982)",
     dict(REAL_LISTING, owner=ISSUER, ask_active=True)),
    ("listing_nfs", "Listing not for sale", "real order now: owner 0xCB43…17F9 bought it and set no asking price",
     dict(REAL_LISTING)),
    ("offer", "Offer, 2 of 5 left", "synthetic: any Shapes token, rising 0.006 → 0.009 ETH over 5d, 3 of 5 executed",
     dict(kind="offer", order=synth("sample.offer"), issuer=ISSUER, owner=ISSUER, action=EXCHANGE,
          deadline=NOW + 3 * DAY + 6 * HOUR, nft=SHAPES, nft_name="Shapes", any_token=True, token_id=0,
          schedule=(6 * 10**15, 9 * 10**15, NOW - 3 * DAY, NOW + 2 * DAY), fee_bps=100, done=3, max_exec=5,
          funding=2 * 10**16, now=NOW)),
    ("reserved", "Reserved action", "synthetic: Artwork 0x4B5f…7a36 operation, 0.002 ETH, owner only",
     dict(kind="reserved", order=synth("sample.reserved"), issuer=ISSUER, owner=ISSUER, action="0xE2281aFd2Cfe08326A891ACa1C74e7729D32C236",
          deadline=NOW + 30 * DAY, target=ARTWORK, target_name="Artwork", price=2 * 10**15, owner_only=True, now=NOW)),
    ("unknown", "Unrecognized action", "synthetic: an order bound to an action the renderer does not know",
     dict(kind="unknown", order=synth("sample.unknown"), issuer=ISSUER, owner=ISSUER, action=synth("sample.stranger.action"),
          deadline=0, now=NOW)),
    ("expired", "Expired", "real order with a synthetic deadline one day ago",
     dict(REAL_LISTING, owner=ISSUER, ask_active=True, deadline=NOW - DAY)),
    ("busy", "Busy", "real order, phase Executing (only reachable inside a transaction)",
     dict(REAL_LISTING, owner=ISSUER, ask_active=True, busy=True)),
    ("long_name", "Long collection name", "synthetic: 'The Extraordinarily Long Collection Name: Vol. II' #98765",
     dict(REAL_LISTING, order=synth("sample.longname"), nft=synth("sample.longcoll"),
          nft_name="The Extraordinarily Long Collection Name: Vol. II", token_id=98765, owner=ISSUER,
          ask=(25 * 10**15, 25 * 10**15, 0, 0), ask_active=True, max_royalty_bps=750, deadline=NOW + 40 * DAY)),
]

# ---------------------------------------------------------------------------------------------
# Gas model, calibrated on the deployed renderer (measured: 272,742 gas for a fixed-price listing
# whose tokenURI is 2,029 bytes; see design/actions-cards/README.md for the probe)
# ---------------------------------------------------------------------------------------------

G_B64_PER_BYTE = 58      # measured: OZ Base64.encode, ~58 gas per input byte at 2-24 KB
G_NUM = 2_200            # measured: one Strings.toString incl. surrounding arithmetic
G_HASH = 300             # measured: keccak256 of a short word
G_HSL = 900              # estimated: integer HSL to hex plus three byte-to-hex writes
G_PIECE = 60             # estimated: memory copy per concatenated fragment
EXTRA_READS = 15_000     # estimated: activationTerms, ownerOf, issuer, freeBalance beyond today's reads


def gas_of(svg_len, json_len):
    """Base64 twice: the SVG into the JSON, then the JSON into the URI."""
    return (G_B64_PER_BYTE * svg_len + G_B64_PER_BYTE * json_len + G_NUM * C["num"] + G_HASH * C["hash"]
            + G_HSL * C["hsl"] + G_PIECE * C["pieces"])


def contrast(a, b):
    la, lb = lum(a), lum(b)
    hi, lo = max(la, lb), min(la, lb)
    return (hi + 0.05) / (lo + 0.05)


def main():
    global FORCE_HUE
    os.makedirs(OUT, exist_ok=True)
    report = {"now": NOW, "states": [], "directions": []}
    for key, title, desc, st in STATES:
        report["states"].append({"key": key, "title": title, "sample": desc})

    # calibration: today's card for the fixed-price listing
    reset()
    m = model(STATES[1][3])
    svg = d_today(m)
    json_len = 4 * ((len(svg) + 2) // 3) + 420  # today's JSON without the image is ~420 bytes
    base_rest = gas_of(len(svg), json_len)
    reads_today = 272_742 - base_rest

    for dkey, dname, fn in DIRECTIONS:
        d = {"key": dkey, "name": dname, "cards": []}
        os.makedirs(os.path.join(OUT, dkey), exist_ok=True)
        for key, title, desc, st in STATES:
            reset()
            m = model(st)
            svg = fn(m)
            pairs = list(PAIRS)
            md = metadata(st, m, 4 * ((len(svg) + 2) // 3))
            jl = len(json.dumps(md, ensure_ascii=False).encode()) - len(md["image"]) + 4 * ((len(svg.encode()) + 2) // 3)
            if dkey == "today":
                jl = 4 * ((len(svg) + 2) // 3) + 420
            g = reads_today + (0 if dkey == "today" else EXTRA_READS) + gas_of(len(svg.encode()), jl)
            worst = min(pairs, key=lambda p: contrast(p[0], p[1]))
            with open(os.path.join(OUT, dkey, key + ".svg"), "w") as fh:
                fh.write(svg)
            d["cards"].append({
                "state": key, "svg_bytes": len(svg.encode()), "est_gas": g,
                "min_contrast": round(contrast(worst[0], worst[1]), 2),
                "min_contrast_text": worst[3][:40], "fills": worst[0] + " on " + worst[1],
            })
        # hue sweep: every text pair at every 5 degrees of hue (all generated hues forced together)
        if dkey != "today":
            mins = []
            for h in range(0, 360, 5):
                FORCE_HUE = h
                reset()
                fn(model(STATES[0][3]))
                for p in PAIRS:
                    mins.append((contrast(p[0], p[1]), h, p[0], p[1], p[3][:30]))
                reset()
                fn(model(STATES[3][3]))
                for p in PAIRS:
                    mins.append((contrast(p[0], p[1]), h, p[0], p[1], p[3][:30]))
            FORCE_HUE = None
            w = min(mins)
            d["hue_sweep_min_contrast"] = {"ratio": round(w[0], 2), "hue": w[1], "fill": w[2], "ground": w[3], "text": w[4]}
        gs = [c["est_gas"] for c in d["cards"]]
        d["est_gas_range"] = [min(gs), max(gs)]
        report["directions"].append(d)

    # metadata samples (direction-independent)
    os.makedirs(os.path.join(OUT, "metadata"), exist_ok=True)
    for key, title, desc, st in STATES:
        reset()
        m = model(st)
        svg = d_instrument(m)
        with open(os.path.join(OUT, "metadata", key + ".json"), "w") as fh:
            json.dump(metadata(st, m, 4 * ((len(svg) + 2) // 3)), fh, indent=2, ensure_ascii=False)
    report["calibration"] = {"measured_today_listing_gas": 272_742, "modelled_reads_today": reads_today}
    with open(os.path.join(OUT, "report.json"), "w") as fh:
        json.dump(report, fh, indent=2, ensure_ascii=False)
    for d in report["directions"]:
        cs = d["cards"]
        print(f'{d["name"]:18} gas {d["est_gas_range"][0]:>9,}..{d["est_gas_range"][1]:>9,}  '
              f'bytes {min(c["svg_bytes"] for c in cs):>5}..{max(c["svg_bytes"] for c in cs):>5}  '
              f'min contrast {min(c["min_contrast"] for c in cs):5.2f}  sweep {d.get("hue_sweep_min_contrast")}')


if __name__ == "__main__":
    sys.exit(main())
