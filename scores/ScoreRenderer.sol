// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

/// @title ScoreRenderer
/// @notice The canonical address score, renderer `shared-phrases-0.1.0`: a static SVG drawn from
/// the exact 20 bytes of an address and nothing else. Stateless, ownerless and immutable. Actions
/// and Scores both read it, so one address has one image in both collections.
///
/// The normative source is docs/actions-scores-handoff/reference/phrase-engine.js with its frozen
/// score-engine.js. This contract reproduces its SVG bytes for every fixture in all four
/// treatments. Rest arithmetic is the integer form of spec/NUMERIC_PORT.md, including the
/// compatibility corrections that keep the approved binary64 roundings.
///
/// Drawing, per lane: the ten score rows give at most five occupied runs, each toned by its full
/// original length (at least 60 units is dark). Each run loses the voice's (at most five) rest
/// windows and, in the accent voice, splits at the last A measure. Segments are emitted lane by
/// lane in ascending time, into one path per fill in first-encountered order.
contract ScoreRenderer {
    string public constant VERSION = "shared-phrases-0.1.0";

    /// @notice Treatments: canonical is the token image; the others are explorer comparisons.
    uint8 public constant CANONICAL = 0;
    uint8 public constant NEUTRAL = 1;
    uint8 public constant BLACK_ON_WHITE = 2;
    uint8 public constant WHITE_ON_BLACK = 3;

    // The frozen score-engine.js tables, one byte per entry. bytes32 values, so an index is a
    // BYTE opcode rather than a memory copy of the table.
    bytes32 private constant THEMES_0_3 = hex"0000010200000102000100020001000200000100020100000100020001000200";
    bytes32 private constant THEMES_4_7 = hex"0003010000030100010000020100000200000301000003010001020003010200";
    bytes32 private constant METERS = hex"3c3c3c3c3048304848304830245454245424245430306030243c543c543c3c24";
    bytes32 private constant BASE = hex"aaff11cc";
    bytes32 private constant TOGGLES = hex"1001800180042001";
    bytes32 private constant ORDERS = hex"070503010602060504030201040006030501070603020401";
    bytes32 private constant LEVELS = hex"02030406030405060001010202030404";

    // Arithmetic in the drawing helpers is unchecked: every operand is bounded by the grammar
    // (heights 36 to 96, bytes up to 255, N at most 65025, products under 2^64), every subtraction
    // is shown nonnegative where it occurs, and fixture and fuzz tests cover the results.
    uint256 private constant D = 65025;
    uint256 private constant F = 1658137500;
    /// @dev Upper bound on serialized marks: 64 lanes x (5 runs + 5 rest splits) + 8 accent splits.
    uint256 private constant MAX_MARKS = 648;
    /// @dev Longest mark command: "M252.4 299h3.2v300h-3.2z" is 24 bytes.
    uint256 private constant MARK_BYTES = 24;

    error InvalidTreatment();

    /// @dev Ten score rows: lane x of row r is bit 63 - x of bits[r]; row r spans y[r] to y[r + 1].
    struct Rows {
        uint64[10] bits;
        uint256[11] y;
    }

    /// @dev Rest window of measure m, voice v at index m * 8 + v, in absolute units; h 0 is none.
    struct Rests {
        uint256 anchor;
        uint256 bridge;
        uint256[40] y;
        uint256[40] h;
    }

    /// @notice The token image of `subject`: the canonical treatment.
    function svg(address subject) external pure returns (string memory) {
        return _svg(subject, CANONICAL);
    }

    /// @notice The same drawing in a treatment: 0 canonical, 1 neutral, 2 black on white, 3 white on
    /// black. Only canonical is a token image.
    function svg(address subject, uint8 treatment) external pure returns (string memory) {
        if (treatment > WHITE_ON_BLACK) revert InvalidTreatment();
        return _svg(subject, treatment);
    }

    // ---- score rows (frozen score-engine.js trace) ----

    function _opening(uint8 n) private pure returns (uint8[8] memory theme, uint8[8] memory phase, uint8 density) {
        unchecked {
            density = n >> 2;
            for (uint256 g = 1; g < 8; ++g) {
                uint256 i = (n & 8) != 0 ? 8 - g : g;
                uint256 at = uint256(n & 3) * 8 + i;
                uint8 f = uint8((n & 4) == 0 ? THEMES_0_3[at] : THEMES_4_7[at]);
                theme[g] = f;
                if (f == 0 || f == 3) phase[g] = uint8((g / 2 + (n >> 2)) & 1);
            }
        }
    }

    function _mask(uint8 f, uint8 phase, uint8 density, uint8 state, bool anchor) private pure returns (uint8 m) {
        unchecked {
            if (anchor) {
                m = uint8(BASE[f]);
            } else {
                uint256 level = uint8(LEVELS[uint256(f) * 4 + density]);
                for (uint256 j; j < level; ++j) m |= uint8(1) << uint8(ORDERS[uint256(f) * 6 + j]);
            }
            if ((state & 2) != 0) m ^= uint8(TOGGLES[uint256(f) * 2]);
            if ((state & 1) != 0) m ^= uint8(TOGGLES[uint256(f) * 2 + 1]);
            if (phase != 0) m = (m << 1) | (m >> 7);
        }
    }

    function _rows(bytes20 data) internal pure returns (Rows memory a) {
        unchecked {
            uint8 first = uint8(data[0]);
            (uint8[8] memory theme, uint8[8] memory phase, uint8 density) = _opening(first >> 4);
            uint8[8] memory states;
            for (uint256 r; r < 5; ++r) {
                uint256 h = r == 0 ? 60 : uint8(METERS[uint256(first & 7) * 4 + r - 1]);
                a.y[2 * r + 1] = a.y[2 * r] + h / 2;
                a.y[2 * r + 2] = a.y[2 * r] + h;
                for (uint256 g; g < 8; ++g) {
                    uint8 n = (uint8(data[r * 4 + g / 2]) >> (g % 2 == 0 ? 4 : 0)) & 15;
                    uint8 p = states[g] ^ (n >> 2);
                    uint8 q = p ^ (n & 3);
                    states[g] = q;
                    // B (odd measures) is A rotated one group left.
                    uint8 f = theme[(g + r % 2) % 8];
                    bool anchor = r == 0 && g == 0;
                    a.bits[r * 2] |= uint64(uint256(_mask(f, phase[g], density, p, anchor)) << ((7 - g) * 8));
                    a.bits[r * 2 + 1] |= uint64(uint256(_mask(f, phase[g], density, q, anchor)) << ((7 - g) * 8));
                }
            }
        }
    }

    // ---- rests (spec/NUMERIC_PORT.md) ----

    function _rests(bytes20 data, Rows memory a) internal pure returns (Rests memory s) {
        unchecked {
            // Anchor: first voice with the greatest occupied area; at most 300 * 8 = 2400.
            uint256 best;
            for (uint256 g; g < 8; ++g) {
                uint256 strength;
                for (uint256 r; r < 10; ++r) {
                    strength += (a.y[r + 1] - a.y[r]) * _popcount(uint8(a.bits[r] >> ((7 - g) * 8)));
                }
                if (strength > best) (best, s.anchor) = (strength, g);
            }
            s.bridge = (s.anchor + 3 + (uint8(data[15]) & 1)) % 8;
            uint256 n = (255 - uint256(uint8(data[4]))) * (255 - uint256(uint8(data[12])));
            uint256 q = 52020 + n + 51 * uint256(uint8(data[9]));
            uint256 phase = uint8(data[10]) % 3;
            for (uint256 m; m < 5; ++m) {
                uint256 y0 = a.y[2 * m];
                uint256 h = a.y[2 * m + 2] - y0;
                for (uint256 v; v < 8; ++v) {
                    uint256 role = (v + m % 2) % 8;
                    uint256 len = _restLength(n, (role + phase) % 4, _multiplier(v, s.anchor, s.bridge), h);
                    uint256 i = m * 8 + v;
                    s.h[i] = len;
                    s.y[i] = y0
                        + (len == 0 ? 0 : _restStart(q, ((role + phase) % 8) / 3, uint8(data[(11 + role) % 20]), h, len, uint8(data[9])));
                }
            }
        }
    }

    function _multiplier(uint256 v, uint256 anchor, uint256 bridge) private pure returns (uint256) {
        if (v == anchor) return 0;
        if (v == bridge) return 35;
        if (v + 1 == anchor || anchor + 1 == v) return 45;
        return 100;
    }

    /// @dev floor(height * clamp(135 N + offset D, 0, 64 D) * multiplier / (10000 D)), with the one
    /// binary64 floor correction, then lengths under 4 are dropped.
    function _restLength(uint256 n, uint256 contour, uint256 mult, uint256 h) private pure returns (uint256 len) {
        unchecked {
            // Contour offsets [4, -6, -20, -4], in units of D.
            uint256 amount = 135 * n;
            if (contour == 0) {
                amount += 4 * D;
            } else {
                uint256 off = contour == 1 ? 6 * D : contour == 2 ? 20 * D : 4 * D;
                amount = amount > off ? amount - off : 0;
            }
            if (amount > 64 * D) amount = 64 * D;
            len = h * amount * mult / (10000 * D);
            // The approved JavaScript evaluates this product as 5.999999999999998.
            if (n == 14450 && contour == 2 && mult == 100 && h == 60) --len;
            if (len < 4) len = 0;
        }
    }

    /// @dev round-half-up(height * M / F - len / 2), less one at the binary64 half ties of
    /// reference/corrections.json, then clamped to the edges.
    function _restStart(uint256 q, uint256 center, uint256 personal, uint256 h, uint256 len, uint256 b9)
        private
        pure
        returns (uint256 start)
    {
        unchecked {
            uint256 c = center == 0 ? 5100 : center == 1 ? 7650 : 6120;
            uint256 mid = q * c + (130050 - q) * (4335 + 16 * personal);
            // Nonnegative: the middle is at least 0.34 and len at most 0.64 h.
            uint256 t = 2 * h * mid - len * F;
            start = (t + F) / (2 * F);
            if (t % (2 * F) == F && (_undershoot(q, center, personal, h) >> b9) & 1 != 0) --start;
            uint256 edge = (14 * h + 99) / 100;
            if (edge < 6) edge = 6;
            uint256 hi = h - edge - len;
            if (start > hi) start = hi;
            if (start < edge) start = edge;
        }
    }

    /// @dev The byte9 bitmaps of reference/corrections.json, keyed by Q, center, personal and height.
    function _undershoot(uint256 q, uint256 center, uint256 personal, uint256 h) private pure returns (uint256) {
        if (center == 2 && h == 60) {
            if (q == 56355 && personal == 210) return 0x0000000000000000000000000000000000000000003f7effffdfbf7ffdffdfbf;
            if (q == 65025 && personal == 170) return type(uint256).max;
            if (q == 86700 && personal == 0) return 0x8c611908441184844319c206110ca00110825211846529104031940963014a14;
        } else if (center == 1) {
            if (q == 98175 && personal == 153) return 0xce86b629af224b0e7231a5ab2b4296a611296a7a8e42a220262a031e62b0a52b;
            if (q == 115311 && personal == 90) return 0x0020000800000000000108421084000000000000000000000000000000210842;
        }
        return 0;
    }

    function _popcount(uint8 m) private pure returns (uint256 k) {
        unchecked {
            while (m != 0) {
                m &= m - 1;
                ++k;
            }
        }
    }

    // ---- drawing ----

    function _svg(address subject, uint8 treatment) private pure returns (string memory) {
        bytes20 data = bytes20(subject);
        Rows memory a = _rows(data);
        Rests memory s = _rests(data, a);
        bool mono = treatment >= BLACK_ON_WHITE;
        // Canonical punctuation: the accent voice's marks in the last A measure take an ink.
        bool ink = treatment == CANONICAL && uint8(data[7]) < 26;
        uint256 accentVoice = uint8(data[14]) % 8;
        uint256 accentY = a.y[8];

        // Slot 0 short (or every mark when mono), 1 sustained, 2 accent ink.
        Paths memory p;
        for (uint256 k; k < 3; ++k) p.buf[k] = new bytes(MAX_MARKS * MARK_BYTES + 32);
        unchecked {
            for (uint256 x; x < 64; ++x) {
                uint256 v = x / 8;
                uint256 r;
                while (r < 10) {
                    if (!_filled(a.bits[r], x)) {
                        ++r;
                        continue;
                    }
                    uint256 start = r;
                    while (r < 10 && _filled(a.bits[r], x)) ++r;
                    uint256 top = a.y[start];
                    uint256 end = a.y[r];
                    uint256 tone = mono ? 0 : end - top >= 60 ? 1 : 0;
                    // Subtract this voice's rest windows, which are disjoint and ascending by measure.
                    for (uint256 m; m < 5 && top < end; ++m) {
                        uint256 ry = s.y[m * 8 + v];
                        uint256 rh = s.h[m * 8 + v];
                        if (rh == 0 || ry + rh <= top) continue;
                        if (ry >= end) break;
                        if (ry > top) _segment(p, x, top, ry, tone, v == accentVoice, accentY, ink);
                        top = ry + rh;
                    }
                    if (top < end) _segment(p, x, top, end, tone, v == accentVoice, accentY, ink);
                }
            }
        }

        bytes memory body;
        for (uint256 k; k < p.count; ++k) {
            uint256 slot = p.order[k];
            bytes memory b = p.buf[slot];
            uint256 len = p.len[slot];
            assembly ("memory-safe") {
                mstore(b, len) // shrink to the bytes written; len <= the allocated length
            }
            body = abi.encodePacked(body, '<path fill="', _fill(slot, treatment, uint8(data[8]) % 3), '" d="', b, '"/>');
        }
        return string.concat(
            '<svg xmlns="http://www.w3.org/2000/svg" width="300" height="420" viewBox="0 0 300 420"><rect width="300" height="420" fill="',
            treatment == BLACK_ON_WHITE ? "#ffffff" : treatment == WHITE_ON_BLACK ? "#000000" : "#dedede",
            '"/><g transform="translate(30 48) scale(0.9375 1.04)">',
            string(body),
            "</g></svg>"
        );
    }

    struct Paths {
        bytes[3] buf;
        uint256[3] len;
        uint256[3] order;
        bool[3] seen;
        uint256 count;
    }

    /// @dev Emits [top, end) of lane x, split at the accent boundary in the accent voice. The split
    /// happens in every treatment, so rectangle boundaries match the reference even without ink.
    function _segment(
        Paths memory p,
        uint256 x,
        uint256 top,
        uint256 end,
        uint256 tone,
        bool accentVoice,
        uint256 accentY,
        bool ink
    ) private pure {
        if (accentVoice && top < accentY && accentY < end) {
            _mark(p, tone, x, top, accentY);
            top = accentY;
        }
        _mark(p, ink && accentVoice && top >= accentY ? 2 : tone, x, top, end);
    }

    /// @dev Appends "M{4x}.4 {y}h3.2v{h}h-3.2z" (at most 24 bytes) with a single 32-byte store.
    /// Each buffer has 32 bytes of slack past its last possible mark, so the store's zero tail
    /// stays inside the allocation; the next mark overwrites it.
    function _mark(Paths memory p, uint256 slot, uint256 x, uint256 top, uint256 end) private pure {
        unchecked {
            if (!p.seen[slot]) {
                p.seen[slot] = true;
                p.order[p.count++] = slot;
            }
            (uint256 w, uint256 n) = _num(uint8(bytes1("M")), 1, x * 4);
            (w, n) = ((w << 24) | 0x2e3420, n + 3); // ".4 "
            (w, n) = _num(w, n, top);
            (w, n) = ((w << 40) | 0x68332e3276, n + 5); // "h3.2v"
            (w, n) = _num(w, n, end - top);
            (w, n) = ((w << 48) | 0x682d332e327a, n + 6); // "h-3.2z"
            bytes memory b = p.buf[slot];
            uint256 i = p.len[slot];
            w <<= (32 - n) * 8;
            assembly ("memory-safe") {
                mstore(add(add(b, 32), i), w)
            }
            p.len[slot] = i + n;
        }
    }

    function _fill(uint256 slot, uint8 treatment, uint256 inkIndex) private pure returns (string memory) {
        if (treatment == BLACK_ON_WHITE) return "#000000";
        if (treatment == WHITE_ON_BLACK) return "#ffffff";
        if (slot == 0) return "#999999";
        if (slot == 1) return "#2b2b2b";
        return inkIndex == 0 ? "#ba4938" : inkIndex == 1 ? "#3756a4" : "#947025";
    }

    function _filled(uint64 row, uint256 x) private pure returns (bool) {
        return (uint256(row) >> (63 - x)) & 1 != 0;
    }

    /// @dev Appends v (at most 300) in decimal to the n bytes packed in w.
    function _num(uint256 w, uint256 n, uint256 v) private pure returns (uint256, uint256) {
        unchecked {
            if (v >= 100) (w, n) = ((w << 8) | (48 + v / 100), n + 1);
            if (v >= 10) (w, n) = ((w << 8) | (48 + (v / 10) % 10), n + 1);
            return ((w << 8) | (48 + v % 10), n + 1);
        }
    }
}
