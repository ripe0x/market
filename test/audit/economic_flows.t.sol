// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {console2} from "forge-std/console2.sol";
import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {IERC165} from "@openzeppelin/contracts/utils/introspection/IERC165.sol";
import {IERC2981} from "@openzeppelin/contracts/interfaces/IERC2981.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {Market} from "../../src/Market.sol";
import {Actions, IActionsMetadata} from "../../src/Actions.sol";
import {Order, OrderSpec, OrderState} from "../../src/Order.sol";
import {FeeConfig} from "../../actions/FeeConfig.sol";
import {ExchangeAction} from "../../actions/ExchangeAction.sol";
import {ReservedAction} from "../../actions/ReservedAction.sol";
import {ReservedActionTarget} from "../../reservations/ReservedActionTarget.sol";
import {IReservedActionTarget} from "../../reservations/IReservedActionTarget.sol";
import {Scores} from "../../scores/Scores.sol";
import {ScoreRenderer} from "../../scores/ScoreRenderer.sol";

// A real ERC-721 collection whose creator can change its ERC-2981 terms, including an
// economically hostile royalty. Market accepts such collections without an allowlist.
contract AuditRoyaltyCollection is ERC721, IERC2981 {
    address public receiver;
    uint256 public bps;
    bool public checkGasContext;
    uint256 public expectedBaseFee;
    uint256 public expectedGasPrice;

    constructor() ERC721("Audit collection", "AC") {}

    function mint(address to, uint256 id) external {
        _mint(to, id);
    }

    function setRoyalty(address to, uint256 bps_) external {
        receiver = to;
        bps = bps_;
    }

    function setCheckGasContext(bool yes, uint256 baseFee, uint256 gasPrice) external {
        checkGasContext = yes;
        expectedBaseFee = baseFee;
        expectedGasPrice = gasPrice;
    }

    function transferFrom(address from, address to, uint256 id) public override {
        if (checkGasContext) {
            require(block.basefee == expectedBaseFee && tx.gasprice == expectedGasPrice, "NFT gas context");
        }
        super.transferFrom(from, to, id);
    }

    function royaltyInfo(uint256, uint256 price) external view returns (address, uint256) {
        return (receiver, price * bps / 10_000);
    }

    function supportsInterface(bytes4 id) public view override(ERC721, IERC165) returns (bool) {
        return id == type(IERC2981).interfaceId || super.supportsInterface(id);
    }
}

contract RateCheckingFeeReceiver {
    uint256 public totalReceived;
    uint256 public expectedBaseFee;
    uint256 public expectedGasPrice;

    constructor(uint256 baseFee, uint256 gasPrice) {
        expectedBaseFee = baseFee;
        expectedGasPrice = gasPrice;
    }

    function setExpected(uint256 baseFee, uint256 gasPrice) external {
        expectedBaseFee = baseFee;
        expectedGasPrice = gasPrice;
    }

    receive() external payable {
        require(block.basefee == expectedBaseFee && tx.gasprice == expectedGasPrice, "gas context not reached");
        totalReceived += msg.value;
    }
}

contract RefusingFeeReceiver {
    receive() external payable {
        revert("refuse fee");
    }
}

contract RefusingRoyaltyReceiver {
    receive() external payable {
        revert("refuse royalty");
    }
}

contract ExhaustingRoyaltyReceiver {
    receive() external payable {
        assembly { for {} 1 {} {} }
    }
}

// A smart-contract buyer: its own balance gives a gas-independent refund measurement.
contract AuditBuyer {
    receive() external payable {}

    function buyAndClaim(Order order, uint256 price) external {
        order.execute{value: price}(abi.encode(ExchangeAction.SaleMode.BuyAndClaim, address(this), price, uint64(0)));
    }

    function buy(Order order, uint256 sent, uint256 maxPrice) external {
        order.execute{value: sent}(abi.encode(ExchangeAction.SaleMode.Buy, address(this), maxPrice, uint64(0)));
    }

    function claim(Order order) external {
        order.execute(abi.encode(ExchangeAction.SaleMode.Claim, address(this), uint256(0), uint64(0)));
    }

    function withdrawSurplus(Order order, uint256 amount) external {
        order.withdrawSurplus(address(this), amount);
    }
}

// A real ERC-721 venue can settle a token sale without reading optional ERC-2981 data.
contract IgnoringRoyaltyVenue {
    function buy(Actions actions, uint256 id, address seller, address recipient) external payable {
        require(actions.ownerOf(id) == seller, "seller changed");
        actions.transferFrom(seller, recipient, id);
        (bool paid,) = payable(seller).call{value: msg.value}("");
        require(paid, "seller refused");
    }
}

// A usable reservation target, independent of Market, that takes payment and consumes its
// reservation. The issuer explicitly authorizes the shared action to reserve its scope.
contract AuditPaidTarget is ReservedActionTarget {
    mapping(address => mapping(address => bool)) public approved;
    uint256 public performances;

    function approveReserver(address reserver, bool yes) external {
        approved[msg.sender][reserver] = yes;
    }

    function _authorizeReservation(address owner, address caller, bytes calldata operation)
        internal
        view
        override
        returns (bytes32)
    {
        require(caller == owner || approved[owner][caller], "not approved");
        return keccak256(abi.encode(owner, operation));
    }

    function _perform(bytes calldata, bytes calldata) internal override returns (bytes memory) {
        performances++;
        return abi.encode(performances);
    }
}

contract EconomicFlowsAudit is Test {
    uint256 constant BASE_FEE = 1_453_986_935; // Tenderly mainnet block 26,559,000
    uint256 constant GAS_PRICE = BASE_FEE + 200_000_000;
    Market market;
    Actions actions;
    FeeConfig fees;
    ExchangeAction exchange;
    ReservedAction reserved;
    AuditRoyaltyCollection nft;
    RateCheckingFeeReceiver feeReceiver;
    address seller = makeAddr("seller");
    address buyer = makeAddr("buyer");
    address bidder = makeAddr("bidder");
    address royaltyReceiver = makeAddr("royalty");
    uint256 nextId = 1;

    function setUp() public {
        vm.warp(1_800_000_000);
        vm.fee(BASE_FEE);
        vm.txGasPrice(GAS_PRICE);
        market = new Market(IActionsMetadata(address(0)));
        actions = market.actions();
        feeReceiver = new RateCheckingFeeReceiver(BASE_FEE, GAS_PRICE);
        fees = new FeeConfig(address(this), address(feeReceiver));
        exchange = new ExchangeAction(market, fees);
        reserved = new ReservedAction(market);
        nft = new AuditRoyaltyCollection();
        vm.deal(seller, 10 ether);
        vm.deal(buyer, 1000 ether);
        vm.deal(bidder, 1000 ether);
        vm.prank(seller);
        nft.setApprovalForAll(address(exchange), true);
    }

    function _schedule(uint256 price) internal pure returns (ExchangeAction.Schedule memory) {
        return ExchangeAction.Schedule(price, price, 1_800_000_000, 1_800_000_000);
    }

    function _sale(uint256 price) internal returns (Order order, uint256 id) {
        id = nextId++;
        nft.mint(seller, id);
        OrderSpec memory spec = OrderSpec(
            address(exchange),
            0,
            abi.encode(ExchangeAction.SaleConfig(ExchangeAction.Side.Sale, nft, id, _schedule(price), 100, 10_000))
        );
        vm.prank(seller);
        order = market.create(spec, seller);
        assertEq(nft.ownerOf(id), address(order));
    }

    function _bid(uint256 price, uint64 fills, uint256 funding) internal returns (Order order) {
        OrderSpec memory spec = OrderSpec(
            address(exchange),
            0,
            abi.encode(ExchangeAction.BidConfig(ExchangeAction.Side.Bid, nft, true, 0, _schedule(price), 100, fills, 0))
        );
        vm.prank(bidder);
        order = market.create{value: funding}(spec, bidder);
    }

    function test_priceAndRoyaltyMatrixAbsoluteWei() public {
        uint256[4] memory prices = [uint256(1), 99, 0.001 ether, 100 ether];
        uint256[3] memory royalties = [uint256(0), 1_000, 20_000];
        for (uint256 j; j < royalties.length; ++j) {
            nft.setRoyalty(royaltyReceiver, royalties[j]);
            for (uint256 i; i < prices.length; ++i) {
                uint256 price = prices[i];
                (Order order, uint256 id) = _sale(price);
                uint256 sellerBefore = seller.balance;
                uint256 royaltyBefore = royaltyReceiver.balance;
                uint256 feeBefore = feeReceiver.totalReceived();
                uint256 fee = price / 100;
                uint256 royalty = price * royalties[j] / 10_000;
                if (royalty > price - fee) royalty = price - fee;
                vm.prank(buyer);
                order.execute{value: price}(abi.encode(ExchangeAction.SaleMode.BuyAndClaim, buyer, price, uint64(0)));
                assertEq(nft.ownerOf(id), buyer, "NFT destination");
                assertEq(actions.ownerOf(order.tokenId()), buyer, "record destination");
                assertEq(seller.balance - sellerBefore, price - fee - royalty, "seller absolute split");
                assertEq(royaltyReceiver.balance - royaltyBefore, royalty, "royalty absolute split");
                assertEq(feeReceiver.totalReceived() - feeBefore, fee, "fee absolute split");
                assertEq(address(order).balance, 0, "no resting ETH");
            }
        }
    }

    function test_zeroFeeQuietAtIdenticalOneEthPrice() public {
        nft.setRoyalty(royaltyReceiver, 0);
        fees.setFee(0);
        (Order order, uint256 id) = _sale(1 ether);
        uint256 sellerBefore = seller.balance;
        vm.prank(buyer);
        order.execute{value: 1 ether}(abi.encode(ExchangeAction.SaleMode.BuyAndClaim, buyer, 1 ether, uint64(0)));
        assertEq(nft.ownerOf(id), buyer);
        assertEq(seller.balance - sellerBefore, 1 ether);
        assertEq(feeReceiver.totalReceived(), 0);
        assertEq(royaltyReceiver.balance, 0);
    }

    function test_refusingOrExhaustingRoyaltyReceiverBlocksOnlyItsSaleAndOwnerCanRecover() public {
        address[2] memory receivers = [address(new RefusingRoyaltyReceiver()), address(new ExhaustingRoyaltyReceiver())];
        for (uint256 i; i < receivers.length; ++i) {
            nft.setRoyalty(receivers[i], 500);
            (Order order, uint256 id) = _sale(1 ether);
            uint256 buyerBefore = buyer.balance;
            vm.prank(buyer);
            vm.expectRevert();
            order.execute{gas: 2_000_000, value: 1 ether}(
                abi.encode(ExchangeAction.SaleMode.BuyAndClaim, buyer, 1 ether, uint64(0))
            );
            assertEq(uint256(order.state()), uint256(OrderState.Live));
            assertEq(nft.ownerOf(id), address(order));
            assertEq(buyer.balance, buyerBefore);
            assertEq(address(order).balance, 0);
            vm.prank(seller);
            order.cancel();
            vm.prank(seller);
            order.release(seller, "");
            assertEq(nft.ownerOf(id), seller);
        }
    }

    function test_archiveScoreCanBeMintedAfterFreeSelfClaimWithoutTrade() public {
        Scores scores = new Scores(market, new ScoreRenderer());
        (Order order, uint256 id) = _sale(1 ether);
        uint256 sellerBefore = seller.balance;
        vm.prank(seller);
        order.execute(abi.encode(ExchangeAction.SaleMode.Claim, seller, uint256(0), uint64(0)));
        assertEq(uint256(order.state()), uint256(OrderState.Completed));
        assertEq(nft.ownerOf(id), seller);
        assertEq(seller.balance, sellerBefore, "no sale or purchase payment");
        assertEq(feeReceiver.totalReceived(), 0);
        assertEq(royaltyReceiver.balance, 0);
        vm.prank(seller);
        scores.claimExecutedAction(address(order), seller);
        assertEq(scores.ownerOf(uint256(uint160(address(order)))), seller);
        assertEq(scores.archiveClaimant(address(order)), address(0));
    }

    function test_decliningAskAtEndTimeLetsBuyerPayHalfTheStartPrice() public {
        nft.setRoyalty(royaltyReceiver, 0);
        uint256 id = nextId++;
        nft.mint(seller, id);
        ExchangeAction.Schedule memory ask = ExchangeAction.Schedule(1 ether, 0.5 ether, 1_800_000_000, 1_800_086_400);
        vm.prank(seller);
        Order order = market.create(
            OrderSpec(
                address(exchange),
                0,
                abi.encode(ExchangeAction.SaleConfig(ExchangeAction.Side.Sale, nft, id, ask, 100, 10_000))
            ),
            seller
        );
        uint256 buyerBefore = buyer.balance;
        uint256 sellerBefore = seller.balance;
        vm.warp(1_800_086_400);
        vm.prank(buyer);
        order.execute{value: 0.5 ether}(abi.encode(ExchangeAction.SaleMode.BuyAndClaim, buyer, 0.5 ether, uint64(0)));
        assertEq(buyerBefore - buyer.balance, 0.5 ether);
        assertEq(seller.balance - sellerBefore, 0.495 ether);
        assertEq(feeReceiver.totalReceived(), 0.005 ether);
        assertEq(nft.ownerOf(id), buyer);
    }

    function test_firstSellerCanConsumeSingleFillBidBeforeAnotherSeller() public {
        nft.setRoyalty(royaltyReceiver, 0);
        address competingSeller = makeAddr("competing seller");
        nft.mint(seller, 1);
        nft.mint(competingSeller, 2);
        vm.prank(seller);
        nft.approve(address(exchange), 1);
        vm.prank(competingSeller);
        nft.approve(address(exchange), 2);
        Order bid = _bid(1 ether, 1, 1 ether);
        vm.prank(competingSeller);
        bid.execute(abi.encode(uint256(2), uint256(0), competingSeller));
        assertEq(uint256(bid.state()), uint256(OrderState.Completed));
        assertEq(nft.ownerOf(2), bidder);
        assertEq(competingSeller.balance, 0.99 ether);
        assertEq(feeReceiver.totalReceived(), 0.01 ether);
        vm.prank(seller);
        vm.expectRevert(Order.WrongState.selector);
        bid.execute(abi.encode(uint256(1), uint256(0), seller));
        assertEq(nft.ownerOf(1), seller, "second seller keeps its NFT but paid failed-call gas onchain");
    }

    function test_buyLaterClaimCancelAndExpireRoundTrips() public {
        nft.setRoyalty(royaltyReceiver, 500);
        (Order bought, uint256 boughtId) = _sale(1 ether);
        AuditBuyer smartBuyer = new AuditBuyer();
        vm.deal(address(smartBuyer), 2 ether);
        smartBuyer.buy(bought, 1.2 ether, 1 ether);
        assertEq(address(smartBuyer).balance, 1 ether, "0.2 ETH overpayment returned");
        assertEq(address(bought).balance, 0, "overpayment refunded");
        assertEq(nft.ownerOf(boughtId), address(bought), "backing remains");
        assertEq(actions.ownerOf(bought.tokenId()), address(smartBuyer), "buyer owns claim");
        smartBuyer.claim(bought);
        assertEq(nft.ownerOf(boughtId), address(smartBuyer));
        assertEq(uint8(bought.state()), uint8(OrderState.Completed));

        (Order canceled, uint256 canceledId) = _sale(1 ether);
        vm.prank(seller);
        canceled.cancel();
        vm.prank(seller);
        canceled.release(seller, "");
        assertEq(nft.ownerOf(canceledId), seller);
        assertEq(address(canceled).balance, 0);

        uint256 expiringId = nextId++;
        nft.mint(seller, expiringId);
        OrderSpec memory spec = OrderSpec(
            address(exchange),
            1_800_000_100,
            abi.encode(
                ExchangeAction.SaleConfig(ExchangeAction.Side.Sale, nft, expiringId, _schedule(1 ether), 100, 10_000)
            )
        );
        vm.prank(seller);
        Order expiring = market.create(spec, seller);
        vm.warp(1_800_000_100);
        expiring.finalizeExpiry();
        vm.prank(seller);
        expiring.release(seller, "");
        assertEq(nft.ownerOf(expiringId), seller);
    }

    function test_hundredFillBidAndWindDown() public {
        nft.setRoyalty(royaltyReceiver, 0);
        uint256 price = 0.001 ether;
        Order bid = _bid(price, 100, 100 * price);
        for (uint256 id = 1; id <= 100; ++id) {
            nft.mint(seller, id);
        }
        uint256 beforeSeller = seller.balance;
        vm.startPrank(seller);
        for (uint256 id = 1; id <= 100; ++id) {
            bid.execute(abi.encode(id, uint256(0), seller));
        }
        vm.stopPrank();
        assertEq(uint8(bid.state()), uint8(OrderState.Completed));
        assertEq(exchange.executions(address(bid)), 100);
        assertEq(address(bid).balance, 0);
        assertEq(seller.balance - beforeSeller, 0.099 ether, "100 net proceeds");
        assertEq(feeReceiver.totalReceived(), 0.001 ether, "100 fees");
        for (uint256 id = 1; id <= 100; ++id) {
            assertEq(nft.ownerOf(id), bidder);
        }
    }

    function test_partialBidDonationCancelAndSurplusRoundTrip() public {
        nft.setRoyalty(royaltyReceiver, 0);
        Order bid = _bid(1 ether, 3, 4 ether);
        nft.mint(seller, 1);
        uint256 beforeSeller = seller.balance;
        vm.prank(seller);
        bid.execute(abi.encode(uint256(1), 0, seller));
        assertEq(nft.ownerOf(1), bidder);
        assertEq(seller.balance - beforeSeller, 0.99 ether);
        assertEq(address(bid).balance, 3 ether);
        vm.deal(buyer, buyer.balance + 0.5 ether);
        vm.prank(buyer);
        (bool funded,) = address(bid).call{value: 0.5 ether}("");
        assertTrue(funded);
        assertEq(address(bid).balance, 3.5 ether);
        vm.prank(bidder);
        bid.cancel();
        uint256 beforeBidder = bidder.balance;
        vm.prank(bidder);
        bid.withdrawSurplus(bidder, 3.5 ether);
        assertEq(bidder.balance - beforeBidder, 3.5 ether);
        assertEq(address(bid).balance, 0);
    }

    function test_originalAskRevivesOnReturnAndCanBeCanceled() public {
        (Order order,) = _sale(1 ether);
        uint256 id = order.tokenId();
        (,,, bool activeBefore,) = exchange.askOf(order);
        assertTrue(activeBefore);
        vm.prank(seller);
        actions.transferFrom(seller, buyer, id);
        (,,, bool activeAway,) = exchange.askOf(order);
        assertFalse(activeAway);
        vm.prank(buyer);
        actions.transferFrom(buyer, seller, id);
        (,,, bool activeReturned,) = exchange.askOf(order);
        assertTrue(activeReturned, "old 1 ETH ask revives for its setter");
        vm.prank(seller);
        exchange.cancelAsk(order);
        (,,, bool activeCanceled,) = exchange.askOf(order);
        assertFalse(activeCanceled);
    }

    function test_feeChangeAndRefusingReceiverRecovery() public {
        nft.setRoyalty(royaltyReceiver, 0);
        (Order oldOrder,) = _sale(1 ether);
        fees.setFee(0);
        RefusingFeeReceiver refuser = new RefusingFeeReceiver();
        fees.setRecipient(address(refuser));
        vm.prank(buyer);
        vm.expectRevert();
        oldOrder.execute{value: 1 ether}(abi.encode(ExchangeAction.SaleMode.BuyAndClaim, buyer, 1 ether, uint64(0)));
        assertEq(uint8(oldOrder.state()), uint8(OrderState.Live), "failed payout rolls back");
        fees.setRecipient(address(feeReceiver));
        uint256 feeBefore = feeReceiver.totalReceived();
        vm.prank(buyer);
        oldOrder.execute{value: 1 ether}(abi.encode(ExchangeAction.SaleMode.BuyAndClaim, buyer, 1 ether, uint64(0)));
        assertEq(feeReceiver.totalReceived() - feeBefore, 0.01 ether, "old snapshot survives rate change");
        (Order newOrder,) = _sale(1 ether);
        feeBefore = feeReceiver.totalReceived();
        vm.prank(buyer);
        newOrder.execute{value: 1 ether}(abi.encode(ExchangeAction.SaleMode.BuyAndClaim, buyer, 1 ether, uint64(0)));
        assertEq(feeReceiver.totalReceived() - feeBefore, 0, "new rate is zero");
    }

    function test_outsideVenueTransfersBackingRightWithoutFeeOrRoyalty() public {
        nft.setRoyalty(royaltyReceiver, 500);
        (Order order, uint256 id) = _sale(1 ether);
        IgnoringRoyaltyVenue venue = new IgnoringRoyaltyVenue();
        uint256 actionId = order.tokenId();
        vm.prank(seller);
        actions.approve(address(venue), actionId);
        uint256 sellerBefore = seller.balance;
        vm.prank(buyer);
        venue.buy{value: 1 ether}(actions, actionId, seller, buyer);
        assertEq(actions.ownerOf(actionId), buyer);
        assertEq(nft.ownerOf(id), address(order), "NFT still held by order");
        assertEq(seller.balance - sellerBefore, 1 ether, "seller receives all resale ETH");
        assertEq(royaltyReceiver.balance, 0, "optional 5% royalty not paid");
        assertEq(feeReceiver.totalReceived(), 0, "1% ExchangeAction fee not paid");
        vm.prank(buyer);
        order.execute(abi.encode(ExchangeAction.SaleMode.Claim, buyer, uint256(0), uint64(0)));
        assertEq(nft.ownerOf(id), buyer, "buyer takes backing for no further payment");
    }

    // Expected failing regression: the native sale accepts an ERC-2981 receiver equal to its
    // own order. The internal self-payment leaves R in the order, now withdrawable by the buyer.
    function test_royaltyPaidToOrderMustNotRebateBuyer() public {
        (Order order, uint256 id) = _sale(1 ether);
        nft.setRoyalty(address(order), 500);
        AuditBuyer smartBuyer = new AuditBuyer();
        vm.deal(address(smartBuyer), 1 ether);
        uint256 sellerBefore = seller.balance;
        smartBuyer.buyAndClaim(order, 1 ether);
        assertEq(nft.ownerOf(id), address(smartBuyer));
        assertEq(seller.balance - sellerBefore, 0.94 ether, "seller absolute proceeds");
        assertEq(feeReceiver.totalReceived(), 0.01 ether, "fee absolute amount");
        assertEq(address(order).balance, 0.05 ether, "royalty rests in the order");
        smartBuyer.withdrawSurplus(order, 0.05 ether);
        assertEq(address(order).balance, 0);
        assertEq(address(smartBuyer).balance, 0, "O1 buyer must spend exactly 1 ETH");
    }

    function test_hundredEthSelfRoyaltyMustNotRebateFiveEth() public {
        (Order order, uint256 id) = _sale(100 ether);
        nft.setRoyalty(address(order), 500);
        AuditBuyer smartBuyer = new AuditBuyer();
        vm.deal(address(smartBuyer), 100 ether);
        uint256 sellerBefore = seller.balance;
        smartBuyer.buyAndClaim(order, 100 ether);
        assertEq(nft.ownerOf(id), address(smartBuyer));
        assertEq(seller.balance - sellerBefore, 94 ether);
        assertEq(feeReceiver.totalReceived(), 1 ether);
        assertEq(address(order).balance, 5 ether);
        smartBuyer.withdrawSurplus(order, 5 ether);
        assertEq(address(order).balance, 0);
        assertEq(address(smartBuyer).balance, 0, "O1 buyer must spend exactly 100 ETH");
    }

    function test_reservedPaymentCreditAndRelease() public {
        AuditPaidTarget target = new AuditPaidTarget();
        bytes memory operation = abi.encode("paint", uint256(1));
        vm.prank(seller);
        target.approveReserver(address(reserved), true);
        OrderSpec memory spec = OrderSpec(
            address(reserved), 0, abi.encode(ReservedAction.Config(target, operation, 0.1 ether, 0.04 ether, true))
        );
        vm.prank(seller);
        Order order = market.create(spec, buyer);
        vm.prank(buyer);
        order.execute{value: 0.1 ether}("");
        assertEq(address(target).balance, 0.04 ether, "target payment");
        assertEq(order.creditOf(seller), 0.06 ether, "issuer credit");
        assertEq(address(order).balance, 0.06 ether, "credit backed");
        uint256 beforeSeller = seller.balance;
        order.releaseCredit(seller);
        assertEq(seller.balance - beforeSeller, 0.06 ether, "credit reaches issuer");
        assertEq(address(order).balance, 0);
        order.release(buyer, "");
    }

    function test_unusedReservationCancelReleaseRoundTrip() public {
        AuditPaidTarget target = new AuditPaidTarget();
        bytes memory operation = abi.encode("paint", uint256(2));
        vm.prank(seller);
        target.approveReserver(address(reserved), true);
        OrderSpec memory spec = OrderSpec(
            address(reserved), 0, abi.encode(ReservedAction.Config(target, operation, 0.1 ether, 0.04 ether, true))
        );
        vm.prank(seller);
        Order order = market.create(spec, buyer);
        assertTrue(target.isReservationLive(address(order)));
        vm.prank(buyer);
        order.cancel();
        order.release(buyer, "");
        (,,, IReservedActionTarget.ReservationState state) = target.reservationOf(address(order));
        assertEq(uint256(state), uint256(IReservedActionTarget.ReservationState.Released));
        assertFalse(target.isReservationLive(address(order)));
        assertEq(address(target).balance, 0);
        assertEq(address(order).balance, 0);
    }

    function test_gasUnitsAtRecentMainnetBasefee() public {
        nft.setRoyalty(royaltyReceiver, 0);
        nft.setCheckGasContext(true, BASE_FEE, GAS_PRICE);
        uint256 id = nextId++;
        nft.mint(seller, id);
        OrderSpec memory saleSpec = OrderSpec(
            address(exchange),
            0,
            abi.encode(ExchangeAction.SaleConfig(ExchangeAction.Side.Sale, nft, id, _schedule(1 ether), 100, 10_000))
        );
        vm.prank(seller);
        uint256 start = gasleft();
        Order sale = market.create(saleSpec, seller);
        console2.log("gas.list.call", start - gasleft());
        vm.prank(buyer);
        start = gasleft();
        sale.execute{value: 1 ether}(abi.encode(ExchangeAction.SaleMode.BuyAndClaim, buyer, 1 ether, uint64(0)));
        console2.log("gas.buyAndClaim.call", start - gasleft());

        (Order split,) = _sale(1 ether);
        vm.prank(buyer);
        start = gasleft();
        split.execute{value: 1 ether}(abi.encode(ExchangeAction.SaleMode.Buy, buyer, 1 ether, uint64(0)));
        console2.log("gas.buy.call", start - gasleft());
        vm.prank(buyer);
        start = gasleft();
        split.execute(abi.encode(ExchangeAction.SaleMode.Claim, buyer, uint256(0), uint64(0)));
        console2.log("gas.claim.call", start - gasleft());

        (Order canceled,) = _sale(1 ether);
        vm.prank(seller);
        start = gasleft();
        canceled.cancel();
        console2.log("gas.cancel.call", start - gasleft());

        OrderSpec memory bidSpec = OrderSpec(
            address(exchange),
            0,
            abi.encode(ExchangeAction.BidConfig(ExchangeAction.Side.Bid, nft, true, 0, _schedule(1 ether), 100, 1, 0))
        );
        vm.prank(bidder);
        start = gasleft();
        Order bid = market.create{value: 1 ether}(bidSpec, bidder);
        console2.log("gas.bid.create.call", start - gasleft());
        uint256 bidToken = nextId++;
        nft.mint(seller, bidToken);
        vm.prank(seller);
        start = gasleft();
        bid.execute(abi.encode(bidToken, uint256(0), seller));
        console2.log("gas.accept.call", start - gasleft());
    }

    function test_gasSpikeMakesSmallOfferUnprofitable() public {
        vm.fee(20 gwei);
        vm.txGasPrice(22 gwei);
        feeReceiver.setExpected(20 gwei, 22 gwei);
        nft.setCheckGasContext(true, 20 gwei, 22 gwei);
        nft.setRoyalty(royaltyReceiver, 0);
        Order bid = _bid(0.001 ether, 1, 0.001 ether);
        nft.mint(seller, 1);
        uint256 sellerBefore = seller.balance;
        vm.prank(seller);
        uint256 start = gasleft();
        bid.execute(abi.encode(uint256(1), 0, seller));
        uint256 gasUnits = start - gasleft();
        uint256 gasCost = gasUnits * 22 gwei;
        uint256 proceeds = seller.balance - sellerBefore;
        console2.log("gas.smallOffer.accept", gasUnits);
        console2.log("wei.smallOffer.gasCostAt22gwei", gasCost);
        assertEq(proceeds, 0.00099 ether, "absolute seller payout");
        assertGt(gasCost, proceeds, "gas cost exceeds seller payout at 22 gwei");
    }
}
