// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Script,console2} from "forge-std/Script.sol";
import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {ERC2981} from "@openzeppelin/contracts/token/common/ERC2981.sol";
import {ScopedMarket} from "../../contracts/scoped/ScopedMarket.sol";
import {FeePolicy} from "../../contracts/scoped/FeePolicy.sol";
import {NFTListings} from "../../contracts/scoped/NFTListings.sol";
import {Payments} from "../../contracts/scoped/Payments.sol";

contract LocalNFT is ERC721, ERC2981 {
    constructor(address royalty) ERC721("Private rehearsal","LOCAL") { _setDefaultRoyalty(royalty,500); }
    function mint(address to,uint256 id) external { _mint(to,id); }
    function supportsInterface(bytes4 id) public view override(ERC721,ERC2981) returns(bool) {
        return super.supportsInterface(id);
    }
}

/// @notice Only disposable Anvil wallets and a local fixture NFT. Never a public deployment script.
contract LocalLifecycle is Script {
    address constant ROYALTY=address(0xBEEF);
    // Private rehearsal allowance, not gas consumed. Foundry must not infer this
    // solely from the gas used by inexpensive targets: the committed call caps
    // require unused headroom at each nested forwarding boundary.
    uint256 constant ALLOWANCE=3_000_000;
    function run() external {
        require(block.chainid==31337,"local chain only");
        uint256 sellerKey=vm.envUint("SCOPED_LOCAL_KEY");
        uint256 buyerKey=vm.deriveKey("test test test test test test test test test test test junk",1);
        address seller=vm.addr(sellerKey); address buyer=vm.addr(buyerKey);
        ScopedMarket m=ScopedMarket(vm.envAddress("SCOPED_MARKET"));
        FeePolicy f=FeePolicy(vm.envAddress("SCOPED_FEE"));
        NFTListings helper=NFTListings(vm.envAddress("SCOPED_LISTINGS"));
        require(address(f.market())==address(m) && address(helper.market())==address(m)
            && f.incomeOwner()==seller && f.rateOwner()==buyer,"local binding mismatch");
        Payments p=m.payments();
        vm.startBroadcast(sellerKey);
        LocalNFT nft=new LocalNFT(ROYALTY);
        nft.mint(seller,1);
        nft.approve(address(helper),1);
        uint256 first=helper.list{gas:ALLOWANCE}(nft,1,100,1 ether,0.94 ether);
        vm.stopBroadcast();

        uint256 askRev=m.askOf(first,seller).revision;
        vm.startBroadcast(buyerKey);
        uint256 receipt=m.buyAndExecute{value:1 ether,gas:ALLOWANCE}(first,seller,1,askRev,1 ether,0,1,buyer,0);
        m.claimReceipt(receipt,buyer);
        m.execute{gas:ALLOWANCE}(f.rateId(),1,buyer,25);
        nft.approve(address(helper),1);
        uint256 second=helper.list{gas:ALLOWANCE}(nft,1,25,2 ether,0);
        vm.stopBroadcast();

        vm.startBroadcast(sellerKey);
        m.bid{value:2 ether}(second,1,2 ether);
        vm.stopBroadcast();
        uint256 bidRev=m.bidOf(second,seller).revision;
        vm.startBroadcast(buyerKey);
        m.sell{gas:ALLOWANCE}(second,seller,1,bidRev,1.895 ether,0);
        vm.stopBroadcast();

        vm.startBroadcast(sellerKey);
        m.execute{gas:ALLOWANCE}(second,1,seller,0);
        m.execute{gas:ALLOWANCE}(f.incomeId(),1,seller,0.015 ether);
        p.withdraw(seller,0.955 ether);
        vm.stopBroadcast();

        require(nft.ownerOf(1)==seller && m.totalSupply(first)==0 && m.totalSupply(second)==0,"delivery");
        require(m.balanceOf(buyer,receipt)==1 && f.rate()==25 && m.totalBidEscrow()==0,"lifecycle");
        require(p.creditOf(seller)==0 && p.creditOf(buyer)==1.895 ether && p.creditOf(ROYALTY)==0.15 ether
            && p.creditOf(address(uint160(f.incomeId())))==0 && p.totalCredits()==2.045 ether,"payments");
        console2.log("Local NFT",address(nft));
        console2.log("First action",first);
        console2.log("Second action",second);
        console2.log("Claimed receipt",receipt);
    }
}
