// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Test} from "forge-std/Test.sol";
import {Market} from "../../contracts/scoped/Market.sol";
import {Payments} from "../../contracts/scoped/Payments.sol";
import {Spec,Word,Source} from "../../contracts/scoped/Types.sol";

// Test-only interfaces to the deployed Safe v1.4.1 contracts. Market has no dependency on these.
interface ISafeWallet {
    function setup(address[] calldata owners,uint256 threshold,address to,bytes calldata data,
        address fallbackHandler,address paymentToken,uint256 payment,address payable paymentReceiver) external;
    function VERSION() external view returns(string memory);
    function nonce() external view returns(uint256);
    function getTransactionHash(address to,uint256 value,bytes calldata data,uint8 operation,
        uint256 safeTxGas,uint256 baseGas,uint256 gasPrice,address gasToken,address refundReceiver,uint256 nonce_)
        external view returns(bytes32);
    function execTransaction(address to,uint256 value,bytes calldata data,uint8 operation,uint256 safeTxGas,
        uint256 baseGas,uint256 gasPrice,address gasToken,address payable refundReceiver,bytes calldata signatures)
        external payable returns(bool);
}
interface ISafeFactory {
    function createProxyWithNonce(address singleton,bytes calldata initializer,uint256 saltNonce)
        external returns(address);
}
contract SafeForkResource {
    uint256 public units;
    address public beneficiary;
    function run(uint256 q,address to) external { units+=q; beneficiary=to; }
}

contract ScopedSafeForkTest is Test {
    address constant SINGLETON=0x41675C099F32341bf84BFc5382aF534df5C7461a;
    address constant FACTORY=0x4e1DCf7AD4e460CfD30791CCC4F9c8a4f820ec67;
    address constant HANDLER=0xfd0732Dc9E303f09fCEf3a7388Ad10A83459Ec99;
    uint256 constant BLOCK_NUMBER=26_559_660;
    Market m;
    Payments p;
    ISafeWallet wallet;
    uint256 ownerKey;
    address alice;
    SafeForkResource resource;

    function setUp() public {
        // Historical fork only; fresh local fixture wallet and simulated balances.
        vm.createSelectFork("https://mainnet.gateway.tenderly.co",BLOCK_NUMBER);
        assertEq(block.chainid,1);
        assertEq(SINGLETON.codehash,0x1fe2df852ba3299d6534ef416eefa406e56ced995bca886ab7a553e6d0c5e1c4);
        assertEq(FACTORY.codehash,0x50c3cdc4074750a7a974204a716c999edd37482f907608d960b2b025ee0b3317);
        assertEq(HANDLER.codehash,0x7c6007a5d711cea8dfd5d91f5940ec29c7f200fe511eb1fc1397b367af3c42f9);
        address owner;
        (owner,ownerKey)=makeAddrAndKey("safe fork fixture owner");
        address[] memory owners=new address[](1); owners[0]=owner;
        bytes memory setup=abi.encodeCall(ISafeWallet.setup,(owners,1,address(0),"",HANDLER,address(0),0,payable(address(0))));
        wallet=ISafeWallet(ISafeFactory(FACTORY).createProxyWithNonce(SINGLETON,setup,0));
        assertEq(wallet.VERSION(),"1.4.1");
        vm.deal(address(wallet),100 ether);
        alice=makeAddr("safe fork counterparty"); vm.deal(alice,100 ether);
        m=new Market(address(0)); p=m.payments(); resource=new SafeForkResource();
    }

    function run(address to,uint256 value,bytes memory data) private {
        bytes32 digest=wallet.getTransactionHash(to,value,data,0,0,0,0,address(0),address(0),wallet.nonce());
        (uint8 v,bytes32 r,bytes32 s)=vm.sign(ownerKey,digest);
        assertTrue(wallet.execTransaction(to,value,data,0,0,0,0,address(0),payable(address(0)),abi.encodePacked(r,s,v)));
    }

    function testSafeV141NativeLifecycleWithoutWalletAdapter() public {
        address holder=address(wallet);
        Spec memory s;
        s.target=address(resource); s.targetHash=s.target.codehash; s.selector=resource.run.selector;
        s.words=new Word[](2);
        s.words[0]=Word(Source.Units,0); s.words[1]=Word(Source.Beneficiary,0);
        s.supply=3; s.maxUnits=3; s.consumable=true; s.cancelable=true;
        s.backingPerUnit=0.1 ether; s.surplusTo=holder;
        uint256 id=uint256(uint160(m.predictAction(holder,holder,s,m.creationNonce(holder))));
        run(address(m),0.3 ether,abi.encodeCall(m.create,(s,holder)));
        assertEq(m.balanceOf(holder,id),3);
        run(address(m),0,abi.encodeCall(m.ask,(id,3,1 ether,1 ether)));
        uint256 first=m.askOf(id,holder).orderId;
        vm.prank(alice); m.buy{value:1 ether}(id,holder,1,first,0);
        assertEq(p.creditOf(holder),1 ether);
        assertEq(m.askOf(id,holder).orderId,first);
        vm.prank(alice); m.ask(id,1,2 ether,2 ether);
        uint256 other=m.askOf(id,alice).orderId;
        run(address(m),2 ether,abi.encodeCall(m.buy,(id,alice,1,other,0)));
        assertEq(m.balanceOf(holder,id),3);
        run(address(m),0,abi.encodeCall(m.safeTransferFrom,(holder,alice,id,1,"")));
        run(address(m),0.5 ether,abi.encodeCall(m.bid,(id,1,0.5 ether)));
        uint256 bidId=m.bidOf(id,holder).orderId;
        vm.prank(alice); m.sell(id,holder,1,bidId,0.5 ether,0);
        assertEq(m.balanceOf(holder,id),3); assertEq(m.totalBidEscrow(),0);
        uint256 receipt=m.nextReceiptId();
        run(address(m),0,abi.encodeCall(m.execute,(id,1,holder,0)));
        assertEq(resource.units(),1); assertEq(resource.beneficiary(),holder);
        run(address(m),0,abi.encodeCall(m.claimReceipt,(receipt,holder)));
        assertEq(m.balanceOf(holder,receipt),1);
        run(address(m),0,abi.encodeCall(m.safeTransferFrom,(holder,alice,receipt,1,"")));
        assertEq(m.balanceOf(alice,receipt),1);
        run(address(m),0,abi.encodeCall(m.surrender,(id,2)));
        assertEq(m.totalSupply(id),0); assertEq(address(uint160(id)).balance,0);
        assertEq(p.creditOf(holder),1.3 ether);
        uint256 before=holder.balance;
        run(address(p),0,abi.encodeCall(p.withdraw,(holder,1.3 ether)));
        assertEq(holder.balance,before+1.3 ether);
        assertEq(p.creditOf(holder),0); assertEq(p.creditOf(alice),2.5 ether);
        assertEq(address(p).balance,p.totalCredits());
    }
}
