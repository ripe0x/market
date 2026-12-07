// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {IERC2981} from "@openzeppelin/contracts/interfaces/IERC2981.sol";
import {IERC165} from "@openzeppelin/contracts/utils/introspection/IERC165.sol";
import {Market} from "../../src/Market.sol";
import {Order, OrderSpec, OrderState} from "../../src/Order.sol";
import {Actions, IActionsMetadata} from "../../src/Actions.sol";
import {ExchangeAction} from "../../actions/ExchangeAction.sol";
import {FeeConfig} from "../../actions/FeeConfig.sol";
import {ReservedAction} from "../../actions/ReservedAction.sol";
import {Artwork} from "../../examples/Artwork.sol";
import {Scores} from "../../scores/Scores.sol";
import {ScoreRenderer} from "../../scores/ScoreRenderer.sol";

// A caller-selected collection is untrusted by the exchange. This one exercises ERC-2981
// answers from zero through twice the sale price while retaining real ERC-721 custody.
contract EconomicCollection is ERC721, IERC2981 {
    address public receiver;
    uint256 public bps;

    constructor() ERC721("Economic collection", "ECON") {}

    function mint(address to, uint256 id) external {
        _mint(to, id);
    }

    function setRoyalty(address to, uint256 bps_) external {
        receiver = to;
        bps = bps_;
    }

    function royaltyInfo(uint256, uint256 price) external view returns (address, uint256) {
        return (receiver, price * bps / 10_000);
    }

    function supportsInterface(bytes4 id) public view override(ERC721, IERC165) returns (bool) {
        return id == type(IERC2981).interfaceId || super.supportsInterface(id);
    }
}

contract EconomicPayee {
    uint256 public receipts;

    receive() external payable {
        require(block.basefee == 10 gwei && tx.gasprice == 20 gwei, "wrong gas environment");
        receipts += msg.value;
    }
}

contract EconomicArtist is EconomicPayee {
    function mint(Artwork art, address to, uint256 id) external {
        art.mint(to, id);
    }
}

contract EconomicRejecter {
    receive() external payable {
        revert("refuse ETH");
    }

    function mint(Artwork art, address to, uint256 id) external {
        art.mint(to, id);
    }
}

contract EconomicFlowsTest is Test {
    uint64 constant NOW = 2_000_000_000;
    address constant SELLER = address(0xA11CE);
    address constant BUYER = address(0xB0B);
    address constant BIDDER = address(0xB1D);
    address constant DONOR = address(0xD0A0);

    Market market;
    FeeConfig fees;
    ExchangeAction exchange;
    ReservedAction reserved;
    EconomicCollection nft;
    EconomicPayee creator;
    EconomicPayee treasury;

    function setUp() public {
        vm.warp(NOW);
        vm.fee(10 gwei);
        vm.txGasPrice(20 gwei);
        market = new Market(IActionsMetadata(address(0)));
        creator = new EconomicPayee();
        treasury = new EconomicPayee();
        fees = new FeeConfig(address(this), address(treasury));
        exchange = new ExchangeAction(market, fees);
        reserved = new ReservedAction(market);
        nft = new EconomicCollection();
        vm.deal(SELLER, 1 ether);
        vm.deal(BUYER, 1_000 ether);
        vm.deal(BIDDER, 1 ether);
        vm.deal(DONOR, 200 ether);
    }

    function _fixed(uint256 price) private pure returns (ExchangeAction.Schedule memory) {
        return ExchangeAction.Schedule(price, price, NOW, NOW);
    }

    function _sale(uint256 id, uint256 price) private returns (Order o) {
        nft.mint(SELLER, id);
        vm.prank(SELLER);
        nft.approve(address(exchange), id);
        ExchangeAction.SaleConfig memory c =
            ExchangeAction.SaleConfig(ExchangeAction.Side.Sale, nft, id, _fixed(price), 100, 10_000);
        vm.prank(SELLER);
        o = market.create(OrderSpec(address(exchange), 0, abi.encode(c)), SELLER);
        assertEq(nft.ownerOf(id), address(o));
    }

    function test_saleLaunchScaleMatrix_absoluteDestinations() public {
        uint256[5] memory prices = [uint256(1), 99, 0.001 ether, 1 ether, 100 ether];
        uint256[4] memory royaltyBps = [uint256(0), 500, 1000, 20_000];
        uint256 id;
        for (uint256 f; f < 2; ++f) {
            fees.setFee(uint16(f * 100));
            for (uint256 r; r < royaltyBps.length; ++r) {
                nft.setRoyalty(address(creator), royaltyBps[r]);
                for (uint256 p; p < prices.length; ++p) {
                    uint256 price = prices[p];
                    Order o = _sale(++id, price);
                    uint256 fee = price * f / 100;
                    uint256 asked = price * royaltyBps[r] / 10_000;
                    uint256 royalty = asked > price - fee ? price - fee : asked;
                    uint256 proceeds = price - fee - royalty;
                    uint256 sellerBefore = SELLER.balance;
                    uint256 buyerBefore = BUYER.balance;
                    uint256 feeBefore = address(treasury).balance;
                    uint256 royaltyBefore = address(creator).balance;
                    uint256 excess = price / 2;
                    vm.prank(BUYER);
                    o.execute{value: price + excess}(
                        abi.encode(ExchangeAction.SaleMode.BuyAndClaim, BUYER, price, uint64(0))
                    );
                    assertEq(BUYER.balance, buyerBefore - price, "exact buyer expenditure and refund");
                    assertEq(SELLER.balance, sellerBefore + proceeds, "seller destination");
                    assertEq(address(treasury).balance, feeBefore + fee, "fee destination");
                    assertEq(address(creator).balance, royaltyBefore + royalty, "royalty destination");
                    assertEq(address(o).balance, 0, "order empty");
                    assertEq(nft.ownerOf(id), BUYER, "NFT delivered");
                    assertEq(uint8(o.state()), uint8(OrderState.Completed));
                    assertEq(address(market).balance, 0);
                    assertEq(address(exchange).balance, 0);
                }
            }
        }
        // Independent launch-scale arithmetic: 1 ETH, 5% royalty, 1% fee => 0.94/0.05/0.01 ETH.
        assertEq(uint256(1 ether - 0.05 ether - 0.01 ether), uint256(0.94 ether));
        assertGt(treasury.receipts(), 0, "gas-priced receipt executed");
        assertGt(creator.receipts(), 0, "gas-priced royalty receipt executed");
    }

    function test_bidDonationThenCancel_roundTrip() public {
        fees.setFee(100);
        nft.setRoyalty(address(creator), 500);
        ExchangeAction.BidConfig memory c =
            ExchangeAction.BidConfig(ExchangeAction.Side.Bid, nft, true, 0, _fixed(1 ether), 100, 2, 0);
        vm.prank(BIDDER);
        Order o = market.create(OrderSpec(address(exchange), 0, abi.encode(c)), BIDDER);
        uint256 donorBefore = DONOR.balance;
        vm.prank(DONOR);
        (bool funded,) = address(o).call{value: 100 ether}("");
        assertTrue(funded);
        assertEq(address(o).balance, 100 ether);
        assertEq(DONOR.balance, donorBefore - 100 ether);

        nft.mint(SELLER, 1000);
        vm.prank(SELLER);
        nft.approve(address(exchange), 1000);
        uint256 sellerBefore = SELLER.balance;
        vm.prank(SELLER);
        o.execute(abi.encode(uint256(1000), 0, SELLER));
        assertEq(nft.ownerOf(1000), BIDDER);
        assertEq(SELLER.balance, sellerBefore + 0.94 ether);
        assertEq(address(creator).balance, 0.05 ether);
        assertEq(address(treasury).balance, 0.01 ether);
        assertEq(address(o).balance, 99 ether);
        assertEq(o.freeBalance(), 99 ether);
        assertEq(exchange.executions(address(o)), 1);

        uint256 bidderBefore = BIDDER.balance;
        vm.prank(BIDDER);
        o.cancel();
        vm.prank(BIDDER);
        o.withdrawSurplus(BIDDER, 99 ether);
        assertEq(BIDDER.balance, bidderBefore + 99 ether);
        assertEq(DONOR.balance, donorBefore - 100 ether, "funder has no recovery claim");
        assertEq(address(o).balance, 0);
        assertEq(o.totalCredits(), 0);
        assertEq(address(market).balance, 0);
    }

    function test_saleTokenOnlyThenClaim_andZeroDemandRelease() public {
        fees.setFee(100);
        nft.setRoyalty(address(creator), 500);
        Order sold = _sale(2000, 1 ether);
        uint256 sellerBefore = SELLER.balance;
        uint256 buyerBefore = BUYER.balance;
        vm.prank(BUYER);
        sold.execute{value: 1 ether}(abi.encode(ExchangeAction.SaleMode.Buy, BUYER, 1 ether, uint64(0)));
        assertEq(BUYER.balance, buyerBefore - 1 ether);
        assertEq(SELLER.balance, sellerBefore + 0.94 ether);
        assertEq(address(creator).balance, 0.05 ether);
        assertEq(address(treasury).balance, 0.01 ether);
        assertEq(nft.ownerOf(2000), address(sold), "backing remains escrowed");
        assertEq(market.actions().ownerOf(uint256(uint160(address(sold)))), BUYER);
        assertEq(address(sold).balance, 0);
        vm.prank(BUYER);
        sold.execute(abi.encode(ExchangeAction.SaleMode.Claim, BUYER, 0, uint64(0)));
        assertEq(nft.ownerOf(2000), BUYER);
        assertEq(address(sold).balance, 0);
        assertEq(uint8(sold.state()), uint8(OrderState.Completed));

        Scores scores = new Scores(market, new ScoreRenderer());
        vm.prank(BUYER);
        scores.claimExecutedAction(address(sold), BUYER);
        assertEq(scores.ownerOf(uint256(uint160(address(sold)))), BUYER);
        assertEq(address(scores).balance, 0, "score mint takes no ETH");
        vm.prank(BUYER);
        scores.transferFrom(BUYER, SELLER, uint256(uint160(address(sold))));
        assertEq(scores.ownerOf(uint256(uint160(address(sold)))), SELLER);
        assertEq(sold.residual(), BUYER, "archive resale changes no order rights");

        // With no buyer, closing and releasing returns exactly the escrowed token.
        Order unsold = _sale(2001, 100 ether);
        vm.prank(SELLER);
        unsold.cancel();
        vm.prank(SELLER);
        unsold.release(SELLER, "");
        assertEq(nft.ownerOf(2001), SELLER);
        assertEq(address(unsold).balance, 0);
        assertEq(uint8(unsold.state()), uint8(OrderState.Canceled));
    }

    function test_bidZeroDemandThenExpiry_recoversEveryWei() public {
        ExchangeAction.BidConfig memory c =
            ExchangeAction.BidConfig(ExchangeAction.Side.Bid, nft, true, 0, _fixed(100 ether), 100, 1, 0);
        vm.prank(BIDDER);
        Order o =
            market.create{value: 1 ether}(OrderSpec(address(exchange), uint64(NOW + 1 days), abi.encode(c)), BIDDER);
        uint256 donorBefore = DONOR.balance;
        vm.prank(DONOR);
        (bool funded,) = address(o).call{value: 99 ether}("");
        assertTrue(funded);
        assertEq(address(o).balance, 100 ether);
        vm.warp(NOW + 1 days);
        o.finalizeExpiry();
        uint256 bidderBefore = BIDDER.balance;
        vm.prank(BIDDER);
        o.withdrawSurplus(BIDDER, 100 ether);
        assertEq(BIDDER.balance, bidderBefore + 100 ether);
        assertEq(DONOR.balance, donorBefore - 99 ether);
        assertEq(address(o).balance, 0);
        assertEq(uint8(o.state()), uint8(OrderState.Expired));
    }

    function test_collectionBidHundredFills_partialAndComplete() public {
        vm.deal(BIDDER, 200 ether);
        fees.setFee(100);
        nft.setRoyalty(address(creator), 500);
        ExchangeAction.BidConfig memory c =
            ExchangeAction.BidConfig(ExchangeAction.Side.Bid, nft, true, 0, _fixed(1 ether), 100, 100, 0);
        uint256 bidderBefore = BIDDER.balance;
        vm.prank(BIDDER);
        Order o =
            market.create{value: 105 ether}(OrderSpec(address(exchange), uint64(NOW + 1 days), abi.encode(c)), BIDDER);
        assertEq(BIDDER.balance, bidderBefore - 105 ether);
        assertEq(address(o).balance, 105 ether);
        for (uint256 i; i < 100; ++i) {
            nft.mint(SELLER, 4000 + i);
        }
        vm.prank(SELLER);
        nft.setApprovalForAll(address(exchange), true);

        uint256 sellerBefore = SELLER.balance;
        uint256 totalCallGas;
        for (uint256 i; i < 100; ++i) {
            vm.prank(SELLER);
            uint256 gasBefore = gasleft();
            o.execute(abi.encode(4000 + i, 0, SELLER));
            totalCallGas += gasBefore - gasleft();
            if (i == 0 || i == 49 || i == 98 || i == 99) {
                uint256 filled = i + 1;
                assertEq(exchange.executions(address(o)), filled);
                assertEq(address(o).balance, 105 ether - filled * 1 ether);
                assertEq(o.freeBalance(), 105 ether - filled * 1 ether);
                assertEq(o.totalCredits(), 0);
                assertEq(SELLER.balance, sellerBefore + filled * 0.94 ether);
                assertEq(address(creator).balance, filled * 0.05 ether);
                assertEq(address(treasury).balance, filled * 0.01 ether);
                assertEq(nft.ownerOf(4000 + i), BIDDER);
                assertEq(uint8(o.state()), uint8(i == 99 ? OrderState.Completed : OrderState.Live));
            }
        }
        assertEq(SELLER.balance, sellerBefore + 94 ether);
        assertEq(address(creator).balance, 5 ether);
        assertEq(address(treasury).balance, 1 ether);
        assertEq(address(o).balance, 5 ether);
        assertEq(o.totalCredits(), 0);
        for (uint256 i; i < 100; ++i) {
            assertEq(nft.ownerOf(4000 + i), BIDDER);
        }
        uint256 beforeRecovery = BIDDER.balance;
        vm.prank(BIDDER);
        o.withdrawSurplus(BIDDER, 5 ether);
        assertEq(BIDDER.balance, beforeRecovery + 5 ether);
        assertEq(address(o).balance, 0);
        assertEq(address(market).balance, 0);
        emit log_named_uint("100 bid calls gas proxy", totalCallGas);
        emit log_named_uint("100 bid calls cost proxy at 20 gwei (wei)", totalCallGas * 20 gwei);
    }

    function test_nestedSale_premiumRoyaltyAndUnderlyingClaim() public {
        fees.setFee(100);
        nft.setRoyalty(address(creator), 500);
        Order underlying = _sale(5000, 3 ether);
        uint256 underlyingId = uint256(uint160(address(underlying)));
        Actions actionTokens = market.actions();
        vm.prank(SELLER);
        actionTokens.approve(address(exchange), underlyingId);
        ExchangeAction.SaleConfig memory c = ExchangeAction.SaleConfig(
            ExchangeAction.Side.Sale, actionTokens, underlyingId, _fixed(1 ether), 100, 10_000
        );
        vm.prank(SELLER);
        Order wrapper = market.create(OrderSpec(address(exchange), 0, abi.encode(c)), SELLER);
        assertEq(market.actions().ownerOf(underlyingId), address(wrapper));
        assertEq(nft.ownerOf(5000), address(underlying));
        uint256 buyerBefore = BUYER.balance;
        uint256 sellerBefore = SELLER.balance;
        vm.prank(BUYER);
        wrapper.execute{value: 1 ether}(abi.encode(ExchangeAction.SaleMode.BuyAndClaim, BUYER, 1 ether, uint64(0)));
        assertEq(BUYER.balance, buyerBefore - 1 ether);
        assertEq(SELLER.balance, sellerBefore + 0.94 ether);
        assertEq(address(creator).balance, 0.05 ether);
        assertEq(address(treasury).balance, 0.01 ether);
        assertEq(market.actions().ownerOf(underlyingId), BUYER);
        assertEq(nft.ownerOf(5000), address(underlying));
        assertEq(address(wrapper).balance, 0);
        assertEq(address(underlying).balance, 0);
        assertEq(wrapper.totalCredits(), 0);
        assertEq(underlying.totalCredits(), 0);
        vm.prank(BUYER);
        underlying.execute(abi.encode(ExchangeAction.SaleMode.Claim, BUYER, 0, uint64(0)));
        assertEq(nft.ownerOf(5000), BUYER);
        assertEq(BUYER.balance, buyerBefore - 1 ether, "underlying claim charges no price");
        assertEq(address(creator).balance, 0.05 ether, "one royalty payment");
        assertEq(address(treasury).balance, 0.01 ether, "one fee payment");
        assertEq(address(wrapper).balance, 0);
        assertEq(address(underlying).balance, 0);
        assertEq(uint8(wrapper.state()), uint8(OrderState.Completed));
        assertEq(uint8(underlying.state()), uint8(OrderState.Completed));
    }

    function test_userCallGasProxiesAt20Gwei() public {
        fees.setFee(100);
        nft.setRoyalty(address(creator), 500);
        nft.mint(SELLER, 6000);
        vm.prank(SELLER);
        nft.approve(address(exchange), 6000);
        ExchangeAction.SaleConfig memory saleCfg =
            ExchangeAction.SaleConfig(ExchangeAction.Side.Sale, nft, 6000, _fixed(1 ether), 100, 10_000);
        OrderSpec memory saleSpec = OrderSpec(address(exchange), 0, abi.encode(saleCfg));
        vm.prank(SELLER);
        uint256 beforeGas = gasleft();
        Order sale = market.create(saleSpec, SELLER);
        uint256 listGas = beforeGas - gasleft();
        vm.prank(BUYER);
        beforeGas = gasleft();
        sale.execute{value: 1 ether}(abi.encode(ExchangeAction.SaleMode.Buy, BUYER, 1 ether, uint64(0)));
        uint256 buyGas = beforeGas - gasleft();
        vm.prank(BUYER);
        beforeGas = gasleft();
        sale.execute(abi.encode(ExchangeAction.SaleMode.Claim, BUYER, 0, uint64(0)));
        uint256 claimGas = beforeGas - gasleft();

        Order instant = _sale(6001, 1 ether);
        vm.prank(BUYER);
        beforeGas = gasleft();
        instant.execute{value: 1 ether}(abi.encode(ExchangeAction.SaleMode.BuyAndClaim, BUYER, 1 ether, uint64(0)));
        uint256 buyClaimGas = beforeGas - gasleft();

        Order abandoned = _sale(6002, 1 ether);
        vm.prank(SELLER);
        beforeGas = gasleft();
        abandoned.cancel();
        uint256 cancelGas = beforeGas - gasleft();
        vm.prank(SELLER);
        beforeGas = gasleft();
        abandoned.release(SELLER, "");
        uint256 releaseGas = beforeGas - gasleft();

        ExchangeAction.BidConfig memory bidCfg =
            ExchangeAction.BidConfig(ExchangeAction.Side.Bid, nft, true, 0, _fixed(1 ether), 100, 1, 0);
        OrderSpec memory bidSpec = OrderSpec(address(exchange), 0, abi.encode(bidCfg));
        vm.prank(BIDDER);
        beforeGas = gasleft();
        Order bid = market.create{value: 1 ether}(bidSpec, BIDDER);
        uint256 bidGas = beforeGas - gasleft();
        nft.mint(SELLER, 6003);
        vm.prank(SELLER);
        nft.approve(address(exchange), 6003);
        vm.prank(SELLER);
        beforeGas = gasleft();
        bid.execute(abi.encode(uint256(6003), 0, SELLER));
        uint256 acceptGas = beforeGas - gasleft();

        assertEq(nft.ownerOf(6000), BUYER);
        assertEq(nft.ownerOf(6001), BUYER);
        assertEq(nft.ownerOf(6002), SELLER);
        assertEq(nft.ownerOf(6003), BIDDER);
        assertGt(listGas, 0);
        assertGt(cancelGas, 0);
        assertGt(buyGas, 0);
        assertGt(buyClaimGas, 0);
        assertGt(bidGas, 0);
        assertGt(acceptGas, 0);
        assertGt(claimGas, 0);
        emit log_named_uint("sale list gas span", listGas);
        emit log_named_uint("sale cancel gas span", cancelGas);
        emit log_named_uint("sale release gas span", releaseGas);
        emit log_named_uint("sale buy gas span", buyGas);
        emit log_named_uint("sale buy-and-claim gas span", buyClaimGas);
        emit log_named_uint("bid create gas span", bidGas);
        emit log_named_uint("bid accept gas span", acceptGas);
        emit log_named_uint("sale owner claim gas span", claimGas);
        emit log_named_uint(
            "sum gas-span cost proxy at 20 gwei (wei)",
            (listGas + cancelGas + releaseGas + buyGas + buyClaimGas + bidGas + acceptGas + claimGas) * 20 gwei
        );
    }

    function test_salePreFundingMovesToBuyerResidual() public {
        fees.setFee(100);
        nft.setRoyalty(address(creator), 0);
        Order o = _sale(3000, 1);
        uint256 donorBefore = DONOR.balance;
        vm.prank(DONOR);
        (bool funded,) = address(o).call{value: 100 ether}("");
        assertTrue(funded);
        assertEq(address(o).balance, 100 ether);
        uint256 sellerBefore = SELLER.balance;
        uint256 buyerBefore = BUYER.balance;
        vm.prank(BUYER);
        o.execute{value: 1}(abi.encode(ExchangeAction.SaleMode.BuyAndClaim, BUYER, 1, uint64(0)));
        assertEq(nft.ownerOf(3000), BUYER);
        assertEq(SELLER.balance, sellerBefore + 1, "one-wei sale proceeds");
        assertEq(BUYER.balance, buyerBefore - 1);
        assertEq(o.residual(), BUYER);
        assertEq(address(o).balance, 100 ether, "prior funding stays for terminal residual");
        vm.prank(BUYER);
        o.withdrawSurplus(BUYER, 100 ether);
        assertEq(BUYER.balance, buyerBefore - 1 + 100 ether);
        assertEq(DONOR.balance, donorBefore - 100 ether);
        assertEq(address(o).balance, 0);
    }

    function test_unrelatedNftSentToSaleOrderHasNoReleasePath() public {
        Order o = _sale(3001, 1 ether);
        nft.mint(DONOR, 3002);
        vm.prank(DONOR);
        nft.safeTransferFrom(DONOR, address(o), 3002);
        assertEq(nft.ownerOf(3002), address(o));
        vm.prank(SELLER);
        o.cancel();
        vm.prank(SELLER);
        o.release(SELLER, "");
        assertEq(nft.ownerOf(3001), SELLER, "configured token recovered");
        assertEq(nft.ownerOf(3002), address(o), "unrelated token remains held");
        vm.prank(SELLER);
        vm.expectRevert(Order.Unauthorized.selector);
        o.call(address(nft), 0, abi.encodeCall(nft.transferFrom, (address(o), SELLER, 3002)));
        assertEq(nft.ownerOf(3002), address(o));
    }

    function test_feeRecipientPaused_saleCanCancelRecoverNft() public {
        Order o = _sale(3003, 1 ether);
        EconomicRejecter rejecter = new EconomicRejecter();
        fees.setRecipient(address(rejecter));
        uint256 buyerBefore = BUYER.balance;
        uint256 sellerBefore = SELLER.balance;
        vm.prank(BUYER);
        vm.expectRevert(bytes("refuse ETH"));
        o.execute{value: 1 ether}(abi.encode(ExchangeAction.SaleMode.BuyAndClaim, BUYER, 1 ether, uint64(0)));
        assertEq(BUYER.balance, buyerBefore);
        assertEq(SELLER.balance, sellerBefore);
        assertEq(nft.ownerOf(3003), address(o));
        assertEq(uint8(o.state()), uint8(OrderState.Live));
        vm.prank(SELLER);
        o.cancel();
        vm.prank(SELLER);
        o.release(SELLER, "");
        assertEq(nft.ownerOf(3003), SELLER);
        assertEq(address(o).balance, 0);
    }

    function test_reservedPaymentCreditArtist_roundTrip() public {
        EconomicArtist artist = new EconomicArtist();
        Artwork art = new Artwork(address(artist));
        artist.mint(art, SELLER, 1);
        vm.prank(SELLER);
        art.approve(address(reserved), 1);
        bytes memory operation = art.operation(1, art.PALETTE(), 1 << 7);
        ReservedAction.Config memory c = ReservedAction.Config(art, operation, 1 ether, 0.001 ether, true);
        vm.prank(SELLER);
        Order o = market.create(OrderSpec(address(reserved), uint64(NOW + 1 days), abi.encode(c)), BUYER);
        assertTrue(art.isReservationLive(address(o)));
        uint256 buyerBefore = BUYER.balance;
        vm.prank(BUYER);
        o.execute{value: 1 ether}(abi.encode(uint8(7)));
        assertEq(BUYER.balance, buyerBefore - 1 ether);
        assertEq(art.colorOf(1), 7);
        assertEq(address(art).balance, 0.001 ether);
        assertEq(o.creditOf(SELLER), 0.999 ether);
        assertEq(o.totalCredits(), 0.999 ether);
        assertEq(o.freeBalance(), 0);
        assertEq(uint8(o.state()), uint8(OrderState.Completed));
        assertEq(nft.balanceOf(BUYER), 0);

        EconomicPayee destination = new EconomicPayee();
        vm.prank(SELLER);
        o.withdrawCredit(address(destination));
        assertEq(address(destination).balance, 0.999 ether);
        assertEq(o.totalCredits(), 0);
        assertEq(address(o).balance, 0);
        art.withdraw();
        assertEq(address(artist).balance, 0.001 ether);
        assertEq(address(art).balance, 0);
    }

    function test_reservedZeroDemandCancelRelease_keepsArtAndNoEth() public {
        EconomicArtist artist = new EconomicArtist();
        Artwork art = new Artwork(address(artist));
        artist.mint(art, SELLER, 2);
        vm.prank(SELLER);
        art.approve(address(reserved), 2);
        bytes memory operation = art.operation(2, art.RENDERER(), 1 << 3);
        ReservedAction.Config memory c = ReservedAction.Config(art, operation, 100 ether, 1 ether, true);
        vm.prank(SELLER);
        Order o = market.create(OrderSpec(address(reserved), uint64(NOW + 1 days), abi.encode(c)), BUYER);
        assertTrue(art.isReservationLive(address(o)));
        assertEq(art.ownerOf(2), SELLER);
        vm.prank(BUYER);
        o.cancel();
        o.release(BUYER, "");
        assertFalse(art.isReservationLive(address(o)));
        assertFalse(art.isScopeReserved(art.scopeOf(2, art.RENDERER())));
        assertEq(art.ownerOf(2), SELLER);
        assertEq(address(o).balance, 0);
        assertEq(address(art).balance, 0);
        assertEq(uint8(o.state()), uint8(OrderState.Canceled));
    }

    function test_artworkArtistRefusesEth_targetValueAccumulates() public {
        EconomicRejecter artist = new EconomicRejecter();
        Artwork art = new Artwork(address(artist));
        artist.mint(art, SELLER, 3);
        vm.prank(SELLER);
        art.approve(address(reserved), 3);
        bytes memory operation = art.operation(3, art.PALETTE(), 1 << 5);
        ReservedAction.Config memory c = ReservedAction.Config(art, operation, 1 ether, 1 ether, true);
        vm.prank(SELLER);
        Order o = market.create(OrderSpec(address(reserved), uint64(NOW + 1 days), abi.encode(c)), BUYER);
        vm.prank(BUYER);
        o.execute{value: 1 ether}(abi.encode(uint8(5)));
        assertEq(art.colorOf(3), 5, "reserved action succeeded");
        assertEq(address(art).balance, 1 ether, "target accumulated payment");
        assertEq(address(o).balance, 0);
        vm.expectRevert(Artwork.NotAllowed.selector);
        art.withdraw();
        assertEq(address(art).balance, 1 ether, "refusal leaves artist proceeds in target");
    }
}
