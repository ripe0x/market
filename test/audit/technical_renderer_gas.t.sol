// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Test} from "forge-std/Test.sol";
import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {Market} from "../../src/Market.sol";
import {Order, OrderSpec} from "../../src/Order.sol";
import {Actions, IActionsMetadata} from "../../src/Actions.sol";
import {ActionsMetadata} from "../../periphery/ActionsMetadata.sol";
import {ExchangeAction} from "../../actions/ExchangeAction.sol";
import {FeeConfig} from "../../actions/FeeConfig.sol";

/// @dev Renderer behavior is under the metadata admin's control by design.
contract ExhaustingRenderer is IActionsMetadata {
    function tokenURI(uint256) external pure returns (string memory) {
        assembly { for {} 1 {} {} }
        return "";
    }
}

contract RendererGasTest is Test {
    function test_brokenRendererCannotConsumeBuiltInFallbackGas() public {
        address seller = makeAddr("seller");
        ActionsMetadata metadata = new ActionsMetadata(address(this));
        Market market = new Market(metadata);
        Actions actions = market.actions();
        ExchangeAction exchange = new ExchangeAction(market, new FeeConfig(address(this), makeAddr("fee")));
        RendererNFT nft = new RendererNFT();
        nft.mint(seller, 1);
        vm.prank(seller);
        nft.approve(address(exchange), 1);
        ExchangeAction.Schedule memory ask = ExchangeAction.Schedule(1 ether, 1 ether, 0, 0);
        vm.prank(seller);
        Order order = market.create(
            OrderSpec(
                address(exchange),
                0,
                abi.encode(
                    ExchangeAction.SaleConfig(ExchangeAction.Side.Sale, IERC721(address(nft)), 1, ask, 100, 10_000)
                )
            ),
            address(0)
        );
        uint256 id = uint256(uint160(address(order)));
        bytes memory fallbackCall = abi.encodeCall(actions.defaultURI, (id));
        (bool directOk, bytes memory directResult) = address(actions).staticcall{gas: 1_000_000}(fallbackCall);
        assertTrue(directOk, "built-in metadata fits within one million gas");
        assertGt(directResult.length, 100);

        metadata.setRenderer(new ExhaustingRenderer());
        metadata.freeze();
        (bool composedOk, bytes memory composedResult) =
            address(actions).staticcall{gas: 1_000_000}(abi.encodeCall(actions.tokenURI, (id)));
        assertTrue(composedOk, "broken renderer should leave gas for built-in fallback");
        assertEq(abi.decode(composedResult, (string)), abi.decode(directResult, (string)));
    }
}

contract RendererNFT is ERC721 {
    constructor() ERC721("Renderer NFT", "RNFT") {}

    function mint(address to, uint256 id) external {
        _mint(to, id);
    }
}
