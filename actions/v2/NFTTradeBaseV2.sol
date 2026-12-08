// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {IERC2981} from "@openzeppelin/contracts/interfaces/IERC2981.sol";
import {IERC165} from "@openzeppelin/contracts/utils/introspection/IERC165.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {IMarketV2} from "../../src/v2/IMarketV2.sol";
import {BoundedCall} from "../../src/v2/BoundedCall.sol";
import {ActionBaseV2} from "./ActionBaseV2.sol";

/// @notice Fixed first party NFT trading economics, with bounded, strict royalty reads.
abstract contract NFTTradeBaseV2 is ActionBaseV2 {
    uint16 public constant MAX_FEE_BPS = 100;
    uint16 public immutable feeBps;
    address public immutable feeRecipient;
    uint256 private constant INTERFACE_GAS = 30_000;
    uint256 private constant ROYALTY_GAS = 200_000;
    uint256 private constant MARKET_ROYALTY_GAS = 750_000;
    uint256 private constant OWNER_GAS = 50_000;

    struct Deductions {
        uint256 price;
        uint256 fee;
        address royaltyTo;
        uint256 royalty;
        uint256 proceeds;
    }

    error InvalidFee();
    error InvalidRoyaltyInterface();
    error RoyaltyUnavailable();
    error InvalidRoyaltyRecipient();
    error NotEscrowed();
    error WrongPayment(uint256 expected, uint256 actual);

    constructor(IMarketV2 market_, uint16 feeBps_, address feeRecipient_) ActionBaseV2(market_) {
        if (feeBps_ > MAX_FEE_BPS || (feeBps_ != 0 && feeRecipient_ == address(0))) revert InvalidFee();
        feeBps = feeBps_;
        feeRecipient = feeRecipient_;
    }

    function _feeTerms() internal view returns (bytes memory) {
        return abi.encode(feeBps, feeRecipient);
    }

    function _deductions(IERC721 nft, uint256 tokenId, uint256 price) internal view returns (Deductions memory d) {
        d.price = price;
        d.fee = Math.mulDiv(price, feeBps, 10_000);
        (d.royaltyTo, d.royalty) = _royalty(nft, tokenId, price);
        uint256 afterFee = price - d.fee;
        if (d.royalty > afterFee) d.royalty = afterFee;
        d.proceeds = afterFee - d.royalty;
    }

    /// @dev A failed support query is unavailable, not a declaration of zero royalty.
    /// ERC721 collections must implement ERC165 correctly. Explicit lack of ERC2981 is zero.
    function _royalty(IERC721 nft, uint256 tokenId, uint256 price)
        internal
        view
        returns (address receiver, uint256 amount)
    {
        if (!_supports(nft, type(IERC165).interfaceId) || _supports(nft, 0xffffffff)) {
            revert InvalidRoyaltyInterface();
        }
        if (!_supports(nft, type(IERC2981).interfaceId)) return (address(0), 0);
        // The fixed Market adapter queries the bound module, which may query an underlying
        // NFT. Its outer allowance must preserve the underlying collection's own gas limit.
        uint256 queryGas = address(nft) == address(market) ? MARKET_ROYALTY_GAS : ROYALTY_GAS;
        (bool ok, bytes memory data) =
            BoundedCall.query(address(nft), abi.encodeCall(IERC2981.royaltyInfo, (tokenId, price)), queryGas, 64);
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

    /// @dev Discovery and structural views can distinguish a failed ownership read from absence.
    function _ownerOf(IERC721 nft, uint256 tokenId) internal view returns (bool known, address owner) {
        (bool ok, bytes memory data) =
            BoundedCall.query(address(nft), abi.encodeCall(IERC721.ownerOf, (tokenId)), OWNER_GAS, 32);
        if (!ok || data.length != 32) return (false, address(0));
        uint256 answer;
        assembly ("memory-safe") { answer := mload(add(data, 0x20)) }
        if (answer == 0 || answer > type(uint160).max) return (false, address(0));
        return (true, address(uint160(answer)));
    }

    function _validPayout(address account, address beneficiary, uint256 amount) internal pure {
        if (amount != 0 && (beneficiary == address(0) || beneficiary == account)) revert InvalidRecipient();
    }
}
