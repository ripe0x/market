// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {IMarket} from "../IMarket.sol";
import {NFTTradeEconomics} from "../nft/NFTTradeEconomics.sol";
import {INFTFeePolicy} from "../interfaces/INFTFeePolicy.sol";
import {ActionBase} from "./ActionBase.sol";

/// @notice NFT economics committed at activation, with bounded policy and royalty reads.
abstract contract NFTTradeBase is ActionBase {
    uint16 public constant MAX_FEE_BPS = NFTTradeEconomics.MAX_FEE_BPS;
    INFTFeePolicy public immutable feePolicy;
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
    error FeePolicyUnavailable();
    error FeeRateChanged(uint16 expected, uint16 actual);
    error InvalidRoyaltyInterface();
    error RoyaltyUnavailable();
    error InvalidRoyaltyRecipient();
    error NotEscrowed();
    error WrongPayment(uint256 expected, uint256 actual);

    constructor(IMarket market_, INFTFeePolicy feePolicy_) ActionBase(market_) {
        address relay = address(market_.payoutRelay());
        (, address recipient) = NFTTradeEconomics.currentFee(feePolicy_, relay);
        feePolicy = feePolicy_;
        feeRecipient = recipient;
        _payoutRelay = relay;
    }

    /// @notice Current default for new accounts. Existing accounts retain their activation fee.
    function feeBps() public view returns (uint16 rate) {
        (rate,) = _currentFee();
    }

    function _snapshotFee(uint16 expectedFeeBps) internal view returns (bytes memory) {
        (uint16 rate, address recipient) = _currentFee();
        if (rate != expectedFeeBps) revert FeeRateChanged(expectedFeeBps, rate);
        return abi.encode(rate, recipient);
    }

    function _currentFee() private view returns (uint16 rate, address recipient) {
        (rate, recipient) = NFTTradeEconomics.currentFee(feePolicy, _payoutRelay);
        if (recipient != feeRecipient) revert InvalidFee();
    }

    function _decodeFeeTerms(bytes memory terms) internal view returns (uint16 rate, address recipient) {
        (rate, recipient) = NFTTradeEconomics.decodeFeeTerms(terms, _payoutRelay);
        if (recipient != feeRecipient) revert InvalidFee();
    }

    function _deductions(IERC721 nft, uint256 tokenId, uint256 price, uint16 committedFeeBps)
        internal
        view
        returns (Deductions memory d)
    {
        d.price = price;
        (d.fee, d.royaltyTo, d.royalty, d.proceeds) = NFTTradeEconomics.deductions(nft, tokenId, price, committedFeeBps);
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
