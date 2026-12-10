// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Test} from "forge-std/Test.sol";
import {IERC1155} from "@openzeppelin/contracts/token/ERC1155/IERC1155.sol";
import {ERC1155Holder} from "@openzeppelin/contracts/token/ERC1155/utils/ERC1155Holder.sol";
import {Market} from "../../contracts/Market.sol";
import {IMarket} from "../../contracts/IMarket.sol";
import {ActionAccount} from "../../contracts/ActionAccount.sol";
import {ActionBase} from "../../contracts/actions/ActionBase.sol";
import {
    AccountState,
    CreateSpec,
    AskParams,
    BuyLimits,
    ExecutionAccess,
    EthRecoveryMode
} from "../../contracts/MarketTypes.sol";
import {ProfiledAction} from "../../contracts/execution/ProfiledAction.sol";
import {SharedActionExecutor} from "../../contracts/execution/SharedActionExecutor.sol";
import {
    ExecutionIdentity,
    ExecutionProfileConfig,
    ExecutionProfileInput
} from "../../contracts/execution/ExecutionProfileTypes.sol";
import {ScopedActionWallet} from "../../examples/market/ScopedActionWallet.sol";
import {ProfiledOperationTarget} from "../../examples/market/ProfiledOperationTarget.sol";
import {MarketDeploy} from "./helpers/MarketDeploy.sol";

contract ProfileRejectEth {
    receive() external payable {
        revert("recipient refuses ETH");
    }
}

contract ProfileDirectCaller is ERC1155Holder {
    function performDirectly(ProfiledOperationTarget target, address account, bytes32 operation, address beneficiary)
        external
        payable
    {
        target.perform{value: msg.value}(account, operation, 1, beneficiary);
    }
}

contract ExecutionProfilesTest is Test {
    Market private market;
    ProfiledAction private profile;
    ProfiledOperationTarget private target;
    ScopedActionWallet private wallet;
    address private issuer;
    address private alice;
    address private bob;
    address private beneficiary;
    bytes32 private constant OPERATION = keccak256("EXPLICIT_OUTPUT");
    uint256 private constant PRICE = 0.1 ether;

    function setUp() public {
        vm.warp(1_000_000);
        issuer = makeAddr("profile issuer");
        alice = makeAddr("profile Alice");
        bob = makeAddr("profile Bob");
        beneficiary = makeAddr("profile beneficiary");
        vm.deal(issuer, 100 ether);
        vm.deal(alice, 100 ether);
        vm.deal(bob, 100 ether);
        vm.deal(address(this), 100 ether);
        market = MarketDeploy.deploy(address(0));
        profile = new ProfiledAction(IMarket(address(market)));
        target = new ProfiledOperationTarget(IMarket(address(market)), address(this));
        wallet = new ScopedActionWallet(IMarket(address(market)), alice);
    }

    function testDedicatedAccountPreservesStableTargetCallerAndExplicitBeneficiary() public {
        ActionAccount account = _create(profile, ExecutionIdentity.Account, alice, true);
        _permit(account, address(account), 1);
        vm.prank(alice);
        account.executeTo{value: PRICE}(beneficiary, _input(7));
        assertEq(target.lastExecutor(), address(account));
        assertEq(target.lastBeneficiary(), beneficiary);
        assertEq(target.lastChoice(), 7);
        assertEq(target.outputCount(OPERATION, beneficiary), 1);
        assertEq(uint256(account.state()), uint256(AccountState.Completed));
        assertEq(account.tokenOwner(), alice);
        assertEq(account.holder(), address(0));
        assertEq(account.payer(), address(0));
        assertEq(account.beneficiary(), address(0));
    }

    function testSharedExecutorKeepsDistinctMarketAccountsAndHolderDecisions() public {
        ActionAccount first = _create(profile, ExecutionIdentity.SharedExecutor, alice, true);
        ActionAccount second = _create(profile, ExecutionIdentity.SharedExecutor, bob, true);
        address executor = address(profile.sharedExecutor());
        _permit(first, executor, 1);
        _permit(second, executor, 1);
        (ExecutionProfileConfig memory config, address resolved) = profile.executionProfile(address(first));
        assertEq(uint256(config.identity), uint256(ExecutionIdentity.SharedExecutor));
        assertEq(resolved, executor);
        assertTrue(address(first) != address(second));
        vm.prank(alice);
        first.executeTo{value: PRICE}(beneficiary, _input(2));
        vm.prank(bob);
        second.executeTo{value: PRICE}(bob, _input(3));
        (uint256 firstCount,) = target.executionState(address(first), OPERATION, executor);
        (uint256 secondCount,) = target.executionState(address(second), OPERATION, executor);
        assertEq(firstCount, 1);
        assertEq(secondCount, 1);
        assertEq(target.outputCount(OPERATION, beneficiary), 1);
        assertEq(target.outputCount(OPERATION, bob), 1);
        assertEq(address(first).balance, 0);
        assertEq(address(second).balance, 0);
    }

    function testHolderWalletRequiresDeliberateAuthorizationAndPreservesIdentity() public {
        ActionAccount account = _create(profile, ExecutionIdentity.HolderWallet, address(wallet), true);
        _permit(account, address(wallet), 1);
        vm.prank(alice);
        vm.expectRevert(ScopedActionWallet.ModuleNotAuthorized.selector);
        wallet.executeAction{value: PRICE}(account, beneficiary, 5);
        _authorize(wallet, alice, true);
        vm.prank(alice);
        wallet.executeAction{value: PRICE}(account, beneficiary, 5);
        assertEq(target.lastExecutor(), address(wallet));
        assertEq(target.lastBeneficiary(), beneficiary);
        assertEq(account.tokenOwner(), address(wallet));
        assertEq(uint256(account.state()), uint256(AccountState.Completed));
        assertEq(address(wallet).balance, 0);
    }

    function testSharedExecutorCapacityRequiresItsOwnAccountGrant() public {
        ActionAccount first = _create(profile, ExecutionIdentity.SharedExecutor, alice, true);
        ActionAccount second = _create(profile, ExecutionIdentity.SharedExecutor, bob, true);
        address executor = address(profile.sharedExecutor());
        _permit(first, executor, 1);
        uint256 bobBefore = bob.balance;
        vm.prank(bob);
        vm.expectRevert(ProfiledOperationTarget.UnavailableOperation.selector);
        second.executeTo{value: PRICE}(beneficiary, _input(2));
        assertEq(bob.balance, bobBefore);
        assertTrue(second.isActive());
        (bool granted, uint256 capacity, uint256 remaining,,) = target.permissions(address(first), OPERATION, executor);
        assertTrue(granted);
        assertEq(capacity, 1);
        assertEq(remaining, 1);
        (granted,,,,) = target.permissions(address(second), OPERATION, executor);
        assertFalse(granted);

        // Separately granting the second account preserves permissionless module creation.
        _permit(second, executor, 1);
        vm.prank(alice);
        first.executeTo{value: PRICE}(beneficiary, _input(2));
        vm.prank(bob);
        second.executeTo{value: PRICE}(beneficiary, _input(2));
        (uint256 firstCount, bytes32 firstReceipt) = target.executionState(address(first), OPERATION, executor);
        (uint256 secondCount, bytes32 secondReceipt) = target.executionState(address(second), OPERATION, executor);
        assertEq(firstCount, 1);
        assertEq(secondCount, 1);
        // Every other receipt field is equal; native account identity keeps them distinct.
        assertTrue(firstReceipt != secondReceipt);
        assertEq(target.outputCount(OPERATION, beneficiary), 2);
    }

    function testTargetGrantCannotBeRevokedRepricedOrReplenished() public {
        ActionAccount account = _create(profile, ExecutionIdentity.Account, alice, false);
        _permit(account, address(account), 2);
        vm.expectRevert(ProfiledOperationTarget.PermissionAlreadyGranted.selector);
        target.grantPermission(address(account), OPERATION, address(account), 0, 0, 0);
        vm.prank(alice);
        account.executeTo{value: PRICE}(beneficiary, _input(1));
        vm.prank(alice);
        account.executeTo{value: PRICE}(beneficiary, _input(1));
        vm.expectRevert(ProfiledOperationTarget.PermissionAlreadyGranted.selector);
        target.grantPermission(address(account), OPERATION, address(account), 3, PRICE, 10);
        vm.prank(alice);
        vm.expectRevert(ProfiledOperationTarget.UnavailableOperation.selector);
        account.executeTo{value: PRICE}(beneficiary, _input(1));
        (bool granted, uint256 capacity, uint256 remaining, uint256 price, uint256 maxChoice) =
            target.permissions(address(account), OPERATION, address(account));
        assertTrue(granted);
        assertEq(capacity, 2);
        assertEq(remaining, 0);
        assertEq(price, PRICE);
        assertEq(maxChoice, 10);
    }

    function testResourceControllerWithdrawsEarnedRevenueWithoutChangingPermission() public {
        ActionAccount account = _create(profile, ExecutionIdentity.Account, alice, false);
        _permit(account, address(account), 1);
        vm.prank(alice);
        account.executeTo{value: PRICE}(beneficiary, _input(1));
        assertEq(address(target).balance, PRICE);
        (uint256 countBefore, bytes32 receiptBefore) =
            target.executionState(address(account), OPERATION, address(account));
        vm.prank(bob);
        vm.expectRevert(ProfiledOperationTarget.NotResourceController.selector);
        target.withdrawRevenue(payable(bob), PRICE);
        assertEq(address(target).balance, PRICE);

        ProfileRejectEth reject = new ProfileRejectEth();
        vm.expectRevert(ProfiledOperationTarget.RevenuePaymentFailed.selector);
        target.withdrawRevenue(payable(address(reject)), PRICE);
        assertEq(address(target).balance, PRICE);

        uint256 recipientBefore = beneficiary.balance;
        target.withdrawRevenue(payable(beneficiary), PRICE);
        assertEq(beneficiary.balance, recipientBefore + PRICE);
        assertEq(address(target).balance, 0);
        (bool granted, uint256 capacity, uint256 remaining, uint256 price, uint256 maxChoice) =
            target.permissions(address(account), OPERATION, address(account));
        assertTrue(granted);
        assertEq(capacity, 1);
        assertEq(remaining, 0);
        assertEq(price, PRICE);
        assertEq(maxChoice, 10);
        (uint256 countAfter, bytes32 receiptAfter) =
            target.executionState(address(account), OPERATION, address(account));
        assertEq(countAfter, countBefore);
        assertEq(receiptAfter, receiptBefore);
        assertEq(target.outputCount(OPERATION, beneficiary), 1);
        vm.prank(alice);
        vm.expectRevert(ProfiledOperationTarget.UnavailableOperation.selector);
        account.executeTo{value: PRICE}(beneficiary, _input(1));
        assertEq(address(target).balance, 0);
    }

    function testGrantedWalletStillRequiresLiveNativeExerciseAtTarget() public {
        ProfileDirectCaller directWallet = new ProfileDirectCaller();
        ActionAccount account = _create(profile, ExecutionIdentity.HolderWallet, address(directWallet), true);
        _permit(account, address(directWallet), 1);
        vm.expectRevert(ProfiledOperationTarget.InvalidContext.selector);
        directWallet.performDirectly{value: PRICE}(target, address(account), OPERATION, beneficiary);
        (,, uint256 remaining,,) = target.permissions(address(account), OPERATION, address(directWallet));
        assertEq(remaining, 1);
        assertTrue(account.isActive());
        assertEq(target.outputCount(OPERATION, beneficiary), 0);
    }

    function testWalletCapacityAlsoBelongsToOneNativeAccount() public {
        ActionAccount first = _create(profile, ExecutionIdentity.HolderWallet, address(wallet), true);
        ActionAccount second = _create(profile, ExecutionIdentity.HolderWallet, address(wallet), true);
        _authorize(wallet, alice, true);
        _permit(first, address(wallet), 1);
        vm.prank(alice);
        vm.expectRevert(ProfiledOperationTarget.UnavailableOperation.selector);
        wallet.executeAction{value: PRICE}(second, beneficiary, 1);
        (,, uint256 remaining,,) = target.permissions(address(first), OPERATION, address(wallet));
        assertEq(remaining, 1);
        assertTrue(second.isActive());
        vm.prank(alice);
        wallet.executeAction{value: PRICE}(first, beneficiary, 1);
        assertEq(target.lastAccount(), address(first));
        assertEq(target.lastExecutor(), address(wallet));
        assertTrue(second.isActive());
    }

    function testWalletRevocationDisablesFutureCallbacksWithoutMovingThePosition() public {
        ActionAccount account = _create(profile, ExecutionIdentity.HolderWallet, address(wallet), false);
        _permit(account, address(wallet), 2);
        _authorize(wallet, alice, true);
        vm.prank(alice);
        wallet.executeAction{value: PRICE}(account, alice, 1);
        _authorize(wallet, alice, false);
        vm.prank(alice);
        vm.expectRevert(ScopedActionWallet.ModuleNotAuthorized.selector);
        wallet.executeAction{value: PRICE}(account, alice, 2);
        assertEq(account.controller(), address(wallet));
        (uint256 count,) = target.executionState(address(account), OPERATION, address(wallet));
        assertEq(count, 1);
        _authorize(wallet, alice, true);
        vm.prank(alice);
        wallet.executeAction{value: PRICE}(account, alice, 2);
        (count,) = target.executionState(address(account), OPERATION, address(wallet));
        assertEq(count, 2);
    }

    function testTransferInvalidatesOldWalletAuthorityAndDoesNotAuthorizeNewWallet() public {
        ActionAccount account = _create(profile, ExecutionIdentity.HolderWallet, address(wallet), false);
        ScopedActionWallet nextWallet = new ScopedActionWallet(IMarket(address(market)), bob);
        _authorize(wallet, alice, true);
        _permit(account, address(wallet), 2);
        uint256 oldEpoch = account.ownershipEpoch();
        uint256 tokenId = account.tokenId();
        vm.prank(alice);
        wallet.transferPosition(address(nextWallet), tokenId);
        assertGt(account.ownershipEpoch(), oldEpoch);
        vm.prank(alice);
        vm.expectRevert(ScopedActionWallet.InvalidAccount.selector);
        wallet.executeAction{value: PRICE}(account, alice, 1);
        vm.prank(bob);
        vm.expectRevert(ScopedActionWallet.ModuleNotAuthorized.selector);
        nextWallet.executeAction{value: PRICE}(account, bob, 1);
        _authorize(nextWallet, bob, true);
        vm.prank(bob);
        vm.expectRevert(ProfiledOperationTarget.UnavailableOperation.selector);
        nextWallet.executeAction{value: PRICE}(account, beneficiary, 1);
        _permit(account, address(nextWallet), 2);
        vm.prank(bob);
        nextWallet.executeAction{value: PRICE}(account, beneficiary, 1);
        assertEq(target.lastExecutor(), address(nextWallet));
        assertEq(target.lastBeneficiary(), beneficiary);
    }

    function testTransferApprovalDoesNotDirectlyAuthorizeExecution() public {
        ActionAccount account = _create(profile, ExecutionIdentity.Account, alice, true);
        _permit(account, address(account), 1);
        vm.prank(alice);
        IERC1155(address(market)).setApprovalForAll(bob, true);
        vm.prank(bob);
        vm.expectRevert(ActionAccount.Unauthorized.selector);
        account.executeTo{value: PRICE}(bob, _input(9));
        assertEq(account.controller(), alice);
        (uint256 count,) = target.executionState(address(account), OPERATION, address(account));
        assertEq(count, 0);
    }

    function testWalletOwnerAloneChoosesBeneficiary() public {
        ActionAccount account = _create(profile, ExecutionIdentity.HolderWallet, address(wallet), true);
        _authorize(wallet, alice, true);
        _permit(account, address(wallet), 1);
        vm.prank(bob);
        vm.expectRevert(ScopedActionWallet.NotOwner.selector);
        wallet.executeAction{value: PRICE}(account, bob, 1);
        vm.prank(alice);
        wallet.executeAction{value: PRICE}(account, beneficiary, 1);
        assertEq(target.outputCount(OPERATION, bob), 0);
        assertEq(target.outputCount(OPERATION, beneficiary), 1);
    }

    function testSharedExecutorRejectsCallsWithoutAuthenticatedAccountContext() public {
        SharedActionExecutor executor = profile.sharedExecutor();
        vm.prank(alice);
        vm.expectRevert(SharedActionExecutor.NotAuthorized.selector);
        executor.performMarketOperation{value: PRICE}(1);
        vm.prank(alice);
        vm.expectRevert(ScopedActionWallet.InvalidOperation.selector);
        wallet.performMarketOperation{value: PRICE}(1);
    }

    function testTargetFailureRollsBackPurchaseCreditsOwnershipAndValue() public {
        ActionAccount account = _create(profile, ExecutionIdentity.HolderWallet, issuer, true);
        _authorize(wallet, alice, true);
        // The target has no wallet capacity. A successful purchase must also roll back.
        vm.prank(issuer);
        account.setAsk(AskParams(1 ether, 0, 1 ether, ""));
        (,, bytes32 beforeOffer) = account.offer();
        uint256 aliceBefore = alice.balance;
        vm.prank(alice);
        vm.expectRevert(ProfiledOperationTarget.UnavailableOperation.selector);
        wallet.buyAndExecuteAction{value: 1 ether + PRICE}(
            account, BuyLimits(beforeOffer, 1 ether, 0), PRICE, beneficiary, 1
        );
        assertEq(account.controller(), issuer);
        assertEq(account.totalCredits(), 0);
        assertEq(account.creditOf(issuer), 0);
        assertEq(address(account).balance, 0);
        assertEq(alice.balance, aliceBefore);
        (,, bytes32 afterOffer) = account.offer();
        assertEq(afterOffer, beforeOffer);
    }

    function testNativeWalletBuyAndExecuteSeparatesPriceExerciseAndRefund() public {
        ActionAccount account = _create(profile, ExecutionIdentity.HolderWallet, issuer, true);
        _authorize(wallet, alice, true);
        _permit(account, address(wallet), 1);
        vm.prank(issuer);
        account.setAsk(AskParams(1 ether, 0, 1 ether, ""));
        (,, bytes32 offerHash) = account.offer();
        vm.prank(alice);
        wallet.buyAndExecuteAction{value: 1.3 ether}(account, BuyLimits(offerHash, 1 ether, 0), PRICE, beneficiary, 4);
        assertEq(account.creditOf(issuer), 1 ether);
        assertEq(account.creditOf(address(wallet)), 0.2 ether);
        assertEq(account.totalCredits(), 1.2 ether);
        assertEq(address(account).balance, 1.2 ether);
        assertEq(address(target).balance, PRICE);
        assertEq(account.tokenOwner(), address(wallet));
        assertEq(target.lastExecutor(), address(wallet));
        assertEq(target.lastBeneficiary(), beneficiary);
        uint256 aliceBefore = alice.balance;
        vm.prank(alice);
        wallet.withdrawAccountCredit(account, alice);
        assertEq(alice.balance, aliceBefore + 0.2 ether);
        assertEq(account.creditOf(address(wallet)), 0);
        assertEq(account.creditOf(issuer), 1 ether);
    }

    function testPermissionlessIndependentModuleDeploymentAndActivation() public {
        vm.prank(bob);
        ProfiledAction independent = new ProfiledAction(IMarket(address(market)));
        ActionAccount account = _create(independent, ExecutionIdentity.Account, bob, true);
        _permit(account, address(account), 1);
        vm.prank(bob);
        account.executeTo{value: PRICE}(beneficiary, _input(1));
        assertTrue(market.isAccount(address(account)));
        assertEq(account.module(), address(independent));
        assertEq(uint256(account.state()), uint256(AccountState.Completed));
    }

    function testHolderWalletProfileCannotTreatAnEOAAsAWallet() public {
        ActionAccount account = _create(profile, ExecutionIdentity.HolderWallet, alice, true);
        vm.prank(alice);
        vm.expectRevert(ProfiledAction.UnsupportedWallet.selector);
        account.executeTo{value: PRICE}(beneficiary, _input(1));
        assertEq(uint256(account.state()), uint256(AccountState.Active));
    }

    function testProfileRejectsPublicExecutionPolicyAndExcessExerciseFunding() public {
        CreateSpec memory spec = _spec(profile, ExecutionIdentity.Account, true);
        spec.executionAccess = ExecutionAccess.ModuleControlled;
        vm.prank(issuer);
        vm.expectRevert(ActionBase.InvalidPolicy.selector);
        market.create(spec, alice);
        ActionAccount account = _create(profile, ExecutionIdentity.Account, alice, true);
        _permit(account, address(account), 1);
        vm.prank(alice);
        vm.expectRevert(ProfiledAction.UnexpectedValue.selector);
        account.executeTo{value: PRICE + 1}(beneficiary, _input(1));
    }

    function testWalletRetainsFrozenResidualRecoveryAfterReceiptTransfer() public {
        ActionAccount account = _create(profile, ExecutionIdentity.HolderWallet, address(wallet), true);
        _authorize(wallet, alice, true);
        _permit(account, address(wallet), 1);
        (bool funded,) = address(account).call{value: 2 ether}("");
        assertTrue(funded);
        vm.prank(alice);
        wallet.executeAction{value: PRICE}(account, beneficiary, 2);
        assertEq(account.resolvedEthRecoveryBeneficiary(), address(wallet));
        uint256 id = account.tokenId();
        vm.prank(alice);
        wallet.transferPosition(bob, id);
        assertEq(account.tokenOwner(), bob);
        vm.prank(bob);
        vm.expectRevert(ScopedActionWallet.NotOwner.selector);
        wallet.withdrawAccountUnallocated(account, bob, 2 ether);
        ProfileRejectEth reject = new ProfileRejectEth();
        vm.prank(alice);
        vm.expectRevert();
        wallet.withdrawAccountUnallocated(account, address(reject), 2 ether);
        assertEq(address(account).balance, 2 ether);
        assertEq(account.resolvedEthRecoveryBeneficiary(), address(wallet));
        uint256 before = alice.balance;
        vm.prank(alice);
        wallet.withdrawAccountUnallocated(account, alice, 2 ether);
        assertEq(alice.balance, before + 2 ether);
        assertEq(address(account).balance, 0);
        assertEq(account.tokenOwner(), bob);
        vm.prank(alice);
        wallet.releaseAccount(account, "");
    }

    function testWalletCanCancelAndRecoverWithoutGrantingArbitraryExecution() public {
        ActionAccount account = _create(profile, ExecutionIdentity.HolderWallet, address(wallet), false);
        (bool funded,) = address(account).call{value: 1 ether}("");
        assertTrue(funded);
        vm.prank(bob);
        vm.expectRevert(ScopedActionWallet.NotOwner.selector);
        wallet.cancelAccount(account);
        vm.prank(alice);
        wallet.cancelAccount(account);
        assertEq(uint256(account.state()), uint256(AccountState.Canceled));
        assertEq(account.resolvedEthRecoveryBeneficiary(), address(wallet));
        assertEq(account.tokenOwner(), address(0));
        uint256 before = beneficiary.balance;
        vm.prank(alice);
        wallet.withdrawAccountUnallocated(account, beneficiary, 1 ether);
        assertEq(beneficiary.balance, before + 1 ether);
        vm.prank(alice);
        wallet.releaseAccount(account, "");
    }

    function _create(ProfiledAction module, ExecutionIdentity identity, address owner, bool complete)
        private
        returns (ActionAccount account)
    {
        vm.prank(issuer);
        return market.create(_spec(module, identity, complete), owner);
    }

    function _spec(ProfiledAction module, ExecutionIdentity identity, bool complete)
        private
        view
        returns (CreateSpec memory)
    {
        ExecutionProfileConfig memory config =
            ExecutionProfileConfig(identity, address(target), OPERATION, PRICE, 10, complete);
        return CreateSpec({
            module: address(module),
            deadline: 0,
            executionAccess: ExecutionAccess.OwnerOnly,
            holderMayCancel: true,
            ethRecoveryMode: EthRecoveryMode.HolderAtClose,
            fixedEthRecoveryBeneficiary: address(0),
            config: abi.encode(config)
        });
    }

    function _permit(ActionAccount account, address executor, uint256 capacity) private {
        target.grantPermission(address(account), OPERATION, executor, capacity, PRICE, 10);
    }

    function _authorize(ScopedActionWallet targetWallet, address owner, bool authorized) private {
        vm.prank(owner);
        targetWallet.setModuleAuthorization(address(profile), authorized);
    }

    function _input(uint256 choice) private pure returns (bytes memory) {
        return abi.encode(ExecutionProfileInput(choice));
    }
}
