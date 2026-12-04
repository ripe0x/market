// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Test} from "forge-std/Test.sol";
import {Market} from "../../src/Market.sol";
import {IActionsMetadata} from "../../src/Actions.sol";

/// @dev The connected market-client still calls this pre-D514 selector in flows.ts.
contract ClientAbiTest is Test {
    function test_connectedClientCanPredictAnOrderAddress() public {
        Market market = new Market(IActionsMetadata(address(0)));
        (bool ok,) = address(market)
            .staticcall(
                abi.encodeWithSignature(
                    "orderAddress(address,address,bytes32,bytes32)",
                    address(this),
                    address(0x1234),
                    bytes32(0),
                    bytes32(0)
                )
            );
        assertTrue(ok, "connected client uses a selector absent from this Market");
    }
}
