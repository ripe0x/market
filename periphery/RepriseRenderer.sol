// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";

/// @title RepriseRenderer
/// @notice The neutral Reprise artwork of a 20-byte address, drawn onchain as SVG: mapping
/// `reprise-neutral-solidity-v1`. Stateless, ownerless and pure: the address is the only input,
/// so for a Market action token the image depends on its account address alone, never on its
/// issuer, owner, caller, operation, state, block or chain. `reprise/reference_v1.py` is the matching
/// reference and `reprise/MAPPING.md` documents every substitution from the approved Python
/// visual reference (`reprise-02.6-neutral`). Output is byte-identical to the reference.
///
/// The 120 x 104 field is never stored as cells. Each primary row is two 120-bit masks (its top
/// and its optional sub-beat), so the field is at most 16 horizontal segments; runs are found per
/// segment and merged vertically across segments with the same maximal span.
///
/// Bounds: at most 16 segments of at most 60 spans each, so at most 960 rectangles of at most 22
/// bytes; the SVG is under `MAX_SVG` bytes.
contract RepriseRenderer {
    string public constant VERSION = "reprise-neutral-solidity-v1";

    uint256 private constant W = 120;
    uint256 private constant H = 104;
    uint256 private constant CELLS = 12_480;
    uint256 private constant PPM = 1_000_000;
    /// @dev Development pressure denominator, 199680 * 510.
    uint256 private constant DEN = 101_836_800;
    uint256 private constant MAX_RECTS = 960;
    uint256 private constant MAX_SVG = 21_504;
    /// @dev Distinct (word, shade, inverse) drawings remembered per render; more are redrawn.
    uint256 private constant MEMO = 64;
    uint256 private constant M1 = 0x55555555555555555555555555555555;
    uint256 private constant M2 = 0x33333333333333333333333333333333;
    uint256 private constant M4 = 0x0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f;
    uint256 private constant M8 = 0x00ff00ff00ff00ff00ff00ff00ff00ff;
    uint256 private constant M16 = 0x0000ffff0000ffff0000ffff0000ffff;
    uint256 private constant M32 = 0x00000000ffffffff00000000ffffffff;
    uint256 private constant M64 = 0x0000000000000000ffffffffffffffff;

    /// @dev Beta(2.4, 2.1) quantiles at k/256, k = 0..256, in ppm, 3 bytes each.
    bytes private constant BETA_Q = hex"00000000e4570132e3016d3e019d8701c78901ed2b020f88022f58024d190269230283bc029d1802b55f02ccb202e32e02f8e8030df303226003363d034995035c73036ee10380e603928a03a3d303b4c603c56b03d5c403e5d603f5a604053704148c0423a904328f044142044fc5045e18046c3f047a3c0488100495bd04a34404b0a804bde904cb0804d80804e4ea04f1ad04fe54050ae00517510523a9052fe7053c0e05481e055417055ffb056bca05778405832b058ebf059a4005a5af05b10e05bc5b05c79805d2c505dde305e8f105f3f205fee40609c80614a0061f6a062a280634d9063f7f064a190654a8065f2c0669a6067415067e7a0688d6069328069d7106a7b106b1e906bc1806c63f06d05e06da7506e48506ee8e06f88f07028a070c7e07166c072054072a36073412073de80747b9075184075b4b07650d076eca077882078236078be6079592079f3a07a8df07b27f07bc1d07c5b707cf4e07d8e307e27407ec0307f59007ff1a0808a2081228081bac08252f082eb008382f0841ae084b2b0854a7085e2208679d087117087a9108840a088d840896fd08a07608a9f008b36b08bce608c66108cfde08d95c08e2da08ec5b08f5dc08ff600908e509126c091bf6092581092f0f0938a0094234094bca095563095f000968a1097245097bec098598098f480998fc09a2b509ac7309b63609bffd09c9cb09d39d09dd7609e75509f13909fb250a05170a0f100a19100a23180a2d270a373f0a415f0a4b870a55b80a5ff20a6a360a74840a7edc0a893e0a93ab0a9e230aa8a70ab3370abdd30ac87c0ad3330addf60ae8c90af3a90afe990b09990b14a90b1fca0b2afc0b36400b41980b4d020b58810b64150b6fbf0b7b7f0b87570b93470b9f510bab760bb7b60bc4130bd08f0bdd2a0be9e60bf6c50c03c80c10f20c1e430c2bbf0c39670c473d0c55460c63820c71f70c80a60c8f950c9ec70cae410cbe080cce220cde960cef6b0d00ab0d125e0d24910d37520d4aaf0d5ebd0d73930d894d0da0100db80c0dd17e0decbc0e0a430e2ad20e4fad0e7b500eb4340f4240";
    /// @dev Pulses as [length, a, b, c].
    bytes private constant PULSES = hex"0203030002020300020304000302020303020304030303050202040000";
    /// @dev The five row sequences, 8 entries each.
    bytes private constant SEQUENCES =
        hex"0001000100020001000102000102000100010100020001000001000201000200000001020100010000";

    /// @dev Everything one render shares. Words pack (w, m, v + 3, f, o + 1) one byte each.
    struct Ctx {
        bytes32 seed;
        uint256 k;
        uint160 a;
        uint256 n;
        uint256 count;
        uint256[3] units; // byte i = unit i
        uint256[3] ulen;
        uint256[3] pola;
        uint256[3] align;
        uint256 change;
        uint256 changeEnd;
        uint256[] memo; // value | key << 128, key = word | (shade + 1) << 40 | inv << 42
        uint256 memoN;
    }

    /// @dev The field: per primary row, its words and its two masks.
    struct Field {
        uint256[][] ws;
        uint256[] top;
        uint256[] bot;
        uint256[] y;
        uint256[] h;
        uint256[] split;
        uint256[] ph;
    }

    function svg(address subject) external pure returns (string memory) {
        Ctx memory c;
        c.a = uint160(subject);
        c.seed = sha256(abi.encodePacked(subject, "phrase-block-04"));
        c.memo = new uint256[](MEMO);
        Field memory fd = _compose(c);
        _develop(c, fd, subject);
        (uint256[] memory segY, uint256[] memory segH, uint256[] memory ink, uint256 segs) = _segments(fd);
        uint256[] memory acc = _punctuate(subject, segH, ink, segs);
        return _serialize(segY, segH, ink, acc, segs);
    }

    // ---------------------------------------------------------------- composition

    function _compose(Ctx memory c) private pure returns (Field memory fd) {
        uint256 weight = _beta(c);
        uint256 n = _pick(c, hex"05050606060708");
        c.n = n;
        uint256[] memory widths = new uint256[](n);
        for (uint256 i; i < n; ++i) {
            widths[i] = _pick(c, hex"02030404050608");
        }
        widths = _partition(W, widths, n, 9);
        uint256 count = _pick(c, hex"050606070708");
        c.count = count;
        uint256[] memory heights = new uint256[](count);
        {
            uint256 pi = _below(c, 7) * 4;
            uint256 plen = uint8(PULSES[pi]);
            for (uint256 i; i < count; ++i) {
                uint256 mult = (i == 0 || i == count - 2) ? _pick(c, hex"6464648c4b") : 100;
                heights[i] = uint8(PULSES[pi + 1 + (i % plen)]) * mult;
            }
        }
        heights = _partition(H, heights, count, 6);
        _motifs(c);
        uint256[] memory words = _words(c, widths, weight);
        (uint256[] memory b, uint256[] memory cc) = _answers(c, words);
        uint256[] memory seq = new uint256[](count);
        {
            uint256 si = _below(c, 5) * 8;
            for (uint256 r; r < count; ++r) {
                seq[r] = uint8(SEQUENCES[si + r]);
            }
            if (count >= 6 && _chance(c, 700_000)) seq[count - 1] = 0;
        }
        fd = _rows(c, words, b, cc, seq, heights);
    }

    function _motifs(Ctx memory c) private pure {
        uint256 pbase = _pick(c, hex"030404050506");
        for (uint256 k; k < 3; ++k) {
            uint256 p = pbase + _pick(c, hex"00010102");
            p = p < 3 ? 2 : p - 1;
            uint256 broad = _below(c, p);
            if (k == 0) p = p < 4 ? 2 : p - 2;
            else if (k == 2) p += 2;
            broad %= p;
            uint256 units;
            for (uint256 i; i < p; ++i) {
                units |= _pick(c, hex"01010102") << (8 * i);
            }
            units = (units & ~(uint256(0xff) << (8 * broad))) | (_pick(c, hex"0607080a") << (8 * broad));
            c.units[k] = units;
            c.ulen[k] = p;
            c.pola[k] = _below(c, 2);
            c.align[k] = _pick(c, hex"000001");
        }
    }

    function _words(Ctx memory c, uint256[] memory widths, uint256 weight)
        private
        pure
        returns (uint256[] memory words)
    {
        uint256[7] memory wt;
        if (weight < 170_000) {
            wt = [uint256(120_000), 240_000, 280_000, 200_000, 110_000, 40_000, 10_000];
        } else if (weight > 870_000) {
            wt = [uint256(10_000), 20_000, 70_000, 170_000, 260_000, 320_000, 150_000];
        } else {
            uint256 om = PPM - weight;
            wt = [
                35_000 + 15 * om * om * om / (100 * PPM * PPM),
                80_000 + 11 * om / 100,
                100_000 + 9 * om / 100,
                300_000,
                230_000,
                120_000 + 15 * weight / 100,
                40_000 + 5 * weight * weight / (100 * PPM)
            ];
        }
        uint256[3] memory perm = [uint256(0), 1, 2];
        for (uint256 i = 2; i > 0; --i) {
            uint256 j = _below(c, i + 1);
            (perm[i], perm[j]) = (perm[j], perm[i]);
        }
        uint256 period = _pick(c, hex"030304");
        uint256[] memory phrase = new uint256[](period);
        bool allStrong = true;
        for (uint256 i; i < period; ++i) {
            uint256 total;
            for (uint256 t; t < 7; ++t) {
                total += wt[t];
            }
            uint256 r = _below(c, total);
            uint256 v;
            for (uint256 acc; v < 7; ++v) {
                acc += wt[v];
                if (r < acc) break;
            }
            uint256 f = _below(c, 2);
            uint256 o = _pick(c, hex"0001010102");
            phrase[i] = _pack(0, perm[i % 3], v, f, o);
            if (v > 1 && v < 5) allStrong = false;
        }
        if (allStrong) phrase[1] = _setV(phrase[1], 3);
        uint256 n = c.n;
        words = new uint256[](n);
        for (uint256 i; i < n; ++i) {
            uint256 word = phrase[i % period] | widths[i];
            if (i >= period && _chance(c, 500_000)) {
                word = _setV(word, _clamp(int256(_v(word)) - 3 + int256(_pick(c, hex"0002")) - 1));
            }
            words[i] = word;
        }
    }

    /// @dev B moves a contiguous part of the phrase and shifts its weight; C answers B.
    function _answers(Ctx memory c, uint256[] memory words)
        private
        pure
        returns (uint256[] memory b, uint256[] memory cc)
    {
        uint256 n = c.n;
        uint256 start = _pick(c, hex"00000001");
        uint256 end = n - _pick(c, hex"00000001");
        if (end < start + 3) end = start + 3;
        if (end > n) end = n;
        if (start == 0 && end == n && _ab(c, 11) % 4 != 0) {
            if (_ab(c, 12) & 1 == 1) start = 1;
            else end = n - 1;
        }
        uint256 span = end - start;
        uint256 shift;
        {
            uint256 s = _below(c, 4);
            shift = (s < 2 ? 1 : s == 2 ? 2 : span - 1) % span;
            if (shift == 0) shift = 1;
        }
        bool up = _below(c, 2) == 1;
        if (!up) shift = span - shift;
        b = _copy(words);
        for (uint256 i; i < span; ++i) {
            b[start + i] = words[start + (i + shift) % span];
        }
        uint256 change = _below(c, n);
        uint256 changeSpan = _pick(c, hex"01020203");
        uint256 changeEnd = change + changeSpan > n ? n : change + changeSpan;
        int256 delta = [int256(-2), -1, 1, 2][_below(c, 4)];
        c.change = change;
        c.changeEnd = changeEnd;
        for (uint256 i = change; i < changeEnd; ++i) {
            b[i] = _setV(b[i], _clamp(int256(_v(b[i])) - 3 + delta));
        }
        cc = _copy(b);
        uint256 cstart = up ? change + 1 : change == 0 ? 0 : change - 1;
        if (cstart > n - 2) cstart = n - 2;
        // delta // 2 with Python's floor: -2 and -1 give -1, 1 gives 0, 2 gives 1.
        int256 half = delta < 0 ? int256(-1) : delta / 2;
        uint256 cend = cstart + changeSpan > n ? n : cstart + changeSpan;
        for (uint256 i = cstart; i < cend; ++i) {
            uint256 word = _setV(cc[i], _clamp(int256(_v(cc[i])) - 3 + half));
            if (_chance(c, 450_000)) word ^= 1 << 24;
            cc[i] = word;
        }
    }

    function _rows(
        Ctx memory c,
        uint256[] memory words,
        uint256[] memory b,
        uint256[] memory cc,
        uint256[] memory seq,
        uint256[] memory heights
    ) private pure returns (Field memory fd) {
        uint256 count = c.count;
        uint256 n = c.n;
        fd.ws = new uint256[][](count);
        fd.top = new uint256[](count);
        fd.bot = new uint256[](count);
        fd.y = new uint256[](count);
        fd.h = new uint256[](count);
        fd.split = new uint256[](count);
        fd.ph = new uint256[](count);
        uint256 y;
        for (uint256 r; r < count; ++r) {
            uint256[] memory ws = _copy(seq[r] == 0 ? words : seq[r] == 1 ? b : cc);
            uint256 i = c.change;
            uint256 j = (i + 1) % n;
            if (seq[r] == 0 && r > 0 && r != count - 1) {
                uint256 u = _w(ws[j]);
                uint256 q = u > 11 ? 3 : u > 8 ? u - 8 : 0;
                int256 d = _ab(c, 13) & 1 == 1 ? int256(1) : -1;
                ws[i] = _setV(ws[i] + q, _clamp(int256(_v(ws[i])) - 3 + d));
                ws[j] -= q;
            }
            if (r > 1 && seq[r] == 2) {
                uint256 u = _w(ws[j]);
                uint256 q = u > 12 ? 4 : u > 8 ? u - 8 : 0;
                ws[i] += q;
                ws[j] -= q;
            }
            uint256 h = heights[r];
            uint256 split = h;
            if (h >= 12 && (r + _ab(c, 7)) % 3 == 0) split = _ab(c, 8) & 1 == 1 ? h / 2 : 2 * h / 3;
            fd.ws[r] = ws;
            fd.top[r] = _build(c, ws, false);
            fd.bot[r] = _build(c, ws, true);
            fd.y[r] = y;
            fd.h[r] = h;
            fd.split[r] = split;
            fd.ph[r] = seq[r];
            y += h;
        }
    }

    function _build(Ctx memory c, uint256[] memory ws, bool local) private pure returns (uint256 bits) {
        uint256 x;
        for (uint256 g; g < ws.length; ++g) {
            uint256 word = ws[g];
            int256 shade;
            bool inv;
            if (local && c.change <= g && g < c.changeEnd) {
                shade = _v(word) <= 3 ? int256(1) : -1;
                inv = g == c.change && _ab(c, 6) & 3 == 0;
            }
            bits |= _motif(c, word, shade, inv) << x;
            x += _w(word);
        }
    }

    /// @dev `_drawWord`, remembered: rows repeat the same few words many times.
    function _motif(Ctx memory c, uint256 word, int256 shade, bool inv) private pure returns (uint256 out) {
        uint256 key = word | (uint256(shade + 1) << 40) | (inv ? 1 << 42 : 0);
        uint256[] memory memo = c.memo;
        uint256 mn = c.memoN;
        for (uint256 i; i < mn; ++i) {
            if (memo[i] >> 128 == key) return memo[i] & type(uint128).max;
        }
        out = _drawWord(c, word, shade, inv);
        if (mn < MEMO) {
            memo[mn] = out | (key << 128);
            c.memoN = mn + 1;
        }
    }

    /// @dev One word: a broad interval and its fine subdivisions, as `w` bits (bit i = column i).
    function _drawWord(Ctx memory c, uint256 word, int256 shade, bool inv) private pure returns (uint256 out) {
        uint256 w = _w(word);
        uint256 m = (word >> 8) & 0xff;
        uint256 f = (word >> 24) & 0xff;
        uint256 o = (word >> 32) & 0xff; // o + 1
        int256 v = int256(_clamp(int256(_v(word)) - 3 + shade)) - 3;
        uint256 full = (1 << w) - 1;
        if (v == 3 || v == -3) {
            out = v == 3 ? full : 0;
            if ((m + f + o + 2) % 3 != 0) out ^= 1 << (w / 3 > 1 ? w / 3 : 1);
            return inv ? out ^ full : out;
        }
        out = _pulses(c, m, v, f, w);
        if (f == 1) {
            // Reverse 128 bits in seven swaps, then drop the 128 - w empty low bits.
            out = ((out >> 1) & M1) | ((out & M1) << 1);
            out = ((out >> 2) & M2) | ((out & M2) << 2);
            out = ((out >> 4) & M4) | ((out & M4) << 4);
            out = ((out >> 8) & M8) | ((out & M8) << 8);
            out = ((out >> 16) & M16) | ((out & M16) << 16);
            out = ((out >> 32) & M32) | ((out & M32) << 32);
            out = (((out >> 64) & M64) | ((out & M64) << 64)) >> (128 - w);
        }
        if (o != 1) {
            uint256 s = o == 2 ? 1 : w - 1;
            out = (out >> s) | ((out & ((1 << s) - 1)) << (w - s));
        }
        if (inv) out ^= full;
    }

    /// @dev The non-extreme word before flip, rotation and inversion.
    function _pulses(Ctx memory c, uint256 m, int256 v, uint256 f, uint256 w) private pure returns (uint256 out) {
        uint256 len = c.ulen[m];
        uint256[] memory ps = new uint256[](len);
        for (uint256 i; i < len; ++i) {
            ps[i] = (c.units[m] >> (8 * i)) & 0xff;
        }
        while (len * 2 > w) {
            uint256 mi = _firstMax(ps, len);
            uint256 ii = type(uint256).max;
            for (uint256 i; i < len; ++i) {
                if (i != mi && (ii == type(uint256).max || ps[i] < ps[ii])) ii = i;
            }
            for (uint256 i = ii; i + 1 < len; ++i) {
                ps[i] = ps[i + 1];
            }
            --len;
        }
        uint256 bi = _firstMax(ps, len);
        uint256[] memory parts = _partition(w, ps, len, 2);
        uint256 al = c.align[m];
        uint256 x;
        for (uint256 i; i < len; ++i) {
            uint256 k = parts[i];
            uint256 inkN = _ink(c, m, v, f, k, i, i == bi);
            uint256 ones = (1 << inkN) - 1;
            if ((i + al) % 3 == 2) ones <<= k - inkN;
            out |= ones << x;
            x += k;
        }
    }

    /// @dev Ink cells of part i (width k): the broad interval or a fine subdivision.
    function _ink(Ctx memory c, uint256 m, int256 v, uint256 f, uint256 k, uint256 i, bool broad)
        private
        pure
        returns (uint256 inkN)
    {
        uint256 av = v < 0 ? uint256(-v) : uint256(v);
        if (broad) {
            bool dom = v >= 1 || (v == 0 && c.pola[m] == 1);
            uint256 amount = _rnd(k * (av < 2 ? 83 : 96), av < 2 && k == 50);
            if (amount > k) amount = k;
            if (amount < 1) amount = 1;
            inkN = dom ? amount : k - amount;
            if (av == 2 && (m + f) % 3 == 0) inkN = v > 0 ? k : 0;
            if (av >= 1 && m == 0 && k >= 4 && (f + c.align[m]) % 2 == 0) inkN = v > 0 ? k : 0;
        } else {
            uint256 duty = v == -2 ? 18 : v == -1 ? 35 : v == 0 ? 50 : v == 1 ? 68 : 84;
            inkN = i % 3 == 0
                ? _rnd(k * duty + 45, false)
                : _rnd(k * duty - 20, (duty == 18 && k == 65) || (duty == 35 && k == 62));
            if (inkN > k - 1) inkN = k - 1;
            if (inkN < 1) inkN = 1;
            if (av == 2 && k >= 3 && (i + m) % 4 == 0) inkN = v > 0 ? k : 0;
            if (av >= 2 && m == 0 && i % 2 == 0) inkN = v > 0 ? k : 0;
        }
    }

    // ---------------------------------------------------------------- development

    function _develop(Ctx memory c, Field memory fd, address subject) private pure {
        uint256 count = c.count;
        uint256 n = c.n;
        uint256 cells;
        for (uint256 r; r < count; ++r) {
            cells += _pop(fd.top[r]) * fd.split[r] + _pop(fd.bot[r]) * (fd.h[r] - fd.split[r]);
        }
        bytes32 d = sha256(abi.encodePacked(subject, "reprise-development-01"));
        // pressure / DEN = min(1, max(0, (before - .76) / .16, max(0, (d0 / 255 - .9) / .1) * .9))
        // exactly: (before - .76) / .16 = (100 cells - 948480) / 199680, the tail (2 d0 - 459) 9 / 510.
        uint256 pressure = cells * 100 > 948_480 ? (cells * 100 - 948_480) * 510 : 0;
        {
            uint256 d0 = 2 * uint256(uint8(d[0]));
            if (d0 > 459) {
                uint256 tail = (d0 - 459) * 9 * 199_680;
                if (tail > pressure) pressure = tail;
            }
        }
        if (pressure > DEN) pressure = DEN;
        bool sustained = cells * 100 > 80 * CELLS
            && uint32(bytes4(sha256(abi.encodePacked(subject, "reprise-sustain-01")))) % 3 == 0;
        if (cells * 100 < 27 * CELLS || sustained || 100 * pressure < 16 * DEN) return;

        bool heavy = cells * 100 >= 53 * CELLS;
        uint256[] memory first = fd.ws[0];
        uint256 target = _target(first, heavy, uint8(d[1]), uint8(d[2]) % 2);
        uint256 sig = first[target] & 0xffff00ff00; // m, f, o
        uint256 center2 = _w(first[target]);
        for (uint256 i; i < target; ++i) {
            center2 += 2 * _w(first[i]);
        }
        for (uint256 r; r < count; ++r) {
            uint256[] memory ws = _copy(fd.ws[r]);
            uint256 g = type(uint256).max;
            {
                uint256 best = type(uint256).max;
                uint256 xx;
                for (uint256 q; q < n; ++q) {
                    uint256 word = ws[q];
                    if ((word >> 8) & 0xff == (sig >> 8) & 0xff) {
                        uint256 mis = ((word ^ sig) >> 24) & 0xff == 0 ? 0 : 1;
                        if (((word ^ sig) >> 32) & 0xff != 0) ++mis;
                        uint256 a2 = 2 * xx + _w(word);
                        uint256 key = (mis << 32) | ((a2 > center2 ? a2 - center2 : center2 - a2) << 8) | q;
                        if (key < best) (best, g) = (key, q);
                    }
                    xx += _w(word);
                }
            }
            if (g == type(uint256).max) continue;
            uint256 ph = fd.ph[r];
            uint256 envelope = (r != 0 && r != count - 1) ? (ph == 0 ? 35 : ph == 1 ? 100 : 78) : 25;
            if (cells * 100 > 80 * CELLS) {
                uint256 floor_ = ph == 0 ? 65 : 90;
                if (floor_ > envelope) envelope = floor_;
            }
            // amount / (100 DEN) = pressure * envelope
            uint256 amount = pressure * envelope;
            uint256 steps = (4 * amount + 38 * DEN) / (100 * DEN);
            if (steps > 4) steps = 4;
            if (steps == 0) continue;
            uint256 j = (uint8(d[3]) & 1 == 1) ? g + 1 : g == 0 ? n : g - 1;
            if (j >= n) j = (uint8(d[3]) & 1 == 1) ? g - 1 : g + 1;
            uint256 ww = _w(ws[j]);
            uint256 transfer = (7 * amount + 25 * DEN) / (100 * DEN);
            if (transfer > (ww > 8 ? ww - 8 : 0)) transfer = ww > 8 ? ww - 8 : 0;
            ws[j] -= transfer;
            int256 stepped = heavy ? -int256(steps) : int256(steps);
            ws[g] = _setV(ws[g] + transfer, _clamp(int256(_v(ws[g])) - 3 + stepped));
            if (heavy && cells * 100 > 83 * CELLS && ph != 0 && amount > 56 * DEN && uint8(d[5]) % 3 != 0) {
                ws[j] = _setV(ws[j], _clamp(int256(_v(ws[j])) - 4));
            }
            fd.ws[r] = ws;
            fd.top[r] = _build(c, ws, false);
            fd.bot[r] = _build(c, ws, true);
        }
    }

    /// @dev Python's `sorted(range(n), key=(-(w + ±v*2 + interior 7), (i + d1) % n))[pick]`,
    /// for pick 0 or 1: the best or second-best index.
    function _target(uint256[] memory first, bool heavy, uint256 d1, uint256 pick) private pure returns (uint256) {
        uint256 n = first.length;
        uint256 b0 = type(uint256).max;
        uint256 b1 = type(uint256).max;
        uint256 k0;
        uint256 k1;
        for (uint256 i; i < n; ++i) {
            int256 v = int256(_v(first[i])) - 3;
            int256 score = int256(_w(first[i])) + (heavy ? v : -v) * 2 + (i != 0 && i != n - 1 ? int256(7) : int256(0));
            // Smaller key sorts first: higher score, then smaller (i + d1) % n.
            uint256 key = (uint256(1000 - score) << 8) | ((i + d1) % n);
            if (key < k0 || b0 == type(uint256).max) {
                (b1, k1) = (b0, k0);
                (b0, k0) = (i, key);
            } else if (key < k1 || b1 == type(uint256).max) {
                (b1, k1) = (i, key);
            }
        }
        return pick == 0 ? b0 : b1;
    }

    // ---------------------------------------------------------------- field, runs, punctuation

    /// @dev Non-empty horizontal segments of identical rows, top to bottom.
    function _segments(Field memory fd)
        private
        pure
        returns (uint256[] memory segY, uint256[] memory segH, uint256[] memory ink, uint256 segs)
    {
        uint256 count = fd.h.length;
        segY = new uint256[](2 * count);
        segH = new uint256[](2 * count);
        ink = new uint256[](2 * count);
        for (uint256 r; r < count; ++r) {
            (segY[segs], segH[segs], ink[segs]) = (fd.y[r], fd.split[r], fd.top[r]);
            ++segs;
            if (fd.h[r] > fd.split[r]) {
                (segY[segs], segH[segs], ink[segs]) = (fd.y[r] + fd.split[r], fd.h[r] - fd.split[r], fd.bot[r]);
                ++segs;
            }
        }
    }

    /// @dev Rectangles of maximal runs, in (y, x) order, merged down segments while the same span
    /// stays maximal. Packed: x | w << 8 | first segment << 16 | end segment << 24 | h << 32.
    function _runs(uint256[] memory segH, uint256[] memory mask, uint256 segs)
        private
        pure
        returns (uint256[] memory rects, uint256 nr)
    {
        rects = new uint256[](MAX_RECTS);
        for (uint256 s; s < segs; ++s) {
            uint256 m = mask[s];
            while (m != 0) {
                uint256 x = Math.log2(m & (~m + 1));
                uint256 t = m >> x;
                uint256 len = Math.log2((t + 1) & ~t);
                uint256 sb = ((1 << len) - 1) << x;
                m &= ~sb;
                if (s > 0 && _maximal(mask[s - 1], sb, x, len)) continue;
                uint256 e = s + 1;
                uint256 h = segH[s];
                while (e < segs && _maximal(mask[e], sb, x, len)) {
                    h += segH[e];
                    ++e;
                }
                rects[nr++] = x | (len << 8) | (s << 16) | (e << 24) | (h << 32);
            }
        }
    }

    function _maximal(uint256 row, uint256 sb, uint256 x, uint256 len) private pure returns (bool) {
        if (row & sb != sb) return false;
        if (x > 0 && (row >> (x - 1)) & 1 == 1) return false;
        return x + len >= W || (row >> (x + len)) & 1 == 0;
    }

    /// @dev Secondary gray for one complete run or a compact group of two or three runs sharing
    /// a top and height, chosen among all eligible groups in (x, y, length) order. Returns the
    /// accent mask per segment; occupied cells never change.
    function _punctuate(
        address subject,
        uint256[] memory segH,
        uint256[] memory ink,
        uint256 segs
    ) private pure returns (uint256[] memory acc) {
        acc = new uint256[](segs);
        bytes32 d = sha256(abi.encodePacked(subject, "reprise-development-01"));
        if (uint16(bytes2(d << 96)) >= 6554) return acc;
        (uint256[] memory rects, uint256 nr) = _runs(segH, ink, segs);
        uint256 inkArea;
        for (uint256 i; i < nr; ++i) {
            inkArea += ((rects[i] >> 8) & 0xff) * (rects[i] >> 32);
        }
        // valid[i]: bit L-1 set when the group of length L starting at rect i qualifies.
        uint256[] memory valid = new uint256[](nr);
        uint256[] memory perX = new uint256[](W);
        uint256 total;
        for (uint256 i; i < nr; ++i) {
            uint256 bits = _groups(rects, nr, i, inkArea);
            valid[i] = bits;
            uint256 cnt = (bits & 1) + ((bits >> 1) & 1) + ((bits >> 2) & 1);
            perX[rects[i] & 0xff] += cnt;
            total += cnt;
        }
        if (total == 0) return acc;
        uint256 idx = uint32(bytes4(d << 112)) % total;
        uint256 bx;
        while (idx >= perX[bx]) idx -= perX[bx++];
        for (uint256 i; i < nr; ++i) {
            if (rects[i] & 0xff != bx) continue;
            for (uint256 l; l < 3; ++l) {
                if ((valid[i] >> l) & 1 == 0) continue;
                if (idx == 0) {
                    uint256 at = i;
                    for (uint256 q; q <= l; ++q) {
                        uint256 rc = rects[at];
                        uint256 sb = ((1 << ((rc >> 8) & 0xff)) - 1) << (rc & 0xff);
                        for (uint256 s = (rc >> 16) & 0xff; s < (rc >> 24) & 0xff; ++s) {
                            acc[s] |= sb;
                        }
                        at = _next(rects, nr, at);
                    }
                    return acc;
                }
                --idx;
            }
        }
    }

    /// @dev The next rect with the same top segment and height, or `nr`.
    function _next(uint256[] memory rects, uint256 nr, uint256 i) private pure returns (uint256) {
        uint256 key = rects[i] >> 16;
        uint256 top = key & 0xff;
        for (uint256 j = i + 1; j < nr; ++j) {
            uint256 kj = rects[j] >> 16;
            if (kj & 0xff != top) return nr;
            if (kj >> 16 == key >> 16) return j;
        }
        return nr;
    }

    function _groups(uint256[] memory rects, uint256 nr, uint256 i, uint256 inkArea)
        private
        pure
        returns (uint256 bits)
    {
        uint256 x0 = rects[i] & 0xff;
        uint256 h = rects[i] >> 32;
        uint256 area;
        uint256 prevEnd;
        uint256 at = i;
        for (uint256 l; l < 3; ++l) {
            if (at == nr) return bits;
            uint256 x = rects[at] & 0xff;
            uint256 w = (rects[at] >> 8) & 0xff;
            if (l > 0 && x > prevEnd + 4) return bits;
            prevEnd = x + w;
            area += w * h;
            if (
                area * 1000 >= 6 * CELLS && area * 1000 <= 24 * CELLS && area * 100 <= inkArea * 13
                    && (prevEnd - x0) * 100 <= W * 24
            ) bits |= 1 << l;
            at = _next(rects, nr, at);
        }
    }

    // ---------------------------------------------------------------- SVG

    function _serialize(
        uint256[] memory segY,
        uint256[] memory segH,
        uint256[] memory ink,
        uint256[] memory acc,
        uint256 segs
    ) private pure returns (string memory) {
        bytes memory buf = new bytes(MAX_SVG + 32);
        uint256 p = _put(
            buf,
            0,
            '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 300 420" shape-rendering="crispEdges"><rect width="300" height="420" fill="#ededed"/><g transform="translate(30 48) scale(2 3)"><path fill="#3f3f3f" d="'
        );
        bool accented;
        for (uint256 s; s < segs; ++s) {
            if (acc[s] != 0) accented = true;
            ink[s] &= ~acc[s];
        }
        p = _paths(buf, p, segY, segH, ink, segs);
        p = _put(buf, p, '"/>');
        if (accented) {
            p = _put(buf, p, '<path fill="#777777" d="');
            p = _paths(buf, p, segY, segH, acc, segs);
            p = _put(buf, p, '"/>');
        }
        p = _put(buf, p, "</g></svg>");
        assembly ("memory-safe") {
            mstore(buf, p)
        }
        return string(buf);
    }

    function _paths(
        bytes memory buf,
        uint256 p,
        uint256[] memory segY,
        uint256[] memory segH,
        uint256[] memory mask,
        uint256 segs
    ) private pure returns (uint256) {
        (uint256[] memory rects, uint256 nr) = _runs(segH, mask, segs);
        for (uint256 i; i < nr; ++i) {
            uint256 rc = rects[i];
            uint256 w = (rc >> 8) & 0xff;
            // "M{x} {y}h{w}v{h}h-{w}z", at most 22 bytes, built in one word and stored at once.
            (uint256 acc, uint256 len) = _num(0x4d, 1, rc & 0xff);
            (acc, len) = _num((acc << 8) | 0x20, len + 1, segY[(rc >> 16) & 0xff]);
            (acc, len) = _num((acc << 8) | 0x68, len + 1, w);
            (acc, len) = _num((acc << 8) | 0x76, len + 1, rc >> 32);
            (acc, len) = _num((acc << 16) | 0x682d, len + 2, w);
            acc = ((acc << 8) | 0x7a) << (8 * (31 - len));
            // The buffer keeps 32 bytes of slack past MAX_SVG for this whole-word store.
            assembly ("memory-safe") {
                mstore(add(add(buf, 32), p), acc)
            }
            p += len + 1;
        }
        return p;
    }

    function _put(bytes memory buf, uint256 p, bytes memory s) private pure returns (uint256) {
        for (uint256 i; i < s.length; ++i) {
            buf[p++] = s[i];
        }
        return p;
    }

    /// @dev Appends the decimal of v < 1000 to the `len` bytes held in `acc`.
    function _num(uint256 acc, uint256 len, uint256 v) private pure returns (uint256, uint256) {
        if (v >= 100) (acc, len) = ((acc << 8) | (48 + v / 100), len + 1);
        if (v >= 10) (acc, len) = ((acc << 8) | (48 + (v / 10) % 10), len + 1);
        return ((acc << 8) | (48 + v % 10), len + 1);
    }

    // ---------------------------------------------------------------- numbers and draws

    /// @dev Draw k is sha256(seed || k as 32 bytes), as a big-endian integer.
    function _below(Ctx memory c, uint256 n) private pure returns (uint256) {
        return uint256(sha256(abi.encodePacked(c.seed, c.k++))) % n;
    }

    function _pick(Ctx memory c, bytes memory table) private pure returns (uint256) {
        return uint8(table[_below(c, table.length)]);
    }

    function _chance(Ctx memory c, uint256 ppm) private pure returns (bool) {
        return _below(c, PPM) < ppm;
    }

    function _beta(Ctx memory c) private pure returns (uint256) {
        uint256 u = _below(c, 1 << 16);
        uint256 s = u >> 8;
        bytes memory q = BETA_Q;
        uint256 lo = _u24(q, s);
        return lo + (_u24(q, s + 1) - lo) * (u & 255) / 256;
    }

    function _u24(bytes memory q, uint256 i) private pure returns (uint256) {
        return (uint256(uint8(q[3 * i])) << 16) | (uint256(uint8(q[3 * i + 1])) << 8) | uint8(q[3 * i + 2]);
    }

    /// @dev Largest remainder. Remainders are ordered as Python orders `(q / s) % 1` for doubles:
    /// q / s rounded to 53 bits (ties to even), its fraction compared exactly; then by index.
    function _partition(uint256 total, uint256[] memory wts, uint256 len, uint256 floor_)
        private
        pure
        returns (uint256[] memory a)
    {
        a = new uint256[](len);
        uint256[] memory key = new uint256[](len);
        uint256 rem = total - floor_ * len;
        uint256 s;
        for (uint256 i; i < len; ++i) {
            s += wts[i];
        }
        uint256 sum;
        uint256 top;
        for (uint256 i; i < len; ++i) {
            uint256 q = rem * wts[i];
            a[i] = floor_ + q / s;
            sum += a[i];
            (uint256 f, uint256 t) = _frac53(q, s);
            key[i] = (f << 8) | t;
            if (t > top) top = t;
        }
        for (uint256 i; i < len; ++i) {
            key[i] = (key[i] >> 8) << (top - (key[i] & 0xff));
        }
        uint256 taken;
        for (uint256 e = total - sum; e > 0; --e) {
            uint256 best = type(uint256).max;
            for (uint256 i; i < len; ++i) {
                if ((taken >> i) & 1 == 0 && (best == type(uint256).max || key[i] > key[best])) best = i;
            }
            taken |= 1 << best;
            ++a[best];
        }
    }

    /// @dev The fraction of the double nearest q / s, as f / 2**t. q < 2**40, 0 < s < 2**16.
    function _frac53(uint256 q, uint256 s) private pure returns (uint256 f, uint256 t) {
        if (q == 0) return (0, 0);
        // e = floor(log2(q / s)), between -16 and 40; t = 52 - e.
        int256 e = int256(Math.log2(q)) - int256(Math.log2(s));
        if (e >= 0 ? q < s << uint256(e) : q << uint256(-e) < s) --e;
        t = uint256(52 - e);
        uint256 num = q << t;
        uint256 n = num / s;
        uint256 r2 = 2 * (num % s);
        if (r2 > s || (r2 == s && n & 1 == 1)) ++n;
        f = n & ((1 << t) - 1);
    }

    /// @dev Python's round(n / 100) of the float expression n / 100 stands for: off an exact tie
    /// they agree; on a tie the float lands below .5 except where the caller passes `up`.
    function _rnd(uint256 n, bool up) private pure returns (uint256 q) {
        q = n / 100;
        uint256 r = n % 100;
        if (r > 50 || (r == 50 && up)) ++q;
    }

    function _firstMax(uint256[] memory ps, uint256 len) private pure returns (uint256 bi) {
        for (uint256 i = 1; i < len; ++i) {
            if (ps[i] > ps[bi]) bi = i;
        }
    }

    /// @dev Set bits of a 128-bit mask.
    function _pop(uint256 x) private pure returns (uint256) {
        x -= (x >> 1) & M1;
        x = (x & M2) + ((x >> 2) & M2);
        x = (x + (x >> 4)) & M4;
        return (x * 0x01010101010101010101010101010101 & type(uint128).max) >> 120;
    }

    function _copy(uint256[] memory xs) private pure returns (uint256[] memory ys) {
        ys = new uint256[](xs.length);
        for (uint256 i; i < xs.length; ++i) {
            ys[i] = xs[i];
        }
    }

    function _ab(Ctx memory c, uint256 i) private pure returns (uint256) {
        return uint8(c.a >> (8 * (19 - i)));
    }

    function _pack(uint256 w, uint256 m, uint256 v3, uint256 f, uint256 o1) private pure returns (uint256) {
        return w | (m << 8) | (v3 << 16) | (f << 24) | (o1 << 32);
    }

    function _w(uint256 word) private pure returns (uint256) {
        return word & 0xff;
    }

    /// @dev v + 3.
    function _v(uint256 word) private pure returns (uint256) {
        return (word >> 16) & 0xff;
    }

    function _setV(uint256 word, uint256 v3) private pure returns (uint256) {
        return (word & ~(uint256(0xff) << 16)) | (v3 << 16);
    }

    /// @dev clamp(v, -3, 3) + 3.
    function _clamp(int256 v) private pure returns (uint256) {
        return v < -3 ? 0 : v > 3 ? 6 : uint256(v + 3);
    }
}
