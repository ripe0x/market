// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Base} from "../utils/Base.sol";
import {Order} from "../../src/Order.sol";

/// Identical probe is run at 76ebb40 and D523 to isolate the added registry read.
contract D523TransferGasTest is Base {
    function test_directActionsTransfersGas() public {
        vm.fee(1 gwei);
        vm.txGasPrice(2 gwei);
        assertEq(block.basefee, 1 gwei);
        assertEq(tx.gasprice, 2 gwei);
        Order order = _listSale(seller, 12345, 1 ether);
        uint256 id = _id(order);

        vm.startPrank(seller);
        uint256 start = gasleft();
        actions.transferFrom(seller, buyer, id);
        uint256 first = start - gasleft();
        vm.stopPrank();
        assertEq(actions.ownerOf(id), buyer);

        vm.startPrank(buyer);
        start = gasleft();
        actions.transferFrom(buyer, seller, id);
        uint256 second = start - gasleft();
        vm.stopPrank();
        assertEq(actions.ownerOf(id), seller);
        emit log_named_uint("first_direct_transfer_gas", first);
        emit log_named_uint("second_direct_transfer_gas", second);
    }
}
