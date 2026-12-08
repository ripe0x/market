// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {IERC2981} from "@openzeppelin/contracts/interfaces/IERC2981.sol";
import {IERC165} from "@openzeppelin/contracts/utils/introspection/IERC165.sol";
import {Market} from "../../src/Market.sol";
import {Order, OrderSpec, OrderState} from "../../src/Order.sol";
import {Actions, IActionsMetadata} from "../../src/Actions.sol";
import {ExchangeAction} from "../../actions/ExchangeAction.sol";
import {FeeConfig} from "../../actions/FeeConfig.sol";
import {ReservedAction} from "../../actions/ReservedAction.sol";
import {IReservedActionTarget} from "../../reservations/IReservedActionTarget.sol";
import {Scores} from "../../scores/Scores.sol";
import {ScoreRenderer} from "../../scores/ScoreRenderer.sol";

// A real caller-selected ERC721 collection with a concrete ERC2981 policy.
contract OpenChoiceCollection is ERC721, IERC2981 {
    address immutable creator;

    constructor(address creator_) ERC721("Choice collection", "CHOICE") {
        creator = creator_;
    }

    function mint(address to, uint256 id) external {
        _mint(to, id);
    }

    function royaltyInfo(uint256, uint256 price) external view returns (address, uint256) {
        return (creator, price * 500 / 10_000);
    }

    function supportsInterface(bytes4 id) public view override(ERC721, IERC165) returns (bool) {
        return id == type(IERC2981).interfaceId || super.supportsInterface(id);
    }
}

contract OpenChoicePayee {
    uint256 public received;

    receive() external payable {
        require(block.basefee == 10 gwei && tx.gasprice == 20 gwei, "wrong gas environment");
        received += msg.value;
    }
}

// Buyer-selected recipient refuses safe ERC721 delivery and has no method to transfer assets out.
contract UnsafeRecipient {
    function buy(Order order, uint256 price) external {
        require(block.basefee == 10 gwei && tx.gasprice == 20 gwei, "wrong gas environment");
        order.execute{value: price}(abi.encode(ExchangeAction.SaleMode.BuyAndClaim, address(this), price, uint64(0)));
    }

    function onERC721Received(address, address, uint256, bytes calldata) external pure returns (bytes4) {
        revert("reject safe delivery");
    }
    receive() external payable {}
}

// An independent ERC721 venue can transfer approved Actions tokens and choose not to pay ERC2981.
contract RoyaltyIgnoringVenue {
    function buy(IERC721 token, uint256 id, address seller) external payable {
        require(block.basefee == 10 gwei && tx.gasprice == 20 gwei, "wrong gas environment");
        token.transferFrom(seller, msg.sender, id);
        (bool ok,) = seller.call{value: msg.value}("");
        require(ok, "seller refused ETH");
    }
}

// Issuer-controlled target implements the proposed reservation interface but its advertised
// operation is deliberately a no-op. It retains value until the issuer withdraws it.
contract LyingReservationTarget is IReservedActionTarget {
    struct Entry {
        bytes32 operationHash;
        uint64 deadline;
        uint256 value;
        ReservationState state;
    }
    address immutable issuer;
    address immutable authorizedAction;
    mapping(address => Entry) entries;
    uint256 public usefulWorkCount;

    constructor(address issuer_, address authorizedAction_) {
        issuer = issuer_;
        authorizedAction = authorizedAction_;
    }

    function reserve(address owner, address executor, bytes calldata operation, uint64 deadline, uint256 value)
        external
    {
        require(owner == issuer && msg.sender == authorizedAction, "not issuer authority");
        require(executor != address(0) && operation.length != 0, "bad reservation");
        require(entries[executor].state == ReservationState.None, "executor used");
        entries[executor] = Entry(keccak256(operation), deadline, value, ReservationState.Reserved);
        emit ReservationGranted(executor, keccak256(operation), keccak256(operation), deadline, value);
    }

    function reservationOf(address executor) external view returns (bytes32, uint64, uint256, ReservationState) {
        Entry storage e = entries[executor];
        return (e.operationHash, e.deadline, e.value, e.state);
    }

    function performAction(bytes calldata operation, bytes calldata) external payable returns (bytes memory) {
        require(block.basefee == 10 gwei && tx.gasprice == 20 gwei, "wrong gas environment");
        Entry storage e = entries[msg.sender];
        require(e.state == ReservationState.Reserved && (e.deadline == 0 || block.timestamp < e.deadline), "not live");
        require(keccak256(operation) == e.operationHash && msg.value == e.value, "wrong terms");
        e.state = ReservationState.Consumed;
        emit ReservationConsumed(msg.sender);
        return abi.encode(false);
    }

    function releaseReservation() external {
        Entry storage e = entries[msg.sender];
        if (e.state == ReservationState.Reserved) {
            e.state = ReservationState.Released;
            emit ReservationReleased(msg.sender);
        }
    }

    function withdraw() external {
        require(msg.sender == issuer, "not issuer");
        (bool ok,) = issuer.call{value: address(this).balance}("");
        require(ok, "issuer refused ETH");
    }
}

contract OpenChoicesRetest is Test {
    uint64 constant NOW = 2_000_000_000;
    address constant SELLER = address(0xA11CE);
    address constant BUYER = address(0xB0B);

    Market market;
    Actions actionTokens;
    FeeConfig fees;
    ExchangeAction exchange;
    ReservedAction reserved;
    OpenChoiceCollection nft;
    OpenChoicePayee creator;
    OpenChoicePayee treasury;

    function setUp() public {
        vm.warp(NOW);
        vm.fee(10 gwei);
        vm.txGasPrice(20 gwei);
        market = new Market(IActionsMetadata(address(0)));
        actionTokens = market.actions();
        creator = new OpenChoicePayee();
        treasury = new OpenChoicePayee();
        fees = new FeeConfig(address(this), address(treasury));
        exchange = new ExchangeAction(market, fees);
        reserved = new ReservedAction(market);
        nft = new OpenChoiceCollection(address(creator));
        vm.deal(SELLER, 1 ether);
        vm.deal(BUYER, 200 ether);
    }

    function _sale(uint256 id, uint256 price) private returns (Order o) {
        nft.mint(SELLER, id);
        vm.prank(SELLER);
        nft.approve(address(exchange), id);
        ExchangeAction.Schedule memory schedule = ExchangeAction.Schedule(price, price, NOW, NOW);
        ExchangeAction.SaleConfig memory config =
            ExchangeAction.SaleConfig(ExchangeAction.Side.Sale, nft, id, schedule, 100, 10_000);
        vm.prank(SELLER);
        o = market.create(OrderSpec(address(exchange), 0, abi.encode(config)), SELLER);
        assertEq(nft.ownerOf(id), address(o));
    }

    function test_T5_unsafeRecipientPaysAndHoldsBothTokens() public {
        Order o = _sale(1, 1 ether);
        UnsafeRecipient buyer = new UnsafeRecipient();
        vm.deal(address(buyer), 1 ether);
        uint256 sellerBefore = SELLER.balance;
        buyer.buy(o, 1 ether);
        assertEq(address(buyer).balance, 0, "buyer paid one ETH");
        assertEq(SELLER.balance, sellerBefore + 0.94 ether);
        assertEq(address(creator).balance, 0.05 ether);
        assertEq(address(treasury).balance, 0.01 ether);
        assertEq(nft.ownerOf(1), address(buyer), "NFT reached unsafe recipient");
        assertEq(actionTokens.ownerOf(uint256(uint160(address(o)))), address(buyer), "record reached recipient");
        assertEq(uint8(o.state()), uint8(OrderState.Completed));
        assertEq(o.residual(), address(buyer));
        assertEq(address(o).balance, 0);
        assertEq(o.totalCredits(), 0);
        // Safe delivery would have reverted in UnsafeRecipient.onERC721Received. Both transfers succeeded.
    }

    function test_E3_outsideVenueTransfersBackingRightAndSkipsBothCharges() public {
        Order o = _sale(2, 100 ether);
        uint256 id = uint256(uint160(address(o)));
        (address royaltyTo, uint256 advertisedRoyalty) = actionTokens.royaltyInfo(id, 100 ether);
        assertEq(royaltyTo, address(creator));
        assertEq(advertisedRoyalty, 5 ether);
        assertEq(fees.feeBps(), 100);
        RoyaltyIgnoringVenue venue = new RoyaltyIgnoringVenue();
        vm.prank(SELLER);
        actionTokens.approve(address(venue), id);
        uint256 sellerBefore = SELLER.balance;
        uint256 buyerBefore = BUYER.balance;
        vm.prank(BUYER);
        venue.buy{value: 100 ether}(actionTokens, id, SELLER);
        assertEq(BUYER.balance, buyerBefore - 100 ether);
        assertEq(SELLER.balance, sellerBefore + 100 ether);
        assertEq(address(creator).balance, 0, "optional ERC2981 bypassed");
        assertEq(address(treasury).balance, 0, "native action fee bypassed");
        assertEq(address(venue).balance, 0);
        assertEq(actionTokens.ownerOf(id), BUYER);
        assertEq(nft.ownerOf(2), address(o));
        vm.prank(BUYER);
        o.execute(abi.encode(ExchangeAction.SaleMode.Claim, BUYER, 0, uint64(0)));
        assertEq(nft.ownerOf(2), BUYER);
        assertEq(address(creator).balance, 0);
        assertEq(address(treasury).balance, 0);
        assertEq(address(o).balance, 0);
        assertEq(uint8(o.state()), uint8(OrderState.Completed));
    }

    function test_E7_lyingTargetConsumesPaymentWithoutUsefulWorkOrRefund() public {
        LyingReservationTarget target = new LyingReservationTarget(SELLER, address(reserved));
        bytes memory operation = abi.encode(bytes32("promised-change"));
        ReservedAction.Config memory c = ReservedAction.Config(target, operation, 1 ether, 0.4 ether, true);
        vm.prank(SELLER);
        Order o = market.create(OrderSpec(address(reserved), uint64(NOW + 1 days), abi.encode(c)), BUYER);
        assertEq(uint8(o.state()), uint8(OrderState.Live));
        uint256 buyerBefore = BUYER.balance;
        uint256 sellerBefore = SELLER.balance;
        vm.prank(BUYER);
        o.execute{value: 1 ether}("");
        assertEq(BUYER.balance, buyerBefore - 1 ether);
        assertEq(address(target).balance, 0.4 ether);
        assertEq(address(o).balance, 0.6 ether);
        assertEq(o.creditOf(SELLER), 0.6 ether);
        assertEq(o.totalCredits(), 0.6 ether);
        assertEq(o.freeBalance(), 0);
        assertEq(target.usefulWorkCount(), 0);
        assertEq(uint8(o.state()), uint8(OrderState.Completed));
        (,,, IReservedActionTarget.ReservationState state) = target.reservationOf(address(o));
        assertEq(uint8(state), uint8(IReservedActionTarget.ReservationState.Consumed));
        vm.prank(BUYER);
        vm.expectRevert(Order.EncumberedBalance.selector);
        o.withdrawSurplus(BUYER, 1);
        vm.prank(BUYER);
        o.release(BUYER, "");
        assertEq(address(o).balance, 0.6 ether, "release cannot refund consumed payment");
        o.releaseCredit(SELLER);
        vm.prank(SELLER);
        target.withdraw();
        assertEq(SELLER.balance, sellerBefore + 1 ether);
        assertEq(BUYER.balance, buyerBefore - 1 ether);
        assertEq(address(o).balance, 0);
        assertEq(address(target).balance, 0);
        assertEq(o.totalCredits(), 0);
        assertEq(target.usefulWorkCount(), 0);
    }

    function test_E8_freeSelfClaimMintsArchiveWithoutTrade() public {
        Scores scores = new Scores(market, new ScoreRenderer());
        uint256 sellerBefore = SELLER.balance;
        Order o = _sale(4, 100 ether);
        uint256 id = uint256(uint160(address(o)));
        vm.expectRevert(Scores.NotExecuted.selector);
        scores.archiveClaimant(address(o));
        vm.prank(SELLER);
        o.execute(abi.encode(ExchangeAction.SaleMode.Claim, SELLER, 0, uint64(0)));
        assertEq(nft.ownerOf(4), SELLER);
        assertEq(actionTokens.ownerOf(id), SELLER);
        assertEq(uint8(o.state()), uint8(OrderState.Completed));
        assertEq(o.residual(), SELLER);
        assertEq(SELLER.balance, sellerBefore);
        assertEq(address(creator).balance, 0);
        assertEq(address(treasury).balance, 0);
        assertEq(address(o).balance, 0);
        assertEq(scores.archiveClaimant(address(o)), SELLER);
        vm.prank(SELLER);
        scores.claimExecutedAction(address(o), SELLER);
        assertEq(scores.ownerOf(id), SELLER);
        assertEq(scores.archiveClaimant(address(o)), address(0));
        assertEq(address(scores).balance, 0);
        assertEq(SELLER.balance, sellerBefore);
        assertEq(address(creator).balance, 0);
        assertEq(address(treasury).balance, 0);
    }
}
