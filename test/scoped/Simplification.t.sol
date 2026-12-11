// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;
import {Test} from "forge-std/Test.sol";
import {Clones} from "@openzeppelin/contracts/proxy/Clones.sol";
import {ERC1155Holder} from "@openzeppelin/contracts/token/ERC1155/utils/ERC1155Holder.sol";
import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {ERC2981} from "@openzeppelin/contracts/token/common/ERC2981.sol";
import {ScopedMarket} from "../../contracts/scoped/ScopedMarket.sol";
import {Action} from "../../contracts/scoped/Action.sol";
import {FeePolicy} from "../../contracts/scoped/FeePolicy.sol";
import {NFTPolicy} from "../../contracts/scoped/NFTPolicy.sol";
import {NFTListings} from "../../contracts/scoped/NFTListings.sol";
import {Spec,Word,Source,Context,Payout} from "../../contracts/scoped/Types.sol";

contract ComparisonTarget {
    uint256 public total;
    mapping(uint256 => uint256) public records;
    function run(uint256 q,address,uint256 n) external payable returns(uint256) { total+=q+n; return total; }
    function fixedOp() external { ++total; }
    // A legitimate high-workload operation, only in a local fixture.
    function batchWrite(uint256 n) external {
        for(uint256 i;i<n;++i) records[i]=i+1;
        total+=n;
    }
}
contract ComparisonPolicy {
    function validate(address) external pure returns(bool) { return true; }
    function backed(address) external pure returns(bool) { return true; }
    function verify(address,Context calldata,bytes32) external pure returns(bool) { return true; }
    function royaltyInfo(address,uint256) external pure returns(address,uint256) { return (address(0),0); }
    function payouts(address,uint256,uint256) external pure returns(Payout[2] memory p) { return p; }
}
contract ComparisonNFT is ERC721,ERC2981 {
    constructor(address royalty) ERC721("Comparison","CMP") { _setDefaultRoyalty(royalty,500); }
    function mint(address owner,uint256 id) external { _mint(owner,id); }
    function supportsInterface(bytes4 id) public view override(ERC721,ERC2981) returns(bool) { return super.supportsInterface(id); }
}

// Deliberately ordinary target with no Market-specific interface.
contract OrdinaryResource {
    address public immutable owner;
    address public authorized;
    uint256 public value;
    constructor(address owner_) { owner=owner_; }
    function grant(address account) external { require(msg.sender==owner); authorized=account; }
    function setValue(uint256 next) external { require(msg.sender==authorized); value=next; }
}
contract RefusesETH { receive() external payable { revert("refuses ETH"); } }
contract ScopedSimplificationTest is Test {
    ScopedMarket m;
    ComparisonTarget target;
    address alice=makeAddr("comparison issuer");
    address bob=makeAddr("comparison buyer");
    address royalty=makeAddr("comparison royalty");
    function setUp() public {
        m=new ScopedMarket(address(0)); target=new ComparisonTarget();
        vm.deal(alice,100 ether); vm.deal(bob,100 ether);
    }
    function spec(uint256 q) private view returns(Spec memory s) {
        s.target=address(target); s.targetHash=s.target.codehash; s.selector=target.run.selector;
        s.words=new Word[](3); s.words[0]=Word(Source.Units,0); s.words[1]=Word(Source.Beneficiary,0);
        s.words[2]=Word(Source.Number,0);
        s.maxNumber=100; s.supply=q; s.maxUnits=q; s.consumable=true; s.cancelable=true;
        s.surplusTo=alice; 
    }
    function logGas(string memory name,uint256 start) private { emit log_named_uint(name,start-gasleft()); }
    function testConfigurationProvenanceAndChainCommitment() public {
        Spec memory s=spec(3);
        address predicted=m.predictAction(alice,alice,s,m.creationNonce(alice));
        vm.record();
        vm.prank(alice); uint256 id=m.create(s,alice);
        (,bytes32[] memory writes)=vm.accesses(predicted);
        assertEq(address(uint160(id)),predicted);
        Action a=m.actionOf(id);
        assertEq(keccak256(abi.encode(a.spec())),keccak256(abi.encode(s)));
        assertEq(a.issuer(),alice);
        assertEq(a.commitment(),keccak256(abi.encode(block.chainid,address(m),predicted,alice,s)));
        bytes32 commitment=a.commitment();
        assertEq(writes.length,0,"no per-action configuration writes");
        assertGt(predicted.code.length,45);
        vm.chainId(11155111);
        assertEq(a.commitment(),commitment,"creation chain remains committed");
        bytes32 runtimeHash=predicted.codehash;
        vm.record();
        vm.prank(alice); m.execute(id,1,bob,17);
        (,bytes32[] memory executionWrites)=vm.accesses(predicted);
        assertEq(executionWrites.length,0,"execution does not write configuration storage");
        assertEq(predicted.codehash,runtimeHash);
        assertEq(a.commitment(),commitment);
        assertEq(target.total(),18);
        assertEq(m.totalSupply(id),2);
    }
    function testHighWorkloadAndInsufficientGasAtomicity() public {
        Spec memory s=spec(1);
        s.selector=target.batchWrite.selector;
        s.words=new Word[](1); s.words[0]=Word(Source.Fixed,bytes32(uint256(100)));
        s.maxNumber=0; 
        s.backingPerUnit=1 ether;
        vm.prank(alice); uint256 id=m.create{value:1 ether}(s,alice);
        // In either design an insufficient transaction budget cannot consume a right
        // or release the protected reserve.
        vm.prank(alice); vm.expectRevert();
        m.execute{gas:200_000}(id,1,bob,0);
        assertEq(target.total(),0); assertEq(m.totalSupply(id),1);
        assertEq(address(m.actionOf(id)).balance,1 ether);
        assertEq(m.payments().creditOf(alice),0);

        vm.prank(alice); m.execute{gas:6_000_000}(id,1,bob,0);
        assertEq(target.total(),100); assertEq(m.totalSupply(id),0);
        assertEq(m.payments().creditOf(alice),1 ether);
        assertEq(address(m.actionOf(id)).balance,0);
    }
    // Compare identical, inexpensive target invocations with a fixed call allowance.
    // These are explicit nested EVM call budgets, not estimates of transaction intrinsic gas.
    function testGasAllowanceWithoutPolicy() public {
        Spec memory s=spec(1);
        s.selector=target.fixedOp.selector;
        s.words=new Word[](0); s.maxNumber=0; s.consumable=false;
        
        vm.prank(alice); uint256 id=m.create(s,alice);

        vm.prank(alice); m.execute{gas:250_000}(id,1,bob,0);
        assertEq(target.total(),1);
        assertEq(m.totalSupply(id),1); assertEq(m.balanceOf(alice,id),1);
    }
    function testGasAllowanceWithPolicyRetainsRequiredHeadroom() public {
        ComparisonPolicy p=new ComparisonPolicy();
        Spec memory s=spec(1);
        s.selector=target.fixedOp.selector;
        s.words=new Word[](0); s.maxNumber=0; s.consumable=false;
        
        s.policy=address(p); s.policyHash=s.policy.codehash;
        vm.prank(alice); uint256 id=m.create(s,alice);
        vm.prank(alice); vm.expectRevert(); m.execute{gas:250_000}(id,1,bob,0);
        assertEq(target.total(),0); assertEq(m.totalSupply(id),1);
        vm.prank(alice); m.execute{gas:1_500_000}(id,1,bob,0);
        assertEq(target.total(),1); assertEq(m.balanceOf(alice,id),1);
    }
    function testOrdinaryAuthorizationAndReusableAskPreserved() public {
        OrdinaryResource resource=new OrdinaryResource(alice);
        Spec memory s=spec(1);
        s.target=address(resource); s.targetHash=address(resource).codehash;
        s.selector=resource.setValue.selector;
        s.words=new Word[](1); s.words[0]=Word(Source.Number,0);
        s.consumable=false;
        vm.prank(alice); uint256 id=m.create(s,alice);
        vm.prank(alice); resource.grant(address(uint160(id)));
        vm.prank(alice); m.ask(id,1,1 ether,1 ether);
        uint256 orderId=m.askOf(id,alice).orderId;
        vm.prank(alice); m.execute(id,1,alice,7);
        assertEq(resource.value(),7);
        assertEq(m.askOf(id,alice).orderId,orderId);
        assertEq(m.askOf(id,alice).quantity,1);
        vm.prank(bob); m.buy{value:1 ether}(id,alice,1,orderId,0);
        vm.prank(alice); vm.expectRevert(); m.execute(id,1,alice,9);
        vm.prank(bob); m.execute(id,1,bob,9);
        assertEq(resource.value(),9);
    }

    function testImmutableImplementationAndNoncanonicalCloneHaveNoAuthority() public {
        Spec memory s=spec(1);
        Action implementation=m.implementation();
        vm.expectRevert(); implementation.spec();
        vm.prank(alice); vm.expectRevert(); implementation.validateCreation();
        address outsider=Clones.cloneWithImmutableArgs(address(implementation),abi.encode(alice,block.chainid,s));
        assertFalse(m.isAction(uint256(uint160(outsider))));
        vm.prank(alice); vm.expectRevert(); Action(payable(outsider)).perform(Context(alice,bob,1,0));
        vm.prank(alice); vm.expectRevert(); m.execute(uint256(uint160(outsider)),1,bob,0);
        assertEq(target.total(),0);
    }

    function testInvalidImmutableCreationRollsBackNonceAndBalance() public {
        Spec memory s=spec(1);
        s.minNumber=101; // greater than committed max 100
        uint256 nonce=m.creationNonce(alice);
        address predicted=m.predictAction(alice,alice,s,nonce);
        vm.prank(alice); vm.expectRevert(); m.create(s,alice);
        assertEq(predicted.code.length,0);
        assertFalse(m.isAction(uint256(uint160(predicted))));
        assertEq(m.creationNonce(alice),nonce);
        assertEq(m.totalSupply(uint256(uint160(predicted))),0);
    }

    function testReceiptSupplyIsSingleClaimRecordAndNoBurnPath() public {
        vm.prank(alice); uint256 id=m.create(spec(1),alice);
        vm.prank(alice); uint256 receipt=m.execute(id,1,bob,17);
        (uint256 source,address holder,address beneficiary,uint256 units,bytes32 resultHash)=m.receipts(receipt);
        assertEq(source,id); assertEq(holder,alice); assertEq(beneficiary,bob);
        assertEq(units,1); assertEq(resultHash,keccak256(abi.encode(uint256(18))));
        assertEq(m.totalSupply(receipt),0);
        vm.prank(bob); vm.expectRevert(); m.claimReceipt(receipt,bob);
        vm.prank(alice); m.claimReceipt(receipt,bob);
        vm.prank(bob); m.safeTransferFrom(bob,alice,receipt,1,"");
        vm.prank(alice); vm.expectRevert(); m.claimReceipt(receipt,alice);
        vm.prank(alice); vm.expectRevert(); m.surrender(receipt,1);
        assertEq(m.totalSupply(receipt),1); assertEq(m.balanceOf(alice,receipt),1);
    }

    function testIncomeWithdrawalFailureAndExactAmountPreserveCustody() public {
        FeePolicy f=new FeePolicy(m,alice,bob,100); f.initialize();
        uint256 incomeId=f.incomeId();
        address account=address(uint160(incomeId));
        vm.prank(alice); m.payments().depositFor{value:1 ether}(account);
        RefusesETH refuses=new RefusesETH();
        vm.prank(alice); vm.expectRevert(); m.execute(incomeId,1,address(refuses),0.4 ether);
        assertEq(m.payments().creditOf(account),1 ether);
        assertEq(m.payments().totalCredits(),1 ether);
        assertEq(m.balanceOf(alice,incomeId),1);
        uint256 before=bob.balance;
        vm.prank(alice); m.execute(incomeId,1,bob,0.4 ether);
        assertEq(bob.balance,before+0.4 ether);
        assertEq(m.payments().creditOf(account),0.6 ether);
        assertEq(address(m.payments()).balance,0.6 ether);
        vm.prank(alice); vm.expectRevert(); m.execute(incomeId,1,bob,0.7 ether);
        assertEq(m.payments().creditOf(account),0.6 ether);
    }

    function testBenchSimple() public {
        Spec memory s=spec(1);
        s.selector=target.fixedOp.selector; s.words=new Word[](0); s.maxNumber=0; s.consumable=false;
        vm.prank(alice);
        uint256 g=gasleft(); uint256 id=m.create(s,alice); logGas("BENCH simple.create",g);
        Action a=m.actionOf(id);
        emit log_named_uint("BENCH simple.cloneBytes",address(a).code.length);
        g=gasleft(); a.spec(); logGas("BENCH simple.spec",g);
        vm.prank(alice); g=gasleft(); m.ask(id,1,1 ether,1 ether); logGas("BENCH simple.ask",g);
        uint256 rev=m.askOf(id,alice).orderId;
        g=gasleft(); m.quoteBuy(id,alice,bob,1); logGas("BENCH simple.quote",g);
        vm.prank(bob); g=gasleft(); m.buy{value:1 ether}(id,alice,1,rev,0); logGas("BENCH simple.buy",g);
        vm.prank(bob); g=gasleft(); m.execute(id,1,bob,0); logGas("BENCH simple.execute",g);
        vm.prank(bob); g=gasleft(); m.execute(id,1,bob,0); logGas("BENCH simple.executeAgain",g);
        assertEq(target.total(),2); assertEq(m.balanceOf(bob,id),1);
    }
    function testBenchQuantity() public {
        Spec memory s=spec(100); s.backingPerUnit=0.1 ether; s.backingSpentPerUnit=0.08 ether; s.valuePerUnit=0.09 ether;
        vm.prank(alice); uint256 g=gasleft(); uint256 id=m.createAndAsk{value:10 ether}(s,alice,0.2 ether,0.2 ether);
        logGas("BENCH quantity.createAndAsk",g);
        Action a=m.actionOf(id); emit log_named_uint("BENCH quantity.cloneBytes",address(a).code.length);
        uint256 rev=m.askOf(id,alice).orderId;
        vm.prank(bob); g=gasleft();
        uint256 receipt=m.buyAndExecute{value:0.63 ether}(id,alice,3,rev,0,3,bob,5);
        // 0.6 gross + 0.03 exact caller funding = 0.63 ETH.
        logGas("BENCH quantity.buyAndExecute",g);
        vm.prank(bob); g=gasleft(); m.claimReceipt(receipt,bob); logGas("BENCH quantity.claimReceipt",g);
        vm.prank(alice); g=gasleft(); m.surrender(id,97); logGas("BENCH quantity.cancel",g);
        assertEq(m.totalSupply(id),0); assertEq(address(a).balance,0);
    }
    function testBenchNFT() public {
        FeePolicy f=new FeePolicy(m,alice,bob,100); f.initialize();
        NFTPolicy policy=new NFTPolicy(m,f); NFTListings helper=new NFTListings(policy);
        ComparisonNFT nft=new ComparisonNFT(royalty); nft.mint(alice,1);
        vm.prank(alice); nft.approve(address(helper),1);
        vm.prank(alice); uint256 g=gasleft(); uint256 id=helper.list(nft,1,100,1 ether,0.94 ether);
        logGas("BENCH nft.list",g);
        emit log_named_uint("BENCH nft.cloneBytes",address(uint160(id)).code.length);
        g=gasleft(); assertEq(policy.actionForToken(address(nft),1),id); logGas("BENCH nft.discovery",g);
        uint256 rev=m.askOf(id,alice).orderId;
        g=gasleft(); m.quoteBuy(id,alice,bob,1); logGas("BENCH nft.quote",g);
        vm.prank(bob); g=gasleft(); m.buyAndExecute{value:1 ether}(id,alice,1,rev,0,1,bob,0); logGas("BENCH nft.buyAndExecute",g);
        assertEq(nft.ownerOf(1),bob);
        assertEq(m.payments().creditOf(alice),0.94 ether);
        assertEq(m.payments().creditOf(royalty),0.05 ether);
    }
    function testBenchMaxConfiguration() public {
        ComparisonPolicy p=new ComparisonPolicy();
        Spec memory s=spec(1);
        s.words=new Word[](8);
        s.words[0]=Word(Source.Units,0); s.words[1]=Word(Source.Beneficiary,0); s.words[2]=Word(Source.Number,0);
        for(uint256 i=3;i<8;++i) s.words[i]=Word(Source.Fixed,bytes32(i));
        s.policy=address(p); s.policyHash=address(p).codehash; s.policyConfig=new bytes(512);
        for(uint256 i;i<512;++i) s.policyConfig[i]=bytes1(uint8(i%255+1));
        vm.prank(alice); uint256 g=gasleft(); uint256 id=m.create(s,alice); logGas("BENCH max.create",g);
        Action a=m.actionOf(id); emit log_named_uint("BENCH max.cloneBytes",address(a).code.length);
        g=gasleft(); Spec memory actual=a.spec(); logGas("BENCH max.spec",g);
        assertEq(keccak256(abi.encode(actual)),keccak256(abi.encode(s)));
        g=gasleft(); a.requireBacked(); logGas("BENCH max.backed",g);
    }
}
