// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {CoreBase} from "./helpers/CoreFixtures.sol";
import {ActionAccount} from "../../contracts/ActionAccount.sol";
import {IMarket} from "../../contracts/IMarket.sol";
import {ActionBase} from "../../contracts/actions/ActionBase.sol";
import {ReservedAction} from "../../contracts/actions/ReservedAction.sol";
import {IReservedActionTarget} from "../../contracts/reservations/IReservedActionTarget.sol";
import {ReservedActionTarget} from "../../contracts/reservations/ReservedActionTarget.sol";
import {ReservedSwitchboard} from "../../examples/market/ReservedSwitchboard.sol";
import {
    AccountState,
    AskParams,
    BuyLimits,
    CreateSpec,
    EthRecoveryMode,
    ExecutionAccess,
    OwnershipQuote
} from "../../contracts/MarketTypes.sol";

/// @dev An ordinary payable target routes the reserved payment to an explicit beneficiary.
/// This fixture demonstrates that the helper's admission policy is target-specific.
contract PaidReservationTarget is ReservedActionTarget {
    address public immutable owner;
    address public immutable operator;
    address payable public immutable paymentRecipient;
    bool public performed;

    constructor(address owner_, address operator_, address payable paymentRecipient_) {
        owner = owner_;
        operator = operator_;
        paymentRecipient = paymentRecipient_;
    }

    function _authorizeReservation(address owner_, address caller, bytes calldata operation, uint256 value)
        internal
        view
        override
        returns (bytes32)
    {
        require(owner_ == owner && caller == operator, "resource authority");
        require(keccak256(operation) == keccak256(abi.encode(true)), "operation");
        require(value == 0.02 ether, "target payment");
        return keccak256("paid reservation");
    }

    function _perform(bytes calldata, bytes calldata input) internal override returns (bytes memory) {
        require(input.length == 0, "input");
        performed = true;
        (bool paid,) = paymentRecipient.call{value: msg.value}("");
        require(paid, "payment");
        return abi.encode(true);
    }
}

contract ReservationSaleTest is CoreBase {
    bytes32 private constant RESOURCE = keccak256("quoted configuration");
    uint64 private constant DEADLINE = 1_000_100;
    ReservedAction private reservationModule;
    ReservedSwitchboard private target;

    function setUp() public override {
        super.setUp();
        reservationModule = new ReservedAction(IMarket(address(market)));
        target = new ReservedSwitchboard();
        vm.startPrank(issuer);
        target.createResource(RESOURCE, false);
        target.setOperator(address(reservationModule), true);
        vm.stopPrank();
    }

    function testOwnershipQuoteAndPurchaseRequireMatchingCurrentGrant() public {
        ActionAccount account = _listed();
        OwnershipQuote memory quote = account.quoteOwnershipSale(buyer);
        assertTrue(quote.available);
        assertEq(quote.seller, issuer);
        assertEq(quote.price, 0.1 ether);
        assertEq(quote.sellerProceeds, 0.1 ether);
        assertEq(quote.payouts.length, 0);
        vm.prank(buyer);
        account.buy{value: 0.1 ether}(BuyLimits(quote.offerHash, 0.1 ether, 0));
        assertEq(account.tokenOwner(), buyer);
        assertEq(account.creditOf(issuer), 0.1 ether);
        assertEq(account.availableCapital(), 0);
        assertTrue(target.isReservationLive(address(account)));
        assertFalse(target.enabled(RESOURCE));

        vm.prank(buyer);
        account.execute{value: 0.05 ether}("");
        assertTrue(target.enabled(RESOURCE));
        assertEq(account.creditOf(issuer), 0.15 ether);
        assertEq(address(target).balance, 0);
        assertEq(uint256(account.state()), uint256(AccountState.Completed));
    }

    function testSalePolicyAuthenticatesAccountModuleAndSeller() public {
        ActionAccount account = _listed();
        vm.expectRevert(ActionBase.NotAuthorized.selector);
        reservationModule.ownershipSalePayouts(address(account), other, buyer, 0.1 ether, "");
        vm.expectRevert(ActionBase.NotAuthorized.selector);
        reservationModule.ownershipSalePayouts(other, issuer, buyer, 0.1 ether, "");
        ReservedAction anotherModule = new ReservedAction(IMarket(address(market)));
        vm.expectRevert(ActionBase.NotAuthorized.selector);
        anotherModule.ownershipSalePayouts(address(account), issuer, buyer, 0.1 ether, "");
        assertEq(account.tokenOwner(), issuer);
        assertEq(account.totalCredits(), 0);
    }

    function testOwnershipSaleRejectsMismatchedUnreadableAndTerminalGrantReports() public {
        ActionAccount account = _listed();
        bytes32 operationHash = keccak256(abi.encode(RESOURCE, true));
        IReservedActionTarget.ReservationState reserved = IReservedActionTarget.ReservationState.Reserved;
        bytes[] memory reports = new bytes[](7);
        reports[0] = abi.encode(bytes32(0), DEADLINE, uint256(0), reserved);
        reports[1] = abi.encode(operationHash, DEADLINE + 1, uint256(0), reserved);
        reports[2] = abi.encode(operationHash, DEADLINE, uint256(1), reserved);
        reports[3] = abi.encode(operationHash, DEADLINE, uint256(0), IReservedActionTarget.ReservationState.None);
        reports[4] = abi.encode(operationHash, DEADLINE, uint256(0), IReservedActionTarget.ReservationState.Consumed);
        reports[5] = abi.encode(operationHash, DEADLINE, uint256(0), IReservedActionTarget.ReservationState.Released);
        reports[6] = hex"00";
        bytes memory read = abi.encodeCall(IReservedActionTarget.reservationOf, (address(account)));
        for (uint256 i; i < reports.length; ++i) {
            // Model observations at the module boundary without changing the genuine grant.
            vm.mockCall(address(target), read, reports[i]);
            _assertSaleUnavailable(account);
            vm.clearMockedCalls();
        }
        assertTrue(account.quoteOwnershipSale(buyer).available);
        assertTrue(target.isReservationLive(address(account)));
    }

    function testOwnershipSaleRejectsFailedGrantRead() public {
        ActionAccount account = _listed();
        vm.mockCallRevert(
            address(target), abi.encodeCall(IReservedActionTarget.reservationOf, (address(account))), hex"00"
        );
        _assertSaleUnavailable(account);
        vm.clearMockedCalls();
        assertTrue(account.quoteOwnershipSale(buyer).available);
    }

    function testOwnershipSaleChecksRecordedTargetCode() public {
        ActionAccount account = _listed();
        vm.mockCall(address(account), abi.encodeWithSignature("activationTerms()"), abi.encode(abi.encode(bytes32(0))));
        _assertSaleUnavailable(account);
        vm.clearMockedCalls();
        assertTrue(account.quoteOwnershipSale(buyer).available);
    }

    function testGenericReservationRetainsPayableTargetSupport() public {
        PaidReservationTarget paidTarget =
            new PaidReservationTarget(issuer, address(reservationModule), payable(beneficiary));
        ReservedAction.Config memory config =
            ReservedAction.Config(paidTarget, abi.encode(true), 0.05 ether, 0.02 ether);
        vm.prank(issuer);
        ActionAccount account = market.create(_reservationSpec(config), issuer);
        uint256 recipientBefore = beneficiary.balance;
        vm.prank(issuer);
        account.execute{value: 0.05 ether}("");
        assertTrue(paidTarget.performed());
        assertEq(beneficiary.balance, recipientBefore + 0.02 ether);
        assertEq(address(paidTarget).balance, 0);
        assertEq(account.creditOf(issuer), 0.03 ether);
        assertEq(account.totalCredits(), 0.03 ether);
        assertEq(account.availableCapital(), 0);
        assertEq(uint256(account.state()), uint256(AccountState.Completed));
    }

    function _listed() private returns (ActionAccount account) {
        ReservedAction.Config memory config = ReservedAction.Config(target, abi.encode(RESOURCE, true), 0.05 ether, 0);
        vm.prank(issuer);
        return market.createAndList(_reservationSpec(config), issuer, AskParams(0.1 ether, 0, 0.1 ether, ""));
    }

    function _reservationSpec(ReservedAction.Config memory config) private view returns (CreateSpec memory) {
        return CreateSpec({
            module: address(reservationModule),
            deadline: DEADLINE,
            executionAccess: ExecutionAccess.OwnerOnly,
            holderMayCancel: true,
            ethRecoveryMode: EthRecoveryMode.HolderAtClose,
            fixedEthRecoveryBeneficiary: address(0),
            config: abi.encode(config)
        });
    }

    function _assertSaleUnavailable(ActionAccount account) private {
        (,, bytes32 offerHash) = account.offer();
        uint256 buyerBefore = buyer.balance;
        vm.expectRevert(ActionAccount.SalePolicyUnavailable.selector);
        account.quoteOwnershipSale(buyer);
        vm.prank(buyer);
        vm.expectRevert(ActionAccount.SalePolicyUnavailable.selector);
        account.buy{value: 0.1 ether}(BuyLimits(offerHash, 0.1 ether, 0));
        assertEq(account.tokenOwner(), issuer);
        assertEq(account.totalCredits(), 0);
        assertEq(address(account).balance, 0);
        assertEq(buyer.balance, buyerBefore);
        (,, bytes32 currentHash) = account.offer();
        assertEq(currentHash, offerHash);
    }
}
