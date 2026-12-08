// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {ERC721Royalty} from "@openzeppelin/contracts/token/ERC721/extensions/ERC721Royalty.sol";
import {Market} from "../../src/Market.sol";
import {Order, OrderSpec} from "../../src/Order.sol";
import {IActionsMetadata} from "../../src/Actions.sol";
import {ExchangeAction} from "../../actions/ExchangeAction.sol";
import {FeeConfig} from "../../actions/FeeConfig.sol";

// A creator-selected NFT can direct its valid ERC-2981 royalty to the buyer.
contract BuyerRoyaltyNFT is ERC721Royalty {
    address private immutable royaltyReceiver;

    constructor(address royaltyReceiver_) ERC721("Buyer Royalty", "BR") {
        royaltyReceiver = royaltyReceiver_;
    }

    function mint(address to, uint256 id) external {
        _mint(to, id);
        _setTokenRoyalty(id, royaltyReceiver, 500);
    }
}

contract BuyerAndFeeRecipient {
    uint256 public received;

    function purchase(Order order) external {
        _checkContext();
        order.execute{value: 1 ether}(
            abi.encode(ExchangeAction.SaleMode.BuyAndClaim, address(this), 1 ether, uint64(0))
        );
    }

    receive() external payable {
        _checkContext();
        received += msg.value;
    }

    function _checkContext() private view {
        require(block.basefee == 1 gwei && tx.gasprice == 2 gwei, "fee context");
    }
}

contract SecurityRoleOverlapTest is Test {
    function test_buyerReceivesRoyaltyAndFeeRebatesFromOneEtherGrossPrice() external {
        vm.warp(1_800_000_000);
        vm.fee(1 gwei);
        vm.txGasPrice(2 gwei);

        Market market = new Market(IActionsMetadata(address(0)));
        BuyerAndFeeRecipient buyer = new BuyerAndFeeRecipient();
        FeeConfig fees = new FeeConfig(address(this), address(buyer));
        ExchangeAction exchange = new ExchangeAction(market, fees);
        BuyerRoyaltyNFT nft = new BuyerRoyaltyNFT(address(buyer));
        nft.mint(address(this), 1);
        nft.approve(address(exchange), 1);

        ExchangeAction.Schedule memory schedule =
            ExchangeAction.Schedule(1 ether, 1 ether, 1_800_000_000, 1_800_000_000);
        ExchangeAction.SaleConfig memory sale = ExchangeAction.SaleConfig({
            side: ExchangeAction.Side.Sale, nft: nft, tokenId: 1, schedule: schedule, maxFeeBps: 100, maxRoyaltyBps: 500
        });
        address seller = address(0xB0B);
        Order order = market.create(OrderSpec(address(exchange), 0, abi.encode(sale)), seller);
        ExchangeAction.Quote memory q = exchange.quote(order, "");
        assertEq(q.price, 1 ether);
        assertEq(q.royalty, 0.05 ether);
        assertEq(q.fee, 0.01 ether);
        assertEq(q.proceeds, 0.94 ether);

        vm.deal(address(buyer), 2 ether);
        buyer.purchase(order);
        assertEq(nft.ownerOf(1), address(buyer));
        assertEq(address(order).balance, 0);
        assertEq(seller.balance, 0.94 ether);
        assertEq(buyer.received(), 0.06 ether);
        assertEq(address(buyer).balance, 1.06 ether);
    }
}
