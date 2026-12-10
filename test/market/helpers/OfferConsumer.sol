// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {IERC1155} from "@openzeppelin/contracts/token/ERC1155/IERC1155.sol";
import {ERC1155Holder} from "@openzeppelin/contracts/token/ERC1155/utils/ERC1155Holder.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {IMarketPublic} from "../../../contracts/interfaces/IMarketPublic.sol";
import {IOfferAccount} from "../../../contracts/interfaces/IOfferAccount.sol";
import {INFTBidOffer} from "../../../contracts/interfaces/INFTBidOffer.sol";
import {OfferSpec} from "../../../contracts/MarketTypes.sol";

/// @dev Local integration fixture. Its caller controls the fixture's NFT and proceeds.
/// All Market interaction uses public interfaces rather than concrete implementations.
contract OfferConsumer is ERC1155Holder {
    address public immutable operator = msg.sender;

    error NotOperator();
    error NoMatchingOffer();
    error WrongOutcome();

    modifier onlyOperator() {
        if (msg.sender != operator) revert NotOperator();
        _;
    }

    function post(IMarketPublic core, OfferSpec calldata spec)
        external
        payable
        onlyOperator
        returns (IOfferAccount offer)
    {
        offer = IOfferAccount(address(core.createOffer{value: msg.value}(spec)));
    }

    function recover(IOfferAccount offer, address recipient) external onlyOperator {
        offer.withdrawUnallocatedEth(recipient, offer.availableCapital());
    }

    function transferToken(IERC1155 collection, address recipient, uint256 tokenId) external onlyOperator {
        collection.safeTransferFrom(address(this), recipient, tokenId, 1, "");
    }

    /// @notice Choose among one bounded page, fill from this contract, and withdraw its
    /// credited proceeds in the same transaction. No ownership token is acquired.
    function discoverFillAndWithdraw(
        IMarketPublic core,
        INFTBidOffer bids,
        IERC721 nft,
        uint256 tokenId,
        uint256 minimumProceeds,
        address proceedsRecipient
    ) external onlyOperator returns (address filledOffer, uint256 proceeds) {
        bytes32 scope = bids.scopeFor(nft, true, 0);
        (address[] memory candidates,,, bool stale) = bids.candidates(scope, 0, 0, 16);
        if (stale) revert NoMatchingOffer();
        for (uint256 i; i < candidates.length; ++i) {
            address candidate = candidates[i];
            if (!core.isOffer(candidate)) continue;
            IOfferAccount offer = IOfferAccount(candidate);
            if (offer.market() != address(core) || offer.module() != address(bids)) continue;
            INFTBidOffer.OfferFillQuote memory quote = bids.quoteFill(candidate, tokenId);
            if (
                !quote.active || !quote.started || !quote.tokenEligible || quote.remaining == 0
                    || quote.capital < quote.deductions.price || quote.deductions.proceeds < minimumProceeds
                    || quote.deliveryRecipient == address(this)
            ) continue;

            nft.approve(address(bids), tokenId);
            offer.fill(abi.encode(tokenId, minimumProceeds, address(this)));
            if (nft.ownerOf(tokenId) != quote.deliveryRecipient) revert WrongOutcome();
            proceeds = offer.creditOf(address(this));
            if (proceeds < minimumProceeds) revert WrongOutcome();
            offer.withdrawCredit(proceedsRecipient);
            return (candidate, proceeds);
        }
        revert NoMatchingOffer();
    }
}
