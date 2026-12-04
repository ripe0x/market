// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

/// @title Actions score renderer
/// @notice Pure SVG renderer for the approved Actions score system.
/// @dev All 160 address bits contribute to the visible, reversible geometry.
///      This contract has no owner, storage, external calls or mutable settings.
contract ActionsScoreRenderer {
    enum Treatment {
        Neutral,
        BlackOnWhite,
        WhiteOnBlack
    }

    // Eight themes, eight two-bit families each; theme 0 is least significant.
    uint128 private constant THEMES = 0x2724707081811c1c2121061084849090;
    // Four remaining measure heights for each of the eight meters.
    bytes32 private constant METERS =
        hex"3c3c3c3c3048304848304830245454245424245430306030243c543c543c3c24";
    // Four density levels for each family, with its two data lanes excluded.
    bytes16 private constant STRUCTURAL = hex"a0a8aaee70787c7e00101011c0c8cccc";
    bytes4 private constant TOGGLE_HIGH = hex"10808020";
    bytes4 private constant TOGGLE_LOW = hex"01010401";

    // Each of ten 64-lane rows has at most 32 horizontal runs. Two tonal
    // layers therefore need at most 640 rectangles, each at most 22 bytes.
    // The complete SVG is below 16 KiB. An extra word permits bounded word
    // copies of string literals without writing beyond the allocation.
    uint256 private constant SVG_CAPACITY = 16384;
    error BufferOverflow();

    /// @param action The unique action address, read most significant byte first.
    /// @param treatment Neutral gray, black on white, or white on black.
    /// @return svg Standalone 300 by 420 SVG, with no text or external assets.
    function render(address action, Treatment treatment) external pure returns (string memory svg) {
        (uint64[10] memory rows, uint16[10] memory heights) = _score(action);
        bytes memory out = new bytes(SVG_CAPACITY + 32);
        uint256 cursor = _append(
            out, 0,
            '<svg xmlns="http://www.w3.org/2000/svg" width="300" height="420" viewBox="0 0 300 420"><rect width="300" height="420" fill="'
        );
        cursor = _append(out, cursor, treatment == Treatment.Neutral ? bytes("#dedede")
            : treatment == Treatment.BlackOnWhite ? bytes("#ffffff") : bytes("#000000"));
        cursor = _append(out, cursor, '"/><g transform="translate(30 48) scale(0.9375 1.04)">');

        if (treatment == Treatment.Neutral) {
            (uint64[10] memory shortRows, uint64[10] memory longRows) = _tones(rows, heights);
            cursor = _append(out, cursor, '<path fill="#999999" d="');
            cursor = _path(out, cursor, shortRows, heights);
            cursor = _append(out, cursor, '"/><path fill="#2b2b2b" d="');
            cursor = _path(out, cursor, longRows, heights);
        } else {
            cursor = _append(out, cursor, treatment == Treatment.BlackOnWhite
                ? bytes('<path fill="#000000" d="') : bytes('<path fill="#ffffff" d="'));
            cursor = _path(out, cursor, rows, heights);
        }
        cursor = _append(out, cursor, '"/></g></svg>');
        assembly ("memory-safe") { mstore(out, cursor) }
        return string(out);
    }

    function _score(address action)
        private pure returns (uint64[10] memory rows, uint16[10] memory heights)
    {
        uint256 value = uint160(action);
        uint256 opening = value >> 156;
        uint256 density = opening >> 2;
        uint256 themeBits = uint256(THEMES) >> ((opening & 7) * 16);
        uint256[8] memory theme;
        uint256[8] memory phase;
        uint256[8] memory states;
        // Group zero is always the stripe family and is never phase shifted.
        for (uint256 g = 1; g < 8; ++g) {
            uint256 source = opening & 8 == 0 ? g : 8 - g;
            uint256 family = (themeBits >> (source * 2)) & 3;
            theme[g] = family;
            if (family == 0 || family == 3) phase[g] = ((g / 2) + density) & 1;
        }
        uint256 meter = (value >> 152) & 7;
        for (uint256 measure; measure < 5; ++measure) {
            uint16 halfHeight = measure == 0 ? 30 : uint16(uint8(METERS[meter * 4 + measure - 1])) / 2;
            heights[measure * 2] = halfHeight;
            heights[measure * 2 + 1] = halfHeight;
            for (uint256 g; g < 8; ++g) {
                uint256 family = theme[(g + (measure & 1)) & 7];
                uint256 nibble = (value >> (156 - (measure * 8 + g) * 4)) & 15;
                uint256 p = states[g] ^ (nibble >> 2);
                uint256 q = p ^ (nibble & 3);
                states[g] = q;
                // The opening anchor has a fixed alphabet so its nibble can
                // be recovered before density, family and phase are known.
                uint256 structural = measure == 0 && g == 0 ? 170
                    : uint8(STRUCTURAL[family * 4 + density]);
                uint256 shift = (7 - g) * 8;
                rows[measure * 2] |= uint64(_mask(structural, family, phase[g], p) << shift);
                rows[measure * 2 + 1] |= uint64(_mask(structural, family, phase[g], q) << shift);
            }
        }
    }

    function _mask(uint256 structural, uint256 family, uint256 phase, uint256 state)
        private pure returns (uint256 mask)
    {
        mask = structural;
        if (state & 2 != 0) mask ^= uint8(TOGGLE_HIGH[family]);
        if (state & 1 != 0) mask ^= uint8(TOGGLE_LOW[family]);
        if (phase != 0) mask = ((mask << 1) | (mask >> 7)) & 255;
    }

    /// @dev Classify complete occupied vertical runs, even across measures.
    ///      The ten row boundaries suffice; no 64 by 300 pixel grid is built.
    function _tones(uint64[10] memory rows, uint16[10] memory heights)
        private pure returns (uint64[10] memory shortRows, uint64[10] memory longRows)
    {
        for (uint256 x; x < 64; ++x) {
            uint64 bit = uint64(uint256(1) << x);
            uint256 r;
            while (r < 10) {
                if (rows[r] & bit == 0) { ++r; continue; }
                uint256 start = r;
                uint256 duration;
                while (r < 10 && rows[r] & bit != 0) {
                    duration += heights[r];
                    ++r;
                }
                if (duration >= 60) {
                    for (uint256 j = start; j < r; ++j) longRows[j] |= bit;
                }
            }
        }
        for (uint256 r; r < 10; ++r) shortRows[r] = rows[r] ^ longRows[r];
    }

    /// @dev Rectangles retain their creation order (row, then left edge).
    ///      Only an identical horizontal span in the immediately prior row
    ///      extends a rectangle. Packing uses x:8, y:9, width:9, height:9 bits.
    function _rectangles(uint64[10] memory rows, uint16[10] memory heights)
        private pure returns (uint256[320] memory boxes, uint256 count)
    {
        // Per left edge: index+1 in bits 0..8, lane width in bits 9..15,
        // and last row+1 in bits 16..19. Width zero means never seen.
        uint256[64] memory active;
        uint256 y;
        for (uint256 r; r < 10; ++r) {
            uint256 x;
            while (x < 64) {
                if ((uint256(rows[r]) >> (63 - x)) & 1 == 0) { ++x; continue; }
                uint256 start = x;
                while (x < 64 && ((uint256(rows[r]) >> (63 - x)) & 1) != 0) ++x;
                uint256 width = x - start;
                uint256 previous = active[start];
                uint256 index;
                if (previous >> 16 == r && (previous >> 9) & 127 == width) {
                    index = (previous & 511) - 1;
                    boxes[index] += uint256(heights[r]) << 26;
                } else {
                    index = count++;
                    boxes[index] = (start * 4) | (y << 8) | ((width * 4) << 17)
                        | (uint256(heights[r]) << 26);
                }
                active[start] = (index + 1) | (width << 9) | ((r + 1) << 16);
            }
            y += heights[r];
        }
    }

    function _path(bytes memory out, uint256 cursor, uint64[10] memory rows, uint16[10] memory heights)
        private pure returns (uint256)
    {
        (uint256[320] memory boxes, uint256 count) = _rectangles(rows, heights);
        if (cursor + count * 22 > SVG_CAPACITY) revert BufferOverflow();
        for (uint256 i; i < count; ++i) {
            uint256 box = boxes[i];
            uint256 width = (box >> 17) & 511;
            out[cursor++] = "M";
            cursor = _number(out, cursor, box & 255);
            out[cursor++] = " ";
            cursor = _number(out, cursor, (box >> 8) & 511);
            out[cursor++] = "h";
            cursor = _number(out, cursor, width);
            out[cursor++] = "v";
            cursor = _number(out, cursor, (box >> 26) & 511);
            out[cursor++] = "h";
            out[cursor++] = "-";
            cursor = _number(out, cursor, width);
            out[cursor++] = "z";
        }
        return cursor;
    }

    /// @dev All coordinates and dimensions are integers in 0..300.
    function _number(bytes memory out, uint256 cursor, uint256 value) private pure returns (uint256) {
        if (value >= 100) {
            out[cursor++] = bytes1(uint8(48 + value / 100));
            out[cursor++] = bytes1(uint8(48 + (value / 10) % 10));
        } else if (value >= 10) {
            out[cursor++] = bytes1(uint8(48 + value / 10));
        }
        out[cursor++] = bytes1(uint8(48 + value % 10));
        return cursor;
    }

    function _append(bytes memory out, uint256 cursor, bytes memory text) private pure returns (uint256) {
        uint256 length = text.length;
        if (cursor + length > SVG_CAPACITY) revert BufferOverflow();
        // out reserves a spare word, so the final partial copy remains within
        // its allocation. Later writes replace that padding before export.
        assembly ("memory-safe") {
            let destination := add(add(out, 32), cursor)
            let source := add(text, 32)
            for { let i := 0 } lt(i, length) { i := add(i, 32) } {
                mstore(add(destination, i), mload(add(source, i)))
            }
        }
        return cursor + length;
    }
}
