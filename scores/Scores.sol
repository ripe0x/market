// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {EIP712} from "@openzeppelin/contracts/utils/cryptography/EIP712.sol";
import {ECDSA} from "@openzeppelin/contracts/utils/cryptography/ECDSA.sol";
import {SignatureChecker} from "@openzeppelin/contracts/utils/cryptography/SignatureChecker.sol";
import {Base64} from "@openzeppelin/contracts/utils/Base64.sol";
import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";
import {Market} from "../src/Market.sol";
import {Order, OrderState} from "../src/Order.sol";
import {ScoreRenderer} from "./ScoreRenderer.sol";

/// @title Scores
/// @notice One permanent, transferable ERC721 per Ethereum address: the token id is
/// `uint160(subject)` and the image is that address's score from the shared `ScoreRenderer`.
/// Every score already exists; minting brings its one canonical collectible into circulation.
/// Owning it gives no rights over the subject address, its assets or any Market order.
///
/// Who may mint the score of a subject:
/// - An ordinary subject: the subject itself, by calling `claim`, or anyone carrying the
///   subject's EIP-712 `Claim` signature (ECDSA, or ERC-1271 for a contract) for that recipient,
///   nonce and deadline.
/// - An order of `market` (an Action): only once the order executed, and only for its
///   beneficiary, the residual recorded when it executed: by calling `claimExecutedAction`, or
///   by anyone carrying the beneficiary's `ArchiveClaim` signature. Orders are refused on the
///   ordinary paths, live or ended, so no ordinary claim can take an Action's score.
///
/// Signed nonces are per signer and purpose (wallet or archive) and advance only with a
/// successful mint or `cancelNonce`. No admin, fee, burn or pause. A minted score never changes
/// hands except by ordinary transfer.
contract Scores is ERC721, EIP712 {
    using Strings for address;

    /// @notice The Market whose orders are Actions. Its `isOrder` registry decides which subjects
    /// are reserved for the archival path.
    Market public immutable market;
    ScoreRenderer public immutable renderer;

    bytes32 public constant CLAIM_TYPEHASH =
        keccak256("Claim(address subject,address recipient,uint256 nonce,uint256 deadline)");
    bytes32 public constant ARCHIVE_CLAIM_TYPEHASH =
        keccak256("ArchiveClaim(address action,address beneficiary,address recipient,uint256 nonce,uint256 deadline)");

    /// @notice Nonce purposes: wallet claims and archive claims never share a sequence.
    uint8 public constant WALLET = 0;
    uint8 public constant ARCHIVE = 1;

    /// @notice The next nonce `signer` must sign for `purpose`.
    mapping(address signer => mapping(uint8 purpose => uint256)) public nonces;

    error ZeroSubject();
    error ActionSubject();
    error NotAction();
    error NotExecuted();
    error NotEntitled();
    error SignatureExpired();
    error InvalidSignature();
    error BadNonce();

    event NonceCanceled(address indexed signer, uint8 indexed purpose, uint256 nonce);

    constructor(Market market_, ScoreRenderer renderer_) ERC721("Scores", "SCORE") EIP712("Scores", "1") {
        market = market_;
        renderer = renderer_;
    }

    // ---- minting ----

    /// @notice Mint the caller's own score to `to`.
    function claim(address to) external {
        _requireOrdinary(msg.sender);
        _safeMint(to, uint160(msg.sender));
    }

    /// @notice Mint `subject`'s score to `recipient` with the subject's signature over
    /// `Claim(subject, recipient, nonce, deadline)`. Anyone may submit it.
    function claimWithSignature(
        address subject,
        address recipient,
        uint256 nonce,
        uint256 deadline,
        bytes calldata signature
    ) external {
        _requireOrdinary(subject);
        _useSignature(
            subject, WALLET, nonce, deadline, keccak256(abi.encode(CLAIM_TYPEHASH, subject, recipient, nonce, deadline)), signature
        );
        _safeMint(recipient, uint160(subject));
    }

    /// @notice Mint an executed order's score to `to`. Only the order's beneficiary, its owner
    /// when it executed, may call. Canceled and expired orders never qualify.
    function claimExecutedAction(address order, address to) external {
        if (archiveClaimant(order) != msg.sender) revert NotEntitled();
        _safeMint(to, uint160(order));
    }

    /// @notice Mint an executed order's score to `recipient` with its beneficiary's signature over
    /// `ArchiveClaim(action, beneficiary, recipient, nonce, deadline)`. Anyone may submit it.
    function claimExecutedActionWithSignature(
        address order,
        address recipient,
        uint256 nonce,
        uint256 deadline,
        bytes calldata signature
    ) external {
        address beneficiary = archiveClaimant(order);
        if (beneficiary == address(0)) revert NotEntitled();
        _useSignature(
            beneficiary,
            ARCHIVE,
            nonce,
            deadline,
            keccak256(abi.encode(ARCHIVE_CLAIM_TYPEHASH, order, beneficiary, recipient, nonce, deadline)),
            signature
        );
        _safeMint(recipient, uint160(order));
    }

    /// @notice Revoke every outstanding signature of the caller for `purpose`.
    function cancelNonce(uint8 purpose) external {
        if (purpose > ARCHIVE) revert BadNonce();
        emit NonceCanceled(msg.sender, purpose, nonces[msg.sender][purpose]++);
    }

    // ---- views ----

    /// @notice Who may claim `order`'s score now: its residual if it is an executed order of
    /// `market` whose score is unminted, otherwise zero. Reverts for an address that is not an
    /// order, so a caller cannot mistake it for an Action.
    function archiveClaimant(address order) public view returns (address) {
        if (!market.isOrder(order)) revert NotAction();
        Order o = Order(payable(order));
        if (o.state() != OrderState.Completed) revert NotExecuted();
        return _ownerOf(uint160(order)) == address(0) ? o.residual() : address(0);
    }

    /// @notice The score of any address, minted or not. Free to read.
    function svg(address subject) external view returns (string memory) {
        return renderer.svg(subject);
    }

    /// @dev Provenance is derived, not stored: only an executed order of `market` can be minted
    /// as an archive, and its beneficiary is fixed when it executes.
    function tokenURI(uint256 id) public view override returns (string memory) {
        _requireOwned(id);
        address subject = address(uint160(id));
        string memory hex_ = subject.toChecksumHexString();
        bool action = market.isOrder(subject);
        bytes memory json = abi.encodePacked(
            '{"name":"Score ',
            hex_,
            '","description":"The score of ',
            hex_,
            action
                ? ', a Market order that executed. This is its permanent score; it has no authority over the order.'
                : ". Owning it gives no rights over the address or its assets.",
            '","image":"data:image/svg+xml;base64,',
            Base64.encode(bytes(renderer.svg(subject))),
            '","attributes":[{"trait_type":"subject","value":"',
            hex_,
            '"},{"trait_type":"renderer","value":"',
            renderer.VERSION(),
            '"},{"trait_type":"origin","value":"',
            action ? "Action archive" : "Wallet claim",
            action
                ? string.concat(
                    '"},{"trait_type":"beneficiary","value":"', Order(payable(subject)).residual().toChecksumHexString()
                )
                : "",
            '"}]}'
        );
        return string.concat("data:application/json;base64,", Base64.encode(json));
    }

    // ---- internals ----

    /// @dev Orders are reserved for the archival path whatever their state. Market marks an order
    /// before activating it, so no action callback runs while it is unmarked, and a CREATE
    /// address of Market that is not yet an order has neither a key nor code.
    function _requireOrdinary(address subject) private view {
        if (subject == address(0)) revert ZeroSubject();
        if (market.isOrder(subject)) revert ActionSubject();
    }

    /// @dev Checks deadline, nonce and signature, then advances the nonce. A failed mint later in
    /// the same call reverts the advance with it.
    function _useSignature(
        address signer,
        uint8 purpose,
        uint256 nonce,
        uint256 deadline,
        bytes32 structHash,
        bytes calldata signature
    ) private {
        if (block.timestamp > deadline) revert SignatureExpired();
        if (nonce != nonces[signer][purpose]++) revert BadNonce();
        if (!_signed(signer, _hashTypedDataV4(structHash), signature)) revert InvalidSignature();
    }

    /// @dev An ECDSA signature by the subject's key, or for a subject with code its ERC-1271 answer.
    /// Both are tried for a subject with code, so an EIP-7702 account can sign either way. Code
    /// length only chooses whether to ask ERC-1271; it never grants anything by itself.
    function _signed(address subject, bytes32 digest, bytes calldata signature) private view returns (bool) {
        (address signer, ECDSA.RecoverError err,) = ECDSA.tryRecoverCalldata(digest, signature);
        if (err == ECDSA.RecoverError.NoError && signer == subject) return true;
        return subject.code.length != 0 && SignatureChecker.isValidERC1271SignatureNowCalldata(subject, digest, signature);
    }
}
