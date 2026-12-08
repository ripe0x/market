// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {IERC165} from "@openzeppelin/contracts/utils/introspection/IERC165.sol";
import {IERC2981} from "@openzeppelin/contracts/interfaces/IERC2981.sol";
import {IActionsMetadata} from "../../src/Actions.sol";
import {Market} from "../../src/Market.sol";
import {Order, OrderSpec, OrderState} from "../../src/Order.sol";
import {FeeConfig} from "../../actions/FeeConfig.sol";
import {ExchangeAction} from "../../actions/ExchangeAction.sol";

contract ForkFeeReceiver {
    uint256 public received;

    receive() external payable {
        require(tx.gasprice == 1 gwei, "gas price");
        require(block.basefee == 174_065_617, "basefee");
        received += msg.value;
    }
}

contract BTechnicalCollectionsTest is Test {
    string private constant RPC = "https://mainnet.gateway.tenderly.co";
    uint256 private constant FORK_BLOCK = 26_580_874;
    uint256 private constant FORK_TIME = 1_796_676_983;
    bytes32 private constant FORK_PARENT_HASH = 0xd3b1cb8d0606f1f3c2b26f0bac88d9039bce046a447a3ed9641fa7eb3578c8a3;

    address private constant BAYC = 0xBC4CA0EdA7647A8aB7C2061c2E118A18a936f13D;
    address private constant BAYC_HOLDER = 0x46EFbAedc92067E6d60E84ED6395099723252496;
    bytes32 private constant BAYC_CODEHASH = 0x0ba5e25e74d81bab327110c8d8b44320f50ad5c3e91a546a5c5a9b605cf653b3;

    address private constant AZUKI = 0xED5AF388653567Af2F388E6224dC7C4b3241C544;
    address private constant AZUKI_HOLDER = 0xC8967D1537F7B995607A1DEa2B0C06E18A9756a2;
    bytes32 private constant AZUKI_CODEHASH = 0xaac5c1986881770562f335902b7fcc80236eb423e3509529d39756fb7e184f34;

    address private constant OPEPEN = 0x6339e5E072086621540D0362C4e3Cea0d643E114;
    address private constant OPEPEN_HOLDER = 0x16a2EBd556Af2a39eBa349be7D6eba7A57c47711;
    bytes32 private constant OPEPEN_CODEHASH = 0x27a58e421dd745d35d42a4d9a56dc984f1169eb7720e0640a42161cb1b471105;
    address private constant OPEPEN_ROYALTY = 0xc8f8e2F59Dd95fF67c3d39109ecA2e2A017D4c8a;

    address private constant MOONBIRDS = 0x23581767a106ae21c074b2276D25e5C3e136a68b;
    address private constant MOONBIRDS_HOLDER = 0x136056db90A323128A961b45A4B14F285dBf4dC5;
    bytes32 private constant MOONBIRDS_CODEHASH = 0xf012e52b591128aebdeaf228ec5f45b3fc91d174b6df5d8974a92d325c28b2ec;
    address private constant MOONBIRDS_ROYALTY = 0x73061676D7D2790f097E2d618F319275D3D3328E;

    Market private market;
    FeeConfig private fees;
    ExchangeAction private exchange;
    ForkFeeReceiver private feeTo;
    address private buyer;
    address private bidder;

    function setUp() public {
        vm.createSelectFork(RPC, FORK_BLOCK);
        assertEq(block.number, FORK_BLOCK);
        assertEq(block.timestamp, FORK_TIME);
        assertEq(blockhash(FORK_BLOCK - 1), FORK_PARENT_HASH);
        vm.fee(174_065_617);
        vm.txGasPrice(1 gwei);
        feeTo = new ForkFeeReceiver();
        market = new Market(IActionsMetadata(address(0)));
        fees = new FeeConfig(address(this), address(feeTo));
        exchange = new ExchangeAction(market, fees);
        buyer = makeAddr("fork buyer");
        bidder = makeAddr("fork bidder");
        vm.deal(buyer, 5 ether);
        vm.deal(bidder, 5 ether);
    }

    function test_BAYC_sale_bid_cancel_expiry() public {
        _lifecycle(BAYC, BAYC_CODEHASH, BAYC_HOLDER, 1, address(0), 0);
    }

    function test_Azuki_sale_bid_cancel_expiry() public {
        _lifecycle(AZUKI, AZUKI_CODEHASH, AZUKI_HOLDER, 1, address(0), 0);
    }

    function test_Opepen_sale_bid_cancel_expiry() public {
        _lifecycle(OPEPEN, OPEPEN_CODEHASH, OPEPEN_HOLDER, 2, OPEPEN_ROYALTY, 0.025 ether);
    }

    function test_Moonbirds_sale_bid_cancel_expiry() public {
        _lifecycle(MOONBIRDS, MOONBIRDS_CODEHASH, MOONBIRDS_HOLDER, 5, MOONBIRDS_ROYALTY, 0.01 ether);
    }

    function _lifecycle(
        address collection,
        bytes32 codehash,
        address holder,
        uint256 tokenId,
        address royaltyTo,
        uint256 royalty
    ) private {
        IERC721 nft = IERC721(collection);
        assertEq(collection.codehash, codehash);
        assertEq(holder.code.length, 0, "holder must be an EOA at pinned block");
        assertEq(nft.ownerOf(tokenId), holder);
        assertTrue(IERC165(collection).supportsInterface(type(IERC721).interfaceId));
        bool hasRoyalty = IERC165(collection).supportsInterface(type(IERC2981).interfaceId);
        assertEq(hasRoyalty, royalty != 0);
        if (hasRoyalty) {
            (address r, uint256 a) = IERC2981(collection).royaltyInfo(tokenId, 1 ether);
            assertEq(r, royaltyTo);
            assertEq(a, royalty);
        }

        uint256 holderStart = holder.balance;
        uint256 royaltyStart = royaltyTo.balance;
        vm.prank(holder);
        nft.approve(address(exchange), tokenId);
        Order sale = _sale(holder, nft, tokenId, 0);
        assertEq(nft.ownerOf(tokenId), address(sale));
        vm.prank(buyer);
        sale.execute{value: 1 ether}(abi.encode(ExchangeAction.SaleMode.BuyAndClaim, buyer, 1 ether, uint64(0)));
        assertEq(nft.ownerOf(tokenId), buyer);
        assertEq(uint8(sale.state()), uint8(OrderState.Completed));
        assertEq(holder.balance - holderStart, 0.99 ether - royalty);
        assertEq(feeTo.received(), 0.01 ether);
        if (royalty != 0) assertEq(royaltyTo.balance - royaltyStart, royalty);
        assertEq(buyer.balance, 4 ether);

        vm.prank(buyer);
        nft.approve(address(exchange), tokenId);
        ExchangeAction.BidConfig memory bidConfig =
            ExchangeAction.BidConfig(ExchangeAction.Side.Bid, nft, false, tokenId, _fixed(), 100, 1, 0);
        vm.prank(bidder);
        Order bid = market.create{value: 1 ether}(OrderSpec(address(exchange), 0, abi.encode(bidConfig)), bidder);
        vm.prank(buyer);
        bid.execute(abi.encode(tokenId, uint256(0.9 ether), buyer));
        assertEq(nft.ownerOf(tokenId), bidder);
        assertEq(uint8(bid.state()), uint8(OrderState.Completed));
        assertEq(buyer.balance, 4.99 ether - royalty);
        assertEq(feeTo.received(), 0.02 ether);
        if (royalty != 0) assertEq(royaltyTo.balance - royaltyStart, 2 * royalty);
        assertEq(address(bid).balance, 0);

        vm.prank(bidder);
        nft.approve(address(exchange), tokenId);
        Order canceled = _sale(bidder, nft, tokenId, 0);
        vm.prank(bidder);
        canceled.cancel();
        vm.prank(bidder);
        canceled.release(bidder, "");
        assertEq(nft.ownerOf(tokenId), bidder);
        assertEq(uint8(canceled.state()), uint8(OrderState.Canceled));

        vm.prank(bidder);
        nft.approve(address(exchange), tokenId);
        Order expired = _sale(bidder, nft, tokenId, uint64(FORK_TIME + 3600));
        vm.warp(FORK_TIME + 3600);
        vm.prank(buyer);
        expired.finalizeExpiry();
        vm.prank(bidder);
        expired.release(bidder, "");
        assertEq(nft.ownerOf(tokenId), bidder);
        assertEq(uint8(expired.state()), uint8(OrderState.Expired));
    }

    function _sale(address seller, IERC721 nft, uint256 tokenId, uint64 deadline) private returns (Order) {
        ExchangeAction.SaleConfig memory saleConfig =
            ExchangeAction.SaleConfig(ExchangeAction.Side.Sale, nft, tokenId, _fixed(), 100, 10_000);
        vm.prank(seller);
        return market.create(OrderSpec(address(exchange), deadline, abi.encode(saleConfig)), seller);
    }

    function _fixed() private view returns (ExchangeAction.Schedule memory) {
        return ExchangeAction.Schedule(1 ether, 1 ether, uint64(block.timestamp), uint64(block.timestamp));
    }
}
