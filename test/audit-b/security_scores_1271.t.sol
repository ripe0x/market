// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {IERC721Receiver} from "@openzeppelin/contracts/token/ERC721/IERC721Receiver.sol";
import {IERC1271} from "@openzeppelin/contracts/interfaces/IERC1271.sol";
import {ECDSA} from "@openzeppelin/contracts/utils/cryptography/ECDSA.sol";
import {Market} from "../../src/Market.sol";
import {Order, OrderSpec} from "../../src/Order.sol";
import {IActionsMetadata} from "../../src/Actions.sol";
import {ReservedAction} from "../../actions/ReservedAction.sol";
import {Artwork} from "../../examples/Artwork.sol";
import {Scores} from "../../scores/Scores.sol";
import {ScoreRenderer} from "../../scores/ScoreRenderer.sol";
import {IReservedActionTarget} from "../../reservations/IReservedActionTarget.sol";

// An untrusted but functioning ERC-1271 wallet: its owner EOA authorizes typed digests.
contract Audit1271Wallet is IERC1271 {
    address public immutable owner;

    constructor(address owner_) {
        owner = owner_;
    }

    function isValidSignature(bytes32 digest, bytes calldata signature) external view returns (bytes4) {
        (address signer, ECDSA.RecoverError err,) = ECDSA.tryRecoverCalldata(digest, signature);
        return
            err == ECDSA.RecoverError.NoError && signer == owner
                ? IERC1271.isValidSignature.selector
                : bytes4(0xffffffff);
    }

    function cancelWalletNonce(Scores scores) external {
        require(msg.sender == owner, "not wallet owner");
        scores.cancelNonce(scores.WALLET());
    }
}

// A delegated EOA can retain its ECDSA authority even if its delegate rejects ERC-1271.
contract Rejecting7702Delegate is IERC1271 {
    function isValidSignature(bytes32, bytes calldata) external pure returns (bytes4) {
        return bytes4(0xffffffff);
    }
}

// A recipient tries the identical signed mint again during ERC721 receipt.
contract ScoreReplayReceiver is IERC721Receiver {
    Scores public immutable scores;
    address public subject;
    uint256 public nonce;
    uint256 public deadline;
    bytes public signature;
    uint256 public rejectedReplays;

    constructor(Scores scores_) {
        scores = scores_;
    }

    function setClaim(address subject_, uint256 nonce_, uint256 deadline_, bytes calldata signature_) external {
        subject = subject_;
        nonce = nonce_;
        deadline = deadline_;
        signature = signature_;
    }

    function onERC721Received(address, address, uint256, bytes calldata) external returns (bytes4) {
        require(msg.sender == address(scores), "wrong collection");
        (bool ok, bytes memory ret) = address(scores)
            .call(abi.encodeCall(Scores.claimWithSignature, (subject, address(this), nonce, deadline, signature)));
        bytes4 selector;
        if (ret.length >= 4) {
            assembly ("memory-safe") {
                selector := mload(add(ret, 0x20))
            }
        }
        require(!ok && selector == Scores.BadNonce.selector, "replay accepted");
        ++rejectedReplays;
        return IERC721Receiver.onERC721Received.selector;
    }
}

contract SecurityScores1271Test is Test {
    uint256 private constant OWNER_KEY = 0xA11CE;
    bytes32 private constant DOMAIN_TYPEHASH =
        keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)");

    function test_1271WalletClaimBindsChainAndRejectsReceiverReplay() external {
        vm.warp(1_800_000_000);
        vm.chainId(1);
        Market market = new Market(IActionsMetadata(address(0)));
        Scores scores = new Scores(market, new ScoreRenderer());
        Audit1271Wallet wallet = new Audit1271Wallet(vm.addr(OWNER_KEY));
        ScoreReplayReceiver receiver = new ScoreReplayReceiver(scores);
        uint256 deadline = 1_800_000_100;
        bytes32 claimHash =
            keccak256(abi.encode(scores.CLAIM_TYPEHASH(), address(wallet), address(receiver), uint256(0), deadline));
        bytes memory sig = _sign(scores, claimHash);
        receiver.setClaim(address(wallet), 0, deadline, sig);

        vm.chainId(2);
        vm.expectRevert(Scores.InvalidSignature.selector);
        scores.claimWithSignature(address(wallet), address(receiver), 0, deadline, sig);
        assertEq(scores.nonces(address(wallet), scores.WALLET()), 0);

        vm.chainId(1);
        scores.claimWithSignature(address(wallet), address(receiver), 0, deadline, sig);
        assertEq(scores.ownerOf(uint160(address(wallet))), address(receiver));
        assertEq(scores.nonces(address(wallet), scores.WALLET()), 1);
        assertEq(receiver.rejectedReplays(), 1);
    }

    function test_1271ArchiveClaimUsesSeparateNonceAndFixedBeneficiary() external {
        vm.warp(1_800_000_000);
        vm.chainId(1);
        Market market = new Market(IActionsMetadata(address(0)));
        Scores scores = new Scores(market, new ScoreRenderer());
        Audit1271Wallet wallet = new Audit1271Wallet(vm.addr(OWNER_KEY));
        ReservedAction reserved = new ReservedAction(market);
        Artwork art = new Artwork(address(this));
        art.mint(address(this), 1);
        art.approve(address(reserved), 1);

        ReservedAction.Config memory c = ReservedAction.Config({
            target: IReservedActionTarget(address(art)),
            operation: art.operation(1, art.PALETTE(), uint256(1) << 7),
            price: 0,
            targetValue: 0,
            ownerOnly: false
        });
        Order order = market.create(OrderSpec(address(reserved), 0, abi.encode(c)), address(wallet));
        order.execute(abi.encode(uint8(7)));
        assertEq(order.residual(), address(wallet));
        assertEq(scores.archiveClaimant(address(order)), address(wallet));

        address recipient = address(0xBEEF);
        uint256 deadline = 1_800_000_100;
        bytes32 claimHash = keccak256(
            abi.encode(
                scores.ARCHIVE_CLAIM_TYPEHASH(), address(order), address(wallet), recipient, uint256(0), deadline
            )
        );
        bytes memory sig = _sign(scores, claimHash);
        scores.claimExecutedActionWithSignature(address(order), recipient, 0, deadline, sig);
        assertEq(scores.ownerOf(uint160(address(order))), recipient);
        assertEq(scores.nonces(address(wallet), scores.ARCHIVE()), 1);
        assertEq(scores.nonces(address(wallet), scores.WALLET()), 0);
        assertEq(scores.archiveClaimant(address(order)), address(0));
    }

    function test_7702DelegatedSubjectCanUseItsOwnEcdsaSignature() external {
        vm.warp(1_800_000_000);
        vm.chainId(1);
        Market market = new Market(IActionsMetadata(address(0)));
        Scores scores = new Scores(market, new ScoreRenderer());
        Rejecting7702Delegate delegate = new Rejecting7702Delegate();
        address subject = vm.addr(OWNER_KEY);
        address recipient = address(0xBEEF);
        uint256 deadline = 1_800_000_100;
        bytes32 claimHash = keccak256(abi.encode(scores.CLAIM_TYPEHASH(), subject, recipient, uint256(0), deadline));
        bytes memory sig = _sign(scores, claimHash);

        vm.signAndAttachDelegation(address(delegate), OWNER_KEY);
        scores.claimWithSignature(subject, recipient, 0, deadline, sig);
        assertEq(subject.code.length, 23);
        assertEq(scores.ownerOf(uint160(subject)), recipient);
        assertEq(scores.nonces(subject, scores.WALLET()), 1);
    }

    function test_1271CancelNonceAndInclusiveDeadlineBoundary() external {
        vm.warp(1_800_000_000);
        vm.chainId(1);
        Market market = new Market(IActionsMetadata(address(0)));
        Scores scores = new Scores(market, new ScoreRenderer());
        Audit1271Wallet wallet = new Audit1271Wallet(vm.addr(OWNER_KEY));
        address recipient = address(0xBEEF);
        uint256 deadline = 1_800_000_100;

        bytes32 oldHash =
            keccak256(abi.encode(scores.CLAIM_TYPEHASH(), address(wallet), recipient, uint256(0), deadline));
        bytes memory oldSig = _sign(scores, oldHash);
        vm.prank(vm.addr(OWNER_KEY));
        wallet.cancelWalletNonce(scores);
        assertEq(scores.nonces(address(wallet), scores.WALLET()), 1);

        vm.warp(deadline);
        vm.expectRevert(Scores.BadNonce.selector);
        scores.claimWithSignature(address(wallet), recipient, 0, deadline, oldSig);
        bytes32 currentHash =
            keccak256(abi.encode(scores.CLAIM_TYPEHASH(), address(wallet), recipient, uint256(1), deadline));
        scores.claimWithSignature(address(wallet), recipient, 1, deadline, _sign(scores, currentHash));
        assertEq(scores.ownerOf(uint160(address(wallet))), recipient);
        assertEq(scores.nonces(address(wallet), scores.WALLET()), 2);

        Audit1271Wallet lateWallet = new Audit1271Wallet(vm.addr(OWNER_KEY));
        bytes32 lateHash =
            keccak256(abi.encode(scores.CLAIM_TYPEHASH(), address(lateWallet), recipient, uint256(0), deadline));
        bytes memory lateSig = _sign(scores, lateHash);
        vm.warp(deadline + 1);
        vm.expectRevert(Scores.SignatureExpired.selector);
        scores.claimWithSignature(address(lateWallet), recipient, 0, deadline, lateSig);
        assertEq(scores.nonces(address(lateWallet), scores.WALLET()), 0);
    }

    function _sign(Scores scores, bytes32 structHash) private returns (bytes memory) {
        bytes32 domain = keccak256(
            abi.encode(
                DOMAIN_TYPEHASH, keccak256(bytes("Scores")), keccak256(bytes("1")), block.chainid, address(scores)
            )
        );
        bytes32 digest = keccak256(abi.encodePacked("\x19\x01", domain, structHash));
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(OWNER_KEY, digest);
        return abi.encodePacked(r, s, v);
    }
}
