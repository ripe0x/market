// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {Market} from "../../src/Market.sol";
import {Actions, IActionsMetadata} from "../../src/Actions.sol";
import {Order, OrderSpec, OrderState} from "../../src/Order.sol";
import {FeeConfig} from "../../actions/FeeConfig.sol";
import {ExchangeAction} from "../../actions/ExchangeAction.sol";
import {ActionBase} from "../../actions/ActionBase.sol";
import {Artwork} from "../../examples/Artwork.sol";

/// The seller is a real contract that receives its sale proceeds and attacks the in-flight order.
contract SecurityPayoutSeller {
    Order public order;
    Actions public immutable actions;
    ExchangeAction public exchange;
    bool public cancelSucceeded;
    bool public withdrawSucceeded;
    bool public transferSucceeded;
    bool public forgedActionSucceeded;
    bytes4 public forgedActionError;
    uint256 public observedGasPrice;
    uint256 public observedBaseFee;

    constructor(Actions actions_) {
        actions = actions_;
    }

    function list(Market market, ExchangeAction exchange_, Artwork art, uint256 tokenId, uint256 price)
        external
        returns (Order)
    {
        exchange = exchange_;
        art.approve(address(exchange_), tokenId);
        ExchangeAction.Schedule memory schedule =
            ExchangeAction.Schedule(price, price, uint64(block.timestamp), uint64(block.timestamp));
        bytes memory config = abi.encode(
            ExchangeAction.SaleConfig(ExchangeAction.Side.Sale, IERC721(address(art)), tokenId, schedule, 100, 10_000)
        );
        order = market.create(OrderSpec(address(exchange_), 0, config), address(this));
        return order;
    }

    receive() external payable {
        observedGasPrice = tx.gasprice;
        observedBaseFee = block.basefee;
        try order.cancel() {
            cancelSucceeded = true;
        } catch {}
        try order.withdrawSurplus(address(this), 1) {
            withdrawSucceeded = true;
        } catch {}
        try actions.transferFrom(address(this), address(0xBEEF), order.tokenId()) {
            transferSucceeded = true;
        } catch {}
        // Supply the exact readable execution context from within the callback. The caller is
        // still this payee, so ActionBase must reject it as an unbound order.
        try exchange.onExecute(
            order.actor(), order.suppliedValue(), order.config(), order.activationTerms(), ""
        ) returns (
            bool, bytes memory
        ) {
            forgedActionSucceeded = true;
        } catch (bytes memory reason) {
            if (reason.length >= 4) {
                bytes4 selector;
                assembly ("memory-safe") {
                    selector := mload(add(reason, 0x20))
                }
                forgedActionError = selector;
            }
        }
    }
}

contract SecurityExchangeCallbackTest is Test {
    function test_sellerPayoutCannotCancelWithdrawOrTransferBusyOrder() public {
        vm.warp(1_000_000);
        vm.fee(0.05 gwei);
        vm.txGasPrice(1 gwei);

        Market market = new Market(IActionsMetadata(address(0)));
        Actions actions = market.actions();
        address treasury = makeAddr("treasury");
        FeeConfig fees = new FeeConfig(address(this), treasury);
        ExchangeAction exchange = new ExchangeAction(market, fees);
        Artwork art = new Artwork(address(this));
        SecurityPayoutSeller seller = new SecurityPayoutSeller(actions);
        address buyer = makeAddr("buyer");

        art.mint(address(seller), 1);
        Order order = seller.list(market, exchange, art, 1, 1 ether);
        assertEq(art.ownerOf(1), address(order));
        assertEq(actions.ownerOf(order.tokenId()), address(seller));

        vm.deal(buyer, 2 ether);
        vm.prank(buyer);
        order.execute{value: 1 ether}(abi.encode(ExchangeAction.SaleMode.BuyAndClaim, buyer, 1 ether, uint64(0)));

        assertEq(seller.observedGasPrice(), 1 gwei);
        assertEq(seller.observedBaseFee(), 0.05 gwei);
        assertFalse(seller.cancelSucceeded());
        assertFalse(seller.withdrawSucceeded());
        assertFalse(seller.transferSucceeded());
        assertFalse(seller.forgedActionSucceeded());
        assertEq(seller.forgedActionError(), ActionBase.NotAuthorized.selector);
        assertEq(uint256(order.state()), uint256(OrderState.Completed));
        assertEq(art.ownerOf(1), buyer);
        assertEq(actions.ownerOf(order.tokenId()), buyer);
        assertEq(address(seller).balance, 0.99 ether);
        assertEq(treasury.balance, 0.01 ether);
        assertEq(address(order).balance, 0);
    }
}
