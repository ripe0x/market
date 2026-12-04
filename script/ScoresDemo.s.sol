// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Addresses} from "./Deploy.s.sol";
import {Order, OrderSpec} from "../src/Order.sol";
import {ExchangeAction} from "../actions/ExchangeAction.sol";
import {TestNFT} from "../test/utils/Mocks.sol";
import {console} from "forge-std/Script.sol";

/// Local Anvil only: after `Deploy.run()`, a seller lists an NFT and a buyer buys and claims it, so
/// the explorer has an executed order whose archive the buyer may claim, plus a live listing.
///
///   forge script script/ScoresDemo.s.sol --sig "run(address,address)" <seller> <buyer> \
///     --rpc-url http://127.0.0.1:8545 --broadcast --unlocked --sender <seller>
contract ScoresDemo is Addresses {
    function run(address seller, address buyer) external {
        require(block.chainid == 31337, "local only");
        ExchangeAction.Schedule memory s =
            ExchangeAction.Schedule(0.1 ether, 0.1 ether, uint64(block.timestamp), uint64(block.timestamp));
        vm.startBroadcast(seller);
        TestNFT nft = new TestNFT();
        nft.mint(seller, 1);
        nft.mint(seller, 2);
        nft.setApprovalForAll(address(exchange()), true);
        Order executed = _list(nft, 1, s);
        Order live = _list(nft, 2, s);
        vm.stopBroadcast();

        vm.startBroadcast(buyer);
        executed.execute{value: 0.1 ether}(abi.encode(ExchangeAction.SaleMode.BuyAndClaim, buyer, 0.1 ether, uint64(0)));
        vm.stopBroadcast();
        console.log("executed order", address(executed));
        console.log("live order", address(live));
    }

    function _list(TestNFT nft, uint256 id, ExchangeAction.Schedule memory s) internal returns (Order) {
        return market().create(
            OrderSpec(
                address(exchange()),
                0,
                abi.encode(ExchangeAction.SaleConfig(ExchangeAction.Side.Sale, nft, id, s, 100, 10_000))
            ),
            address(0)
        );
    }
}
