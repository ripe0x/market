// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test, console} from "forge-std/Test.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {Addresses} from "../../script/Deploy.s.sol";
import {Order, OrderSpec} from "../../src/Order.sol";
import {ExchangeAction} from "../../actions/ExchangeAction.sol";
import {RepriseRenderer} from "../../periphery/RepriseRenderer.sol";
import {ActionsRenderer} from "../../periphery/ActionsRenderer.sol";
import {ScoreRenderer} from "../../scores/ScoreRenderer.sol";
import {IActionsMetadata} from "../../src/Actions.sol";

/// The Deploy script's neutral-art steps against live mainnet state, simulated on a fork: the
/// script's CREATE2 addresses match the deployed contracts, RepriseRenderer and its card deploy
/// through the standard CREATE2 deployer, the metadata admin repoints, and a real Actions token's
/// tokenURI carries the Reprise of its order's address with the card otherwise unchanged.
/// Nothing is broadcast.
contract RepriseMainnetTest is Test, Addresses {
    string private constant RPC = "https://mainnet.gateway.tenderly.co";
    uint256 private constant FORK_BLOCK = 26_585_426;
    address private constant CREATE2_DEPLOYER = 0x4e59b44847b379578588920cA78FbF26c0B4956C;
    address private constant LIVE_METADATA = 0x6B9fc9054dC21Cc87a98ba16112742798827D0bc;
    address private constant LIVE_MARKET = 0x899bD447D8f1f4768100fFE80B565141bbf39809;
    address private constant LIVE_ACTIONS = 0xF3698794d6b724b04Ab16522318C6f4Bc96cCb9F;
    address private constant LIVE_CARD = 0xc81c9c2e51162c94A563f21c30273Cf32D843677;
    address private constant LIVE_EXCHANGE = 0x06f36D80842448c50A9c130a7fB8f98A2DeaAEB5;
    IERC721 private constant BAYC = IERC721(0xBC4CA0EdA7647A8aB7C2061c2E118A18a936f13D);

    function setUp() public {
        vm.createSelectFork(RPC, FORK_BLOCK);
        vm.fee(1 gwei);
        vm.txGasPrice(2 gwei);
    }

    function test_scriptAddressesMatchMainnet() public view {
        assertEq(address(metadata()), LIVE_METADATA);
        assertEq(address(market()), LIVE_MARKET);
        assertEq(address(market().actions()), LIVE_ACTIONS);
        assertEq(address(exchange()), LIVE_EXCHANGE);
        assertEq(address(renderer()), LIVE_CARD);
        assertEq(address(metadata().renderer()), LIVE_CARD);
        assertEq(metadata().admin(), METADATA_ADMIN);
        assertFalse(metadata().frozen());
        assertEq(address(reprise()).code.length, 0, "not deployed yet");
    }

    function test_neutralArt_thenUseNeutralArt_onLiveState() public {
        // neutralArt(): the two CREATE2 deployments the script would send.
        uint256 g = gasleft();
        (bool ok,) = CREATE2_DEPLOYER.call(abi.encodePacked(SALT, type(RepriseRenderer).creationCode));
        uint256 gasRenderer = g - gasleft();
        assertTrue(ok);
        g = gasleft();
        (ok,) = CREATE2_DEPLOYER.call(
            abi.encodePacked(
                SALT, type(ActionsRenderer).creationCode, abi.encode(market().actions(), address(reprise()))
            )
        );
        uint256 gasCard = g - gasleft();
        assertTrue(ok);
        assertEq(address(reprise()).code.length, type(RepriseRenderer).runtimeCode.length);
        assertEq(address(repriseCard().actions()), LIVE_ACTIONS);
        assertEq(address(repriseCard().score()), address(reprise()));
        console.log("deploy RepriseRenderer gas (call)", gasRenderer);
        console.log("deploy ActionsRenderer card gas (call)", gasCard);

        // A real Actions token: a funded bid on the live ExchangeAction.
        address bidder = makeAddr("fork bidder");
        vm.deal(bidder, 1 ether);
        bytes memory config = abi.encode(
            ExchangeAction.BidConfig(
                ExchangeAction.Side.Bid,
                BAYC,
                true,
                0,
                ExchangeAction.Schedule(0.1 ether, 0.1 ether, uint64(block.timestamp), uint64(block.timestamp)),
                100,
                1,
                0
            )
        );
        vm.prank(bidder);
        Order order = market().create{value: 0.1 ether}(OrderSpec(address(exchange()), 0, config), address(0));
        uint256 id = uint256(uint160(address(order)));
        assertEq(market().actions().ownerOf(id), bidder);
        string memory before = market().actions().tokenURI(id);

        // useNeutralArt(), as the metadata admin.
        vm.startPrank(METADATA_ADMIN);
        metadata().setRenderer(repriseCard());
        market().actions().refreshMetadata();
        vm.stopPrank();
        assertEq(address(metadata().renderer()), address(repriseCard()));

        g = gasleft();
        string memory uri = market().actions().tokenURI(id);
        console.log("Actions.tokenURI gas on the fork", g - gasleft());
        bytes memory json = _b64decode(_after(bytes(uri), "data:application/json;base64,"));
        bytes memory oldJson = _b64decode(_after(bytes(before), "data:application/json;base64,"));
        string memory image = string(_b64decode(_imageB64(json)));
        assertEq(image, reprise().svg(address(order)));
        assertEq(_withoutImage(json), _withoutImage(oldJson), "only the image changes");
        assertEq(market().actions().ownerOf(id), bidder);
        vm.prank(makeAddr("anyone"));
        assertEq(market().actions().tokenURI(id), uri);
    }

    // ---- helpers ----

    function _after(bytes memory s, bytes memory prefix) internal pure returns (bytes memory out) {
        for (uint256 i; i < prefix.length; ++i) {
            require(s[i] == prefix[i], "prefix");
        }
        out = new bytes(s.length - prefix.length);
        for (uint256 i; i < out.length; ++i) {
            out[i] = s[prefix.length + i];
        }
    }

    function _imageB64(bytes memory json) internal pure returns (bytes memory out) {
        bytes memory key = '"image":"data:image/svg+xml;base64,';
        uint256 start = _find(json, key) + key.length;
        uint256 end = start;
        while (json[end] != '"') ++end;
        out = new bytes(end - start);
        for (uint256 i; i < out.length; ++i) {
            out[i] = json[start + i];
        }
    }

    function _withoutImage(bytes memory json) internal pure returns (bytes memory) {
        bytes memory key = '"image":"';
        uint256 start = _find(json, key);
        uint256 end = start + key.length;
        while (json[end] != '"') ++end;
        bytes memory out = new bytes(json.length - (end + 1 - start));
        uint256 o;
        for (uint256 i; i < json.length; ++i) {
            if (i < start || i > end) out[o++] = json[i];
        }
        return out;
    }

    function _find(bytes memory hay, bytes memory needle) internal pure returns (uint256) {
        for (uint256 i; i + needle.length <= hay.length; ++i) {
            bool ok = true;
            for (uint256 k; k < needle.length && ok; ++k) {
                if (hay[i + k] != needle[k]) ok = false;
            }
            if (ok) return i;
        }
        revert("not found");
    }

    function _b64decode(bytes memory s) internal pure returns (bytes memory out) {
        uint256 pad = s.length != 0 && s[s.length - 1] == "=" ? (s[s.length - 2] == "=" ? 2 : 1) : 0;
        out = new bytes(s.length / 4 * 3 - pad);
        uint256 o;
        for (uint256 i; i < s.length; i += 4) {
            uint256 n = (_v(s[i]) << 18) | (_v(s[i + 1]) << 12) | (_v(s[i + 2]) << 6) | _v(s[i + 3]);
            for (uint256 k; k < 3 && o < out.length; ++k) {
                out[o++] = bytes1(uint8(n >> (16 - 8 * k)));
            }
        }
    }

    function _v(bytes1 c) internal pure returns (uint256) {
        if (c >= "A" && c <= "Z") return uint8(c) - 65;
        if (c >= "a" && c <= "z") return uint8(c) - 71;
        if (c >= "0" && c <= "9") return uint8(c) + 4;
        if (c == "+") return 62;
        if (c == "/") return 63;
        return 0;
    }
}
