// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {IMarket} from "../IMarket.sol";
import {NFTTradeEconomics} from "../nft/NFTTradeEconomics.sol";
import {ActionBase} from "./ActionBase.sol";

/// @notice Fixed first party NFT trading economics, with bounded, strict royalty reads.
abstract contract NFTTradeBase is ActionBase {
    uint16 public constant MAX_FEE_BPS = NFTTradeEconomics.MAX_FEE_BPS;
    uint16 public immutable feeBps;
    address public immutable feeRecipient;
    address private immutable _payoutRelay;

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

    constructor(IMarket market_, uint16 feeBps_, address feeRecipient_) ActionBase(market_) {
        address relay = address(market_.payoutRelay());
        NFTTradeEconomics.validateFee(feeBps_, feeRecipient_, relay);
        feeBps = feeBps_;
        feeRecipient = feeRecipient_;
        _payoutRelay = relay;
    }

    function _feeTerms() internal view returns (bytes memory) {
        return abi.encode(feeBps, feeRecipient);
    }

    function _deductions(IERC721 nft, uint256 tokenId, uint256 price) internal view returns (Deductions memory d) {
        d.price = price;
        (d.fee, d.royaltyTo, d.royalty, d.proceeds) = NFTTradeEconomics.deductions(nft, tokenId, price, feeBps);
    }

    /// @dev A failed support query is unavailable, not a declaration of zero royalty.
    /// ERC721 collections must implement ERC165 correctly. Explicit lack of ERC2981 is zero.
    function _royalty(IERC721 nft, uint256 tokenId, uint256 price)
        internal
        view
        returns (address receiver, uint256 amount)
    {
        return NFTTradeEconomics.royalty(nft, tokenId, price);
    }

    /// @dev Discovery and structural views can distinguish a failed ownership read from absence.
    function _ownerOf(IERC721 nft, uint256 tokenId) internal view returns (bool known, address owner) {
        return NFTTradeEconomics.ownerOf(nft, tokenId);
    }

    function _validPayout(address account, address beneficiary, uint256 amount) internal view {
        NFTTradeEconomics.validPayout(account, beneficiary, amount, _payoutRelay);
    }
}
