// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;
import {Script,console2} from "forge-std/Script.sol";
import {RepriseRenderer} from "../../periphery/RepriseRenderer.sol";
import {ScopedMetadata} from "../../contracts/scoped/ScopedMetadata.sol";
import {ScopedMarket} from "../../contracts/scoped/ScopedMarket.sol";
import {FeePolicy} from "../../contracts/scoped/FeePolicy.sol";
import {NFTPolicy} from "../../contracts/scoped/NFTPolicy.sol";
import {NFTListings} from "../../contracts/scoped/NFTListings.sol";

/// @notice Deliberately local-only qualification. No public deployment path.
contract DeployScoped is Script {
    function run() external {
        require(block.chainid==31337,"local chain only");
        uint256 key=vm.envUint("SCOPED_LOCAL_KEY");
        address signer=vm.addr(key);
        address rateOwner=vm.addr(vm.deriveKey("test test test test test test test test test test test junk",1));
        require(rateOwner!=signer,"distinct local role wallets");
        vm.startBroadcast(key);
        RepriseRenderer art=new RepriseRenderer();
        ScopedMetadata metadata=new ScopedMetadata(address(art));
        ScopedMarket market=new ScopedMarket(address(metadata));
        FeePolicy fee=new FeePolicy(market,signer,rateOwner,100);
        fee.initialize();
        NFTPolicy policy=new NFTPolicy(market,fee);
        NFTListings listings=new NFTListings(policy);
        vm.stopBroadcast();
        console2.log("NFTListings",address(listings));
        console2.log("ScopedMarket",address(market));
        console2.log("Payments",address(market.payments()));
        console2.log("Action implementation",address(market.implementation()));
        console2.log("NFTPolicy",address(policy));
        console2.log("Income ID",fee.incomeId());
        console2.log("Rate ID",fee.rateId());
    }
}
