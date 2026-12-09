// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {IERC2981} from "@openzeppelin/contracts/interfaces/IERC2981.sol";
import {IERC165} from "@openzeppelin/contracts/utils/introspection/IERC165.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {BoundedCall} from "../BoundedCall.sol";
import {INFTFeePolicy} from "../interfaces/INFTFeePolicy.sol";

/// @notice Shared fee commitment validation and royalty rules for first party NFT modules.
library NFTTradeEconomics {
    uint16 internal constant MAX_FEE_BPS = 100;
    uint256 private constant INTERFACE_GAS = 30_000;
    uint256 private constant ROYALTY_GAS = 200_000;
    uint256 private constant OWNER_GAS = 50_000;
    uint256 private constant FEE_POLICY_GAS = 50_000;

    error InvalidFee();
    error FeePolicyUnavailable();
    error InvalidRoyaltyInterface();
    error RoyaltyUnavailable();
    error InvalidRoyaltyRecipient();
    error InvalidRecipient();

    function validateFee(uint16 feeBps, address feeRecipient, address payoutRelay) internal pure {
        if (feeBps > MAX_FEE_BPS || (feeBps != 0 && (feeRecipient == address(0) || feeRecipient == payoutRelay))) {
            revert InvalidFee();
        }
    }

    /// @notice Read the policy once for a new commitment. Existing accounts use their saved terms.
    function currentFee(INFTFeePolicy policy, address payoutRelay)
        internal
        view
        returns (uint16 feeBps, address recipient)
    {
        (bool ok, bytes memory data) =
            BoundedCall.query(address(policy), abi.encodeCall(INFTFeePolicy.currentFee, ()), FEE_POLICY_GAS, 64);
        if (!ok || data.length != 64) revert FeePolicyUnavailable();
        uint256 rateWord;
        uint256 recipientWord;
        assembly ("memory-safe") {
            rateWord := mload(add(data, 0x20))
            recipientWord := mload(add(data, 0x40))
        }
        if (rateWord > type(uint16).max || recipientWord > type(uint160).max) revert FeePolicyUnavailable();
        feeBps = uint16(rateWord);
        recipient = address(uint160(recipientWord));
        validateFee(feeBps, recipient, payoutRelay);
    }

    /// @notice Decode the exact fee commitment recorded during account activation.
    function decodeFeeTerms(bytes memory terms, address payoutRelay)
        internal
        pure
        returns (uint16 feeBps, address recipient)
    {
        if (terms.length != 64) revert InvalidFee();
        (feeBps, recipient) = abi.decode(terms, (uint16, address));
        validateFee(feeBps, recipient, payoutRelay);
    }

    function deductions(IERC721 nft, uint256 tokenId, uint256 price, uint16 feeBps)
        internal
        view
        returns (uint256 fee, address royaltyTo, uint256 royaltyAmount, uint256 proceeds)
    {
        fee = Math.mulDiv(price, feeBps, 10_000);
        (royaltyTo, royaltyAmount) = royalty(nft, tokenId, price);
        uint256 afterFee = price - fee;
        if (royaltyAmount > afterFee) royaltyAmount = afterFee;
        proceeds = afterFee - royaltyAmount;
    }

    /// @dev A failed support query is unavailable, not a declaration of zero royalty.
    /// ERC721 collections must implement ERC165 correctly. Explicit lack of ERC2981 is zero.
    function royalty(IERC721 nft, uint256 tokenId, uint256 price)
        internal
        view
        returns (address receiver, uint256 amount)
    {
        if (!_supports(nft, type(IERC165).interfaceId) || _supports(nft, 0xffffffff)) {
            revert InvalidRoyaltyInterface();
        }
        if (!_supports(nft, type(IERC2981).interfaceId)) return (address(0), 0);
        (bool ok, bytes memory data) =
            BoundedCall.query(address(nft), abi.encodeCall(IERC2981.royaltyInfo, (tokenId, price)), ROYALTY_GAS, 64);
        if (!ok || data.length != 64) revert RoyaltyUnavailable();
        uint256 receiverWord;
        assembly ("memory-safe") {
            receiverWord := mload(add(data, 0x20))
            amount := mload(add(data, 0x40))
        }
        if (receiverWord > type(uint160).max) revert RoyaltyUnavailable();
        receiver = address(uint160(receiverWord));
        if (amount != 0 && receiver == address(0)) revert InvalidRoyaltyRecipient();
    }

    function _supports(IERC721 nft, bytes4 interfaceId) private view returns (bool) {
        (bool ok, bytes memory data) =
            BoundedCall.query(address(nft), abi.encodeCall(IERC165.supportsInterface, (interfaceId)), INTERFACE_GAS, 32);
        if (!ok || data.length != 32) revert RoyaltyUnavailable();
        uint256 answer;
        assembly ("memory-safe") { answer := mload(add(data, 0x20)) }
        if (answer > 1) revert InvalidRoyaltyInterface();
        return answer == 1;
    }

    /// @dev Structural views can distinguish an unavailable ownership read from absence.
    function ownerOf(IERC721 nft, uint256 tokenId) internal view returns (bool known, address owner) {
        (bool ok, bytes memory data) =
            BoundedCall.query(address(nft), abi.encodeCall(IERC721.ownerOf, (tokenId)), OWNER_GAS, 32);
        if (!ok || data.length != 32) return (false, address(0));
        uint256 answer;
        assembly ("memory-safe") { answer := mload(add(data, 0x20)) }
        if (answer == 0 || answer > type(uint160).max) return (false, address(0));
        return (true, address(uint160(answer)));
    }

    function validPayout(address account, address beneficiary, uint256 amount, address payoutRelay) internal pure {
        if (amount != 0 && (beneficiary == address(0) || beneficiary == account || beneficiary == payoutRelay)) {
            revert InvalidRecipient();
        }
    }
}
