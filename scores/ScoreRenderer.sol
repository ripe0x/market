// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

/// @title ScoreRenderer
/// @notice The canonical address score: a static SVG drawn from the exact 20 bytes of an address
/// and nothing else. Stateless, ownerless and immutable. Actions and Scores both read it, so one
/// address has one image in both collections.
///
/// The image is the approved refined score (scores/reference/render.py is normative; the tables
/// below are copied from scores/reference/score.py). 40 nibbles drive five measures of eight
/// groups, A B A B A, each group a 2-bit state that every nibble changes twice; the field is ten
/// logical rows of 64 lanes. A vertical run of at least 60 logical units prints dark, a shorter
/// one light. The output is byte-identical to the reference for every fixture in
/// test/fixtures/scores/vectors.json, and its visible paths decode back to the address.
contract ScoreRenderer {
    bytes private constant THEMES =
        hex"00000102000001020001000200010002000001000201000001000200010002000003010000030100010000020100000200000301000003010001020003010200";
    bytes private constant METERS = hex"3c3c3c3c3048304848304830245454245424245430306030243c543c543c3c24";
    bytes private constant BASE = hex"aaff11cc";
    bytes private constant TOGGLES = hex"1001800180042001";
    bytes private constant ORDERS = hex"070503010602060504030201040006030501070603020401";
    bytes private constant LEVELS = hex"02030406030405060001010202030404";

    /// @notice 0 neutral (the token image), 1 black on white, 2 white on black.
    uint8 public constant NEUTRAL = 0;
    uint8 public constant BLACK_ON_WHITE = 1;
    uint8 public constant WHITE_ON_BLACK = 2;

    /// @dev Ten logical rows: lane x of row r is bit 63 - x of bits[r]; row r spans y[r] to y[r + 1].
    struct Rows {
        uint64[10] bits;
        uint256[11] y;
    }

    error InvalidTreatment();

    /// @notice The token image of `subject`: neutral gray on #dedede.
    function svg(address subject) external pure returns (string memory) {
        return _svg(subject, NEUTRAL);
    }

    /// @notice The same geometry in a comparison treatment. Only `NEUTRAL` is a token image.
    function svg(address subject, uint8 treatment) external pure returns (string memory) {
        return _svg(subject, treatment);
    }

    /// @notice The ten logical rows: 64 lanes each as a bit mask, and the 11 row boundaries.
    function rows(address subject) external pure returns (uint64[10] memory bits, uint256[11] memory y) {
        Rows memory a = _rows(subject);
        return (a.bits, a.y);
    }

    function _svg(address subject, uint8 treatment) private pure returns (string memory) {
        if (treatment > WHITE_ON_BLACK) revert InvalidTreatment();
        Rows memory a = _rows(subject);
        string memory ink;
        if (treatment == NEUTRAL) {
            (uint64[10] memory brief, uint64[10] memory sustained) = _tones(a);
            ink = string.concat(
                '<path fill="#999999" d="', _path(brief, a.y), '"/><path fill="#2b2b2b" d="', _path(sustained, a.y), '"/>'
            );
        } else {
            ink = string.concat(
                '<path fill="', treatment == BLACK_ON_WHITE ? "#000000" : "#ffffff", '" d="', _path(a.bits, a.y), '"/>'
            );
        }
        return string.concat(
            '<svg xmlns="http://www.w3.org/2000/svg" width="300" height="420" viewBox="0 0 300 420"><rect width="300" height="420" fill="',
            treatment == NEUTRAL ? "#dedede" : treatment == BLACK_ON_WHITE ? "#ffffff" : "#000000",
            '"/><g transform="translate(30 48) scale(0.9375 1.04)">',
            ink,
            "</g></svg>"
        );
    }

    // ---- score ----

    /// @dev The opening nibble's theme, per-group phase and density. Group 0 is always family 0;
    /// bit 3 reverses groups 1 to 7. Phases are set on the A arrangement and stay in place for B.
    function _opening(uint8 n) private pure returns (uint8[8] memory theme, uint8[8] memory phase, uint8 density) {
        density = n >> 2;
        for (uint256 g = 1; g < 8; ++g) {
            uint256 i = (n & 8) != 0 ? 8 - g : g;
            uint8 f = uint8(THEMES[uint256(n & 7) * 8 + i]);
            theme[g] = f;
            if (f == 0 || f == 3) phase[g] = uint8((g / 2 + (n >> 2)) & 1);
        }
    }

    /// @dev One group's 8-lane mask for a family, phase, density and 2-bit state. The anchor (row 0,
    /// group 0) uses the fixed base so the opening can be decoded.
    function _mask(uint8 f, uint8 phase, uint8 density, uint8 state, bool anchor) private pure returns (uint8 m) {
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

    function _rows(address subject) private pure returns (Rows memory a) {
        bytes20 data = bytes20(subject);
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

    function _filled(uint64 row, uint256 x) private pure returns (bool) {
        return (uint256(row) >> (63 - x)) & 1 != 0;
    }

    /// @dev Splits occupancy by the length of each complete vertical run: at least 60 is sustained.
    function _tones(Rows memory a) private pure returns (uint64[10] memory brief, uint64[10] memory sustained) {
        for (uint256 x; x < 64; ++x) {
            uint256 r;
            while (r < 10) {
                if (!_filled(a.bits[r], x)) {
                    ++r;
                    continue;
                }
                uint256 start = r;
                while (r < 10 && _filled(a.bits[r], x)) ++r;
                uint64 bit = uint64(1 << (63 - x));
                bool long = a.y[r] - a.y[start] >= 60;
                for (uint256 j = start; j < r; ++j) {
                    if (long) sustained[j] |= bit;
                    else brief[j] |= bit;
                }
            }
        }
    }

    // ---- drawing ----

    /// @dev True when [x, end) is a maximal run of `row`.
    function _sameSpan(uint64 row, uint256 x, uint256 end) private pure returns (bool) {
        if (x > 0 && _filled(row, x - 1)) return false;
        if (end < 64 && _filled(row, end)) return false;
        for (uint256 i = x; i < end; ++i) {
            if (!_filled(row, i)) return false;
        }
        return true;
    }

    function _num(bytes memory b, uint256 p, uint256 n) private pure returns (uint256) {
        if (n >= 100) b[p++] = bytes1(uint8(48 + n / 100));
        if (n >= 10) b[p++] = bytes1(uint8(48 + (n / 10) % 10));
        b[p++] = bytes1(uint8(48 + n % 10));
        return p;
    }

    /// @dev "M{x} {y}h{w}v{h}h-{w}z", the reference serialization.
    function _rect(bytes memory b, uint256 p, uint256 x, uint256 y, uint256 w, uint256 h) private pure returns (uint256) {
        b[p++] = "M";
        p = _num(b, p, x);
        b[p++] = " ";
        p = _num(b, p, y);
        b[p++] = "h";
        p = _num(b, p, w);
        b[p++] = "v";
        p = _num(b, p, h);
        b[p++] = "h";
        b[p++] = "-";
        p = _num(b, p, w);
        b[p++] = "z";
        return p;
    }

    /// @dev Each maximal horizontal run becomes one rectangle that extends down through every
    /// following row with the identical run, in first-row then x order, as the reference merges.
    function _path(uint64[10] memory bits, uint256[11] memory y) private pure returns (string memory) {
        // At most 32 runs per row and 320 in all; each command is at most 22 bytes.
        bytes memory out = new bytes(7040);
        uint256 p;
        for (uint256 r; r < 10; ++r) {
            uint256 x;
            while (x < 64) {
                if (!_filled(bits[r], x)) {
                    ++x;
                    continue;
                }
                uint256 start = x;
                while (x < 64 && _filled(bits[r], x)) ++x;
                if (r > 0 && _sameSpan(bits[r - 1], start, x)) continue;
                uint256 end = r + 1;
                while (end < 10 && _sameSpan(bits[end], start, x)) ++end;
                p = _rect(out, p, start * 4, y[r], (x - start) * 4, y[end] - y[r]);
            }
        }
        assembly ("memory-safe") {
            mstore(out, p)
        }
        return string(out);
    }
}
