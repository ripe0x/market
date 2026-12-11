// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;
import {Script,console2} from "forge-std/Script.sol";
import {RepriseRenderer} from "../../periphery/RepriseRenderer.sol";
import {Metadata} from "../../contracts/Metadata.sol";
import {Market} from "../../contracts/Market.sol";
import {FeePolicy} from "../../contracts/FeePolicy.sol";
import {NFTPolicy} from "../../contracts/NFTPolicy.sol";
import {NFTListings} from "../../contracts/NFTListings.sol";

/// @notice Deliberately local-only qualification. No public deployment path.
contract Deploy is Script {
    function run() external {
        require(block.chainid==31337,"local chain only");
        uint256 key=vm.envUint("SCOPED_LOCAL_KEY");
        address signer=vm.addr(key);
        address rateOwner=vm.addr(vm.deriveKey("test test test test test test test test test test test junk",1));
        require(rateOwner!=signer,"distinct local role wallets");
        vm.startBroadcast(key);
        RepriseRenderer art=new RepriseRenderer();
        Metadata metadata=new Metadata(address(art));
        Market market=new Market(address(metadata));
        FeePolicy fee=new FeePolicy(market,signer,rateOwner,100);
        fee.initialize();
        NFTPolicy policy=new NFTPolicy(market,fee);
        NFTListings listings=new NFTListings(policy);
        vm.stopBroadcast();
        console2.log("NFTListings",address(listings));
        console2.log("Market",address(market));
        console2.log("Payments",address(market.payments()));
        console2.log("Action implementation",address(market.implementation()));
        console2.log("NFTPolicy",address(policy));
        console2.log("Income ID",fee.incomeId());
        console2.log("Rate ID",fee.rateId());
    }
}
