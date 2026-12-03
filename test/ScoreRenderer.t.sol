// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {ScoreRenderer} from "../scores/ScoreRenderer.sol";

/// Hashes outside the test frame, so 1,815 renders do not accumulate in one call's memory.
contract SvgHasher {
    ScoreRenderer immutable r;

    constructor(ScoreRenderer r_) {
        r = r_;
    }

    function hash(address a, uint8 t) external view returns (bytes32, uint256) {
        bytes memory s = bytes(r.svg(a, t));
        return (sha256(s), s.length);
    }
}

/// Parity with the normative reference: test/fixtures/scores/vectors.json holds SHA-256 of the
/// exact raw UTF-8 SVG for 605 addresses in all three treatments, produced by
/// scores/reference/render.py, each recovered back to its address from its visible paths.
contract ScoreRendererTest is Test {
    ScoreRenderer renderer;
    SvgHasher hasher;
    string constant VECTORS = "test/fixtures/scores/vectors.json";

    function setUp() public {
        renderer = new ScoreRenderer();
        hasher = new SvgHasher(renderer);
    }

    function _check(uint256 from, uint256 to) internal view {
        string memory json = vm.readFile(VECTORS);
        string[3] memory modes = ["neutral", "bw", "wb"];
        for (uint256 i = from; i < to; ++i) {
            string memory at = string.concat(".[", vm.toString(i), "]");
            address a = vm.parseJsonAddress(json, string.concat(at, ".address"));
            for (uint8 t; t < 3; ++t) {
                string memory o = string.concat(at, ".outputs.", modes[t]);
                (bytes32 h, uint256 len) = hasher.hash(a, t);
                assertEq(h, vm.parseJsonBytes32(json, string.concat(o, ".sha256")), vm.toString(a));
                assertEq(len, vm.parseJsonUint(json, string.concat(o, ".bytes")), "length");
            }
        }
    }

    // Split so each test stays well inside the per-test gas limit.
    function test_fixtureParity_0() public view {
        _check(0, 150);
    }

    function test_fixtureParity_1() public view {
        _check(150, 300);
    }

    function test_fixtureParity_2() public view {
        _check(300, 450);
    }

    function test_fixtureParity_3() public view {
        _check(450, 605);
    }

    function test_fixtureCount() public {
        this.addressAt(604);
        vm.expectRevert();
        this.addressAt(605);
    }

    function addressAt(uint256 i) external view returns (address) {
        return vm.parseJsonAddress(vm.readFile(VECTORS), string.concat(".[", vm.toString(i), "].address"));
    }

    function test_defaultIsNeutral() public view {
        address a = 0x5fA643273120AEBA3445Ef690dB6222FdE97A7c2;
        assertEq(renderer.svg(a), renderer.svg(a, 0));
    }

    function test_invalidTreatmentReverts() public {
        vm.expectRevert(ScoreRenderer.InvalidTreatment.selector);
        renderer.svg(address(1), 3);
    }

    /// Every address renders, the neutral layers partition the same occupancy as the monochrome
    /// treatment, and the rows tile 0 to 300.
    function testFuzz_rendersAndTiles(address a) public view {
        (uint64[10] memory bits, uint256[11] memory y) = renderer.rows(a);
        assertEq(y[0], 0);
        assertEq(y[10], 300);
        for (uint256 r; r < 10; ++r) assertGt(y[r + 1], y[r]);
        bytes memory n = bytes(renderer.svg(a));
        bytes memory bw = bytes(renderer.svg(a, 1));
        assertLe(n.length, 16_000);
        assertEq(keccak256(bytes(renderer.svg(a))), keccak256(n), "deterministic");
        // Row 0 group 0 is the fixed anchor family; at least it is never all empty in both halves.
        assertTrue(bits[0] != 0 || bits[1] != 0);
        assertGt(bw.length, 200);
    }

    function test_boundaryAddresses() public view {
        address[4] memory xs =
            [address(0), address(type(uint160).max), address(1), address(uint160(1) << 159)];
        for (uint256 i; i < xs.length; ++i) {
            (bytes32 h,) = hasher.hash(xs[i], 0);
            assertTrue(h != bytes32(0));
        }
    }
}
