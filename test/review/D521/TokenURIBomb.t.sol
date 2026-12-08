// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Test} from "forge-std/Test.sol";
import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {Market} from "../../../src/Market.sol";
import {Order, OrderSpec} from "../../../src/Order.sol";
import {Actions, IActionsMetadata} from "../../../src/Actions.sol";
import {ActionsMetadata} from "../../../periphery/ActionsMetadata.sol";
import {ExchangeAction} from "../../../actions/ExchangeAction.sol";
import {FeeConfig} from "../../../actions/FeeConfig.sol";

/// A renderer that builds a large ABI-encoded string, burns forwarded gas down to a sliver so
/// nothing refunds to the caller, then RETURNs the big buffer. The caller must copy it back to
/// decode the string; that copy is meant to exceed the 500k Actions reserves for defaultURI.
contract ReturnBombRenderer is IActionsMetadata {
    uint256 public immutable len;
    constructor(uint256 len_) { len = len_; }
    function tokenURI(uint256) external view returns (string memory) {
        uint256 L = len;
        assembly {
            mstore(0x00, 0x20)          // ABI offset
            mstore(0x20, L)             // string length
            mstore(add(0x40, L), 0)     // touch end to expand memory to 0x40+L
            // burn remaining forwarded gas so no refund reaches the caller
            for {} gt(gas(), 40000) {} {}
            return(0, add(0x40, L))
        }
    }
}

contract RNFT is ERC721 {
    constructor() ERC721("R","R") {}
    function mint(address to, uint256 id) external { _mint(to, id); }
}

contract TokenURIBombTest is Test {
    function _setup(IActionsMetadata meta) internal returns (Actions actions, uint256 id) {
        Market market = new Market(meta);
        actions = market.actions();
        ExchangeAction exchange = new ExchangeAction(market, new FeeConfig(address(this), makeAddr("fee")));
        RNFT nft = new RNFT();
        address seller = makeAddr("seller");
        nft.mint(seller, 1);
        vm.prank(seller);
        nft.approve(address(exchange), 1);
        ExchangeAction.Schedule memory ask = ExchangeAction.Schedule(1 ether, 1 ether, 0, 0);
        vm.prank(seller);
        Order order = market.create(
            OrderSpec(address(exchange), 0,
                abi.encode(ExchangeAction.SaleConfig(ExchangeAction.Side.Sale, IERC721(address(nft)), 1, ask, 100, 10_000))),
            address(0));
        id = uint256(uint160(address(order)));
    }

    function test_returnBombDoesNotDefeatFallback_intermediaryAbsorbs() public {
        ActionsMetadata meta = new ActionsMetadata(address(this));
        (Actions actions, uint256 id) = _setup(meta);
        // sanity: defaultURI alone fits comfortably
        (bool dOk,) = address(actions).staticcall{gas: 1_000_000}(abi.encodeCall(actions.defaultURI, (id)));
        assertTrue(dOk, "defaultURI fits in 1M");

        meta.setRenderer(new ReturnBombRenderer(700_000));
        meta.freeze();

        // Marketplaces / eth_call supply large gas. Does the fallback still answer?
        (bool ok, bytes memory out) = address(actions).staticcall{gas: 30_000_000}(abi.encodeCall(actions.tokenURI, (id)));
        emit log_named_uint("tokenURI ok (1=yes)", ok ? 1 : 0);
        if (ok) {
            emit log_named_uint("returned length", bytes(abi.decode(out, (string))).length);
        }
        assertTrue(ok, "fallback survives: ActionsMetadata intermediary frame absorbs the bomb");
    }
}
