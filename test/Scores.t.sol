// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {IERC721Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";
import {IERC721Receiver} from "@openzeppelin/contracts/token/ERC721/IERC721Receiver.sol";
import {ECDSA} from "@openzeppelin/contracts/utils/cryptography/ECDSA.sol";
import {Base} from "./utils/Base.sol";
import {Market} from "../src/Market.sol";
import {IActionsMetadata} from "../src/Actions.sol";
import {Order, OrderState} from "../src/Order.sol";
import {ExchangeAction} from "../actions/ExchangeAction.sol";
import {ReservedAction} from "../actions/ReservedAction.sol";
import {ActionBase} from "../actions/ActionBase.sol";
import {ActionsMetadata} from "../periphery/ActionsMetadata.sol";
import {ActionsRenderer} from "../periphery/ActionsRenderer.sol";
import {ScoreRenderer} from "../scores/ScoreRenderer.sol";
import {Scores} from "../scores/Scores.sol";

/// A contract wallet: ERC-1271 accepts its owner's ECDSA signature. A party the system accepts by
/// design, so a real contract, not a stand-in.
contract Wallet1271 {
    address immutable owner;

    constructor(address owner_) {
        owner = owner_;
    }

    function isValidSignature(bytes32 hash, bytes calldata sig) external view returns (bytes4) {
        (address s, ECDSA.RecoverError e,) = ECDSA.tryRecoverCalldata(hash, sig);
        return e == ECDSA.RecoverError.NoError && s == owner ? bytes4(0x1626ba7e) : bytes4(0xffffffff);
    }

    function onERC721Received(address, address, uint256, bytes calldata) external pure returns (bytes4) {
        return IERC721Receiver.onERC721Received.selector;
    }

    function claim(Scores s, address to) external {
        s.claim(to);
    }
}

/// An action that makes its own order try to mint scores through `Order.call`: its own (the
/// ordinary path) or, for an order it ended, its archive.
/// Completes on any execution and moves nothing: an executed order whose owner is another order.
contract CompleteAction is ActionBase {
    constructor(Market m) ActionBase(m) {}

    function onActivate(address order, bytes calldata) external view returns (bytes memory) {
        _activating(order);
        return "";
    }

    function onExecute(address actor, uint256 value, bytes calldata config, bytes calldata terms, bytes calldata)
        external
        view
        returns (bool, bytes memory)
    {
        _executing(actor, value, config, terms);
        return (true, "");
    }

    function onRelease(address, address, bytes calldata, bytes calldata, bytes calldata) external pure returns (bytes memory) {
        return "";
    }
}

contract SelfClaimAction is ActionBase {
    Scores immutable scores;

    constructor(Market m, Scores s) ActionBase(m) {
        scores = s;
    }

    /// A nonempty config names another order whose Actions token the issuer escrows here: the only
    /// way an Actions token enters an order (D523).
    function onActivate(address order, bytes calldata config) external returns (bytes memory) {
        Order o = _activating(order);
        if (config.length != 0) _escrow(o, market.actions(), abi.decode(config, (uint256)));
        return "";
    }

    function onExecute(address actor, uint256 value, bytes calldata config, bytes calldata terms, bytes calldata input)
        external
        returns (bool, bytes memory)
    {
        Order o = _executing(actor, value, config, terms);
        (bool archive, address target) = abi.decode(input, (bool, address));
        o.call(
            address(scores),
            0,
            archive ? abi.encodeCall(Scores.claimExecutedAction, (target, address(o))) : abi.encodeCall(Scores.claim, (actor))
        );
        return (false, "");
    }

    function onRelease(address, address, bytes calldata, bytes calldata, bytes calldata) external pure returns (bytes memory) {
        return "";
    }
}

/// Probes the reservation at activation: records whether Market already marks the order, and
/// tries every claim path that names the order before it goes live.
contract ActivationProbe is ActionBase {
    Scores immutable scores;
    bool public markedDuringActivation;
    bytes4 public signedClaimError;

    constructor(Market m, Scores s) ActionBase(m) {
        scores = s;
    }

    function onActivate(address order, bytes calldata) external returns (bytes memory) {
        _activating(order);
        markedDuringActivation = market.isOrder(order);
        try scores.claimWithSignature(order, address(this), 0, block.timestamp, new bytes(65)) {}
        catch (bytes memory err) {
            signedClaimError = bytes4(err);
        }
        return "";
    }

    function onExecute(address, uint256, bytes calldata, bytes calldata, bytes calldata) external pure returns (bool, bytes memory) {
        return (false, "");
    }

    function onRelease(address, address, bytes calldata, bytes calldata, bytes calldata) external pure returns (bytes memory) {
        return "";
    }
}

/// Has no ERC-721 receiver hook, so a safe mint to it reverts.
contract NoReceiver {}

/// Looks like an executed order whose residual is the attacker, but Market never created it.
contract FakeOrder {
    address immutable who;

    constructor(address who_) {
        who = who_;
    }

    function state() external pure returns (OrderState) {
        return OrderState.Completed;
    }

    function residual() external view returns (address) {
        return who;
    }
}

/// A recipient that re-enters every mint path from its receiver hook.
contract ReentrantReceiver {
    Scores immutable scores;
    address public target;
    uint256 public reentryFailures;

    constructor(Scores s) {
        scores = s;
    }

    function claimArchive(address order) external {
        target = order;
        scores.claimExecutedAction(order, address(this));
    }

    function onERC721Received(address, address, uint256, bytes calldata) external returns (bytes4) {
        if (msg.sender != address(scores)) return IERC721Receiver.onERC721Received.selector;
        try scores.claimExecutedAction(target, address(this)) {}
        catch {
            ++reentryFailures;
        }
        try scores.claim(address(this)) {}
        catch {
            ++reentryFailures;
        }
        return IERC721Receiver.onERC721Received.selector;
    }
}

contract ScoresTest is Base {
    ScoreRenderer score;
    Scores scores;
    ActionsMetadata meta;
    ActionsRenderer actionsRenderer;

    uint256 alicePk = 0xA11CE;
    address alice;

    function setUp() public override {
        super.setUp();
        meta = new ActionsMetadata(address(this));
        market = new Market(IActionsMetadata(address(meta)));
        actions = market.actions();
        exchange = new ExchangeAction(market, fees);
        reserved = new ReservedAction(market);
        score = new ScoreRenderer();
        scores = new Scores(market, score);
        actionsRenderer = new ActionsRenderer(actions, score);
        meta.setRenderer(actionsRenderer);
        alice = vm.addr(alicePk);
    }

    // ---- ordinary claims ----

    function test_selfClaim_mintsCanonicalId_andTransfersKeepTheSubject() public {
        vm.prank(alice);
        scores.claim(alice);
        uint256 id = uint256(uint160(alice));
        assertEq(scores.ownerOf(id), alice);
        assertEq(scores.balanceOf(alice), 1);

        string memory before = scores.tokenURI(id);
        vm.prank(alice);
        scores.transferFrom(alice, holder, id);
        assertEq(scores.ownerOf(id), holder);
        assertEq(scores.tokenURI(id), before, "subject is fixed");
        // The new owner holds alice's score, not alice's address; its own call mints its own score.
        vm.prank(holder);
        scores.claim(holder);
        assertEq(scores.ownerOf(uint160(holder)), holder);
        assertEq(scores.ownerOf(id), holder);
    }

    function test_selfClaim_toAnotherRecipient_andOnlyOnce() public {
        vm.prank(alice);
        scores.claim(holder);
        assertEq(scores.ownerOf(uint160(alice)), holder);
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721InvalidSender.selector, address(0)));
        scores.claim(alice);
    }

    function test_claimToZero_reverts() public {
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721InvalidReceiver.selector, address(0)));
        scores.claim(address(0));
    }

    function test_strangerCannotClaimAnotherAddress() public {
        // A stranger's call always mints the stranger's own score; there is no path that names
        // another subject without its signature.
        vm.prank(attacker);
        scores.claim(attacker);
        assertEq(scores.ownerOf(uint160(attacker)), attacker);
        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721NonexistentToken.selector, uint256(uint160(alice))));
        scores.ownerOf(uint160(alice));
    }

    // ---- signatures ----

    function _digest(Scores s, address subject, address recipient, uint256 deadline) internal view returns (bytes32) {
        return _digest(s, subject, recipient, 0, deadline);
    }

    function _digest(Scores s, address subject, address recipient, uint256 nonce, uint256 deadline)
        internal
        view
        returns (bytes32)
    {
        return _typed(
            s,
            keccak256(
                abi.encode(
                    keccak256("Claim(address subject,address recipient,uint256 nonce,uint256 deadline)"),
                    subject,
                    recipient,
                    nonce,
                    deadline
                )
            )
        );
    }

    function _archiveDigest(Scores s, address order, address beneficiary, address recipient, uint256 nonce, uint256 deadline)
        internal
        view
        returns (bytes32)
    {
        return _typed(
            s,
            keccak256(
                abi.encode(
                    keccak256(
                        "ArchiveClaim(address action,address beneficiary,address recipient,uint256 nonce,uint256 deadline)"
                    ),
                    order,
                    beneficiary,
                    recipient,
                    nonce,
                    deadline
                )
            )
        );
    }

    function _typed(Scores s, bytes32 structHash) internal view returns (bytes32) {
        (, string memory name, string memory version, uint256 chainId, address verifying,,) = s.eip712Domain();
        bytes32 domain = keccak256(
            abi.encode(
                keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)"),
                keccak256(bytes(name)),
                keccak256(bytes(version)),
                chainId,
                verifying
            )
        );
        return keccak256(abi.encodePacked("\x19\x01", domain, structHash));
    }

    function _sign(uint256 pk, bytes32 digest) internal pure returns (bytes memory) {
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(pk, digest);
        return abi.encodePacked(r, s, v);
    }

    function test_signedClaim_byRelayer() public {
        uint256 deadline = block.timestamp + 1 hours;
        bytes memory sig = _sign(alicePk, _digest(scores, alice, holder, deadline));
        vm.prank(attacker); // anyone may relay
        scores.claimWithSignature(alice, holder, 0, deadline, sig);
        assertEq(scores.ownerOf(uint160(alice)), holder);

        // Replay: the nonce advanced with the mint.
        assertEq(scores.nonces(alice, scores.WALLET()), 1);
        vm.expectRevert(Scores.BadNonce.selector);
        scores.claimWithSignature(alice, holder, 0, deadline, sig);
    }

    function test_signedClaim_isBoundToRecipientSubjectDeadline() public {
        uint256 deadline = block.timestamp + 1 hours;
        bytes memory sig = _sign(alicePk, _digest(scores, alice, holder, deadline));
        vm.expectRevert(Scores.InvalidSignature.selector);
        scores.claimWithSignature(alice, attacker, 0, deadline, sig);
        vm.expectRevert(Scores.InvalidSignature.selector);
        scores.claimWithSignature(attacker, holder, 0, deadline, sig);
        vm.expectRevert(Scores.InvalidSignature.selector);
        scores.claimWithSignature(alice, holder, 0, deadline + 1, sig);
        // Signed by someone else for alice.
        bytes memory wrong = _sign(0xBAD, _digest(scores, alice, holder, deadline));
        vm.expectRevert(Scores.InvalidSignature.selector);
        scores.claimWithSignature(alice, holder, 0, deadline, wrong);
        vm.expectRevert(Scores.InvalidSignature.selector);
        scores.claimWithSignature(alice, holder, 0, deadline, hex"1234");
    }

    function test_signedClaim_expires() public {
        uint256 deadline = block.timestamp + 1 hours;
        bytes memory sig = _sign(alicePk, _digest(scores, alice, holder, deadline));
        skip(1 hours + 1);
        vm.expectRevert(Scores.SignatureExpired.selector);
        scores.claimWithSignature(alice, holder, 0, deadline, sig);
    }

    function test_signedClaim_isBoundToChainAndContract() public {
        uint256 deadline = block.timestamp + 1 hours;
        bytes memory sig = _sign(alicePk, _digest(scores, alice, holder, deadline));
        Scores other = new Scores(market, score);
        vm.expectRevert(Scores.InvalidSignature.selector);
        other.claimWithSignature(alice, holder, 0, deadline, sig);
        vm.chainId(block.chainid + 1);
        vm.expectRevert(Scores.InvalidSignature.selector);
        scores.claimWithSignature(alice, holder, 0, deadline, sig);
    }

    function test_zeroSubject_neverMints() public {
        uint256 deadline = block.timestamp + 1 hours;
        vm.expectRevert(Scores.ZeroSubject.selector);
        scores.claimWithSignature(address(0), holder, 0, deadline, new bytes(65));
        // Still renders.
        assertGt(bytes(scores.svg(address(0))).length, 0);
    }

    function test_contractWallet_erc1271_andSelfCall() public {
        Wallet1271 w = new Wallet1271(alice);
        uint256 deadline = block.timestamp + 1 hours;
        // A signature from the wallet's owner, checked by the wallet itself.
        bytes memory sig = _sign(alicePk, _digest(scores, address(w), address(w), deadline));
        scores.claimWithSignature(address(w), address(w), 0, deadline, sig);
        assertEq(scores.ownerOf(uint160(address(w))), address(w));

        Wallet1271 w2 = new Wallet1271(alice);
        bytes memory bad = _sign(0xBAD, _digest(scores, address(w2), address(w2), deadline));
        vm.expectRevert(Scores.InvalidSignature.selector);
        scores.claimWithSignature(address(w2), address(w2), 0, deadline, bad);
        // The contract may also act for itself.
        w2.claim(scores, address(w2));
        assertEq(scores.ownerOf(uint160(address(w2))), address(w2));
    }

    /// A key that signs ECDSA for an address that also has code (an EIP-7702 account) is accepted.
    function test_delegatedEoa_ecdsaStillWorks() public {
        vm.etch(alice, abi.encodePacked(hex"ef0100", address(0xff)));
        uint256 deadline = block.timestamp + 1 hours;
        scores.claimWithSignature(alice, holder, 0, deadline, _sign(alicePk, _digest(scores, alice, holder, deadline)));
        assertEq(scores.ownerOf(uint160(alice)), holder);
    }

    // ---- nonces and purposes ----

    function test_cancelNonce_revokesOutstandingSignatures() public {
        uint256 deadline = block.timestamp + 1 hours;
        bytes memory sig = _sign(alicePk, _digest(scores, alice, holder, 0, deadline));
        uint8 wallet = scores.WALLET();
        vm.prank(alice);
        scores.cancelNonce(wallet);
        vm.expectRevert(Scores.BadNonce.selector);
        scores.claimWithSignature(alice, holder, 0, deadline, sig);
        // Only alice's own wallet sequence moved.
        assertEq(scores.nonces(alice, scores.ARCHIVE()), 0);
        assertEq(scores.nonces(holder, scores.WALLET()), 0);
        scores.claimWithSignature(alice, holder, 1, deadline, _sign(alicePk, _digest(scores, alice, holder, 1, deadline)));
        assertEq(scores.ownerOf(uint160(alice)), holder);
        vm.expectRevert(Scores.BadNonce.selector);
        scores.cancelNonce(2);
    }

    /// A rejected safe receiver reverts the whole claim: the nonce and the score stay available.
    function test_rejectedReceiver_keepsNonceAndEligibility() public {
        address sink = address(new NoReceiver());
        uint256 deadline = block.timestamp + 1 hours;
        bytes memory sig = _sign(alicePk, _digest(scores, alice, sink, 0, deadline));
        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721InvalidReceiver.selector, sink));
        scores.claimWithSignature(alice, sink, 0, deadline, sig);
        assertEq(scores.nonces(alice, scores.WALLET()), 0);
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721InvalidReceiver.selector, sink));
        scores.claim(sink);
        scores.claimWithSignature(alice, holder, 0, deadline, _sign(alicePk, _digest(scores, alice, holder, 0, deadline)));
        assertEq(scores.ownerOf(uint160(alice)), holder);
    }

    /// A wallet claim signature is never an archive claim signature, and the reverse.
    function test_walletAndArchiveSignaturesAreNotInterchangeable() public {
        Order o = _listSale(seller, 1, 1 ether);
        _buyAndClaim(o, buyer, alice, 1 ether);
        assertEq(scores.archiveClaimant(address(o)), alice);
        uint256 deadline = block.timestamp + 1 hours;
        // Alice's wallet claim for herself cannot mint the order's archive.
        bytes memory walletSig = _sign(alicePk, _digest(scores, alice, holder, 0, deadline));
        vm.expectRevert(Scores.InvalidSignature.selector);
        scores.claimExecutedActionWithSignature(address(o), holder, 0, deadline, walletSig);
        // Her archive signature cannot mint her own score.
        bytes memory archiveSig = _sign(alicePk, _archiveDigest(scores, address(o), alice, holder, 0, deadline));
        vm.expectRevert(Scores.InvalidSignature.selector);
        scores.claimWithSignature(alice, holder, 0, deadline, archiveSig);
        // Both still work for their own purpose, each on its own nonce.
        scores.claimExecutedActionWithSignature(address(o), holder, 0, deadline, archiveSig);
        scores.claimWithSignature(alice, holder, 0, deadline, walletSig);
        assertEq(scores.ownerOf(_id(o)), holder);
        assertEq(scores.ownerOf(uint160(alice)), holder);
        assertEq(scores.nonces(alice, scores.WALLET()), 1);
        assertEq(scores.nonces(alice, scores.ARCHIVE()), 1);
    }

    // ---- signed archive claims ----

    function test_signedArchive_byRelayer_boundToRecipientAndBeneficiary() public {
        Order o = _listSale(seller, 1, 1 ether);
        _buyAndClaim(o, attacker, alice, 1 ether); // the payer is a relayer; alice is entitled
        uint256 deadline = block.timestamp + 1 hours;
        bytes memory sig = _sign(alicePk, _archiveDigest(scores, address(o), alice, holder, 0, deadline));
        vm.startPrank(attacker);
        vm.expectRevert(Scores.InvalidSignature.selector);
        scores.claimExecutedActionWithSignature(address(o), attacker, 0, deadline, sig);
        // The seller (issuer) and the payer cannot authorize it.
        uint256 sellerPk = 0x5E11E8;
        bytes memory other = _sign(sellerPk, _archiveDigest(scores, address(o), vm.addr(sellerPk), holder, 0, deadline));
        vm.expectRevert(Scores.InvalidSignature.selector);
        scores.claimExecutedActionWithSignature(address(o), holder, 0, deadline, other);
        // Expired.
        vm.warp(deadline + 1);
        vm.expectRevert(Scores.SignatureExpired.selector);
        scores.claimExecutedActionWithSignature(address(o), holder, 0, deadline, sig);
        vm.warp(T0);
        scores.claimExecutedActionWithSignature(address(o), holder, 0, deadline, sig);
        vm.stopPrank();
        assertEq(scores.ownerOf(_id(o)), holder);
        // Claimed: no beneficiary is left, so a replay is refused before its signature is read.
        vm.expectRevert(Scores.NotEntitled.selector);
        scores.claimExecutedActionWithSignature(address(o), holder, 1, deadline, sig);
    }

    function test_signedArchive_contractWalletBeneficiary_andRejectedReceiver() public {
        Wallet1271 w = new Wallet1271(alice);
        Order o = _listSale(seller, 1, 1 ether);
        _buyAndClaim(o, buyer, address(w), 1 ether);
        assertEq(scores.archiveClaimant(address(o)), address(w));
        uint256 deadline = block.timestamp + 1 hours;
        address sink = address(new NoReceiver());
        bytes memory toSink = _sign(alicePk, _archiveDigest(scores, address(o), address(w), sink, 0, deadline));
        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721InvalidReceiver.selector, sink));
        scores.claimExecutedActionWithSignature(address(o), sink, 0, deadline, toSink);
        assertEq(scores.archiveClaimant(address(o)), address(w), "still eligible");
        assertEq(scores.nonces(address(w), scores.ARCHIVE()), 0);
        scores.claimExecutedActionWithSignature(
            address(o), address(w), 0, deadline, _sign(alicePk, _archiveDigest(scores, address(o), address(w), address(w), 0, deadline))
        );
        assertEq(scores.ownerOf(_id(o)), address(w));
    }

    /// Market marks an order before its action's activation callback runs, so a claim naming the
    /// order from inside that callback is already refused.
    function test_reservationPrecedesActivationCallback() public {
        ActivationProbe probe = new ActivationProbe(market, scores);
        Order o = _create(seller, _spec(address(probe), 0, ""), 0);
        assertTrue(probe.markedDuringActivation());
        assertEq(probe.signedClaimError(), Scores.ActionSubject.selector);
        assertTrue(market.isOrder(address(o)));
    }

    /// Execution never calls Scores.
    function test_executionMakesNoScoresCall() public {
        Order o = _listSale(seller, 1, 1 ether);
        vm.expectCall(address(scores), "", 0);
        _buyAndClaim(o, buyer, buyer, 1 ether);
        assertEq(uint8(o.state()), uint8(OrderState.Completed));
    }

    /// An archive mint that fails at the receiver leaves the executed order and its entitlement
    /// as they were; the archive stays claimable to another recipient.
    function test_rejectedArchiveReceiver_keepsEntitlement() public {
        Order o = _listSale(seller, 1, 1 ether);
        address sink = address(new NoReceiver());
        _buyAndClaim(o, buyer, buyer, 1 ether);
        vm.prank(buyer);
        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721InvalidReceiver.selector, sink));
        scores.claimExecutedAction(address(o), sink);
        assertEq(scores.archiveClaimant(address(o)), buyer);
        vm.prank(buyer);
        scores.claimExecutedAction(address(o), buyer);
        assertEq(scores.ownerOf(_id(o)), buyer);
    }

    // ---- reservation of Action subjects ----

    function test_orders_cannotTakeTheOrdinaryPath() public {
        SelfClaimAction a = new SelfClaimAction(market, scores);
        Order o = _create(seller, _spec(address(a), 0, ""), 0);
        // Live order calling claim() for itself through Order.call.
        vm.prank(seller);
        vm.expectRevert(Scores.ActionSubject.selector);
        o.execute(abi.encode(false, address(0)));
        // No signature path either: the reservation is checked before any signature.
        vm.expectRevert(Scores.ActionSubject.selector);
        scores.claimWithSignature(address(o), seller, 0, block.timestamp + 1, new bytes(65));
    }

    function test_futureOrderAddress_cannotBePreempted() public {
        // The next order's CREATE address has no code and no known key: neither path can mint it.
        address next = vm.computeCreateAddress(address(market), vm.getNonce(address(market)));
        bytes memory forged = _sign(0xBAD, _digest(scores, next, attacker, block.timestamp + 1));
        vm.expectRevert(Scores.InvalidSignature.selector);
        scores.claimWithSignature(next, attacker, 0, block.timestamp + 1, forged);
        Order o = _listSale(seller, 1, 1 ether);
        assertEq(address(o), next);
        vm.expectRevert(Scores.NotExecuted.selector);
        scores.archiveClaimant(address(o));
    }

    // ---- archives ----

    function _buyAndClaim(Order o, address payer, address recipient, uint256 price) internal {
        vm.prank(payer);
        o.execute{value: price}(abi.encode(ExchangeAction.SaleMode.BuyAndClaim, recipient, price, uint64(0)));
    }

    function test_archive_saleGoesToTheBuyer_notSellerOrPayer() public {
        Order o = _listSale(seller, 1, 1 ether);
        vm.expectRevert(Scores.NotExecuted.selector);
        scores.claimExecutedAction(address(o), seller);

        // A relayer pays; the record and the archive right go to the named recipient.
        _buyAndClaim(o, attacker, buyer, 1 ether);
        assertEq(scores.archiveClaimant(address(o)), buyer);
        vm.prank(seller);
        vm.expectRevert(Scores.NotEntitled.selector);
        scores.claimExecutedAction(address(o), seller);
        vm.prank(attacker);
        vm.expectRevert(Scores.NotEntitled.selector);
        scores.claimExecutedAction(address(o), attacker);

        vm.prank(buyer);
        scores.claimExecutedAction(address(o), holder);
        assertEq(scores.ownerOf(_id(o)), holder);
        assertEq(scores.archiveClaimant(address(o)), address(0));
        vm.prank(buyer);
        vm.expectRevert(Scores.NotEntitled.selector);
        scores.claimExecutedAction(address(o), buyer);

        // The Actions record and the Score are separate tokens.
        assertEq(actions.ownerOf(_id(o)), buyer);
        vm.prank(holder);
        scores.transferFrom(holder, bidder, _id(o));
        assertEq(actions.ownerOf(_id(o)), buyer);
    }

    /// A bid's Actions token sold on before execution: the holder at execution is entitled; the
    /// original bidder and the seller who executed are not.
    function test_archive_bidTransferredBeforeExecution_delegatedExecutor() public {
        Order o = _bid(0.5 ether, 1, 0.5 ether);
        vm.prank(bidder);
        actions.transferFrom(bidder, holder, _id(o));
        nft.mint(seller, 9);
        vm.startPrank(seller);
        nft.approve(address(exchange), 9);
        o.execute(abi.encode(uint256(9), uint256(0), seller));
        vm.stopPrank();
        assertEq(uint8(o.state()), uint8(OrderState.Completed));
        assertEq(scores.archiveClaimant(address(o)), holder);
        // A transfer of the kept record after execution does not move the right.
        vm.prank(holder);
        actions.transferFrom(holder, attacker, _id(o));
        vm.prank(attacker);
        vm.expectRevert(Scores.NotEntitled.selector);
        scores.claimExecutedAction(address(o), attacker);
        vm.prank(bidder);
        vm.expectRevert(Scores.NotEntitled.selector);
        scores.claimExecutedAction(address(o), bidder);
        vm.prank(holder);
        scores.claimExecutedAction(address(o), holder);
        assertEq(scores.ownerOf(_id(o)), holder);
    }

    function test_archive_partialBid_canceled_expired_failed_doNotQualify() public {
        // Partly executed bid stays live.
        Order bid = _bid(0.1 ether, 2, 0.2 ether);
        nft.mint(seller, 3);
        vm.startPrank(seller);
        nft.approve(address(exchange), 3);
        bid.execute(abi.encode(uint256(3), uint256(0), seller));
        vm.stopPrank();
        vm.expectRevert(Scores.NotExecuted.selector);
        scores.archiveClaimant(address(bid));

        // Canceled.
        Order c = _listSale(seller, 4, 1 ether);
        vm.prank(seller);
        c.cancel();
        vm.prank(seller);
        vm.expectRevert(Scores.NotExecuted.selector);
        scores.claimExecutedAction(address(c), seller);
        // Still reserved: the canceled order's own address cannot take the ordinary path.
        vm.expectRevert(Scores.ActionSubject.selector);
        scores.claimWithSignature(address(c), seller, 0, block.timestamp + 1, new bytes(65));

        // Expired and finalized.
        Order e = _listToken(seller, address(nft), _mintTo(seller, 5), _fixed(1 ether), uint64(T0 + 1 days));
        vm.warp(T0 + 2 days);
        e.finalizeExpiry();
        vm.expectRevert(Scores.NotExecuted.selector);
        scores.archiveClaimant(address(e));

        // A failed execution (underpaid) rolls back: still live, no entitlement.
        vm.warp(T0);
        Order f = _listSale(seller, 6, 1 ether);
        vm.prank(buyer);
        vm.expectRevert();
        f.execute{value: 0.5 ether}(abi.encode(ExchangeAction.SaleMode.BuyAndClaim, buyer, 1 ether, uint64(0)));
        vm.expectRevert(Scores.NotExecuted.selector);
        scores.archiveClaimant(address(f));
    }

    function test_archive_fakeOrderAndPlainAddressRefused() public {
        FakeOrder fake = new FakeOrder(attacker);
        vm.prank(attacker);
        vm.expectRevert(Scores.NotAction.selector);
        scores.claimExecutedAction(address(fake), attacker);
        vm.prank(alice);
        vm.expectRevert(Scores.NotAction.selector);
        scores.claimExecutedAction(alice, alice);
    }

    function test_archive_reentrantReceiver_mintsOnce() public {
        Order o = _listSale(seller, 1, 1 ether);
        ReentrantReceiver r = new ReentrantReceiver(scores);
        vm.deal(address(r), 1 ether);
        _buyAndClaim(o, buyer, address(r), 1 ether);
        assertEq(scores.archiveClaimant(address(o)), address(r));
        r.claimArchive(address(o));
        assertEq(scores.ownerOf(_id(o)), address(r));
        // Re-entering the archive failed (already minted); its own ordinary claim succeeded, and
        // that mint's own hook failed both again.
        assertEq(r.reentryFailures(), 3);
        assertEq(scores.ownerOf(uint160(address(r))), address(r));
        assertEq(scores.balanceOf(address(r)), 2);
    }

    /// An order whose action routes Scores calls: it can claim another order's archive when it is
    /// that order's residual, but never its own score through the ordinary path.
    function test_archive_orderAsResidual_canClaimThroughItsAction() public {
        SelfClaimAction a = new SelfClaimAction(market, scores);
        // The inner order completes without delivering anything (an order receives no NFT from
        // ExchangeAction, D522); the router escrows its Actions token at activation (D523).
        CompleteAction c = new CompleteAction(market);
        Order inner = _create(seller, _spec(address(c), 0, ""), 0);
        vm.prank(seller);
        actions.approve(address(a), _id(inner));
        Order router = _create(seller, _spec(address(a), 0, abi.encode(_id(inner))), 0);
        assertEq(actions.ownerOf(_id(inner)), address(router));
        inner.execute("");
        assertEq(scores.archiveClaimant(address(inner)), address(router));
        vm.prank(seller);
        router.execute(abi.encode(true, address(inner)));
        assertEq(scores.ownerOf(_id(inner)), address(router));
    }

    // ---- metadata ----

    function test_tokenURI_ordinaryAndArchive_sameImageAsActions() public {
        vm.prank(alice);
        scores.claim(alice);
        string memory j = _json(scores.tokenURI(uint160(alice)));
        _has(j, '{"trait_type":"origin","value":"Wallet claim"}');
        _has(j, '{"trait_type":"renderer","value":"shared-phrases-0.1.0"}');
        _has(j, string.concat('{"trait_type":"subject","value":"', vm.toString(alice), '"}'));
        _hasNot(j, "beneficiary");
        _has(j, '"name":"Score 0x');
        assertEq(_svgOf(j), score.svg(alice));

        Order o = _listSale(seller, 1, 1 ether);
        string memory actionImage = _svgOf(_json(actions.tokenURI(_id(o))));
        _buyAndClaim(o, buyer, buyer, 1 ether);
        vm.prank(buyer);
        scores.claimExecutedAction(address(o), buyer);
        string memory sj = _json(scores.tokenURI(_id(o)));
        _has(sj, '{"trait_type":"origin","value":"Action archive"}');
        _has(sj, string.concat('{"trait_type":"beneficiary","value":"', vm.toString(buyer), '"}'));
        assertEq(_svgOf(sj), actionImage, "one address, one image in both collections");
        assertEq(_svgOf(_json(actions.tokenURI(_id(o)))), actionImage);
    }

    function test_tokenURI_unmintedAndOutOfRange() public {
        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721NonexistentToken.selector, uint256(uint160(alice))));
        scores.tokenURI(uint160(alice));
        uint256 big = uint256(type(uint160).max) + 1;
        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721NonexistentToken.selector, big));
        scores.tokenURI(big);
        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721NonexistentToken.selector, big));
        scores.ownerOf(big);
    }

    // ---- helpers ----

    function _mintTo(address to, uint256 id) internal returns (uint256) {
        nft.mint(to, id);
        return id;
    }

    function _json(string memory uri) internal pure returns (string memory) {
        bytes memory u = bytes(uri);
        bytes memory p = bytes("data:application/json;base64,");
        for (uint256 i; i < p.length; ++i) assertEq(u[i], p[i], "data uri prefix");
        bytes memory b64 = new bytes(u.length - p.length);
        for (uint256 i; i < b64.length; ++i) b64[i] = u[p.length + i];
        return string(Base64Decode.decode(b64));
    }

    function _svgOf(string memory json) internal pure returns (string memory) {
        bytes memory j = bytes(json);
        bytes memory key = bytes('"image":"data:image/svg+xml;base64,');
        uint256 start = _find(j, key) + key.length;
        uint256 end = start;
        while (j[end] != '"') ++end;
        bytes memory b64 = new bytes(end - start);
        for (uint256 i; i < b64.length; ++i) b64[i] = j[start + i];
        return string(Base64Decode.decode(b64));
    }

    function _hasNot(string memory hay, string memory needle) internal pure {
        assertEq(_find(bytes(hay), bytes(needle)), type(uint256).max, needle);
    }

    function _has(string memory hay, string memory needle) internal pure {
        assertTrue(_find(bytes(hay), bytes(needle)) != type(uint256).max, needle);
    }

    function _find(bytes memory hay, bytes memory needle) internal pure returns (uint256) {
        if (needle.length > hay.length) return type(uint256).max;
        for (uint256 i; i <= hay.length - needle.length; ++i) {
            bool ok = true;
            for (uint256 k; k < needle.length && ok; ++k) {
                if (hay[i + k] != needle[k]) ok = false;
            }
            if (ok) return i;
        }
        return type(uint256).max;
    }
}

library Base64Decode {
    function decode(bytes memory s) internal pure returns (bytes memory out) {
        uint256 pad = s.length != 0 && s[s.length - 1] == "=" ? (s[s.length - 2] == "=" ? 2 : 1) : 0;
        out = new bytes(s.length / 4 * 3 - pad);
        uint256 o;
        for (uint256 i; i < s.length; i += 4) {
            uint256 n = (_v(s[i]) << 18) | (_v(s[i + 1]) << 12) | (_v(s[i + 2]) << 6) | _v(s[i + 3]);
            for (uint256 k; k < 3 && o < out.length; ++k) out[o++] = bytes1(uint8(n >> (16 - 8 * k)));
        }
    }

    function _v(bytes1 c) private pure returns (uint256) {
        if (c >= "A" && c <= "Z") return uint8(c) - 65;
        if (c >= "a" && c <= "z") return uint8(c) - 71;
        if (c >= "0" && c <= "9") return uint8(c) + 4;
        if (c == "+") return 62;
        if (c == "/") return 63;
        return 0;
    }
}
