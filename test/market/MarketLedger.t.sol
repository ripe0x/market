// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {MarketDeploy} from "./helpers/MarketDeploy.sol";

import {Test} from "forge-std/Test.sol";
import {ERC1155Holder} from "@openzeppelin/contracts/token/ERC1155/utils/ERC1155Holder.sol";
import {Base64} from "@openzeppelin/contracts/utils/Base64.sol";
import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";
import {Market} from "../../contracts/Market.sol";
import {ActionAccount} from "../../contracts/ActionAccount.sol";
import {IActionModule, IActionRoyalty, IActionRenderer} from "../../contracts/IActionModule.sol";
import {
    CreateSpec,
    AskParams,
    BuyLimits,
    Offer,
    Payout,
    AccountState,
    AccountPhase,
    ExecutionAccess,
    EthRecoveryMode
} from "../../contracts/MarketTypes.sol";
import {ActionsRenderer} from "../../contracts/metadata/ActionsRenderer.sol";
import {ScoreRenderer} from "../../scores/ScoreRenderer.sol";

/// @dev Local fixture only. Mutable settings select bounded failure cases for the ledger's
/// dependency boundary; no approvals, external assets, or network targets are involved.
contract LedgerModule is IActionModule, IActionRoyalty {
    Market public immutable market;
    bool public rejectActivation;
    uint256 public activationTermsLength;
    uint8 public royaltyMode;
    address public royaltyReceiver;
    uint256 public royaltyAmount;

    constructor(Market market_) {
        market = market_;
    }

    function setRejectActivation(bool reject_) external {
        rejectActivation = reject_;
    }

    function setActivationTermsLength(uint256 length) external {
        activationTermsLength = length;
    }

    function setRoyalty(uint8 mode, address receiver, uint256 amount) external {
        royaltyMode = mode;
        royaltyReceiver = receiver;
        royaltyAmount = amount;
    }

    function onActivate(address account, bytes calldata config) external view returns (bytes memory) {
        require(msg.sender == account && market.isAccount(account), "account provenance");
        ActionAccount a = ActionAccount(payable(account));
        require(a.module() == address(this) && a.phase() == AccountPhase.Activating, "activation context");
        require(a.tokenOwner() == address(0) && a.controller() == address(0), "minted before activation");
        require(!rejectActivation, "fixture rejects activation");
        if (activationTermsLength != 0) return new bytes(activationTermsLength);
        return abi.encode(keccak256(config));
    }

    function onExecute(address actor, uint256 value, bytes calldata config, bytes calldata terms, bytes calldata input)
        external
        returns (bool complete, bytes memory)
    {
        ActionAccount a = ActionAccount(payable(msg.sender));
        require(market.isAccount(msg.sender) && a.module() == address(this), "account provenance");
        require(a.phase() == AccountPhase.Executing && a.actor() == actor && a.suppliedValue() == value, "context");
        require(
            keccak256(config) == keccak256(a.config()) && keccak256(terms) == keccak256(a.activationTerms()), "terms"
        );
        require(a.inputHash() == keccak256(input), "input");
        address beneficiary;
        uint256 amount;
        (complete, beneficiary, amount) = abi.decode(input, (bool, address, uint256));
        if (amount != 0) a.credit(beneficiary, amount);
        return (complete, "");
    }

    function onRelease(address, bytes calldata, bytes calldata, bytes calldata) external pure returns (bytes memory) {
        return "";
    }

    function ownershipSalePayouts(address, address, address, uint256, bytes calldata)
        external
        pure
        returns (Payout[] memory payouts)
    {
        return new Payout[](0);
    }

    function ownershipRoyalty(address, uint256) external view returns (address, uint256) {
        if (royaltyMode == 1) revert("unavailable royalty");
        if (royaltyMode == 2) {
            assembly ("memory-safe") {
                mstore(0, 0)
                return(0, 1)
            }
        }
        if (royaltyMode == 3) {
            assembly ("memory-safe") {
                mstore(0, 0)
                mstore(32, 0)
                mstore(64, 0)
                return(0, 96)
            }
        }
        if (royaltyMode == 4) {
            assembly ("memory-safe") {
                mstore(0, shl(200, 1))
                mstore(32, 1)
                return(0, 64)
            }
        }
        if (royaltyMode == 5) {
            assembly ("memory-safe") { for {} 1 {} {} }
        }
        return (royaltyReceiver, royaltyAmount);
    }
}

contract LedgerRenderer is IActionRenderer {
    uint8 private immutable _mode;

    constructor(uint8 mode) {
        _mode = mode;
    }

    function tokenURI(address) external view returns (string memory) {
        if (_mode == 1) revert("renderer unavailable");
        if (_mode == 2) {
            assembly ("memory-safe") {
                mstore(0, 64)
                mstore(32, 0)
                return(0, 64)
            }
        }
        if (_mode == 3) {
            // The caller must inspect RETURNDATASIZE before it attempts an ABI copy.
            bytes memory large = new bytes(262_144);
            assembly ("memory-safe") { return(add(large, 32), mload(large)) }
        }
        if (_mode == 4) {
            assembly ("memory-safe") { for {} 1 {} {} }
        }
        if (_mode == 5) return "";
        if (_mode == 6) {
            assembly ("memory-safe") {
                mstore(0, 32)
                mstore(32, not(0))
                return(0, 64)
            }
        }
        return 'data:application/json;utf8,{"name":"fixture"}';
    }
}

/// @dev Controlled local boundary fixture. The complete valid ABI response reaches the
/// accepted byte cap, then spends its remaining allowance before returning that response.
contract LedgerMaximumRenderer is IActionRenderer {
    uint256 private constant RESPONSE_BYTES = 196_608;

    function tokenURI(address) external view returns (string memory) {
        require(gasleft() <= 8_000_000, "render allowance exceeded");
        bytes memory result = abi.encode(_uri());
        assembly ("memory-safe") {
            for {} gt(gas(), 2000) {} {}
            return(add(result, 32), mload(result))
        }
    }

    function expectedURI() external pure returns (string memory) {
        return _uri();
    }

    function _uri() private pure returns (string memory) {
        bytes memory result = new bytes(RESPONSE_BYTES - 64);
        assembly ("memory-safe") {
            let end := add(add(result, 32), mload(result))
            for { let cursor := add(result, 32) } lt(cursor, end) { cursor := add(cursor, 32) } {
                mstore(cursor, 0x6161616161616161616161616161616161616161616161616161616161616161)
            }
        }
        bytes memory prefix = bytes("data:text/plain,");
        for (uint256 i; i < prefix.length; ++i) {
            result[i] = prefix[i];
        }
        return string(result);
    }
}

contract MintCallbackObserver is ERC1155Holder {
    bool private immutable _reject;
    bool public called;
    address public lastOperator;

    constructor(bool reject_) {
        _reject = reject_;
    }

    function onERC1155Received(address operator, address from, uint256 id, uint256 value, bytes memory)
        public
        override
        returns (bytes4)
    {
        require(!_reject, "mint rejected");
        ActionAccount account = ActionAccount(payable(address(uint160(id))));
        require(from == address(0) && value == 1, "mint shape");
        require(Market(msg.sender).balanceOf(address(this), id) == 1, "mint balance visible");
        require(
            account.phase() == AccountPhase.Finalizing && account.activationOwner() == address(this), "mint context"
        );
        called = true;
        lastOperator = operator;
        return this.onERC1155Received.selector;
    }
}

contract MarketLedgerTest is Test {
    using Strings for address;
    Market private market;
    LedgerModule private module;
    address private issuer;
    address private other;

    function setUp() public {
        vm.warp(1_000_000);
        issuer = makeAddr("ledger issuer");
        other = makeAddr("ledger other");
        vm.deal(issuer, 10 ether);
        market = MarketDeploy.deploy(address(0));
        module = new LedgerModule(market);
    }

    function testInitialOwnerReceivesUnitAfterActivationWithFinalizingContext() public {
        MintCallbackObserver receiver = new MintCallbackObserver(false);
        vm.prank(issuer);
        ActionAccount account = market.create(_spec(), address(receiver));
        assertEq(account.issuer(), issuer);
        assertEq(account.controller(), address(receiver));
        assertEq(market.ownerOf(account.tokenId()), address(receiver));
        assertEq(market.balanceOf(address(receiver), account.tokenId()), 1);
        assertTrue(receiver.called());
        assertEq(receiver.lastOperator(), issuer);
        assertEq(uint256(account.state()), uint256(AccountState.Active));
        assertEq(uint256(account.phase()), uint256(AccountPhase.Idle));
        assertEq(account.activationOwner(), address(0));
        assertEq(account.ownershipEpoch(), 1);
    }

    function testRejectedMintReceiverRollsBackActivation() public {
        MintCallbackObserver receiver = new MintCallbackObserver(true);
        uint64 nonce = vm.getNonce(address(market));
        address predicted = vm.computeCreateAddress(address(market), nonce);
        uint256 beforeBalance = issuer.balance;
        vm.prank(issuer);
        vm.expectRevert("mint rejected");
        market.create{value: 1 ether}(_spec(), address(receiver));
        assertFalse(market.isAccount(predicted));
        assertEq(predicted.code.length, 0);
        assertEq(vm.getNonce(address(market)), nonce);
        assertEq(issuer.balance, beforeBalance);
        assertEq(market.balanceOf(address(receiver), uint256(uint160(predicted))), 0);
    }

    function testIssuerCanOnlyAttachAnInitialAskToItsOwnPosition() public {
        CreateSpec memory spec = _spec();
        AskParams memory ask = AskParams(1 ether, 0, 1 ether, hex"1234");
        vm.prank(issuer);
        vm.expectRevert(Market.InvalidInitialAsk.selector);
        market.createAndList(spec, other, ask);

        vm.prank(issuer);
        ActionAccount account = market.createAndList(spec, address(0), ask);
        (Offer memory offer, bool available, bytes32 hash) = account.offer();
        assertTrue(available);
        assertTrue(hash != bytes32(0));
        assertEq(offer.seller, issuer);
        assertEq(offer.price, 1 ether);
        assertEq(offer.minSellerProceeds, 1 ether);
        assertEq(offer.sellerTerms, hex"1234");
        assertEq(offer.ownershipEpoch, account.ownershipEpoch());
    }

    function testCreationRejectsExpiredAndMissingOrDelegatedModules() public {
        CreateSpec memory spec = _spec();
        spec.deadline = uint64(block.timestamp);
        vm.expectRevert(Market.BadDeadline.selector);
        market.create(spec, issuer);

        spec.deadline = 0;
        spec.module = other;
        vm.expectRevert(Market.NoModuleCode.selector);
        market.create(spec, issuer);

        vm.etch(other, abi.encodePacked(hex"ef0100", address(module)));
        vm.expectRevert(Market.DelegatedModule.selector);
        market.create(spec, issuer);
    }

    function testRecoveryPolicyHasOneCanonicalEncoding() public {
        CreateSpec memory spec = _spec();
        spec.fixedEthRecoveryBeneficiary = other;
        vm.expectRevert(Market.InvalidRecoveryPolicy.selector);
        market.create(spec, issuer);

        spec.ethRecoveryMode = EthRecoveryMode.FixedBeneficiary;
        spec.fixedEthRecoveryBeneficiary = address(0);
        vm.expectRevert(Market.InvalidRecoveryPolicy.selector);
        market.create(spec, issuer);

        spec.fixedEthRecoveryBeneficiary = other;
        ActionAccount account = market.create(spec, issuer);
        assertEq(account.fixedEthRecoveryBeneficiary(), other);
        assertEq(uint256(account.ethRecoveryMode()), uint256(EthRecoveryMode.FixedBeneficiary));
    }

    function testRejectedActivationRollsBackAndPrefundingDoesNotPreventRetry() public {
        uint64 nonce = vm.getNonce(address(market));
        address predicted = vm.computeCreateAddress(address(market), nonce);
        vm.deal(predicted, 2 ether);
        CreateSpec memory spec = _spec();
        module.setRejectActivation(true);
        vm.prank(issuer);
        vm.expectRevert("fixture rejects activation");
        market.create{value: 1 ether}(spec, address(0));
        assertFalse(market.isAccount(predicted));
        assertEq(predicted.code.length, 0);
        assertEq(predicted.balance, 2 ether);
        assertEq(vm.getNonce(address(market)), nonce);

        module.setRejectActivation(false);
        vm.prank(issuer);
        ActionAccount account = market.create{value: 1 ether}(spec, address(0));
        assertEq(address(account), predicted);
        assertEq(account.availableCapital(), 3 ether);
        assertEq(account.controller(), issuer);
    }

    function testSelfOwnershipIsRejectedButIndependentAccountsCanHoldPositions() public {
        ActionAccount first = _create(0);
        ActionAccount second = _create(0);
        uint256 id = first.tokenId();
        vm.prank(issuer);
        vm.expectRevert(Market.InvalidTransfer.selector);
        market.safeTransferFrom(issuer, address(first), id, 1, "");

        vm.prank(issuer);
        market.safeTransferFrom(issuer, address(second), id, 1, "");
        assertEq(first.controller(), address(second));
        assertEq(second.controller(), issuer);
    }

    function testRelayCannotBeInitialOwnerAndIssuanceRollsBack() public {
        CreateSpec memory spec = _spec();
        address relay = address(market.payoutRelay());
        uint64 nonce = vm.getNonce(address(market));
        address predicted = vm.computeCreateAddress(address(market), nonce);
        uint256 balanceBefore = issuer.balance;

        vm.prank(issuer);
        vm.expectRevert(Market.InvalidOwner.selector);
        market.create{value: 1 ether}(spec, relay);

        assertFalse(market.isAccount(predicted));
        assertEq(predicted.code.length, 0);
        assertEq(vm.getNonce(address(market)), nonce);
        assertEq(issuer.balance, balanceBefore);
        assertEq(market.balanceOf(relay, uint256(uint160(predicted))), 0);
    }

    function testRelayCannotReceiveActivePositionThroughSingleOrBatchTransfer() public {
        ActionAccount account = _create(1 ether);
        uint256 id = account.tokenId();
        address relay = address(market.payoutRelay());
        vm.prank(issuer);
        account.setAsk(AskParams(0.1 ether, 0, 0.1 ether, ""));
        (, bool available, bytes32 offerHash) = account.offer();
        assertTrue(available);
        uint256 epoch = account.ownershipEpoch();

        uint256[] memory ids = new uint256[](1);
        uint256[] memory amounts = new uint256[](1);
        ids[0] = id;
        amounts[0] = 1;
        vm.startPrank(issuer);
        vm.expectRevert(Market.InvalidTransfer.selector);
        market.safeTransferFrom(issuer, relay, id, 1, "");
        vm.expectRevert(Market.InvalidTransfer.selector);
        market.safeBatchTransferFrom(issuer, relay, ids, amounts, "");
        vm.expectRevert(Market.InvalidTransfer.selector);
        market.safeTransferFrom(issuer, relay, id, 1, hex"1234");
        vm.stopPrank();

        assertEq(account.controller(), issuer);
        assertEq(account.ownershipEpoch(), epoch);
        (, bool afterAvailable, bytes32 afterHash) = account.offer();
        assertTrue(afterAvailable);
        assertEq(afterHash, offerHash);
        assertEq(account.availableCapital(), 1 ether);
    }

    function testNativeAcquisitionRejectsRelayDestinationWithoutConsumingOffer() public {
        ActionAccount account = _create(0);
        vm.prank(issuer);
        account.setAsk(AskParams(0, 0, 0, ""));
        (,, bytes32 offerHash) = account.offer();
        BuyLimits memory limits = BuyLimits(offerHash, 0, 0);

        // The zero price isolates destination admission from payout admission.
        vm.startPrank(address(market.payoutRelay()));
        vm.expectRevert(Market.InvalidTransfer.selector);
        account.buy(limits);
        vm.expectRevert(Market.InvalidTransfer.selector);
        account.buyAndExecute(limits, 0, abi.encode(true, address(0), 0));
        vm.stopPrank();

        (, bool available, bytes32 afterHash) = account.offer();
        assertTrue(available);
        assertEq(afterHash, offerHash);
        assertEq(account.controller(), issuer);
        assertEq(uint256(account.phase()), uint256(AccountPhase.Idle));
        assertEq(account.pendingFrom(), address(0));
        assertEq(account.pendingTo(), address(0));
        assertEq(account.totalCredits(), 0);
    }

    function testRelayCannotReceiveCompletedReceiptAndRecoveryStaysFrozen() public {
        ActionAccount account = _create(1 ether);
        uint256 id = account.tokenId();
        address relay = address(market.payoutRelay());
        vm.prank(issuer);
        account.execute(abi.encode(true, address(0), 0));

        vm.prank(issuer);
        vm.expectRevert(Market.InvalidTransfer.selector);
        market.safeTransferFrom(issuer, relay, id, 1, "");
        assertEq(account.tokenOwner(), issuer);
        assertEq(account.closingHolder(), issuer);
        assertEq(account.resolvedEthRecoveryBeneficiary(), issuer);

        ActionAccount recipient = _create(0);
        vm.prank(issuer);
        market.safeTransferFrom(issuer, address(recipient), id, 1, "");
        assertEq(account.tokenOwner(), address(recipient));
        assertEq(account.closingHolder(), issuer);
        assertEq(account.resolvedEthRecoveryBeneficiary(), issuer);
    }

    function testBurnKeepsProvenanceAndCoreRecoveryAvailableAfterModuleCodeLoss() public {
        ActionAccount account = _create(3 ether);
        bytes32 commitment = account.commitmentHash();
        bytes32 codehash = account.moduleCodehash();
        vm.prank(issuer);
        account.execute(abi.encode(false, other, 1 ether));
        vm.etch(address(module), "");
        vm.expectRevert(ActionAccount.ModuleCodeChanged.selector);
        account.checkModuleCode();

        vm.prank(issuer);
        account.cancel();
        assertTrue(market.isAccount(address(account)));
        assertEq(address(market.accountOf(account.tokenId())), address(account));
        assertEq(market.tokenOwner(address(account)), address(0));
        assertEq(account.controller(), address(0));
        assertEq(account.closingHolder(), issuer);
        assertEq(account.resolvedEthRecoveryBeneficiary(), issuer);
        assertEq(account.commitmentHash(), commitment);
        assertEq(account.moduleCodehash(), codehash);

        account.releaseCredit(other);
        uint256 before = issuer.balance;
        account.releaseUnallocatedEth();
        assertEq(issuer.balance - before, 2 ether);
        assertEq(other.balance, 1 ether);
        assertEq(address(account).balance, 0);
    }

    function testRoyaltyFailureNeverBecomesAnInventedZeroAnswer() public {
        ActionAccount account = _create(0);
        uint256 id = account.tokenId();
        module.setRoyalty(0, other, 0.1 ether);
        (address receiver, uint256 amount) = market.royaltyInfo(id, 1 ether);
        assertEq(receiver, other);
        assertEq(amount, 0.1 ether);

        for (uint8 mode = 1; mode <= 5; ++mode) {
            module.setRoyalty(mode, other, 0);
            vm.expectRevert(Market.RoyaltyUnavailable.selector);
            market.royaltyInfo(id, 1 ether);
        }
        module.setRoyalty(0, address(0), 1);
        vm.expectRevert(Market.RoyaltyUnavailable.selector);
        market.royaltyInfo(id, 1 ether);
    }

    function testOutsideRoyaltyAdvertisementMayNameTheRepresentedAccountAndIsCapped() public {
        ActionAccount account = _create(0);
        module.setRoyalty(0, address(account), 2 ether);
        (address receiver, uint256 amount) = market.royaltyInfo(account.tokenId(), 1 ether);
        assertEq(receiver, address(account));
        assertEq(amount, 1 ether);
    }

    function testRoyaltyChecksCodeCommitmentWhileCompletedReceiptsReturnZero() public {
        ActionAccount active = _create(0);
        ActionAccount completed = _create(0);
        uint256 activeId = active.tokenId();
        uint256 completedId = completed.tokenId();
        vm.prank(issuer);
        completed.execute(abi.encode(true, address(0), 0));
        vm.etch(address(module), "");

        vm.expectRevert(ActionAccount.ModuleCodeChanged.selector);
        market.royaltyInfo(activeId, 1 ether);
        (address receiver, uint256 amount) = market.royaltyInfo(completedId, 1 ether);
        assertEq(receiver, address(0));
        assertEq(amount, 0);
        vm.prank(issuer);
        market.safeTransferFrom(issuer, other, completedId, 1, "");
        assertEq(completed.tokenOwner(), other);
        assertEq(completed.controller(), address(0));
        assertEq(completed.closingHolder(), issuer);
    }

    function testRendererRejectsMissingCodeAndUsesValidPinnedResult() public {
        address metadata = MarketDeploy.deployMetadata();
        (address actionDeployer, address offerDeployer, address seriesDeployer) = MarketDeploy.deployers();
        vm.expectRevert(Market.InvalidRenderer.selector);
        MarketDeploy.deploy(other, metadata, actionDeployer, offerDeployer, seriesDeployer);
        _useRenderer(address(new LedgerRenderer(0)));
        ActionAccount account = _create(0);
        assertEq(market.tokenURI(account.tokenId()), 'data:application/json;utf8,{"name":"fixture"}');
    }

    function testRendererFailuresAlwaysRetainStructuralFallbackAndEconomicPaths() public {
        for (uint8 mode = 1; mode <= 6; ++mode) {
            _useRenderer(address(new LedgerRenderer(mode)));
            ActionAccount account = _create(1 ether);
            assertEq(market.tokenURI(account.tokenId()), market.defaultURI(account.tokenId()));
            string memory json = _json(market.tokenURI(account.tokenId()));
            assertEq(vm.parseJsonString(json, ".attributes[0].value"), address(market).toHexString());
            assertEq(vm.parseJsonString(json, ".attributes[1].value"), issuer.toHexString());
            vm.prank(issuer);
            account.execute(abi.encode(false, other, 0.1 ether));
            account.releaseCredit(other);
            vm.prank(issuer);
            account.cancel();
            account.releaseUnallocatedEth();
            assertEq(address(account).balance, 0);
        }
    }

    function testRendererRemainsCompatibleWithOriginalScoreArtworkAndReceiptState() public {
        ScoreRenderer score = new ScoreRenderer();
        ActionsRenderer adapter = new ActionsRenderer(address(score));
        assertEq(address(adapter.artwork()), address(score));
        _useRenderer(address(adapter));
        ActionAccount account = _create(0);
        string memory json = _json(market.tokenURI(account.tokenId()));
        assertEq(vm.parseJsonString(json, ".attributes[0].value"), address(market).toHexString());
        assertEq(vm.parseJsonString(json, ".attributes[4].value"), "active");
        string memory expectedImage =
            string.concat("data:image/svg+xml;base64,", Base64.encode(bytes(score.svg(address(account)))));
        assertEq(vm.parseJsonString(json, ".image"), expectedImage);

        vm.prank(issuer);
        account.execute(abi.encode(true, address(0), 0));
        json = _json(market.tokenURI(account.tokenId()));
        assertEq(vm.parseJsonString(json, ".attributes[4].value"), "completed");
        assertEq(vm.parseJsonString(json, ".image"), expectedImage);
        assertEq(account.controller(), address(0));
    }

    function testFallbackDescriptionsDistinguishActiveExpiredAndCompletedReceipts() public {
        _useRenderer(address(new LedgerRenderer(1)));
        CreateSpec memory spec = _spec();
        spec.deadline = 1_000_100;
        vm.prank(issuer);
        ActionAccount completed = market.create{value: 1 ether}(spec, address(0));
        vm.prank(issuer);
        ActionAccount expired = market.create(spec, address(0));

        string memory activeJson = _json(market.tokenURI(completed.tokenId()));
        assertEq(vm.parseJsonString(activeJson, ".attributes[8].value"), "active");
        assertEq(
            vm.parseJsonString(activeJson, ".description"),
            "A transferable Market action with committed onchain execution rules. Execution is subject to its current state, module, and target conditions."
        );

        vm.prank(issuer);
        completed.execute(abi.encode(true, other, 0.25 ether));
        string memory receiptURI = market.tokenURI(completed.tokenId());
        string memory receiptJson = _json(receiptURI);
        assertEq(vm.parseJsonString(receiptJson, ".attributes[8].value"), "completed");
        assertEq(
            vm.parseJsonString(receiptJson, ".description"),
            "A transferable historical receipt of a completed Market action. Receipt ownership grants no live execution authority, previously allocated credits, or frozen recovery rights."
        );
        address receiptHolder = makeAddr("metadata receipt holder");
        uint256 completedId = completed.tokenId();
        vm.prank(issuer);
        market.safeTransferFrom(issuer, receiptHolder, completedId, 1, "");
        vm.warp(1_000_100);
        assertEq(market.tokenURI(completedId), receiptURI, "receipt text survives transfer and old deadline");
        assertEq(completed.controller(), address(0));
        assertEq(completed.creditOf(other), 0.25 ether);
        assertEq(completed.creditOf(receiptHolder), 0);
        assertEq(completed.closingHolder(), issuer);
        assertEq(completed.resolvedEthRecoveryBeneficiary(), issuer);

        string memory expiredJson = _json(market.tokenURI(expired.tokenId()));
        assertEq(vm.parseJsonString(expiredJson, ".attributes[8].value"), "expired");
        assertEq(
            vm.parseJsonString(expiredJson, ".description"),
            "An expired Market action awaiting finalization. It cannot be executed or transferred. Finalization burns the ownership token."
        );
        assertEq(uint256(expired.state()), uint256(AccountState.Active));
        assertEq(expired.controller(), address(0));
        uint256 expiredId = expired.tokenId();
        expired.finalizeExpiry();
        vm.expectRevert();
        market.tokenURI(expiredId);
    }

    function testLargeActivationTermsDoNotConsumeTheRendererFallbackReserve() public {
        _useRenderer(address(new LedgerRenderer(4)));
        module.setActivationTermsLength(8_192);
        ActionAccount account = _create(0);
        bytes memory terms = account.activationTerms();
        assertEq(terms.length, 8_192);
        assertEq(account.activationTermsHash(), keccak256(terms));
        bytes memory query = abi.encodeCall(Market.tokenURI, (account.tokenId()));
        vm.cool(address(account));
        // The renderer exhausts its eight-million-gas allowance. Structural identity must
        // still fit in the reserved budget without copying the full stored activation terms.
        (bool ok, bytes memory data) = address(market).staticcall{gas: 9_100_000}(query);
        assertTrue(ok, "structural fallback must survive renderer exhaustion");
        assertEq(abi.decode(data, (string)), market.defaultURI(account.tokenId()));
    }

    function testMaximumRendererResultSurvivesNearExhaustedRenderBudget() public {
        LedgerMaximumRenderer renderer = new LedgerMaximumRenderer();
        _useRenderer(address(renderer));
        ActionAccount account = _create(0);
        string memory expected = renderer.expectedURI();
        assertEq(bytes(expected).length + 64, market.MAX_RENDER_BYTES());
        bytes memory query = abi.encodeCall(Market.tokenURI, (account.tokenId()));

        // Cover both a caller-limited render allowance and the complete eight-million cap.
        uint256[2] memory limits = [uint256(8_300_000), uint256(9_200_000)];
        for (uint256 i; i < limits.length; ++i) {
            vm.cool(address(account));
            vm.cool(address(renderer));
            uint256 start = gasleft();
            (bool ok, bytes memory data) = address(market).staticcall{gas: limits[i]}(query);
            uint256 used = start - gasleft();
            assertTrue(ok, "maximum successful render must fit the caller reserve");
            assertGt(used, 7_000_000, "fixture must consume most of the render allowance");
            assertEq(data.length, market.MAX_RENDER_BYTES());
            assertEq(abi.decode(data, (string)), expected);
        }
    }

    function _useRenderer(address renderer) private {
        market = MarketDeploy.deploy(renderer);
        module = new LedgerModule(market);
    }

    function _create(uint256 funding) private returns (ActionAccount account) {
        CreateSpec memory spec = _spec();
        vm.prank(issuer);
        return market.create{value: funding}(spec, address(0));
    }

    function _spec() private view returns (CreateSpec memory) {
        return CreateSpec({
            module: address(module),
            deadline: 0,
            executionAccess: ExecutionAccess.OwnerOnly,
            holderMayCancel: true,
            ethRecoveryMode: EthRecoveryMode.HolderAtClose,
            fixedEthRecoveryBeneficiary: address(0),
            config: abi.encode("ledger fixture")
        });
    }

    function _json(string memory uri) private pure returns (string memory) {
        bytes memory source = bytes(uri);
        bytes memory prefix = bytes("data:application/json;base64,");
        require(source.length > prefix.length, "missing encoded metadata");
        bytes memory encoded = new bytes(source.length - prefix.length);
        for (uint256 i; i < prefix.length; ++i) {
            require(source[i] == prefix[i], "wrong metadata prefix");
        }
        for (uint256 i; i < encoded.length; ++i) {
            encoded[i] = source[i + prefix.length];
        }
        return string(Base64.decode(string(encoded)));
    }
}
