// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {ScoreRenderer} from "../scores/ScoreRenderer.sol";

/// Exposes the internal score rows and rests so their numbers can be compared with the reference.
contract ScoreRendererHarness is ScoreRenderer {
    function structure(address a) external pure returns (uint256 anchor, uint256 bridge, uint256[40] memory y, uint256[40] memory h) {
        Rests memory s = _rests(bytes20(a), _rows(bytes20(a)));
        return (s.anchor, s.bridge, s.y, s.h);
    }
}

/// SHA-256 and length of the production renderer's SVG outside the test frame, so thousands of
/// renders do not accumulate in one call's memory. Kept out of the harness: with both functions
/// the harness exceeds the via-IR stack limit.
contract SvgHasher {
    ScoreRenderer immutable renderer = new ScoreRenderer();

    function hash(address a, uint8 t) external view returns (bytes32, uint256) {
        bytes memory s = bytes(renderer.svg(a, t));
        return (sha256(s), s.length);
    }
}

/// Parity with the approved renderer `shared-phrases-0.1.0`. test/fixtures/scores/shared-phrases.bin
/// is derived by test/fixtures/scores/derive.cjs from the handoff's golden.jsonl (SHA-256
/// d2c756cf...4db9): for each of 986 addresses, SHA-256 and byte length of the exact expected SVG
/// in all four treatments, and the expected anchor, bridge and 40 rest windows. The corpus
/// includes the 13 numeric regression addresses.
contract ScoreRendererTest is Test {
    ScoreRendererHarness renderer;
    SvgHasher hasher;
    string constant FIXTURES = "test/fixtures/scores/shared-phrases.bin";
    uint256 constant REC = 278;
    string[4] modes = ["canonical", "neutral", "bw", "wb"];

    function setUp() public {
        renderer = new ScoreRendererHarness();
        hasher = new SvgHasher();
    }

    function _u(bytes memory b, uint256 at, uint256 n) internal pure returns (uint256 v) {
        for (uint256 i; i < n; ++i) v = (v << 8) | uint8(b[at + i]);
    }

    function _addr(bytes memory b, uint256 i) internal pure returns (address) {
        return address(uint160(_u(b, i * REC, 20)));
    }

    function _check(uint256 from, uint256 to) internal view {
        bytes memory b = vm.readFileBinary(FIXTURES);
        if (to > b.length / REC) to = b.length / REC;
        for (uint256 i = from; i < to; ++i) {
            address a = _addr(b, i);
            for (uint8 t; t < 4; ++t) {
                (bytes32 h, uint256 len) = hasher.hash(a, t);
                uint256 at = i * REC + 20 + t * 34;
                if (h != bytes32(_u(b, at, 32)) || len != _u(b, at + 32, 2)) {
                    revert(string.concat(vm.toString(a), " ", modes[t], " differs"));
                }
            }
        }
    }

    // 986 addresses x 4 treatments, split so each test stays inside the per-test gas limit.
    function test_fixtureParity_00() public view {
        _check(0, 50);
    }

    function test_fixtureParity_01() public view {
        _check(50, 100);
    }

    function test_fixtureParity_02() public view {
        _check(100, 150);
    }

    function test_fixtureParity_03() public view {
        _check(150, 200);
    }

    function test_fixtureParity_04() public view {
        _check(200, 250);
    }

    function test_fixtureParity_05() public view {
        _check(250, 300);
    }

    function test_fixtureParity_06() public view {
        _check(300, 350);
    }

    function test_fixtureParity_07() public view {
        _check(350, 400);
    }

    function test_fixtureParity_08() public view {
        _check(400, 450);
    }

    function test_fixtureParity_09() public view {
        _check(450, 500);
    }

    function test_fixtureParity_10() public view {
        _check(500, 550);
    }

    function test_fixtureParity_11() public view {
        _check(550, 600);
    }

    function test_fixtureParity_12() public view {
        _check(600, 650);
    }

    function test_fixtureParity_13() public view {
        _check(650, 700);
    }

    function test_fixtureParity_14() public view {
        _check(700, 750);
    }

    function test_fixtureParity_15() public view {
        _check(750, 800);
    }

    function test_fixtureParity_16() public view {
        _check(800, 850);
    }

    function test_fixtureParity_17() public view {
        _check(850, 900);
    }

    function test_fixtureParity_18() public view {
        _check(900, 950);
    }

    function test_fixtureParity_19() public view {
        _check(950, 1000);
    }

    function test_fixtureCount() public view {
        assertEq(vm.readFileBinary(FIXTURES).length, 986 * REC);
    }

    /// Anchor, bridge and every rest window (absolute start and length) equal the reference.
    function test_restStructureParity() public view {
        bytes memory b = vm.readFileBinary(FIXTURES);
        for (uint256 i; i < b.length / REC; ++i) {
            address a = _addr(b, i);
            (uint256 anchor, uint256 bridge, uint256[40] memory y, uint256[40] memory h) = renderer.structure(a);
            uint256 at = i * REC + 156;
            bool ok = anchor == _u(b, at, 1) && bridge == _u(b, at + 1, 1);
            for (uint256 k; k < 40 && ok; ++k) {
                ok = h[k] == _u(b, at + 82 + k, 1) && y[k] == _u(b, at + 2 + 2 * k, 2);
            }
            if (!ok) revert(string.concat(vm.toString(a), " rest structure differs"));
        }
    }

    /// The 13 whole-address numeric regressions from the handoff, read from its own file.
    function test_numericRegressionsAreInTheCorpus() public view {
        bytes memory b = vm.readFileBinary(FIXTURES);
        string memory reg = vm.readFile("docs/actions-scores-handoff/fixtures/numeric-regressions.json");
        address[] memory want = vm.parseJsonAddressArray(reg, ".addresses");
        assertEq(want.length, 13);
        for (uint256 i; i < want.length; ++i) {
            bool found;
            for (uint256 j; j < b.length / REC && !found; ++j) found = _addr(b, j) == want[i];
            assertTrue(found, vm.toString(want[i]));
        }
    }

    function test_defaultIsCanonical_andVersion() public view {
        address a = 0x5fA643273120AEBA3445Ef690dB6222FdE97A7c2;
        assertEq(renderer.svg(a), renderer.svg(a, 0));
        assertEq(renderer.VERSION(), "shared-phrases-0.1.0");
    }

    function test_invalidTreatmentReverts() public {
        vm.expectRevert(ScoreRenderer.InvalidTreatment.selector);
        renderer.svg(address(1), 4);
    }

    /// Caller, time, block and chain never change the drawing.
    function test_contextIndependent() public {
        address a = 0xd8c4e28b775ce7556B59f628a2f6928Fa8d93DD6;
        bytes32 h = keccak256(bytes(renderer.svg(a)));
        vm.prank(address(0xbeef));
        assertEq(keccak256(bytes(renderer.svg(a))), h);
        vm.warp(4_000_000_000);
        vm.roll(30_000_000);
        vm.chainId(11155111);
        assertEq(keccak256(bytes(renderer.svg(a))), h);
    }

    /// Any address renders within the derived bounds: at most 648 marks and 15,828 bytes, three
    /// ink paths, and rest windows inside their measures and away from the edges.
    function testFuzz_boundsAndRests(address a) public view {
        bytes memory s = bytes(renderer.svg(a));
        assertLe(s.length, 15_828);
        uint256 marks;
        uint256 paths;
        for (uint256 i; i < s.length; ++i) {
            if (s[i] == "M") ++marks;
            if (s[i] == "<" && i + 1 < s.length && s[i + 1] == "p") ++paths;
        }
        assertLe(marks, 648);
        assertGe(paths, 1);
        assertLe(paths, 3);
        (uint256 anchor,, uint256[40] memory y, uint256[40] memory h) = renderer.structure(a);
        for (uint256 m; m < 5; ++m) assertEq(h[m * 8 + anchor], 0, "anchor never rests");
        for (uint8 t = 1; t < 4; ++t) assertLe(bytes(renderer.svg(a, t)).length, 15_828);
        for (uint256 k; k < 40; ++k) {
            if (h[k] != 0) {
                assertGe(h[k], 4);
                assertLe(y[k] + h[k], 300);
            }
        }
    }

    /// Edge bytes: all zero, all ones, single bits at each end, repeated bytes, silence extremes
    /// and the colour threshold either side of 26.
    function test_boundaryAddresses_render() public view {
        address[8] memory xs = [
            address(0),
            address(type(uint160).max),
            address(1),
            address(uint160(1) << 159),
            0x1111111111111111111111111111111111111111,
            0x0000000000000000190000000000000000000000,
            0x00000000000000001a0000000000000000000000,
            0xFffFfFfFFf00000000000000Ff00000000000000
        ];
        for (uint256 i; i < xs.length; ++i) {
            for (uint8 t; t < 4; ++t) {
                (bytes32 h, uint256 len) = hasher.hash(xs[i], t);
                assertTrue(h != bytes32(0) && len > 195);
            }
        }
    }
}
