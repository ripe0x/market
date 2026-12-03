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
///   subject's EIP-712 `Claim` signature (ECDSA, or ERC-1271 for a contract) for that recipient
///   before its deadline.
/// - An order of `market` (an Action): only `claimExecutedAction`, only once the order executed,
///   and only by the order's residual, the owner recorded when it executed. Orders are refused on
///   the ordinary paths, live or ended, so no ordinary claim can take an Action's score.
///
/// No admin, fee, burn, pause or mutable state beyond ERC721 ownership. A minted score never
/// changes hands except by ordinary transfer.
contract Scores is ERC721, EIP712 {
    using Strings for address;

    /// @notice The Market whose orders are Actions. Its `isOrder` registry decides which subjects
    /// are reserved for the archival path.
    Market public immutable market;
    ScoreRenderer public immutable renderer;

    bytes32 public constant CLAIM_TYPEHASH = keccak256("Claim(address subject,address recipient,uint256 deadline)");

    error ZeroSubject();
    error ActionSubject();
    error NotAction();
    error NotExecuted();
    error NotEntitled();
    error SignatureExpired();
    error InvalidSignature();

    constructor(Market market_, ScoreRenderer renderer_) ERC721("Scores", "SCORE") EIP712("Scores", "1") {
        market = market_;
        renderer = renderer_;
    }

    // ---- minting ----

    /// @notice Mint the caller's own score to `to`.
    function claim(address to) external {
        _claimOrdinary(msg.sender, to);
    }

    /// @notice Mint `subject`'s score to `recipient` with the subject's signature over
    /// `Claim(subject, recipient, deadline)`. Anyone may submit it. The score can be minted once,
    /// so a signature is spent when any claim of that subject succeeds.
    function claimWithSignature(address subject, address recipient, uint256 deadline, bytes calldata signature)
        external
    {
        if (block.timestamp > deadline) revert SignatureExpired();
        if (!_signed(subject, _hashTypedDataV4(keccak256(abi.encode(CLAIM_TYPEHASH, subject, recipient, deadline))), signature)) {
            revert InvalidSignature();
        }
        _claimOrdinary(subject, recipient);
    }

    /// @notice Mint an executed order's score to `to`. Only the order's residual, its owner when it
    /// executed, may call. Canceled and expired orders never qualify.
    function claimExecutedAction(address order, address to) external {
        if (archiveClaimant(order) != msg.sender) revert NotEntitled();
        _safeMint(to, uint160(order));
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
            '"},{"trait_type":"origin","value":"',
            action ? "Executed action" : "Address",
            '"}]}'
        );
        return string.concat("data:application/json;base64,", Base64.encode(json));
    }

    // ---- internals ----

    function _claimOrdinary(address subject, address to) private {
        if (subject == address(0)) revert ZeroSubject();
        // Reserved for the archival path whatever the order's state; a CREATE address of Market
        // that is not yet an order has neither a key nor code, so it cannot be claimed early.
        if (market.isOrder(subject)) revert ActionSubject();
        _safeMint(to, uint160(subject));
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
