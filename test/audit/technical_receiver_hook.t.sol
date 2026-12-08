// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Test} from "forge-std/Test.sol";
import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {IERC721Receiver} from "@openzeppelin/contracts/token/ERC721/IERC721Receiver.sol";
import {Market} from "../../src/Market.sol";
import {Order, OrderSpec, OrderState} from "../../src/Order.sol";
import {Actions, IActionsMetadata} from "../../src/Actions.sol";
import {ExchangeAction} from "../../actions/ExchangeAction.sol";
import {FeeConfig} from "../../actions/FeeConfig.sol";

/// @dev A buyer contract that explicitly refuses incoming ERC-721s.
contract RefusingNFTBuyer is IERC721Receiver {
    bool public hookCalled;
    receive() external payable {}

    function onERC721Received(address, address, uint256, bytes calldata) external returns (bytes4) {
        hookCalled = true;
        revert("refuse NFT");
    }

    function buy(Order order) external payable {
        order.execute{value: msg.value}(
            abi.encode(ExchangeAction.SaleMode.BuyAndClaim, address(this), msg.value, uint64(0))
        );
    }
}

contract HookNFT is ERC721 {
    constructor() ERC721("Hook NFT", "HOOK") {}

    function mint(address to, uint256 id) external {
        _mint(to, id);
    }
}

contract ReceiverHookTest is Test {
    /// T5, accepted: native delivery uses transferFrom, so a recipient's onERC721Received is not
    /// called (no receiver callback inside an execution). The buyer chooses its recipient.
    function test_nativeSaleDeliversWithoutReceiverHook() public {
        address seller = makeAddr("seller");
        Market market = new Market(IActionsMetadata(address(0)));
        Actions actions = market.actions();
        ExchangeAction exchange = new ExchangeAction(market, new FeeConfig(address(this), makeAddr("fee")));
        HookNFT nft = new HookNFT();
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
        RefusingNFTBuyer buyer = new RefusingNFTBuyer();
        vm.deal(address(this), 1 ether);
        buyer.buy{value: 1 ether}(order);
        assertEq(uint256(order.state()), uint256(OrderState.Completed));
        assertEq(actions.ownerOf(uint256(uint160(address(order)))), address(buyer));
        assertEq(nft.ownerOf(1), address(buyer));
        assertFalse(buyer.hookCalled());
    }
}
