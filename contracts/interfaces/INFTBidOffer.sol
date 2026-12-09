// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {IOfferModule} from "../IOfferModule.sol";
import {INFTFeePolicy} from "./INFTFeePolicy.sol";
import {AccountState} from "../MarketTypes.sol";

/// @notice Typed terms, economics and bounded discovery for ordinary funded NFT bids.
/// Maker, delivery recipient and lifecycle authority are exposed by IOfferAccount.
interface INFTBidOffer is IOfferModule {
    struct Schedule {
        uint256 startPrice;
        uint256 endPrice;
        uint64 startTime;
        uint64 endTime;
    }

    struct Config {
        IERC721 nft;
        bool anyToken;
        uint256 tokenId;
        Schedule schedule;
        uint64 maxFills;
        uint16 expectedFeeBps; // Activation requires this exact current rate.
    }

    struct Deductions {
        uint256 price;
        uint256 fee;
        address royaltyTo;
        uint256 royalty;
        uint256 proceeds;
    }

    struct BidView {
        Config config;
        AccountState state;
        bool active;
        bool started;
        uint64 remaining;
        uint256 capital;
        uint256 currentPrice;
        uint16 feeBps;
        address feeRecipient;
        bytes32 scope;
    }

    struct OfferFillQuote {
        Deductions deductions;
        bool active;
        bool started;
        bool tokenEligible;
        uint64 remaining;
        uint256 capital;
        address deliveryRecipient;
    }

    function SCHEMA_ID() external view returns (bytes32);
    function MAX_PAGE_SIZE() external view returns (uint256);
    function MAX_FEE_BPS() external view returns (uint16);
    function feePolicy() external view returns (INFTFeePolicy);

    /// @notice Current default for new offers. viewOf reports each offer's committed fee.
    function feeBps() external view returns (uint16);
    function feeRecipient() external view returns (address);
    function fills(address offer) external view returns (uint64);
    function scopeOf(address offer) external view returns (bytes32);
    function scopeRevision(bytes32 scope) external view returns (uint256);
    function configOf(address offer) external view returns (Config memory);
    function viewOf(address offer) external view returns (BidView memory);
    function quoteFill(address offer, uint256 tokenId) external view returns (OfferFillQuote memory);
    function remaining(address offer) external view returns (uint64);
    function priceAt(Schedule memory schedule, uint256 timestamp) external pure returns (uint256);
    function scopeFor(IERC721 nft, bool anyToken, uint256 tokenId) external pure returns (bytes32);
    function candidateCount(bytes32 scope) external view returns (uint256);

    /// @notice Start at cursor=0, expectedRevision=0. Continue with the returned cursor
    /// and revision; restart when stale is true. nextCursor=0 marks the end.
    /// Entries are candidates and require current term, funding and eligibility checks.
    function candidates(bytes32 scope, uint256 cursor, uint256 expectedRevision, uint256 limit)
        external
        view
        returns (address[] memory offers, uint256 nextCursor, uint256 revision, bool stale);

    function prune(address offer) external returns (bool removed);
}
