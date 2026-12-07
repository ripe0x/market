// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {IERC2981} from "@openzeppelin/contracts/interfaces/IERC2981.sol";
import {IERC165} from "@openzeppelin/contracts/utils/introspection/IERC165.sol";
import {Market} from "../../src/Market.sol";
import {Order, OrderSpec} from "../../src/Order.sol";
import {Actions, IActionsMetadata} from "../../src/Actions.sol";
import {ExchangeAction} from "../../actions/ExchangeAction.sol";
import {FeeConfig} from "../../actions/FeeConfig.sol";

// A creator-selected ERC721 collection can spend more than 100,000 gas answering ERC2981.
contract GasHungryRoyaltyNFT is ERC721, IERC2981 {
    uint256[64] private work;
    address private immutable receiver;

    constructor(address receiver_) ERC721("Expensive Royalty", "EXP") {
        receiver = receiver_;
        for (uint256 i; i < work.length; ++i) {
            work[i] = i + 1;
        }
    }

    function mint(address to, uint256 id) external {
        _mint(to, id);
    }

    function supportsInterface(bytes4 id) public view override(ERC721, IERC165) returns (bool) {
        return id == type(IERC2981).interfaceId || super.supportsInterface(id);
    }

    function royaltyInfo(uint256, uint256 price) external view returns (address, uint256) {
        uint256 sum;
        for (uint256 i; i < work.length; ++i) {
            sum += work[i];
        }
        require(sum == 2080, "work missing");
        return (receiver, price * 500 / 10_000);
    }
}

contract SecurityRoyaltyFallbackTest is Test {
    function test_actionsRoyaltySilentlyDropsWhenUnderlyingLookupExceedsGasCap() external {
        vm.warp(1_800_000_000);
        Market market = new Market(IActionsMetadata(address(0)));
        Actions actions = market.actions();
        FeeConfig fees = new FeeConfig(address(this), address(0xFEE));
        ExchangeAction exchange = new ExchangeAction(market, fees);
        GasHungryRoyaltyNFT nft = new GasHungryRoyaltyNFT(address(0xBEEF));
        nft.mint(address(this), 1);
        nft.approve(address(exchange), 1);

        ExchangeAction.Schedule memory schedule =
            ExchangeAction.Schedule(1 ether, 1 ether, 1_800_000_000, 1_800_000_000);
        ExchangeAction.SaleConfig memory sale = ExchangeAction.SaleConfig({
            side: ExchangeAction.Side.Sale, nft: nft, tokenId: 1, schedule: schedule, maxFeeBps: 100, maxRoyaltyBps: 500
        });
        Order order = market.create(OrderSpec(address(exchange), 0, abi.encode(sale)), address(0));
        ExchangeAction.Quote memory q = exchange.quote(order, "");
        assertEq(q.price, 1 ether);
        assertEq(q.fee, 0.01 ether);
        assertEq(q.royalty, 0.05 ether);
        assertEq(q.proceeds, 0.94 ether);

        (address to, uint256 amount) = actions.royaltyInfo(uint160(address(order)), 1 ether);
        assertEq(to, address(0));
        assertEq(amount, 0);
    }
}
