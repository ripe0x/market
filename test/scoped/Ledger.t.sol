// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;
import {Test} from "forge-std/Test.sol";
import {ERC1155Holder} from "@openzeppelin/contracts/token/ERC1155/utils/ERC1155Holder.sol";
import {ScopedMarket} from "../../contracts/scoped/ScopedMarket.sol";
import {Spec,Word} from "../../contracts/scoped/Types.sol";

contract LedgerTarget { function run() external {} }

/// @dev Inspect real callback context and state, rather than trusting a helper's return value.
contract LedgerObserver is ERC1155Holder {
    ScopedMarket immutable market;
    address public lastOperator;
    address public lastFrom;
    uint256 public lastId;
    uint256 public lastQuantity;
    uint256 public observedBalance;
    uint256 public observedSupply;
    uint256 public observedSellerAsk;
    bool public observedLocked;
    bool public batch;
    bytes32 public dataHash;
    constructor(ScopedMarket m) { market=m; }
    function buy(uint256 id,address seller,uint256 quantity,uint256 revision) external payable {
        market.buy{value:msg.value}(id,seller,quantity,revision,msg.value,0);
    }
    function onERC1155Received(address operator,address from,uint256 id,uint256 quantity,bytes memory data)
        public override returns(bytes4)
    {
        require(msg.sender==address(market));
        lastOperator=operator; lastFrom=from; lastId=id; lastQuantity=quantity;
        observedBalance=market.balanceOf(address(this),id);
        observedSupply=market.totalSupply(id);
        observedSellerAsk=market.askOf(id,from).quantity;
        observedLocked=market.busy(id); batch=false; dataHash=keccak256(data);
        return this.onERC1155Received.selector;
    }
    function onERC1155BatchReceived(address operator,address from,uint256[] memory ids,uint256[] memory quantities,bytes memory data)
        public override returns(bytes4)
    {
        require(msg.sender==address(market) && ids.length==1);
        lastOperator=operator; lastFrom=from; lastId=ids[0]; lastQuantity=quantities[0];
        observedBalance=market.balanceOf(address(this),ids[0]);
        observedSupply=market.totalSupply(ids[0]); observedSellerAsk=market.askOf(ids[0],from).quantity;
        observedLocked=market.busy(ids[0]); batch=true; dataHash=keccak256(data);
        return this.onERC1155BatchReceived.selector;
    }
}
contract ScopedLedgerTest is Test {
    ScopedMarket m;
    LedgerTarget t;
    address alice=makeAddr("issuer");
    address bob=makeAddr("operator");
    function setUp() public {
        m=new ScopedMarket(address(0)); t=new LedgerTarget();
        vm.deal(address(this),10 ether);
    }
    function spec() private view returns(Spec memory s) {
        s.target=address(t); s.targetHash=s.target.codehash; s.selector=t.run.selector; s.words=new Word[](0);
        s.supply=3; s.maxUnits=1; s.consumable=true; s.cancelable=true;
        s.surplusTo=alice; s.gasLimit=100_000;
    }
    function testNativePurchaseCallbackObservesSettledLedgerAndRemainingAsk() public {
        vm.prank(alice); uint256 id=m.createAndAsk(spec(),alice,1 ether,1 ether);
        LedgerObserver r=new LedgerObserver(m);
        r.buy{value:1 ether}(id,alice,1,m.askOf(id,alice).revision);
        assertEq(r.lastOperator(),address(r)); assertEq(r.lastFrom(),alice);
        assertEq(r.lastId(),id); assertEq(r.lastQuantity(),1);
        assertEq(r.observedBalance(),1); assertEq(r.observedSupply(),3);
        assertEq(r.observedSellerAsk(),2); assertTrue(r.observedLocked()); assertFalse(r.batch());
        assertEq(r.dataHash(),keccak256("")); assertFalse(m.busy(id));
        assertEq(m.payments().creditOf(alice),1 ether);
    }
    function testNativeIssuanceCallbackObservesMintedSupplyAndLock() public {
        LedgerObserver r=new LedgerObserver(m);
        vm.prank(alice); uint256 id=m.create(spec(),address(r));
        assertEq(r.lastOperator(),alice); assertEq(r.lastFrom(),address(0));
        assertEq(r.lastId(),id); assertEq(r.lastQuantity(),3);
        assertEq(r.observedBalance(),3); assertEq(r.observedSupply(),3);
        assertTrue(r.observedLocked()); assertFalse(r.batch());
        assertFalse(m.busy(id));
    }
    function testDirectBatchWithOneItemPreservesBatchHookDataAndApprovalSemantics() public {
        vm.prank(alice); uint256 id=m.createAndAsk(spec(),alice,1 ether,0);
        LedgerObserver r=new LedgerObserver(m);
        vm.prank(alice); m.setApprovalForAll(bob,true);
        uint256[] memory ids=new uint256[](1); ids[0]=id;
        uint256[] memory quantities=new uint256[](1); quantities[0]=1;
        bytes memory data=hex"1234abcd";
        vm.prank(bob); m.safeBatchTransferFrom(alice,address(r),ids,quantities,data);
        assertEq(r.lastOperator(),bob); assertEq(r.lastFrom(),alice);
        assertEq(r.lastId(),id); assertEq(r.lastQuantity(),1);
        assertEq(r.observedBalance(),1); assertEq(r.observedSupply(),3);
        assertEq(r.observedSellerAsk(),0); assertFalse(r.observedLocked()); assertTrue(r.batch());
        assertEq(r.dataHash(),keccak256(data));
        assertEq(m.balanceOf(alice,id),2);
    }
}
