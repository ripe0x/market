// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;
import {Test} from "forge-std/Test.sol";
import {Order,OrderBook} from "../../contracts/OrderBook.sol";
import {PackedOrderBook} from "./support/PackedOrderBook.sol";

contract FullBookFixture {
    using OrderBook for OrderBook.Book;
    OrderBook.Book private b;
    function put(address who,Order calldata o,bool high) external { b.put(who,o,high); }
    function fill(address who,uint256 q,bool high) external { b.fill(who,q,high); }
    function remove(address who,bool high) external { b.remove(who,high); }
    function best() external view returns(address,Order memory){ return b.best(); }
    function get(address who) external view returns(Order memory){return b.get(who);}
}
contract PackedBookFixture {
    using PackedOrderBook for PackedOrderBook.Book;
    PackedOrderBook.Book private b;
    function put(address who,Order calldata o,bool high) external { b.put(who,o,high); }
    function fill(address who,uint256 q,bool high) external { b.fill(who,q,high); }
    function remove(address who,bool high) external { b.remove(who,high); }
    function best() external view returns(address,Order memory){ return b.best(); }
    function get(address who) external view returns(Order memory){return b.get(who);}
}
contract OrderPackingTest is Test {
    FullBookFixture full;
    PackedBookFixture packed;
    function setUp() public { full=new FullBookFixture();packed=new PackedBookFixture(); }
    function check(address who) private view {
        assertEq(keccak256(abi.encode(full.get(who))),keccak256(abi.encode(packed.get(who))));
        (address a,Order memory x)=full.best();
        (address b,Order memory y)=packed.best();
        assertEq(a,b);assertEq(keccak256(abi.encode(x)),keccak256(abi.encode(y)));
    }
    function testFuzz_PackedFixtureMatchesFullDomainSubset(uint256 seed,bool high) public {
        for(uint256 i;i<32;++i){
            uint256 r=uint256(keccak256(abi.encode(seed,i)));
            address who=address(uint160(100+r%8));
            uint256 op=(r>>8)%3;
            if(op==0){
                Order memory o=Order(1+(r>>32)%100, uint128(r>>64),uint128(r>>64)/2,i+1);
                full.put(who,o,high);packed.put(who,o,high);
            }else if(op==1){
                full.remove(who,high);packed.remove(who,high);
            }else if(full.get(who).quantity!=0){
                full.fill(who,1,high);packed.fill(who,1,high);
            }
            for(uint256 k;k<8;++k)check(address(uint160(100+k)));
        }
    }
    function testPackedPriceCapChangesAdmittedDomain() public {
        // Do not silently add this cap to the production order contract.
        Order memory o=Order(1,uint256(type(uint128).max)+1,0,1);
        full.put(address(1),o,true);
        assertEq(full.get(address(1)).price,o.price);
        vm.expectRevert(PackedOrderBook.PriceOutOfRange.selector);
        packed.put(address(1),o,true);
    }
    function testBenchPacking() public {
        uint256 oldGas;uint256 newGas;uint256 g;
        for(uint256 i=1;i<=64;++i){
            Order memory o=Order(3,i*1 ether,i*0.9 ether,i);
            address who=address(uint160(100+i));
            g=gasleft();full.put(who,o,true);oldGas+=g-gasleft();
            g=gasleft();packed.put(who,o,true);newGas+=g-gasleft();
        }
        emit log_named_uint("BENCH full.64 inserts",oldGas);
        emit log_named_uint("BENCH packed.64 inserts",newGas);
        address top=address(uint160(164));
        g=gasleft();(address a,Order memory x)=full.best();oldGas=g-gasleft();
        g=gasleft();(address b,Order memory y)=packed.best();newGas=g-gasleft();
        assertEq(a,b);assertEq(keccak256(abi.encode(x)),keccak256(abi.encode(y)));
        emit log_named_uint("BENCH full.best",oldGas);emit log_named_uint("BENCH packed.best",newGas);
        g=gasleft();full.fill(top,1,true);oldGas=g-gasleft();
        g=gasleft();packed.fill(top,1,true);newGas=g-gasleft();
        emit log_named_uint("BENCH full.partial fill",oldGas);emit log_named_uint("BENCH packed.partial fill",newGas);
        g=gasleft();full.remove(top,true);oldGas=g-gasleft();
        g=gasleft();packed.remove(top,true);newGas=g-gasleft();
        emit log_named_uint("BENCH full.remove root",oldGas);emit log_named_uint("BENCH packed.remove root",newGas);
        check(top);
    }
}
