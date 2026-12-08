// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Base} from "./utils/Base.sol";
import {Market} from "../src/Market.sol";
import {Actions, IActionsMetadata} from "../src/Actions.sol";
import {Order, OrderSpec} from "../src/Order.sol";
import {ExchangeAction} from "../actions/ExchangeAction.sol";
import {ReservedAction} from "../actions/ReservedAction.sol";
import {ActionBase} from "../actions/ActionBase.sol";
import {ActionsMetadata} from "../periphery/ActionsMetadata.sol";
import {ActionsRenderer} from "../periphery/ActionsRenderer.sol";
import {ScoreRenderer} from "../scores/ScoreRenderer.sol";

contract RevertingRenderer is IActionsMetadata {
    function tokenURI(uint256) external pure returns (string memory) {
        revert("broken");
    }
}

contract EmptyRenderer is IActionsMetadata {
    function tokenURI(uint256) external pure returns (string memory) {
        return "";
    }
}

/// A real but unknown action: activates with nothing, never completes.
contract StrangerAction is ActionBase {
    constructor(Market m) ActionBase(m) {}

    function onActivate(address order, bytes calldata) external view returns (bytes memory) {
        _activating(order);
        return "";
    }

    function onExecute(address, uint256, bytes calldata, bytes calldata, bytes calldata)
        external
        pure
        returns (bool, bytes memory)
    {
        return (false, "");
    }

    function onRelease(address, address, bytes calldata, bytes calldata, bytes calldata)
        external
        pure
        returns (bytes memory)
    {
        return "";
    }
}

contract MetadataTest is Base {
    address admin = makeAddr("metadataAdmin");
    ActionsMetadata meta;
    ActionsRenderer renderer;
    ScoreRenderer score;

    event BatchMetadataUpdate(uint256 fromTokenId, uint256 toTokenId);

    function setUp() public virtual override {
        super.setUp();
        meta = new ActionsMetadata(admin);
        market = new Market(IActionsMetadata(address(meta)));
        actions = market.actions();
        exchange = new ExchangeAction(market, fees);
        reserved = new ReservedAction(market);
        score = new ScoreRenderer();
        renderer = new ActionsRenderer(actions, score);
    }

    function _useRenderer() internal {
        vm.prank(admin);
        meta.setRenderer(renderer);
    }

    function _json(Order o) internal view returns (string memory) {
        return _decodeDataUri(actions.tokenURI(_id(o)), "data:application/json;base64,");
    }

    // ---- fallback ----

    function test_noRenderer_servesBuiltInMetadata() public {
        Order o = _listSale(seller, 1, 1 ether);
        assertEq(actions.tokenURI(_id(o)), actions.defaultURI(_id(o)));
    }

    function test_revertingOrEmptyRenderer_fallsBack() public {
        Order o = _listSale(seller, 1, 1 ether);
        vm.startPrank(admin);
        meta.setRenderer(new RevertingRenderer());
        assertEq(actions.tokenURI(_id(o)), actions.defaultURI(_id(o)));
        meta.setRenderer(new EmptyRenderer());
        assertEq(actions.tokenURI(_id(o)), actions.defaultURI(_id(o)));
        vm.stopPrank();
    }

    function test_endedOrder_hasNoTokenURI() public {
        _useRenderer();
        Order o = _listSale(seller, 1, 1 ether);
        vm.prank(seller);
        o.cancel();
        vm.expectRevert();
        actions.tokenURI(_id(o));
    }

    /// An executed order keeps its Actions token; both metadata sources mark it with a filterable
    /// status trait, even after its deadline.
    function test_executedOrder_isMarkedExecuted() public {
        Order o = _listToken(seller, address(nft), _mintTo(seller, 12), _fixed(1 ether), uint64(T0 + 1 days));
        vm.prank(buyer);
        o.execute{value: 1 ether}(abi.encode(ExchangeAction.SaleMode.BuyAndClaim, buyer, 1 ether, uint64(0)));
        vm.warp(T0 + 2 days);
        _has(_json(o), '{"trait_type":"status","value":"executed"}');

        _useRenderer();
        _has(_json(o), '{"trait_type":"status","value":"Executed"}');
    }

    // ---- admin ----

    function test_onlyAdminSetsRenderer_andFreezeIsFinal() public {
        vm.expectRevert(ActionsMetadata.NotAdmin.selector);
        vm.prank(attacker);
        meta.setRenderer(renderer);

        vm.prank(attacker);
        vm.expectRevert(ActionsMetadata.NotAdmin.selector);
        meta.freeze();

        vm.startPrank(admin);
        meta.setRenderer(renderer);
        meta.freeze();
        vm.expectRevert(ActionsMetadata.IsFrozen.selector);
        meta.setRenderer(IActionsMetadata(address(0)));
        vm.stopPrank();
        assertEq(address(meta.renderer()), address(renderer));
        assertTrue(meta.frozen());
    }

    function test_adminHandsOverInTwoSteps() public {
        address next = makeAddr("nextAdmin");
        vm.prank(admin);
        meta.setAdmin(next);
        assertEq(meta.admin(), admin);
        vm.prank(attacker);
        vm.expectRevert(ActionsMetadata.NotAdmin.selector);
        meta.acceptAdmin();
        vm.prank(next);
        meta.acceptAdmin();
        assertEq(meta.admin(), next);
        vm.prank(admin);
        vm.expectRevert(ActionsMetadata.NotAdmin.selector);
        meta.setRenderer(renderer);
    }

    function test_refreshEmitsErc4906_andInterface() public {
        vm.expectEmit(address(actions));
        emit BatchMetadataUpdate(0, type(uint256).max);
        vm.prank(attacker);
        actions.refreshMetadata();
        assertTrue(actions.supportsInterface(0x49064906));
        assertTrue(actions.supportsInterface(0x80ac58cd));
    }

    // ---- rendering ----

    /// Every action gets the same card from the order alone: a listing, an offer and an unknown
    /// action differ only in their addresses. No kind, collection or price is read or shown.
    function test_sameCardForEveryAction() public {
        _useRenderer();
        Order listing = _listSale(seller, 7, 1.25 ether);
        Order offer = _bid(0.0125 ether, 3, 1 ether);
        StrangerAction a = new StrangerAction(market);
        Order stranger = _create(seller, _spec(address(a), 0, ""), 0);
        Order[3] memory os = [listing, offer, stranger];
        for (uint256 i; i < 3; ++i) {
            string memory j = _json(os[i]);
            _has(j, string.concat('"name":"Market Action ', _hex(address(os[i])), '"'));
            _has(j, '"description":"Ownership of one Market order: one committed contract action in its own account."');
            _has(j, string.concat('{"trait_type":"action","value":"', _hex(os[i].action()), '"}'));
            _has(j, string.concat('{"trait_type":"issuer","value":"', _hex(os[i].issuer()), '"}'));
            _has(j, '{"trait_type":"status","value":"Live"}');
            _hasNot(j, "ETH");
            _hasNot(j, "Test");
            _hasNot(j, "kind");
        }
    }

    function test_expiredOrder_isMarkedExpired() public {
        _useRenderer();
        Order o = _listToken(seller, address(nft), _mintTo(seller, 14), _fixed(1 ether), uint64(T0 + 1 hours));
        vm.warp(T0 + 2 hours);
        _has(_json(o), '{"trait_type":"status","value":"Expired"}');
    }

    /// The image is the score of the order's address, unchanged by kind, price, owner or state, and
    /// carries no text.
    function test_imageIsTheOrderAddressScore() public {
        _useRenderer();
        Order o = _listToken(seller, address(nft), _mintTo(seller, 13), _fixed(1 ether), uint64(T0 + 1 days));
        string memory live = _svgOf(_json(o));
        assertEq(live, score.svg(address(o)));
        _hasNot(live, "<text");
        vm.prank(buyer);
        o.execute{value: 1 ether}(abi.encode(ExchangeAction.SaleMode.BuyAndClaim, buyer, 1 ether, uint64(0)));
        assertEq(_svgOf(_json(o)), live);
        vm.prank(buyer);
        actions.transferFrom(buyer, holder, _id(o));
        assertEq(_svgOf(_json(o)), live);
        Order bid = _bid(0.1 ether, 1, 0.1 ether);
        assertEq(_svgOf(_json(bid)), score.svg(address(bid)));
    }

    // ---- helpers ----

    function _mintTo(address to, uint256 id) internal returns (uint256) {
        nft.mint(to, id);
        return id;
    }

    function _svgOf(string memory json) internal pure returns (string memory) {
        bytes memory j = bytes(json);
        bytes memory key = bytes('"image":"data:image/svg+xml;base64,');
        uint256 start = _find(j, key) + key.length;
        uint256 end = start;
        while (j[end] != '"') ++end;
        bytes memory b64 = new bytes(end - start);
        for (uint256 i; i < b64.length; ++i) b64[i] = j[start + i];
        return string(_b64decode(b64));
    }

    function _decodeDataUri(string memory uri, string memory prefix) internal pure returns (string memory) {
        bytes memory u = bytes(uri);
        bytes memory p = bytes(prefix);
        for (uint256 i; i < p.length; ++i) assertEq(u[i], p[i], "data uri prefix");
        bytes memory b64 = new bytes(u.length - p.length);
        for (uint256 i; i < b64.length; ++i) b64[i] = u[p.length + i];
        return string(_b64decode(b64));
    }

    function _has(string memory hay, string memory needle) internal pure {
        assertTrue(_find(bytes(hay), bytes(needle)) != type(uint256).max, needle);
    }

    function _hasNot(string memory hay, string memory needle) internal pure {
        assertEq(_find(bytes(hay), bytes(needle)), type(uint256).max, needle);
    }

    function _find(bytes memory hay, bytes memory needle) internal pure returns (uint256) {
        if (needle.length > hay.length) return type(uint256).max;
        for (uint256 i; i <= hay.length - needle.length; ++i) {
            bool ok = true;
            for (uint256 k; k < needle.length && ok; ++k) {
                if (hay[i + k] != needle[k]) ok = false;
            }
            if (ok) return i;
        }
        return type(uint256).max;
    }

    function _b64decode(bytes memory s) internal pure returns (bytes memory out) {
        uint256 pad = s.length != 0 && s[s.length - 1] == "=" ? (s[s.length - 2] == "=" ? 2 : 1) : 0;
        out = new bytes(s.length / 4 * 3 - pad);
        uint256 o;
        for (uint256 i; i < s.length; i += 4) {
            uint256 n = (_v(s[i]) << 18) | (_v(s[i + 1]) << 12) | (_v(s[i + 2]) << 6) | _v(s[i + 3]);
            for (uint256 k; k < 3 && o < out.length; ++k) out[o++] = bytes1(uint8(n >> (16 - 8 * k)));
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

    function _hex(address a) internal pure returns (string memory) {
        return vm.toLowercase(vm.toString(a));
    }

}
