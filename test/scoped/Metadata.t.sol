// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Test} from "forge-std/Test.sol";
import {ScopedMarket} from "../../contracts/scoped/ScopedMarket.sol";
import {ScopedMetadata} from "../../contracts/scoped/ScopedMetadata.sol";
import {Spec,Word} from "../../contracts/scoped/Types.sol";
import {RepriseRenderer} from "../../periphery/RepriseRenderer.sol";

contract MetadataTarget { function run() external {} }
contract BrokenMetadata {
    function uri(address,uint256) external pure returns(string memory) {
        assembly { return(0, 70_000) }
    }
}
contract ScopedMetadataTest is Test {
    address alice=makeAddr("collector");
    function create(ScopedMarket m,MetadataTarget target,uint256 q) private returns(uint256 id) {
        Spec memory s;
        s.target=address(target); s.targetHash=s.target.codehash; s.selector=target.run.selector;
        s.words=new Word[](0); s.supply=q; s.maxUnits=q; s.consumable=true;
        s.surplusTo=alice; s.gasLimit=100_000;
        vm.prank(alice); id=m.create(s,alice);
    }
    function testApprovedArtworkBindingAndUniqueReceiptSeed() public {
        RepriseRenderer art=new RepriseRenderer();
        ScopedMetadata md=new ScopedMetadata(address(art));
        uint256 before=gasleft();
        ScopedMarket m=new ScopedMarket(address(md));
        uint256 used=before-gasleft();
        emit log_named_uint("Market construction gas (test measurement)",used);
        assertLt(used,16_777_216);
        assertLt(address(m).code.length,24_576);
        assertLt(address(m.implementation()).code.length,24_576);
        MetadataTarget target=new MetadataTarget();
        uint256 id=create(m,target,1);
        assertEq(md.artAddress(m,id),address(uint160(id)));
        string memory full=md.uri(address(m),id);
        assertEq(m.uri(id),full);
        assertTrue(keccak256(bytes(full))!=keccak256(bytes(m.defaultURI(id))));
        vm.prank(alice); uint256 receipt=m.execute(id,1,alice,0);
        vm.prank(alice); m.claimReceipt(receipt,alice);
        assertEq(md.artAddress(m,receipt),address(uint160(id)));
        assertEq(m.uri(receipt),md.uri(address(m),receipt));
    }
    function testMalformedRendererFallbackAndEconomicIndependence() public {
        BrokenMetadata bad=new BrokenMetadata();
        ScopedMarket m=new ScopedMarket(address(bad));
        MetadataTarget target=new MetadataTarget();
        uint256 id=create(m,target,1);
        assertEq(m.uri(id),m.defaultURI(id));
        vm.prank(alice); m.execute(id,1,alice,0);
        assertEq(m.totalSupply(id),0);
    }
}
