// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;
import {Test} from "forge-std/Test.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {IERC2981} from "@openzeppelin/contracts/interfaces/IERC2981.sol";
import {ScopedMarket} from "../../contracts/scoped/ScopedMarket.sol";
import {FeePolicy} from "../../contracts/scoped/FeePolicy.sol";
import {NFTPolicy} from "../../contracts/scoped/NFTPolicy.sol";
import {NFTListings} from "../../contracts/scoped/NFTListings.sol";
import {Spec,Word,Source} from "../../contracts/scoped/Types.sol";

/// @notice Read-only RPC fork, local simulated transactions only. Same pinned assets as prior qualification.
contract ScopedNFTForkTest is Test {
    IERC721 private constant OPEPEN=IERC721(0x6339e5E072086621540D0362C4e3Cea0d643E114);
    IERC721 private constant AZUKI=IERC721(0xED5AF388653567Af2F388E6224dC7C4b3241C544);
    address private constant OPEPEN_OWNER=0x16a2EBd556Af2a39eBa349be7D6eba7A57c47711;
    address private constant AZUKI_OWNER=0xC8967D1537F7B995607A1DEa2B0C06E18A9756a2;
    ScopedMarket m;
    FeePolicy fee;
    NFTPolicy policy;
    address buyer;
    address incomeOwner;
    function setUp() public {
        vm.createSelectFork("https://mainnet.gateway.tenderly.co",26_559_660);
        assertEq(block.chainid,1); assertEq(block.number,26_559_660);
        buyer=makeAddr("scoped fork buyer"); incomeOwner=makeAddr("scoped fork income");
        vm.deal(buyer,10 ether);
        m=new ScopedMarket(address(0));
        fee=new FeePolicy(m,incomeOwner,makeAddr("scoped fork rate"),100);
        fee.initialize();
        policy=new NFTPolicy(m,fee);
    }
    function create(IERC721 nft,uint256 tokenId,address owner) private returns(uint256 id) {
        assertEq(nft.ownerOf(tokenId),owner);
        Spec memory s;
        s.target=address(nft); s.targetHash=s.target.codehash; s.selector=IERC721.transferFrom.selector;
        s.words=new Word[](3);
        s.words[0]=Word(Source.Self,0); s.words[1]=Word(Source.Beneficiary,0);
        s.words[2]=Word(Source.Fixed,bytes32(tokenId));
        s.supply=1; s.maxUnits=1; s.consumable=true; s.surplusTo=owner; s.gasLimit=300_000;
        s.policy=address(policy); s.policyHash=s.policy.codehash;
        s.policyConfig=abi.encode(uint16(100),address(uint160(fee.incomeId())));
        vm.startPrank(owner);
        id=m.create(s,owner);
        nft.transferFrom(owner,address(uint160(id)),tokenId);
        vm.stopPrank();
        assertEq(policy.actionForToken(address(nft),tokenId),id);
    }
    function testOpepenAskAtomicExerciseAndRoyalty() public {
        NFTListings helper=new NFTListings(policy);
        assertEq(OPEPEN.ownerOf(2),OPEPEN_OWNER);
        vm.startPrank(OPEPEN_OWNER);
        OPEPEN.approve(address(helper),2);
        uint256 id=helper.list(OPEPEN,2,100,1 ether,0.965 ether);
        vm.stopPrank();
        assertEq(policy.actionForToken(address(OPEPEN),2),id);
        (address royalty,uint256 amount)=IERC2981(address(OPEPEN)).royaltyInfo(2,1 ether);
        assertEq(amount,0.025 ether);
        (address advertised,uint256 advertisedAmount)=m.royaltyInfo(id,1 ether);
        assertEq(advertised,royalty); assertEq(advertisedAmount,amount);
        (uint256 gross,uint256 net,uint256 rev)=m.quoteBuy(id,OPEPEN_OWNER,buyer,1);
        assertEq(gross,1 ether); assertEq(net,0.965 ether);
        vm.prank(buyer); m.buyAndExecute{value:gross}(id,OPEPEN_OWNER,1,rev,gross,0,1,buyer,0);
        assertEq(OPEPEN.ownerOf(2),buyer); assertEq(m.totalSupply(id),0);
        assertEq(m.payments().creditOf(OPEPEN_OWNER),0.965 ether);
        assertEq(m.payments().creditOf(royalty),0.025 ether);
        assertEq(m.payments().creditOf(address(uint160(fee.incomeId()))),0.01 ether);
    }
    function testAzukiNativeActionBidThenExercise() public {
        uint256 id=create(AZUKI,1,AZUKI_OWNER);
        vm.prank(buyer); m.bid{value:1 ether}(id,1,1 ether);
        (address best,)=m.bestBid(id); assertEq(best,buyer);
        (uint256 gross,uint256 net,uint256 rev)=m.quoteSell(id,AZUKI_OWNER,buyer,1);
        assertEq(gross,1 ether); assertEq(net,0.99 ether);
        vm.prank(AZUKI_OWNER); m.sell(id,buyer,1,rev,0.99 ether,0);
        assertEq(AZUKI.ownerOf(1),address(uint160(id))); assertEq(m.balanceOf(buyer,id),1);
        vm.prank(buyer); m.execute(id,1,buyer,0);
        assertEq(AZUKI.ownerOf(1),buyer); assertEq(m.totalBidEscrow(),0);
        assertEq(m.payments().creditOf(AZUKI_OWNER),0.99 ether);
        assertEq(m.payments().creditOf(address(uint160(fee.incomeId()))),0.01 ether);
    }
}
