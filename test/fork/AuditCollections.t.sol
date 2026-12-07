// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {IERC2981} from "@openzeppelin/contracts/interfaces/IERC2981.sol";
import {IERC165} from "@openzeppelin/contracts/utils/introspection/IERC165.sol";
import {Market} from "../../src/Market.sol";
import {Order, OrderSpec, OrderState} from "../../src/Order.sol";
import {Actions, IActionsMetadata} from "../../src/Actions.sol";
import {ExchangeAction} from "../../actions/ExchangeAction.sol";
import {FeeConfig} from "../../actions/FeeConfig.sol";

/// @dev Reads gas fields from inside a state-changing external call on the fork.
contract ForkEnvironmentProbe {
    function observe() external returns (uint256 blockNumber, uint256 basefee, uint256 gasPrice) {
        return (block.number, block.basefee, tx.gasprice);
    }
}

contract TechnicalMainnetCollectionsTest is Test {
    string private constant RPC = "https://mainnet.gateway.tenderly.co";
    // Tenderly eth_getProof limits old blocks. This recent pin was selected after the first
    // candidate, 26,559,000, failed the proof-window preflight; live ownership was re-read.
    uint256 private constant FORK_BLOCK = 26_559_660;
    uint256 private constant BASEFEE = 1_275_402_941;
    uint256 private constant FORK_TIME = 1_796_421_827;

    IERC721 private constant BAYC = IERC721(0xBC4CA0EdA7647A8aB7C2061c2E118A18a936f13D);
    IERC721 private constant AZUKI = IERC721(0xED5AF388653567Af2F388E6224dC7C4b3241C544);
    IERC721 private constant OPEPEN = IERC721(0x6339e5E072086621540D0362C4e3Cea0d643E114);
    IERC721 private constant CHIMPERS = IERC721(0x80336Ad7A747236ef41F47ed2C7641828a480BAA);

    address private constant BAYC_1 = 0x46EFbAedc92067E6d60E84ED6395099723252496;
    address private constant AZUKI_1 = 0xC8967D1537F7B995607A1DEa2B0C06E18A9756a2;
    address private constant AZUKI_2 = 0x9D7526b3A7721E1A1E204b0e79E2938e0F095aE5;
    address private constant OPEPEN_2 = 0x16a2EBd556Af2a39eBa349be7D6eba7A57c47711;
    address private constant OPEPEN_3 = 0x1a37dE324fcfABfab490146fb6cf140685F9845b;
    address private constant CHIMPERS_101 = 0x93114493173Dd680371F26e7C739bDF1b688905d;
    address private constant CHIMPERS_601 = 0x0a17ebEFd3D212849622A8EEa239CeCF614B557e;
    address private constant CHIMPERS_ROYALTY = 0x988A19F06B6A800BA8B5E350E1C127535edB1001;
    address private constant CHIMPERS_ROYALTY_A = 0x83C979f426C90c326C50A6B9b172eE02d225d57E;
    address private constant CHIMPERS_ROYALTY_B = 0x6Cc435F69fbac8cCdDc8757E46A9D4376FDB16b5;

    address private buyer = makeAddr("buyer");
    address private secondBuyer = makeAddr("second buyer");
    address private bidder = makeAddr("bidder");
    address private feeReceiver = makeAddr("fee receiver");

    Market private market;
    Actions private actions;
    ExchangeAction private exchange;

    function setUp() public {
        vm.createSelectFork(RPC, FORK_BLOCK);
        vm.fee(BASEFEE);
        vm.txGasPrice(2 gwei);
        ForkEnvironmentProbe probe = new ForkEnvironmentProbe();
        (uint256 observedBlock, uint256 observedBasefee, uint256 observedGasPrice) = probe.observe();
        assertEq(observedBlock, FORK_BLOCK);
        assertEq(observedBasefee, BASEFEE);
        assertEq(observedGasPrice, 2 gwei);
        assertEq(block.timestamp, FORK_TIME);
        market = new Market(IActionsMetadata(address(0)));
        actions = market.actions();
        exchange = new ExchangeAction(market, new FeeConfig(address(this), feeReceiver));
        vm.deal(buyer, 3 ether);
        vm.deal(secondBuyer, 3 ether);
        vm.deal(bidder, 4 ether);
    }

    function _fixed() private pure returns (ExchangeAction.Schedule memory) {
        return ExchangeAction.Schedule(1 ether, 1 ether, 0, 0);
    }

    function _sale(IERC721 nft, uint256 tokenId, address seller, uint64 deadline) private returns (Order order) {
        assertEq(nft.ownerOf(tokenId), seller);
        vm.startPrank(seller);
        nft.approve(address(exchange), tokenId);
        order = market.create(
            OrderSpec(
                address(exchange),
                deadline,
                abi.encode(ExchangeAction.SaleConfig(ExchangeAction.Side.Sale, nft, tokenId, _fixed(), 100, 10_000))
            ),
            address(0)
        );
        vm.stopPrank();
        assertEq(nft.ownerOf(tokenId), address(order));
    }

    function _bid(IERC721 nft, bool anyToken, uint256 id, uint64 maxExecutions, uint256 funding)
        private
        returns (Order order)
    {
        vm.prank(bidder);
        order = market.create{value: funding}(
            OrderSpec(
                address(exchange),
                0,
                abi.encode(
                    ExchangeAction.BidConfig(
                        ExchangeAction.Side.Bid, nft, anyToken, id, _fixed(), 100, maxExecutions, 0
                    )
                )
            ),
            address(0)
        );
        assertEq(address(order).balance, funding);
    }

    function _assertNonexistentReverts(IERC721 nft) private view {
        (bool ok,) = address(nft).staticcall(abi.encodeCall(IERC721.ownerOf, (999_999_999)));
        assertFalse(ok, "real collection ownerOf must reject a nonexistent id");
    }

    function test_baycListBuyResellAndClaim() public {
        assertFalse(IERC165(address(BAYC)).supportsInterface(type(IERC2981).interfaceId));
        _assertNonexistentReverts(BAYC);
        Order order = _sale(BAYC, 1, BAYC_1, 0);
        uint256 sellerBefore = BAYC_1.balance;

        vm.prank(buyer);
        order.execute{value: 1 ether}(abi.encode(ExchangeAction.SaleMode.Buy, buyer, 1 ether, uint64(0)));
        assertEq(actions.ownerOf(uint160(address(order))), buyer);
        assertEq(BAYC.ownerOf(1), address(order));
        assertEq(BAYC_1.balance - sellerBefore, 0.99 ether);
        assertEq(feeReceiver.balance, 0.01 ether);

        vm.prank(buyer);
        exchange.setAsk(order, ExchangeAction.Schedule(2 ether, 2 ether, 0, 0), 0, 10_000);
        vm.prank(secondBuyer);
        order.execute{value: 2 ether}(abi.encode(ExchangeAction.SaleMode.BuyAndClaim, secondBuyer, 2 ether, uint64(0)));
        assertEq(BAYC.ownerOf(1), secondBuyer);
        assertEq(actions.ownerOf(uint160(address(order))), secondBuyer);
        assertEq(uint256(order.state()), uint256(OrderState.Completed));
        assertEq(buyer.balance, 3 ether - 1 ether + 1.98 ether);
        assertEq(feeReceiver.balance, 0.03 ether);
        assertEq(address(order).balance, 0);
    }

    function test_azukiNamedBidThenCancelAndExpiryOfSeparateSale() public {
        assertFalse(IERC165(address(AZUKI)).supportsInterface(type(IERC2981).interfaceId));
        _assertNonexistentReverts(AZUKI);
        Order bid = _bid(AZUKI, false, 1, 1, 1.1 ether);
        uint256 sellerBefore = AZUKI_1.balance;
        vm.startPrank(AZUKI_1);
        AZUKI.approve(address(exchange), 1);
        bid.execute(abi.encode(uint256(1), 0.99 ether, AZUKI_1));
        vm.stopPrank();
        assertEq(AZUKI.ownerOf(1), bidder);
        assertEq(AZUKI_1.balance - sellerBefore, 0.99 ether);
        assertEq(feeReceiver.balance, 0.01 ether);
        assertEq(address(bid).balance, 0.1 ether);
        assertEq(uint256(bid.state()), uint256(OrderState.Completed));
        vm.prank(bidder);
        bid.withdrawSurplus(bidder, 0.1 ether);
        assertEq(address(bid).balance, 0);

        uint64 deadline = uint64(FORK_TIME + 3_600);
        Order expiringSale = _sale(AZUKI, 2, AZUKI_2, deadline);
        vm.warp(deadline);
        expiringSale.finalizeExpiry();
        assertEq(uint256(expiringSale.state()), uint256(OrderState.Expired));
        vm.prank(AZUKI_2);
        expiringSale.release(AZUKI_2, "");
        assertEq(AZUKI.ownerOf(2), AZUKI_2);
    }

    function test_opepenRoyaltyBuyAndClaimThenCancelAnotherSale() public {
        assertTrue(IERC165(address(OPEPEN)).supportsInterface(type(IERC2981).interfaceId));
        _assertNonexistentReverts(OPEPEN);
        (address royaltyTo, uint256 asked) = IERC2981(address(OPEPEN)).royaltyInfo(2, 1 ether);
        assertEq(asked, 0.025 ether);
        Order order = _sale(OPEPEN, 2, OPEPEN_2, 0);
        uint256 sellerBefore = OPEPEN_2.balance;
        uint256 royaltyBefore = royaltyTo.balance;
        vm.prank(buyer);
        order.execute{value: 1 ether}(abi.encode(ExchangeAction.SaleMode.BuyAndClaim, buyer, 1 ether, uint64(0)));
        assertEq(OPEPEN.ownerOf(2), buyer);
        assertEq(OPEPEN_2.balance - sellerBefore, 0.965 ether);
        assertEq(royaltyTo.balance - royaltyBefore, 0.025 ether);
        assertEq(feeReceiver.balance, 0.01 ether);
        assertEq(address(order).balance, 0);

        Order canceled = _sale(OPEPEN, 3, OPEPEN_3, 0);
        vm.prank(OPEPEN_3);
        canceled.cancel();
        vm.prank(OPEPEN_3);
        canceled.release(OPEPEN_3, "");
        assertEq(OPEPEN.ownerOf(3), OPEPEN_3);
    }

    function test_chimpersCollectionWideBidTwoFillsAndContractRoyaltyReceiver() public {
        assertTrue(IERC165(address(CHIMPERS)).supportsInterface(type(IERC2981).interfaceId));
        _assertNonexistentReverts(CHIMPERS);
        assertGt(CHIMPERS_ROYALTY.code.length, 0, "royalty recipient is a contract");
        (address r101, uint256 asked101) = IERC2981(address(CHIMPERS)).royaltyInfo(101, 1 ether);
        (address r601, uint256 asked601) = IERC2981(address(CHIMPERS)).royaltyInfo(601, 1 ether);
        assertEq(r101, CHIMPERS_ROYALTY);
        assertEq(r601, CHIMPERS_ROYALTY);
        assertEq(asked101, 0.055 ether);
        assertEq(asked601, 0.055 ether);
        assertEq(CHIMPERS.ownerOf(101), CHIMPERS_101);
        assertEq(CHIMPERS.ownerOf(601), CHIMPERS_601);
        Order bid = _bid(CHIMPERS, true, 0, 2, 2.2 ether);
        uint256 s101Before = CHIMPERS_101.balance;
        uint256 s601Before = CHIMPERS_601.balance;
        uint256 royaltyBefore = CHIMPERS_ROYALTY.balance;
        uint256 royaltyABefore = CHIMPERS_ROYALTY_A.balance;
        uint256 royaltyBBefore = CHIMPERS_ROYALTY_B.balance;

        vm.startPrank(CHIMPERS_101);
        CHIMPERS.approve(address(exchange), 101);
        bid.execute(abi.encode(uint256(101), 0.935 ether, CHIMPERS_101));
        vm.stopPrank();
        assertEq(uint256(bid.state()), uint256(OrderState.Live));
        assertEq(CHIMPERS.ownerOf(101), bidder);
        assertEq(CHIMPERS_101.balance - s101Before, 0.935 ether);

        vm.startPrank(CHIMPERS_601);
        CHIMPERS.approve(address(exchange), 601);
        bid.execute(abi.encode(uint256(601), 0.935 ether, CHIMPERS_601));
        vm.stopPrank();
        assertEq(CHIMPERS.ownerOf(601), bidder);
        assertEq(CHIMPERS_601.balance - s601Before, 0.935 ether);
        // The royalty proxy forwards every payment: 10% and 90% reach these two beneficiaries.
        assertEq(CHIMPERS_ROYALTY.balance - royaltyBefore, 0);
        assertEq(CHIMPERS_ROYALTY_A.balance - royaltyABefore, 0.011 ether);
        assertEq(CHIMPERS_ROYALTY_B.balance - royaltyBBefore, 0.099 ether);
        assertEq(feeReceiver.balance, 0.02 ether);
        assertEq(uint256(bid.state()), uint256(OrderState.Completed));
        assertEq(address(bid).balance, 0.2 ether);
        vm.prank(bidder);
        bid.withdrawSurplus(bidder, 0.2 ether);
        assertEq(address(bid).balance, 0);
    }
}
