// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;
import {Test} from "forge-std/Test.sol";
import {Payments} from "../../contracts/Payments.sol";

contract SymbolicRecipient {
    Payments immutable vault;
    bool immutable reject;
    uint256 public received;
    constructor(Payments p,bool reject_) { vault=p;reject=reject_; }
    receive() external payable {
        received+=msg.value;
        if(reject) revert("recipient rejects");
    }
}
contract SymbolicNestedRecipient {
    Payments immutable vault;
    address immutable output;
    bool private inCallback;
    bool immutable reject;
    uint256 private amount;
    constructor(Payments p,address output_,bool reject_) {vault=p;output=output_;reject=reject_;}
    function collect(uint256 outer,uint256 inner) external {
        amount=inner;
        vault.withdraw(address(this),outer);
    }
    receive() external payable {
        if(!inCallback){
            inCallback=true;
            vault.withdraw(output,amount);
            inCallback=false;
        }
        if(reject) revert("recipient rejects");
    }
}

/// @notice Bounded symbolic obligations against the actual Payments implementation.
/// No copies of its accounting functions, no external chain or real assets.
/// Concrete fixture identities and symbolic uint96 amounts. For arbitrary-length
/// sequences and arbitrary receiver code, retain the separate inductive model,
/// stateful tests and independent review. The tests assert positive success paths
/// explicitly so an unexpected revert is not treated as a successful proof.
contract PaymentsSymbolicTest is Test {
    Payments p;
    SymbolicRecipient acceptor;
    SymbolicRecipient rejector;
    SymbolicNestedRecipient nested;
    SymbolicNestedRecipient nestedReject;
    address constant A=address(0xA11CE);
    address constant B=address(0xB0B);
    address constant OUT=address(0xC0FFEE);
    function setUp() public {
        p=new Payments();
        acceptor=new SymbolicRecipient(p,false);
        rejector=new SymbolicRecipient(p,true);
        nested=new SymbolicNestedRecipient(p,OUT,false);
        nestedReject=new SymbolicNestedRecipient(p,OUT,true);
        vm.deal(address(this),type(uint128).max);
    }
    function deposit(address recipient,uint256 amount) private {
        (bool ok,)=address(p).call{value:amount}(abi.encodeCall(p.depositFor,(recipient)));
        assert(ok);
    }
    function withdraw(address owner,address recipient,uint256 amount) private returns(bool ok) {
        vm.prank(owner);
        (ok,)=address(p).call(abi.encodeCall(p.withdraw,(recipient,amount)));
    }
    function check_DepositExactAndIsolated(uint96 a,uint96 b,uint96 c) public {
        deposit(A,a);deposit(B,b);deposit(A,c);
        assert(p.creditOf(A)==uint256(a)+c);
        assert(p.creditOf(B)==b);
        assert(p.totalCredits()==uint256(a)+b+c);
        assert(address(p).balance==p.totalCredits());
    }
    function check_WithdrawalExactAndIsolated(uint96 a,uint96 b,uint96 amount) public {
        vm.assume(amount<=a);
        deposit(A,a);deposit(B,b);
        uint256 before_=OUT.balance;
        assert(withdraw(A,OUT,amount));
        assert(p.creditOf(A)==uint256(a)-amount);
        assert(p.creditOf(B)==b);
        assert(p.totalCredits()==uint256(a)+b-amount);
        assert(address(p).balance==p.totalCredits());
        assert(OUT.balance==before_+amount);
    }
    function check_InsufficientCreditLeavesOtherCreditIntact(uint96 a,uint96 b,uint96 amount) public {
        vm.assume(amount>a);
        deposit(A,a);deposit(B,b);
        assert(!withdraw(A,OUT,amount));
        assert(p.creditOf(A)==a);
        assert(p.creditOf(B)==b);
        assert(p.totalCredits()==uint256(a)+b);
        assert(address(p).balance==p.totalCredits());
    }
    function check_RecipientRejectionRollsBack(uint96 a,uint96 b,uint96 amount) public {
        vm.assume(amount>0 && amount<=a);
        deposit(A,a);deposit(B,b);
        assert(!withdraw(A,address(rejector),amount));
        assert(rejector.received()==0);
        assert(p.creditOf(A)==a);
        assert(p.creditOf(B)==b);
        assert(p.totalCredits()==uint256(a)+b);
        assert(address(p).balance==p.totalCredits());
    }
    function check_ContractRecipientExact(uint96 a,uint96 b,uint96 amount) public {
        vm.assume(amount<=a);
        deposit(A,a);deposit(B,b);
        assert(withdraw(A,address(acceptor),amount));
        assert(acceptor.received()==amount);
        assert(p.creditOf(A)==uint256(a)-amount);
        assert(p.creditOf(B)==b);
        assert(address(p).balance==p.totalCredits());
        assert(p.totalCredits()==uint256(a)+b-amount);
    }
    // Parameterize the initial credit as the two withdrawals plus a free
    // remainder. This covers the earlier admissible domain without asking the
    // solver to recover a symbolic subtraction from a sum inequality.
    function check_NestedOwnWithdrawalConservesCredits(uint96 remaining,uint96 b,uint96 outer,uint96 inner) public {
        vm.assume(outer>0);
        deposit(address(nested),uint256(outer)+inner+remaining);deposit(B,b);
        (bool ok,)=address(nested).call(abi.encodeCall(nested.collect,(outer,inner)));
        assert(ok);
        assert(p.creditOf(address(nested))==remaining);
        assert(p.creditOf(B)==b);
        assert(p.totalCredits()==uint256(remaining)+b);
        assert(address(p).balance==p.totalCredits());
    }
    function check_NestedOwnWithdrawalDeliversExactETH(uint96 remaining,uint96 b,uint96 outer,uint96 inner) public {
        vm.assume(outer>0);
        deposit(address(nested),uint256(outer)+inner+remaining);deposit(B,b);
        uint256 receiverBefore=address(nested).balance;
        uint256 outputBefore=OUT.balance;
        (bool ok,)=address(nested).call(abi.encodeCall(nested.collect,(outer,inner)));
        assert(ok);
        assert(address(nested).balance==receiverBefore+outer);
        assert(OUT.balance==outputBefore+inner);
    }
    function check_NestedRejectionRollsBackWholeWithdrawal(uint96 a,uint96 b,uint96 outer,uint96 inner) public {
        vm.assume(outer>0 && uint256(outer)+inner<=a);
        deposit(address(nestedReject),a);deposit(B,b);
        uint256 before_=OUT.balance;
        (bool ok,)=address(nestedReject).call(abi.encodeCall(nestedReject.collect,(outer,inner)));
        assert(!ok);
        assert(p.creditOf(address(nestedReject))==a);
        assert(p.creditOf(B)==b);
        assert(p.totalCredits()==uint256(a)+b);
        assert(address(p).balance==p.totalCredits());
        assert(OUT.balance==before_);
    }
    function check_InvalidRecipientsCannotChangeLiabilities(uint96 amount,uint8 selector) public {
        vm.assume(selector<3);
        address recipient=selector==0?address(0):selector==1?address(p):address(this);
        (bool ok,)=address(p).call{value:amount}(abi.encodeCall(p.depositFor,(recipient)));
        assert(!ok);assert(p.totalCredits()==0);assert(address(p).balance==0);
    }
    // Same scenarios also execute in Forge with concrete randomized inputs.
    function testFuzz_ActualPaymentsTransitions(uint96 a,uint96 b,uint96 c) public {
        check_DepositExactAndIsolated(a,b,c);
    }
}
