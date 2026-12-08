// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {IActionsMetadata, Actions} from "../../src/Actions.sol";
import {Market} from "../../src/Market.sol";
import {IAction, Order, OrderSpec, OrderState} from "../../src/Order.sol";
import {FeeConfig} from "../../actions/FeeConfig.sol";
import {ExchangeAction} from "../../actions/ExchangeAction.sol";
import {ActionsMetadata} from "../../periphery/ActionsMetadata.sol";
import {RoyaltyNFT} from "../utils/Mocks.sol";

// A user-selected action is a supported, untrusted integration surface.
contract LargeTermsAction is IAction {
    function onActivate(address, bytes calldata) external pure returns (bytes memory) {
        return new bytes(16_000);
    }

    function onExecute(address, uint256, bytes calldata, bytes calldata, bytes calldata)
        external
        pure
        returns (bool, bytes memory)
    {
        return (false, "");
    }

    function onRelease(address, address, bytes calldata, bytes calldata, bytes calldata)
        external
        pure
        returns (bytes memory)
    {
        return "";
    }
}

// The metadata source is a documented, externally controlled integration surface.
contract GasSinkMetadata is IActionsMetadata {
    function tokenURI(uint256) external pure returns (string memory) {
        assembly {
            for {} 1 {} {}
        }
    }
}

contract EnvironmentRoyaltyReceiver {
    uint256 public received;

    receive() external payable {
        require(tx.gasprice == 1 gwei, "gas price");
        require(block.basefee == 184_524_636, "base fee");
        received += msg.value;
    }
}

contract TechnicalCompositionTest is Test {
    function test_nestedSaleExternalRoyaltyDropsWhileExchangePays() public {
        vm.warp(1_800_000_000);
        vm.fee(184_524_636);
        vm.txGasPrice(1 gwei);

        address seller = makeAddr("seller");
        address buyer = makeAddr("buyer");
        address feeRecipient = makeAddr("feeRecipient");
        vm.deal(seller, 10 ether);
        vm.deal(buyer, 10 ether);

        Market market = new Market(IActionsMetadata(address(0)));
        Actions actions = market.actions();
        FeeConfig fees = new FeeConfig(address(this), feeRecipient);
        ExchangeAction exchange = new ExchangeAction(market, fees);
        RoyaltyNFT nft = new RoyaltyNFT();
        EnvironmentRoyaltyReceiver royaltyReceiver = new EnvironmentRoyaltyReceiver();
        nft.mint(seller, 1);
        nft.setRoyalty(address(royaltyReceiver), 500);

        address collection = address(nft);
        uint256 id = 1;
        Order top;
        uint256 droppedAt;
        for (uint256 depth = 1; depth <= 12; ++depth) {
            vm.prank(seller);
            RoyaltyNFT(collection).approve(address(exchange), id);
            ExchangeAction.Schedule memory schedule =
                ExchangeAction.Schedule(1 ether, 1 ether, uint64(block.timestamp), uint64(block.timestamp));
            ExchangeAction.SaleConfig memory config =
                ExchangeAction.SaleConfig(ExchangeAction.Side.Sale, RoyaltyNFT(collection), id, schedule, 100, 10_000);
            vm.prank(seller);
            top = market.create(OrderSpec(address(exchange), 0, abi.encode(config)), seller);
            (address receiver, uint256 amount) = actions.royaltyInfo(uint256(uint160(address(top))), 1 ether);
            if (depth == 1) {
                assertEq(receiver, address(royaltyReceiver));
                assertEq(amount, 0.05 ether);
            }
            if (amount == 0) {
                droppedAt = depth;
                break;
            }
            collection = address(actions);
            id = uint256(uint160(address(top)));
        }
        assertGt(droppedAt, 1, "external ERC2981 gas cutoff must be reached");
        emit log_named_uint("royalty-drop-depth", droppedAt);
        (address droppedReceiver, uint256 droppedAmount) = actions.royaltyInfo(uint256(uint160(address(top))), 1 ether);
        assertEq(droppedReceiver, address(0));
        assertEq(droppedAmount, 0);
        (address directReceiver, uint256 directAmount) = exchange.royaltyOf(address(top), 1 ether);
        assertEq(directReceiver, address(royaltyReceiver));
        assertEq(directAmount, 0.05 ether);

        vm.prank(buyer);
        top.execute{value: 1 ether}(abi.encode(ExchangeAction.SaleMode.BuyAndClaim, buyer, 1 ether, uint64(0)));
        assertEq(royaltyReceiver.received(), 0.05 ether);
        assertEq(feeRecipient.balance, 0.01 ether);
        assertEq(seller.balance, 10.94 ether);
        assertEq(buyer.balance, 9 ether);
        assertEq(uint8(top.state()), uint8(OrderState.Completed));
    }

    function test_largeActivationTermsDefeatRendererFallback() public {
        vm.warp(1_800_000_000);
        ActionsMetadata metadata = new ActionsMetadata(address(this));
        Market market = new Market(metadata);
        metadata.setRenderer(new GasSinkMetadata());
        Actions actions = market.actions();
        LargeTermsAction action = new LargeTermsAction();
        Order order = market.create(OrderSpec(address(action), 0, ""), address(0));
        uint256 id = uint256(uint160(address(order)));
        assertEq(order.activationTerms().length, 16_000);

        (bool defaultOk, bytes memory defaultData) =
            address(actions).staticcall{gas: 5_000_000}(abi.encodeCall(Actions.defaultURI, (id)));
        assertTrue(defaultOk, "built-in metadata should fit the caller gas budget");
        assertGt(bytes(abi.decode(defaultData, (string))).length, 0);

        (bool tokenOk,) = address(actions).staticcall{gas: 5_000_000}(abi.encodeCall(Actions.tokenURI, (id)));
        assertFalse(tokenOk, "renderer exhausts gas left for built-in fallback");
    }

    function test_saleQuoteReportsPriceForFreeClaimAndCanceledAsk() public {
        vm.warp(1_800_000_000);
        address seller = makeAddr("seller");
        Market market = new Market(IActionsMetadata(address(0)));
        FeeConfig fees = new FeeConfig(address(this), makeAddr("feeRecipient"));
        ExchangeAction exchange = new ExchangeAction(market, fees);
        RoyaltyNFT nft = new RoyaltyNFT();
        nft.mint(seller, 1);
        vm.prank(seller);
        nft.approve(address(exchange), 1);
        ExchangeAction.Schedule memory schedule =
            ExchangeAction.Schedule(1 ether, 1 ether, uint64(block.timestamp), uint64(block.timestamp));
        ExchangeAction.SaleConfig memory config =
            ExchangeAction.SaleConfig(ExchangeAction.Side.Sale, nft, 1, schedule, 100, 10_000);
        vm.prank(seller);
        Order order = market.create(OrderSpec(address(exchange), 0, abi.encode(config)), seller);

        bytes memory claimInput = abi.encode(ExchangeAction.SaleMode.Claim, seller, uint256(0), uint64(0));
        ExchangeAction.Quote memory claimQuote = exchange.quote(order, claimInput);
        assertEq(claimQuote.price, 1 ether, "quote ignores Claim mode");
        vm.prank(seller);
        exchange.cancelAsk(order);
        (,,, bool active,) = exchange.askOf(order);
        assertFalse(active);
        ExchangeAction.Quote memory canceledQuote = exchange.quote(order, claimInput);
        assertEq(canceledQuote.price, 0, "quote reports a zero price for an unavailable ask");
        address buyer = makeAddr("buyer");
        vm.prank(buyer);
        vm.expectRevert(ExchangeAction.NotForSale.selector);
        order.execute(abi.encode(ExchangeAction.SaleMode.Buy, buyer, uint256(0), uint64(0)));

        vm.prank(seller);
        order.execute(claimInput);
        assertEq(nft.ownerOf(1), seller);
        assertEq(uint8(order.state()), uint8(OrderState.Completed));
    }
}
