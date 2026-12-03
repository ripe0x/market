// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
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

/// A collection whose name tries to break out of JSON and SVG.
contract HostileNameNFT is ERC721 {
    constructor() ERC721('Evil"},<script>x</script>Ape&', "EVIL") {}

    function mint(address to, uint256 id) external {
        _mint(to, id);
    }
}

/// A collection whose name() burns all the gas it gets.
contract GasBombNameNFT is ERC721 {
    constructor() ERC721("", "") {}

    function mint(address to, uint256 id) external {
        _mint(to, id);
    }

    function name() public pure override returns (string memory) {
        while (true) {}
        return "";
    }
}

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

    function setUp() public override {
        super.setUp();
        meta = new ActionsMetadata(admin);
        market = new Market(IActionsMetadata(address(meta)));
        actions = market.actions();
        exchange = new ExchangeAction(market, fees);
        reserved = new ReservedAction(market);
        score = new ScoreRenderer();
        renderer = new ActionsRenderer(actions, exchange, reserved, score);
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
    /// status trait, even after its deadline, and the card stops showing its last live terms.
    function test_executedOrder_isMarkedExecuted() public {
        Order o = _listToken(seller, address(nft), _mintTo(seller, 12), _fixed(1 ether), uint64(T0 + 1 days));
        vm.prank(buyer);
        o.execute{value: 1 ether}(abi.encode(ExchangeAction.SaleMode.BuyAndClaim, buyer, 1 ether, uint64(0)));
        vm.warp(T0 + 2 days);
        _has(_json(o), '{"trait_type":"status","value":"executed"}');

        _useRenderer();
        string memory j = _json(o);
        _has(j, '{"trait_type":"status","value":"Executed"}');
        _has(j, string.concat('"name":"Listing ', _short(address(o)), ' (executed)"'));
        string memory desc = j;
        _has(desc, "Held Test #12. Executed. A kept record. It owns nothing.");
        _hasNot(desc, "Price");
        _hasNot(desc, "Owner may claim the NFT");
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

    function test_listingCard() public {
        _useRenderer();
        Order o = _listSale(seller, 7, 1.25 ether);
        string memory j = _json(o);
        // The name is the Actions token's own (kind and order address), never the held NFT's.
        _has(j, string.concat('"name":"Listing ', _short(address(o)), '"'));
        _has(j, "owned through this token. Holds Test #7. Live.");
        _has(j, '{"trait_type":"kind","value":"Listing"}');
        _has(j, '{"trait_type":"status","value":"Live"}');
        string memory desc = j;
        _has(desc, "Price 1.25 ETH");
        _has(desc, "Owner may claim the NFT");
    }

    function test_decliningListing_showsCurrentPrice_andTimeLeft() public {
        _useRenderer();
        nft.mint(seller, 8);
        ExchangeAction.Schedule memory s = ExchangeAction.Schedule(2 ether, 1 ether, uint64(T0), uint64(T0 + 10 days));
        Order o = _listToken(seller, address(nft), 8, s, uint64(T0 + 20 days));
        vm.warp(T0 + 5 days);
        string memory j = _json(o);
        _has(j, '{"trait_type":"status","value":"Live"}');
        string memory desc = j;
        _has(desc, "Live, 15d 0h left");
        _has(desc, "Price 1.5 ETH");
        _has(desc, "Owner may claim the NFT");
    }

    function test_offerCard_countsExecutions() public {
        _useRenderer();
        Order o = _bid(0.0125 ether, 3, 1 ether);
        nft.mint(seller, 9);
        vm.startPrank(seller);
        nft.approve(address(exchange), 9);
        o.execute(abi.encode(uint256(9), uint256(0), seller));
        vm.stopPrank();
        string memory j = _json(o);
        _has(j, '"name":"Offer 0x');
        _has(j, "owned through this token. Test any token. Live");
        string memory desc = j;
        _has(desc, "Price 0.0125 ETH");
        _has(desc, "2 of 3 left");
    }

    function test_notForSaleListing_showsNotForSale() public {
        _useRenderer();
        nft.mint(issuer, 10);
        // A listing whose owner (the buyer) has no asking price reads "Not for sale".
        Order o = _listToken(issuer, address(nft), 10, _fixed(3 ether), uint64(T0 + 2 hours));
        vm.prank(issuer);
        exchange.cancelAsk(o); // issuer takes it off sale
        string memory j = _json(o);
        _has(j, string.concat('"name":"Listing ', _short(address(o)), '"'));
        _has(j, "Holds Test #10.");
        _has(j, '{"trait_type":"status","value":"Live"}');
        _has(j, "Live, 2h 0m left");
        _has(j, "Not for sale");
    }

    function test_listingOfAnOrder_namesTheOrder() public {
        _useRenderer();
        nft.mint(issuer, 11);
        Order und = _listToken(issuer, address(nft), 11, _fixed(1 ether), uint64(T0 + 1 days));
        Order listing = _listToken(issuer, address(actions), _id(und), _fixed(0.2 ether), 0);
        _has(_json(listing), "Holds Market order 0x");
    }

    function test_unknownActionIsLabelled() public {
        _useRenderer();
        StrangerAction a = new StrangerAction(market);
        Order o = _create(seller, _spec(address(a), 0, ""), 0);
        string memory j = _json(o);
        _has(j, string.concat('"name":"Unrecognized action ', _short(address(o)), '"'));
        _has(j, '{"trait_type":"kind","value":"Unrecognized action"}');
        _has(j, "Check before trading");
    }

    function test_hostileCollectionName_isSanitized() public {
        _useRenderer();
        HostileNameNFT evil = new HostileNameNFT();
        evil.mint(seller, 1);
        Order o = _listToken(seller, address(evil), 1, _fixed(1 ether), 0);
        string memory j = _json(o);
        // Quotes, braces, angle brackets, slashes and ampersands are dropped; at most 24 chars kept.
        _has(j, "Holds EvilscriptxscriptApe #1.");
        _hasNot(j, "<script>");
    }

    function test_gasBombName_showsAddress() public {
        _useRenderer();
        GasBombNameNFT bomb = new GasBombNameNFT();
        bomb.mint(seller, 1);
        Order o = _listToken(seller, address(bomb), 1, _fixed(1 ether), 0);
        string memory j = _json(o);
        _has(j, "owned through this token. Holds 0x");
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

    /// The renderer's short form of an address: first 6 and last 4 hex characters.
    function _short(address a) internal pure returns (string memory) {
        bytes memory h = bytes(vm.toLowercase(vm.toString(a)));
        bytes memory out = new bytes(13);
        for (uint256 i; i < 6; ++i) out[i] = h[i];
        (out[6], out[7], out[8]) = (".", ".", ".");
        for (uint256 i; i < 4; ++i) out[9 + i] = h[38 + i];
        return string(out);
    }

}
