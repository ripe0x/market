// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Test} from "forge-std/Test.sol";
import {ERC1155Holder} from "@openzeppelin/contracts/token/ERC1155/utils/ERC1155Holder.sol";
import {Market} from "../../contracts/Market.sol";
import {SeriesAccount} from "../../contracts/SeriesAccount.sol";
import {ISeriesMarket} from "../../contracts/ISeriesMarket.sol";
import {AccountState, AccountPhase, ExecutionAccess} from "../../contracts/MarketTypes.sol";
import {
    UsageMode,
    SeriesSpec,
    SeriesAskParams,
    SeriesOffer,
    SeriesBuyLimits,
    SeriesQuote
} from "../../contracts/SeriesTypes.sol";
import {MarketDeploy} from "./helpers/MarketDeploy.sol";
import {SeriesProbe, SeriesCounter} from "./helpers/SeriesFixtures.sol";

contract SeriesReceiptReceiver is ERC1155Holder {
    bool public rejectReceipts;

    function reject(bool value) external {
        rejectReceipts = value;
    }

    function use(SeriesAccount a, uint256 amount) external {
        a.execute(address(this), amount, address(this), "");
    }

    function onERC1155Received(address operator, address from, uint256 id, uint256 value, bytes memory data)
        public
        override
        returns (bytes4)
    {
        require(!rejectReceipts || id <= type(uint160).max, "receipt rejected");
        return super.onERC1155Received(operator, from, id, value, data);
    }
}

contract SeriesCoreTest is Test {
    Market internal market;
    SeriesProbe internal probe;
    SeriesCounter internal target;
    address internal issuer = address(0x1001);
    address internal alice = address(0x1002);
    address internal bob = address(0x1003);
    address internal carol = address(0x1004);
    address internal residual = address(0x1005);
    uint64 internal constant END = 2_000_000;
    uint256 internal constant RESERVE = 0.1 ether;

    function setUp() public {
        vm.warp(1_000_000);
        vm.deal(address(this), 1_000 ether);
        vm.deal(issuer, 1_000 ether);
        vm.deal(alice, 1_000 ether);
        vm.deal(bob, 1_000 ether);
        market = MarketDeploy.deploy(address(0));
        probe = new SeriesProbe(ISeriesMarket(address(market)));
        target = new SeriesCounter();
    }

    function _config(uint256 spend) internal view returns (SeriesProbe.Config memory c) {
        c.target = address(target);
        c.unitSpend = spend;
    }

    function _spec(SeriesProbe.Config memory c) internal view returns (SeriesSpec memory s) {
        s = SeriesSpec({
            module: address(probe),
            deadline: END,
            executionAccess: c.publicFulfillment ? ExecutionAccess.ModuleControlled : ExecutionAccess.OwnerOnly,
            usageMode: UsageMode.Consumable,
            holderMayCancel: true,
            supply: 100,
            refundPerUnit: RESERVE,
            residualBeneficiary: residual,
            config: abi.encode(c)
        });
    }

    function _create(uint256 spend) internal returns (SeriesAccount a) {
        SeriesSpec memory s = _spec(_config(spend));
        vm.prank(issuer);
        a = market.createSeries{value: 100 * RESERVE}(s, issuer);
    }

    function _transfer(SeriesAccount a, address from, address to, uint256 amount) internal {
        uint256 id = a.tokenId();
        vm.prank(from);
        market.safeTransferFrom(from, to, id, amount, "");
    }

    function _list(SeriesAccount a, address seller, uint256 amount, uint256 price, uint256 minFill)
        internal
        returns (SeriesBuyLimits memory limits)
    {
        vm.prank(seller);
        a.setAsk(SeriesAskParams(amount, price, 0, minFill, 0, ""));
        (,, bytes32 hash) = a.offer(seller);
        return SeriesBuyLimits(hash, price * amount, 0);
    }

    function testFixedSupplyAndProtectedBackingAtActivation() public {
        SeriesAccount a = _create(RESERVE);
        assertEq(a.initialSupply(), 100);
        assertEq(a.outstandingSupply(), 100);
        assertEq(market.totalSupply(a.tokenId()), 100);
        assertEq(a.balanceOf(issuer), 100);
        assertEq(a.refundLiability(), 10 ether);
        assertEq(a.availableCapital(), 0);
        assertEq(a.actor(), address(0));
        assertEq(uint256(a.phase()), uint256(AccountPhase.Idle));
        vm.expectRevert(SeriesAccount.Unauthorized.selector);
        a.beginActivation(issuer, 0);
        vm.expectRevert();
        market.coreSeriesBurn(issuer, 1);
        vm.expectRevert();
        market.mintSeriesReceipt(issuer, 1);
        assertEq(market.totalSupply(a.tokenId()), 100);
    }

    function testUnderfundingAndUnboundedSupplyRejectedAtomically() public {
        SeriesSpec memory s = _spec(_config(RESERVE));
        vm.expectRevert();
        vm.prank(issuer);
        market.createSeries{value: 100 * RESERVE - 1}(s, issuer);
        s.supply = type(uint256).max;
        vm.expectRevert();
        vm.prank(issuer);
        market.createSeries{value: 100 * RESERVE}(s, issuer);
    }

    function testFundedSeriesRequiresAnExitInBothFactories() public {
        SeriesSpec memory s = _spec(_config(0));
        s.deadline = 0;
        s.holderMayCancel = false;
        SeriesAskParams memory ask = SeriesAskParams(100, 0.1 ether, 0, 1, 0, "");
        uint256 issuerBalance = issuer.balance;
        uint64 marketNonce = vm.getNonce(address(market));

        for (uint256 i; i < 2; ++i) {
            s.usageMode = i == 0 ? UsageMode.Consumable : UsageMode.Reusable;
            vm.expectRevert(Market.InvalidRecoveryPolicy.selector);
            vm.prank(issuer);
            market.createSeries{value: 10 ether}(s, issuer);
            vm.expectRevert(Market.InvalidRecoveryPolicy.selector);
            vm.prank(issuer);
            market.createSeriesAndList{value: 10 ether}(s, issuer, ask);
        }

        assertEq(issuer.balance, issuerBalance);
        assertEq(vm.getNonce(address(market)), marketNonce);
    }

    function testFundedSeriesCanExitAfterRefusedExercise() public {
        SeriesSpec memory s = _spec(_config(0));
        s.deadline = 0;
        s.usageMode = UsageMode.Reusable;
        vm.prank(issuer);
        SeriesAccount perpetual = market.createSeries{value: 10 ether}(s, issuer);

        s.deadline = END;
        s.usageMode = UsageMode.Consumable;
        s.holderMayCancel = false;
        vm.prank(issuer);
        SeriesAccount expiring = market.createSeries{value: 10 ether}(s, issuer);

        _transfer(perpetual, issuer, alice, 40);
        _transfer(expiring, issuer, alice, 40);
        target.setRejecting(true);
        vm.expectRevert(SeriesCounter.ResourceUnavailable.selector);
        vm.prank(alice);
        perpetual.execute(alice, 40, alice, "");
        vm.expectRevert(SeriesCounter.ResourceUnavailable.selector);
        vm.prank(alice);
        expiring.execute(alice, 40, alice, "");

        assertEq(perpetual.refundLiability(), 10 ether);
        assertEq(expiring.refundLiability(), 10 ether);
        assertEq(perpetual.balanceOf(alice), 40);
        assertEq(expiring.balanceOf(alice), 40);
        uint256 before = alice.balance;
        vm.startPrank(alice);
        perpetual.cancel(40);
        vm.expectRevert(SeriesAccount.CancellationDisabled.selector);
        expiring.cancel(40);
        vm.warp(END);
        expiring.claim(40);
        assertEq(perpetual.creditOf(alice), 4 ether);
        assertEq(expiring.creditOf(alice), 4 ether);
        perpetual.withdrawCredit(alice);
        expiring.withdrawCredit(alice);
        vm.stopPrank();

        assertEq(alice.balance - before, 8 ether);
        assertEq(address(perpetual).balance, 6 ether);
        assertEq(address(expiring).balance, 6 ether);
        assertEq(perpetual.refundLiability(), 6 ether);
        assertEq(expiring.refundLiability(), 6 ether);
        assertEq(perpetual.balanceOf(issuer), 60);
        assertEq(expiring.balanceOf(issuer), 60);
        assertEq(perpetual.balanceOf(alice), 0);
        assertEq(expiring.balanceOf(alice), 0);
        assertEq(perpetual.claimedUnitsOf(alice), 40);
        assertEq(expiring.claimedUnitsOf(alice), 40);
        assertEq(target.calls(), 0);
    }

    function testPartialFillsRequireNewRevisionAndKeepOtherOrders() public {
        SeriesAccount a = _create(RESERVE);
        _transfer(a, issuer, alice, 20);
        SeriesBuyLimits memory old = _list(a, issuer, 50, 0.01 ether, 3);
        SeriesBuyLimits memory aliceLimits = _list(a, alice, 10, 0.02 ether, 1);
        vm.prank(bob);
        a.buyUnits{value: 0.1 ether}(issuer, 10, old);
        (SeriesOffer memory issuerAsk, bool available, bytes32 next) = a.offer(issuer);
        assertTrue(available);
        assertEq(issuerAsk.quantity, 40);
        assertTrue(next != old.expectedOffer);
        (,, bytes32 aliceHash) = a.offer(alice);
        assertEq(aliceHash, aliceLimits.expectedOffer);
        assertEq(a.balanceOf(bob), 10);
        assertEq(a.creditOf(issuer), 0.1 ether);
        assertEq(a.refundLiability(), 10 ether);
        vm.expectRevert(SeriesAccount.OfferChanged.selector);
        vm.prank(bob);
        a.buyUnits{value: 0.1 ether}(issuer, 10, old);
        assertEq(a.balanceOf(bob), 10);
    }

    function testMinimumFillAllowsLastRemainderAndRejectsOversize() public {
        SeriesAccount a = _create(RESERVE);
        SeriesBuyLimits memory limits = _list(a, issuer, 10, 1 ether, 4);
        assertFalse(a.quoteUnits(issuer, 3, alice).available);
        assertFalse(a.quoteUnits(issuer, type(uint256).max, alice).available);
        vm.prank(alice);
        a.buyUnits{value: 8 ether}(issuer, 8, limits);
        SeriesQuote memory q = a.quoteUnits(issuer, 2, bob);
        assertTrue(q.available);
        vm.prank(bob);
        a.buyUnits{value: 2 ether}(issuer, 2, SeriesBuyLimits(q.offerHash, 2 ether, 0));
        (, bool available,) = a.offer(issuer);
        assertFalse(available);
        assertEq(a.balanceOf(alice), 8);
        assertEq(a.balanceOf(bob), 2);
    }

    function testIncomingTransferPreservesRecipientAskAndOutgoingOnlyInvalidatesSender() public {
        SeriesAccount a = _create(RESERVE);
        _transfer(a, issuer, alice, 20);
        SeriesBuyLimits memory aliceLimits = _list(a, alice, 10, 1 ether, 1);
        _list(a, issuer, 10, 1 ether, 1);
        _transfer(a, issuer, alice, 3);
        (,, bytes32 aliceHash) = a.offer(alice);
        assertEq(aliceHash, aliceLimits.expectedOffer);
        (, bool issuerAvailable,) = a.offer(issuer);
        assertFalse(issuerAvailable);
        _transfer(a, alice, bob, 1);
        (, bool aliceAvailable,) = a.offer(alice);
        assertFalse(aliceAvailable);
        assertEq(a.balanceOf(alice), 22);
    }

    function testBatchDuplicateIdsAndZeroTransferConserveBalances() public {
        SeriesAccount a = _create(RESERVE);
        SeriesBuyLimits memory limits = _list(a, issuer, 20, 1 ether, 1);
        uint256 revision = a.offerRevision(issuer);
        _transfer(a, issuer, alice, 0);
        (,, bytes32 hash) = a.offer(issuer);
        assertEq(hash, limits.expectedOffer);
        assertEq(a.offerRevision(issuer), revision);
        uint256[] memory ids = new uint256[](3);
        uint256[] memory values = new uint256[](3);
        ids[0] = a.tokenId();
        ids[1] = a.tokenId();
        ids[2] = a.tokenId();
        values[0] = 2;
        values[1] = 0;
        values[2] = 3;
        vm.prank(issuer);
        market.safeBatchTransferFrom(issuer, alice, ids, values, "");
        assertEq(a.balanceOf(issuer), 95);
        assertEq(a.balanceOf(alice), 5);
        assertEq(a.outstandingSupply(), 100);
        assertEq(a.refundLiability(), 10 ether);
        assertEq(market.totalSupply(a.tokenId()), 100);
    }

    function testTransferOperatorHasNoDirectExerciseAuthority() public {
        SeriesAccount a = _create(RESERVE);
        _transfer(a, issuer, alice, 10);
        vm.prank(alice);
        market.setApprovalForAll(bob, true);
        vm.expectRevert(SeriesAccount.Unauthorized.selector);
        vm.prank(bob);
        a.execute(alice, 1, bob, "");
        // A transfer approval is still powerful: a permitted transfer changes the holder.
        uint256 id = a.tokenId();
        vm.prank(bob);
        market.safeTransferFrom(alice, bob, id, 1, "");
        vm.prank(bob);
        a.execute(bob, 1, bob, "");
        assertEq(a.balanceOf(alice), 9);
        assertEq(a.balanceOf(bob), 0);
        assertEq(a.consumedQuantity(), 1);
    }

    function testPublicFulfillmentAuthenticatesHolderActorAndBeneficiary() public {
        SeriesProbe.Config memory c = _config(RESERVE + 0.01 ether);
        c.publicFulfillment = true;
        c.publicUnitValue = 0.01 ether;
        SeriesSpec memory s = _spec(c);
        vm.prank(issuer);
        SeriesAccount a = market.createSeries{value: 10 ether}(s, alice);
        vm.expectRevert(SeriesProbe.InvalidCondition.selector);
        vm.prank(bob);
        a.execute{value: 0.01 ether}(alice, 1, bob, "");
        assertEq(a.balanceOf(alice), 100);
        vm.prank(bob);
        a.execute{value: 0.01 ether}(alice, 1, alice, "");
        assertEq(a.balanceOf(alice), 99);
        assertEq(probe.observedHolder(address(a)), alice);
        assertEq(probe.observedActor(address(a)), bob);
        assertEq(probe.observedPayer(address(a)), bob);
        assertEq(target.lastBeneficiary(), alice);
        assertEq(target.lastCaller(), address(a));
        assertEq(target.received(), RESERVE + 0.01 ether);
    }

    function testBudgetRefundPreservesPriorSurplusAndOtherUnitReserves() public {
        SeriesAccount a = _create(0.08 ether);
        _transfer(a, issuer, alice, 5);
        (bool sent,) = address(a).call{value: 1 ether}("");
        assertTrue(sent);
        vm.prank(alice);
        a.execute{value: 0.03 ether}(alice, 2, alice, "");
        // 0.23 invocation budget spent 0.16; 0.07 unused reserve returns to the holder.
        assertEq(a.creditOf(alice), 0.07 ether);
        assertEq(a.refundLiability(), 9.8 ether);
        assertEq(a.availableCapital(), 1 ether);
        assertEq(address(a).balance, 10.87 ether);
        assertEq(probe.observedLiability(address(a)), 9.8 ether);
        assertEq(a.balanceOf(alice), 3);
        assertEq(a.balanceOf(issuer), 95);
    }

    function testPublicPayerRemainderReturnsSeparatelyFromHolderReserve() public {
        SeriesProbe.Config memory c = _config(0.01 ether);
        c.publicFulfillment = true;
        c.publicUnitValue = 0.03 ether;
        SeriesSpec memory s = _spec(c);
        vm.prank(issuer);
        SeriesAccount a = market.createSeries{value: 10 ether}(s, alice);
        vm.prank(bob);
        a.execute{value: 0.03 ether}(alice, 1, alice, "");
        assertEq(a.creditOf(alice), 0.1 ether);
        assertEq(a.creditOf(bob), 0.02 ether);
        assertEq(a.availableCapital(), 0);
        assertEq(a.refundLiability(), 9.9 ether);
    }

    function testAnotherHoldersBackingCannotFundUse() public {
        SeriesAccount a = _create(2 * RESERVE);
        _transfer(a, issuer, alice, 1);
        vm.expectRevert(SeriesAccount.InsufficientCapital.selector);
        vm.prank(alice);
        a.execute(alice, 1, alice, "");
        assertEq(a.balanceOf(alice), 1);
        assertEq(a.outstandingSupply(), 100);
        assertEq(a.refundLiability(), 10 ether);
        assertEq(target.calls(), 0);
    }

    function testTargetFailurePreservesUnitAndFundsAndModuleFailureCannotBlockClaim() public {
        SeriesAccount a = _create(RESERVE);
        _transfer(a, issuer, alice, 10);
        target.setRejecting(true);
        vm.expectRevert(SeriesCounter.ResourceUnavailable.selector);
        vm.prank(alice);
        a.execute(alice, 3, alice, "");
        assertEq(a.balanceOf(alice), 10);
        assertEq(a.refundLiability(), 10 ether);
        assertEq(a.completedUses(), 0);
        assertEq(probe.executions(address(a)), 0);
        vm.etch(address(probe), hex"00");
        vm.warp(END);
        vm.prank(alice);
        a.claim(3);
        assertEq(a.balanceOf(alice), 7);
        assertEq(a.creditOf(alice), 0.3 ether);
        assertEq(a.refundLiability(), 9.7 ether);
        assertEq(uint256(a.phase()), uint256(AccountPhase.Idle));
    }

    function testExpiredUnitsTransferClaimsAndNoPremiumRefundExists() public {
        SeriesAccount a = _create(RESERVE);
        SeriesBuyLimits memory limits = _list(a, issuer, 10, 0.5 ether, 1);
        vm.prank(alice);
        a.buyUnits{value: 5 ether}(issuer, 10, limits);
        vm.warp(END);
        a.finalizeExpiry();
        _transfer(a, alice, bob, 4);
        vm.expectRevert(SeriesAccount.WrongState.selector);
        vm.prank(bob);
        a.execute(bob, 1, bob, "");
        vm.prank(bob);
        a.claim(4);
        assertEq(a.creditOf(bob), 0.4 ether);
        assertEq(a.creditOf(issuer), 5 ether);
        assertEq(a.balanceOf(alice), 6);
        assertEq(a.refundLiability(), 9.6 ether);
        a.releaseUnallocatedEth();
        assertEq(residual.balance, 0);
        assertEq(a.refundLiability(), 9.6 ether);
        vm.prank(bob);
        a.withdrawCredit(bob);
        assertEq(a.creditOf(bob), 0);
        assertEq(a.creditOf(issuer), 5 ether);
    }

    function testClaimEntitlementStaysWithClaimantAfterRemainingUnitsTransfer() public {
        SeriesAccount a = _create(RESERVE);
        _transfer(a, issuer, alice, 10);
        vm.prank(alice);
        a.cancel(3);
        assertEq(a.claimedUnitsOf(alice), 3);
        _transfer(a, alice, bob, 7);
        vm.warp(END);
        vm.prank(bob);
        a.claim(7);
        assertEq(a.claimedUnitsOf(alice), 3);
        assertEq(a.claimedUnitsOf(bob), 7);
        assertEq(a.claimedUnitsOf(issuer), 0);
        assertEq(a.claimedQuantity(), 10);
        assertEq(a.creditOf(alice), 0.3 ether);
        assertEq(a.creditOf(bob), 0.7 ether);
    }

    function testCancellationOnlyBurnsOwnUnitsAndActiveCapitalRemainsCommitted() public {
        SeriesAccount a = _create(RESERVE);
        _transfer(a, issuer, alice, 10);
        (bool sent,) = address(a).call{value: 1 ether}("");
        assertTrue(sent);
        vm.prank(alice);
        a.cancel(4);
        assertEq(a.creditOf(alice), 0.4 ether);
        assertEq(a.balanceOf(alice), 6);
        assertEq(a.balanceOf(issuer), 90);
        assertEq(a.outstandingSupply(), 96);
        vm.expectRevert(SeriesAccount.WrongState.selector);
        a.releaseUnallocatedEth();
        vm.warp(END);
        vm.prank(issuer);
        a.claim(90);
        vm.prank(alice);
        a.claim(6);
        assertEq(a.outstandingSupply(), 0);
        assertEq(a.totalCredits(), 10 ether);
        assertEq(a.creditOf(alice), 1 ether);
        assertEq(a.creditOf(issuer), 9 ether);
        assertEq(a.availableCapital(), 1 ether);
        a.releaseUnallocatedEth();
        assertEq(residual.balance, 1 ether);
        assertEq(address(a).balance, 10 ether);
        assertEq(a.totalCredits(), 10 ether);
    }

    function testExpiredSurplusRecoveryDoesNotWaitForInactiveHolders() public {
        SeriesAccount a = _create(RESERVE);
        _transfer(a, issuer, alice, 10);
        (bool sent,) = address(a).call{value: 1 ether}("");
        assertTrue(sent);
        vm.warp(END);
        a.finalizeExpiry();
        vm.prank(bob);
        vm.expectRevert(SeriesAccount.Unauthorized.selector);
        a.withdrawUnallocatedEth(bob, 1 ether);
        vm.prank(residual);
        vm.expectRevert(SeriesAccount.InsufficientCapital.selector);
        a.withdrawUnallocatedEth(residual, 1 ether + 1);
        a.releaseUnallocatedEth();
        assertEq(residual.balance, 1 ether);
        assertEq(a.outstandingSupply(), 100);
        assertEq(a.refundLiability(), 10 ether);
        assertEq(address(a).balance, 10 ether);
        vm.prank(alice);
        a.claim(10);
        assertEq(a.creditOf(alice), 1 ether);
        assertEq(a.refundLiability(), 9 ether);
        vm.prank(alice);
        a.withdrawCredit(alice);
        assertEq(address(a).balance, 9 ether);
        assertEq(a.balanceOf(issuer), 90);
        assertEq(a.availableCapital(), 0);
    }

    function testReusableUnitsKeepBackingAndRefundUnspentSuppliedValue() public {
        SeriesSpec memory s = _spec(_config(0.01 ether));
        s.usageMode = UsageMode.Reusable;
        vm.prank(issuer);
        SeriesAccount a = market.createSeries{value: 10 ether}(s, alice);
        vm.prank(alice);
        a.execute{value: 0.03 ether}(alice, 1, bob, "");
        vm.prank(alice);
        a.execute{value: 0.02 ether}(alice, 1, bob, "");
        assertEq(a.balanceOf(alice), 100);
        assertEq(a.creditOf(alice), 0.03 ether);
        assertEq(a.outstandingSupply(), 100);
        assertEq(a.completedUses(), 0);
        assertEq(a.refundLiability(), 10 ether);
        assertEq(target.performed(), 2);
        _transfer(a, alice, bob, 100);
        vm.expectRevert(SeriesAccount.InvalidQuantity.selector);
        vm.prank(alice);
        a.execute(alice, 1, alice, "");
    }

    function testPurchaseExecutionFailureRevertsEntireAcquisition() public {
        SeriesAccount a = _create(RESERVE);
        SeriesBuyLimits memory limits = _list(a, issuer, 10, 0.5 ether, 1);
        target.setRejecting(true);
        vm.expectRevert(SeriesCounter.ResourceUnavailable.selector);
        vm.prank(alice);
        a.buyUnitsAndExecute{value: 5 ether}(issuer, 10, limits, 0, alice, "");
        assertEq(a.balanceOf(issuer), 100);
        assertEq(a.balanceOf(alice), 0);
        assertEq(a.creditOf(issuer), 0);
        assertEq(a.refundLiability(), 10 ether);
        (,, bytes32 hash) = a.offer(issuer);
        assertEq(hash, limits.expectedOffer);
    }

    function testReceiptRejectionRevertsConsumptionAndTargetEffect() public {
        SeriesAccount a = _create(RESERVE);
        SeriesReceiptReceiver holder = new SeriesReceiptReceiver();
        _transfer(a, issuer, address(holder), 3);
        holder.reject(true);
        vm.expectRevert(bytes("receipt rejected"));
        holder.use(a, 2);
        assertEq(a.balanceOf(address(holder)), 3);
        assertEq(target.calls(), 0);
        assertEq(a.completedUses(), 0);
        holder.reject(false);
        holder.use(a, 2);
        assertEq(a.balanceOf(address(holder)), 1);
        assertEq(target.performed(), 2);
        assertEq(a.completedUses(), 1);
    }

    function testProportionalPayoutAndPurchaseRefundStayProtected() public {
        SeriesProbe.Config memory c = _config(RESERVE);
        c.saleBps = 1_000;
        c.saleRecipient = carol;
        SeriesSpec memory s = _spec(c);
        vm.prank(issuer);
        SeriesAccount a = market.createSeries{value: 10 ether}(s, issuer);
        SeriesBuyLimits memory limits = _list(a, issuer, 10, 0.5 ether, 1);
        SeriesQuote memory q = a.quoteUnits(issuer, 3, alice);
        assertEq(q.totalPrice, 1.5 ether);
        assertEq(q.sellerProceeds, 1.35 ether);
        vm.prank(alice);
        a.buyUnits{value: 1.6 ether}(issuer, 3, limits);
        assertEq(a.creditOf(issuer), 1.35 ether);
        assertEq(a.creditOf(carol), 0.15 ether);
        assertEq(a.creditOf(alice), 0.1 ether);
        vm.prank(alice);
        a.execute(alice, 3, alice, "");
        assertEq(a.creditOf(issuer), 1.35 ether);
        assertEq(a.creditOf(carol), 0.15 ether);
        assertEq(a.creditOf(alice), 0.1 ether);
        assertEq(a.refundLiability(), 9.7 ether);
    }
}
