// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {Market} from "../../src/Market.sol";
import {Order, OrderSpec} from "../../src/Order.sol";
import {Actions, IActionsMetadata} from "../../src/Actions.sol";
import {ExchangeAction} from "../../actions/ExchangeAction.sol";
import {FeeConfig} from "../../actions/FeeConfig.sol";
import {Artwork} from "../../examples/Artwork.sol";

contract AuditFeeReceiver {
    uint256 public received;

    receive() external payable {
        require(block.basefee == 1 gwei && tx.gasprice == 2 gwei, "fee context");
        received += msg.value;
    }
}

contract SecuritySelfOwnedOrderTest is Test {
    function test_selfOwnedSaleIsRefusedAtCreation() external {
        vm.warp(1_800_000_000);
        vm.fee(1 gwei);
        vm.txGasPrice(2 gwei);

        Market market = new Market(IActionsMetadata(address(0)));
        AuditFeeReceiver feeTo = new AuditFeeReceiver();
        FeeConfig fees = new FeeConfig(address(this), address(feeTo));
        ExchangeAction exchange = new ExchangeAction(market, fees);
        Artwork art = new Artwork(address(this));
        art.mint(address(this), 1);
        art.approve(address(exchange), 1);

        address predicted = vm.computeCreateAddress(address(market), 3);
        ExchangeAction.Schedule memory schedule =
            ExchangeAction.Schedule(1 ether, 1 ether, 1_800_000_000, 1_800_000_000);
        ExchangeAction.SaleConfig memory sale = ExchangeAction.SaleConfig({
            side: ExchangeAction.Side.Sale, nft: art, tokenId: 1, schedule: schedule, maxFeeBps: 100, maxRoyaltyBps: 0
        });
        // D522: Actions.mint refuses the order itself as owner, so the creation reverts and the
        // NFT never leaves its holder.
        vm.expectRevert(Actions.InvalidTransfer.selector);
        market.create(OrderSpec(address(exchange), 0, abi.encode(sale)), predicted);
        assertEq(art.ownerOf(1), address(this));
    }
}
