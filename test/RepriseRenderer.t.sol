// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test, console} from "forge-std/Test.sol";
import {RepriseRenderer} from "../periphery/RepriseRenderer.sol";
import {ActionsRenderer} from "../periphery/ActionsRenderer.sol";
import {ScoreRenderer} from "../scores/ScoreRenderer.sol";
import {Order} from "../src/Order.sol";
import {ExchangeAction} from "../actions/ExchangeAction.sol";
import {MetadataTest} from "./Metadata.t.sol";

/// The pure renderer: exact parity with reprise/reference_v1.py, canvas, palette, bounds and
/// independence from everything but the address.
contract RepriseRendererTest is Test {
    RepriseRenderer r;

    /// test/fixtures/reprise/v1.bin, written by `python3 -I reprise/tools/fixtures.py`:
    /// A001-A100, B001-B100 (the handoff cohorts), ZERO, MAX, S0001-S1000 (stress).
    uint256 constant RECORD = 54;
    uint256 constant RECORDS = 1202;

    /// ZERO is punctuated in v1.
    address constant ACCENTED = address(0);
    address constant MAX = 0xFFfFfFffFFfffFFfFFfFFFFFffFFFffffFfFFFfF;
    address constant B001 = 0xBcCE8a5d0045042Ed86C58e9fda71417CF21a1E3;

    bytes constant HEAD =
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 300 420" shape-rendering="crispEdges"><rect width="300" height="420" fill="#ededed"/><g transform="translate(30 48) scale(2 3)"><path fill="#3f3f3f" d="';

    function setUp() public {
        r = new RepriseRenderer();
    }

    /// Every fixture address, 1202 in all, equals the reference by SHA-256 and length. Split in
    /// chunks to stay under the per-test gas limit.
    function test_matchesReferenceV1_cohortA() public view {
        _parity(0, 100);
    }

    function test_matchesReferenceV1_cohortB_andEdges() public view {
        _parity(100, 202);
    }

    function test_matchesReferenceV1_stress0() public view {
        _parity(202, 402);
    }

    function test_matchesReferenceV1_stress1() public view {
        _parity(402, 602);
    }

    function test_matchesReferenceV1_stress2() public view {
        _parity(602, 802);
    }

    function test_matchesReferenceV1_stress3() public view {
        _parity(802, 1002);
    }

    function test_matchesReferenceV1_stress4() public view {
        _parity(1002, RECORDS);
    }

    function _parity(uint256 from, uint256 to) internal view {
        bytes memory bin = vm.readFileBinary("test/fixtures/reprise/v1.bin");
        assertEq(bin.length, RECORD * RECORDS, "fixture size");
        uint256 maxLen;
        uint256 maxGas;
        uint256 minLen = type(uint256).max;
        uint256 accented;
        for (uint256 i = from; i < to; ++i) {
            (address a, bytes32 h, uint256 len) = _record(bin, i);
            uint256 g = gasleft();
            bytes memory s = bytes(r.svg(a));
            g -= gasleft();
            assertEq(s.length, len, vm.toString(a));
            assertEq(sha256(s), h, vm.toString(a));
            if (s.length > maxLen) maxLen = s.length;
            if (s.length < minLen) minLen = s.length;
            if (g > maxGas) maxGas = g;
            if (_find(s, '<path fill="#777777"') != type(uint256).max) ++accented;
        }
        console.log("records", from, to);
        console.log("svg bytes min", minLen);
        console.log("svg bytes max", maxLen);
        console.log("max svg call gas", maxGas);
        console.log("accented", accented);
    }

    function test_zeroAndMaxAddresses() public view {
        bytes memory bin = vm.readFileBinary("test/fixtures/reprise/v1.bin");
        (address z, bytes32 hz,) = _record(bin, 200);
        (address m, bytes32 hm,) = _record(bin, 201);
        assertEq(z, address(0));
        assertEq(m, MAX);
        assertEq(sha256(bytes(r.svg(z))), hz);
        assertEq(sha256(bytes(r.svg(m))), hm);
        _wellFormed(bytes(r.svg(z)));
        _wellFormed(bytes(r.svg(m)));
    }

    /// Only the address matters: callers, block, time, chain and fees change nothing.
    function test_independentOfCallerAndEnvironment() public {
        address a = 0xB4f24393D1192171072593F27782DC5b68b6c83E;
        string memory first = r.svg(a);
        vm.prank(makeAddr("someone"));
        assertEq(r.svg(a), first);
        vm.warp(2_000_000_000);
        vm.roll(30_000_000);
        vm.chainId(11155111);
        vm.fee(50 gwei);
        vm.txGasPrice(60 gwei);
        vm.prank(makeAddr("another"), makeAddr("origin"));
        assertEq(r.svg(a), first);
        // A different address legitimately draws a different composition.
        assertTrue(keccak256(bytes(r.svg(address(uint160(a) ^ 1)))) != keccak256(bytes(first)));
    }

    /// Any address: the fixed canvas, the three neutral fills, nothing else, within the bound.
    function testFuzz_wellFormedAndBounded(address a) public view {
        bytes memory s = bytes(r.svg(a));
        _wellFormed(s);
    }

    function test_accentUsesSecondaryGrayOnly() public view {
        bytes memory s = bytes(r.svg(ACCENTED));
        assertTrue(_find(s, '<path fill="#777777" d="M') != type(uint256).max, "accent path");
        // B001 has no punctuation: one path only.
        bytes memory plain = bytes(r.svg(B001));
        _wellFormed(plain);
        assertEq(_find(plain, "#777777"), type(uint256).max, "no accent");
    }

    function test_version() public view {
        assertEq(r.VERSION(), "reprise-neutral-solidity-v1");
    }

    // ---- helpers ----

    function _wellFormed(bytes memory s) internal pure {
        assertLe(s.length, 21_504, "bound");
        for (uint256 i; i < HEAD.length; ++i) {
            assertEq(s[i], HEAD[i], "head");
        }
        bytes memory tail = "</g></svg>";
        for (uint256 i; i < tail.length; ++i) {
            assertEq(s[s.length - tail.length + i], tail[i], "tail");
        }
        // Every fill is one of the three neutral grays.
        bytes memory key = 'fill="#';
        uint256 fills;
        for (uint256 i; i + key.length + 6 <= s.length; ++i) {
            bool hit = true;
            for (uint256 k; k < key.length && hit; ++k) {
                if (s[i + k] != key[k]) hit = false;
            }
            if (!hit) continue;
            ++fills;
            bytes6 c = bytes6(
                bytes.concat(
                    s[i + 7], s[i + 8], s[i + 9], s[i + 10], s[i + 11], s[i + 12]
                )
            );
            assertTrue(c == bytes6("ededed") || c == bytes6("3f3f3f") || c == bytes6("777777"), "fill");
        }
        assertGe(fills, 2);
        assertLe(fills, 3);
        // Only path geometry follows the head: M, digits, spaces, h, v, -, z, and the closing tags.
        for (uint256 i = HEAD.length; i < s.length - tail.length; ++i) {
            bytes1 b = s[i];
            bool ok = (b >= "0" && b <= "9") || b == "M" || b == " " || b == "h" || b == "v" || b == "-"
                || b == "z";
            if (!ok) {
                // `"/>` or `"/><path fill="#777777" d="`
                assertTrue(b == '"' || b == "/" || b == ">" || b == "<", "geometry");
                bytes memory accentOpen = '"/><path fill="#777777" d="';
                bytes memory close = '"/>';
                if (_at(s, i, accentOpen)) i += accentOpen.length - 1;
                else if (_at(s, i, close) && i + close.length == s.length - tail.length) i += close.length - 1;
                else revert("unexpected markup");
            }
        }
    }

    function _at(bytes memory s, uint256 i, bytes memory w) internal pure returns (bool) {
        if (i + w.length > s.length) return false;
        for (uint256 k; k < w.length; ++k) {
            if (s[i + k] != w[k]) return false;
        }
        return true;
    }

    function _find(bytes memory hay, bytes memory needle) internal pure returns (uint256) {
        if (needle.length > hay.length) return type(uint256).max;
        for (uint256 i; i <= hay.length - needle.length; ++i) {
            if (_at(hay, i, needle)) return i;
        }
        return type(uint256).max;
    }

    function _record(bytes memory bin, uint256 i) internal pure returns (address a, bytes32 h, uint256 len) {
        uint256 off = i * RECORD;
        assembly {
            let p := add(add(bin, 32), off)
            a := shr(96, mload(p))
            h := mload(add(p, 20))
            len := shr(240, mload(add(p, 52)))
        }
    }
}

/// Actions tokens through the existing pipeline, Actions -> ActionsMetadata -> ActionsRenderer ->
/// RepriseRenderer, with ActionsRenderer deployed unchanged and RepriseRenderer in the place of
/// ScoreRenderer. Every inherited MetadataTest test runs again in this configuration.
contract RepriseMetadataTest is MetadataTest {
    RepriseRenderer reprise;
    ActionsRenderer scoreCard;

    function setUp() public override {
        super.setUp();
        scoreCard = renderer; // the current mainnet configuration, ScoreRenderer art
        reprise = new RepriseRenderer();
        score = ScoreRenderer(address(reprise));
        renderer = new ActionsRenderer(actions, score);
    }

    /// The card is the existing card: name, description and traits byte for byte; only the image
    /// changes, and it is the Reprise of the order's address.
    function test_onlyTheImageChanges() public {
        Order o = _listSale(seller, 21, 1 ether);
        vm.prank(admin);
        meta.setRenderer(scoreCard);
        bytes memory before = bytes(_json(o));
        _useRenderer();
        bytes memory now_ = bytes(_json(o));
        bytes memory key = '"image":"data:image/svg+xml;base64,';
        uint256 a = _find(before, key) + key.length;
        uint256 b = _find(now_, key) + key.length;
        assertEq(a, b, "same prefix length");
        for (uint256 i; i < a; ++i) {
            assertEq(before[i], now_[i]);
        }
        uint256 ea = a;
        while (before[ea] != '"') ++ea;
        uint256 eb = b;
        while (now_[eb] != '"') ++eb;
        assertEq(before.length - ea, now_.length - eb, "same suffix length");
        for (uint256 i; ea + i < before.length; ++i) {
            assertEq(before[ea + i], now_[eb + i]);
        }
        assertEq(_svgOf(string(now_)), reprise.svg(address(o)));
    }

    /// Holding the order address constant, a different issuer, action, price and owner give the
    /// same image: the same Market nonce recreates the same address after a state revert.
    function test_sameAddress_differentIssuerAndAction_sameImage() public {
        _useRenderer();
        uint256 snap = vm.snapshotState();
        Order sale = _listSale(seller, 22, 3 ether);
        string memory image = _svgOf(_json(sale));
        vm.revertToState(snap);
        Order bid = _bid(0.2 ether, 2, 0.4 ether);
        assertEq(address(bid), address(sale), "same address");
        assertEq(bid.issuer(), bidder);
        assertEq(_svgOf(_json(bid)), image);
    }

    /// Owner, caller and state do not change the image; ownership and transfers behave as before.
    function test_imageStableAcrossTransferExecutionAndCallers() public {
        _useRenderer();
        Order o = _listToken(seller, address(nft), _mintTo(seller, 23), _fixed(1 ether), uint64(T0 + 1 days));
        uint256 id = _id(o);
        string memory image = _svgOf(_json(o));
        assertEq(actions.ownerOf(id), seller);
        vm.prank(attacker);
        assertEq(_svgOf(_json(o)), image);
        vm.prank(buyer);
        o.execute{value: 1 ether}(abi.encode(ExchangeAction.SaleMode.BuyAndClaim, buyer, 1 ether, uint64(0)));
        assertEq(actions.ownerOf(id), buyer);
        assertEq(_svgOf(_json(o)), image);
        vm.prank(buyer);
        actions.transferFrom(buyer, holder, id);
        assertEq(actions.ownerOf(id), holder);
        assertEq(_svgOf(_json(o)), image);
        vm.warp(T0 + 30 days);
        assertEq(_svgOf(_json(o)), image);
    }

    /// Ids that are not orders, and canceled orders, have no metadata, as before.
    function test_nonexistentAndBurned_revert() public {
        _useRenderer();
        vm.expectRevert();
        actions.tokenURI(uint256(uint160(makeAddr("not an order"))));
        vm.expectRevert();
        actions.tokenURI(type(uint256).max);
        Order o = _listSale(seller, 24, 1 ether);
        vm.prank(seller);
        o.cancel();
        vm.expectRevert();
        actions.tokenURI(_id(o));
    }

    function test_gas_tokenURI() public {
        _useRenderer();
        Order[3] memory os = [_listSale(seller, 25, 1 ether), _bid(0.1 ether, 1, 0.1 ether), _listSale(seller, 26, 2 ether)];
        for (uint256 i; i < 3; ++i) {
            uint256 g = gasleft();
            string memory uri = actions.tokenURI(_id(os[i]));
            g -= gasleft();
            console.log("tokenURI gas", g, "bytes", bytes(uri).length);
        }
    }
}
