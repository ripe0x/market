// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {IERC165} from "@openzeppelin/contracts/utils/introspection/IERC165.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {IOfferMarket} from "../IOfferMarket.sol";
import {IOfferModule} from "../IOfferModule.sol";
import {IOfferAccount} from "../interfaces/IOfferAccount.sol";
import {INFTBidOffer} from "../interfaces/INFTBidOffer.sol";
import {AccountState} from "../MarketTypes.sol";
import {NFTTradeEconomics} from "../nft/NFTTradeEconomics.sol";
import {INFTFeePolicy} from "../interfaces/INFTFeePolicy.sol";
import {OfferBase} from "./OfferBase.sol";

/// @notice A funded offer to buy eligible NFTs for its fixed recipient. Sellers approve
/// this module and fill their chosen offer. The account allocates ETH credits; NFTs use
/// callback free transferFrom. The offer has no transferable position while active.
/// The accepted collection must differ from the bound Market's collection.
contract NFTBidOffer is OfferBase, INFTBidOffer {
    bytes32 public constant override SCHEMA_ID = keccak256("market.nft-bid-offer.config.fee-terms.1");
    uint256 public constant override MAX_PAGE_SIZE = 64;
    uint16 public constant override MAX_FEE_BPS = NFTTradeEconomics.MAX_FEE_BPS;
    INFTFeePolicy public immutable override feePolicy;
    address public immutable override feeRecipient;
    address private immutable _payoutRelay;

    mapping(address offer => uint64) public override fills;
    mapping(bytes32 scope => address[]) private _candidates;
    mapping(address offer => uint256) private _indexPlusOne;
    mapping(address offer => bytes32) public override scopeOf;
    mapping(bytes32 scope => uint256) public override scopeRevision;

    error InvalidConfig();
    error IneligibleToken();
    error NotStarted();
    error NoCapacity();
    error InsufficientFunding();
    error DeliveryFailed();
    error BelowMinimumProceeds(uint256 proceeds, uint256 minimum);
    error InvalidInput();
    error InvalidPageSize();
    error InvalidFee();
    error FeePolicyUnavailable();
    error FeeRateChanged(uint16 expected, uint16 actual);
    error InvalidRoyaltyInterface();
    error RoyaltyUnavailable();
    error InvalidRoyaltyRecipient();
    error WrongPayment(uint256 expected, uint256 actual);

    event Filled(
        address indexed offer,
        address indexed actor,
        uint256 indexed tokenId,
        address recipient,
        address proceedsTo,
        uint256 price,
        uint256 fee,
        uint256 royalty,
        uint64 remaining
    );
    event CandidateAdded(bytes32 indexed scope, address indexed offer, uint256 revision);
    event CandidateRemoved(bytes32 indexed scope, address indexed offer, uint256 revision);

    constructor(IOfferMarket market_, INFTFeePolicy feePolicy_) OfferBase(market_) {
        address relay = market_.payoutRelay();
        (, address recipient) = NFTTradeEconomics.currentFee(feePolicy_, relay);
        feePolicy = feePolicy_;
        feeRecipient = recipient;
        _payoutRelay = relay;
    }

    /// @notice Current default for new offers. Existing offers retain their activation fee.
    function feeBps() public view override returns (uint16 rate) {
        (rate,) = _currentFee();
    }

    function supportsInterface(bytes4 interfaceId) external pure override returns (bool) {
        return interfaceId == type(INFTBidOffer).interfaceId || interfaceId == type(IOfferModule).interfaceId
            || interfaceId == type(IERC165).interfaceId;
    }

    function configOf(address offer) external view returns (Config memory) {
        return abi.decode(_read(offer).config(), (Config));
    }

    /// @notice Structural facts do not query token ownership or royalties. Underfunded and
    /// future bids remain candidates because their availability may change without recreation.
    function viewOf(address offer) external view returns (BidView memory v) {
        IOfferAccount a = _read(offer);
        v.config = abi.decode(a.config(), (Config));
        v.state = a.state();
        v.active = a.isActive();
        v.started = block.timestamp >= v.config.schedule.startTime;
        v.remaining = _remaining(offer, v.config);
        v.capital = a.availableCapital();
        v.currentPrice = priceAt(v.config.schedule, block.timestamp);
        (v.feeBps, v.feeRecipient) = _decodeFeeTerms(a.activationTerms());
        v.scope = scopeOf[offer];
    }

    /// @notice Advisory fill economics. Eligibility covers committed collection and token
    /// criteria, not a particular seller's ownership or approval. Required royalty failures
    /// revert rather than producing a zero deduction.
    function quoteFill(address offer, uint256 tokenId) external view returns (OfferFillQuote memory q) {
        IOfferAccount a = _read(offer);
        Config memory c = abi.decode(a.config(), (Config));
        (uint16 committedRate, address committedRecipient) = _decodeFeeTerms(a.activationTerms());
        q.deductions = _deductions(c.nft, tokenId, priceAt(c.schedule, block.timestamp), committedRate);
        _validPayout(offer, committedRecipient, q.deductions.fee);
        _validPayout(offer, q.deductions.royaltyTo, q.deductions.royalty);
        q.active = a.isActive();
        q.started = block.timestamp >= c.schedule.startTime;
        q.tokenEligible = _eligible(c, tokenId);
        q.remaining = _remaining(offer, c);
        q.capital = a.availableCapital();
        q.deliveryRecipient = a.recipient();
    }

    function remaining(address offer) external view returns (uint64) {
        Config memory c = abi.decode(_read(offer).config(), (Config));
        return _remaining(offer, c);
    }

    /// @return terms abi.encode(uint16 feeBps, address feeRecipient).
    function onActivate(address offer, bytes calldata config) external override callback returns (bytes memory terms) {
        IOfferAccount a = _activating(offer, config);
        Config memory c = abi.decode(config, (Config));
        if (
            address(c.nft).code.length == 0 || c.schedule.startTime > c.schedule.endTime
                || (a.deadline() != 0 && a.deadline() <= c.schedule.startTime) || c.maxFills == 0
                || (c.anyToken && c.tokenId != 0)
        ) revert InvalidConfig();
        if (address(c.nft) == address(market)) revert IneligibleToken();
        terms = _snapshotFee(c.expectedFeeBps);
        _add(offer, scopeFor(c.nft, c.anyToken, c.tokenId));
        return terms;
    }

    /// @param input abi.encode(uint256 tokenId, uint256 minProceeds, address proceedsTo).
    function onFill(
        address actor,
        uint256 suppliedValue,
        bytes calldata config,
        bytes calldata terms,
        bytes calldata input
    ) external override callback returns (bool complete, bytes memory result) {
        IOfferAccount a = _filling(actor, suppliedValue, config, terms, input);
        if (suppliedValue != 0) revert WrongPayment(0, suppliedValue);
        if (input.length != 96) revert InvalidInput();
        (uint256 tokenId, uint256 minProceeds, address proceedsTo) = abi.decode(input, (uint256, uint256, address));
        if (proceedsTo == address(0) || proceedsTo == address(a)) revert InvalidRecipient();
        Config memory c = abi.decode(config, (Config));
        if (!_eligible(c, tokenId)) revert IneligibleToken();
        if (block.timestamp < c.schedule.startTime) revert NotStarted();
        uint64 capacity = _remaining(address(a), c);
        if (capacity == 0) revert NoCapacity();
        (bool known, address owner) = NFTTradeEconomics.ownerOf(c.nft, tokenId);
        if (!known || owner != actor) revert NotAuthorized();

        (uint16 committedRate, address committedRecipient) = _decodeFeeTerms(terms);
        Deductions memory d = _deductions(c.nft, tokenId, priceAt(c.schedule, block.timestamp), committedRate);
        if (a.availableCapital() < d.price) revert InsufficientFunding();
        if (d.proceeds < minProceeds) revert BelowMinimumProceeds(d.proceeds, minProceeds);
        _validPayout(address(a), proceedsTo, d.proceeds);
        _validPayout(address(a), committedRecipient, d.fee);
        _validPayout(address(a), d.royaltyTo, d.royalty);
        address recipient = a.recipient();
        if (recipient == actor) revert InvalidRecipient();

        // Consume capacity and allocate the whole gross payment before the token's external
        // transfer. A failed transfer or failed ownership verification rolls everything back.
        ++fills[address(a)];
        complete = capacity == 1;
        if (complete) _remove(address(a));
        _credit(a, proceedsTo, d.proceeds);
        _credit(a, d.royaltyTo, d.royalty);
        _credit(a, committedRecipient, d.fee);
        c.nft.transferFrom(actor, recipient, tokenId);
        (known, owner) = NFTTradeEconomics.ownerOf(c.nft, tokenId);
        if (!known || owner != recipient) revert DeliveryFailed();
        emit Filled(address(a), actor, tokenId, recipient, proceedsTo, d.price, d.fee, d.royalty, capacity - 1);
        return (complete, abi.encode(tokenId, recipient, d.proceeds));
    }

    /// @notice This module retains no NFT backing. Cleanup only removes a terminal index entry.
    /// ETH recovery is handled independently by the account. Repetition returns false.
    function onRelease(address actor, bytes calldata config, bytes calldata terms, bytes calldata input)
        external
        override
        callback
        returns (bytes memory result)
    {
        IOfferAccount a = _releasing(actor, config, terms, input);
        if (input.length != 0) revert InvalidInput();
        return abi.encode(_remove(address(a)));
    }

    /// @notice Price clamps to the endpoints. A zero duration schedule uses endPrice at or
    /// after its start. Fills separately enforce that startTime has been reached.
    function priceAt(Schedule memory schedule, uint256 timestamp) public pure returns (uint256) {
        if (timestamp >= schedule.endTime) return schedule.endPrice;
        if (timestamp <= schedule.startTime) return schedule.startPrice;
        uint256 elapsed = timestamp - schedule.startTime;
        uint256 duration = schedule.endTime - schedule.startTime;
        return schedule.endPrice < schedule.startPrice
            ? schedule.startPrice - Math.mulDiv(schedule.startPrice - schedule.endPrice, elapsed, duration)
            : schedule.startPrice + Math.mulDiv(schedule.endPrice - schedule.startPrice, elapsed, duration);
    }

    /// @notice Token and collection scopes are distinct. Collection scopes use tokenId zero.
    function scopeFor(IERC721 nft, bool anyToken, uint256 tokenId) public pure returns (bytes32) {
        if (anyToken && tokenId != 0) revert InvalidConfig();
        return keccak256(abi.encode(SCHEMA_ID, nft, anyToken, tokenId));
    }

    function candidateCount(bytes32 scope) external view returns (uint256) {
        return _candidates[scope].length;
    }

    /// @notice Bounded current-membership pagination. Any insertion or swap-and-pop removal
    /// changes the revision. Stale continuations must restart from cursor=0, expectedRevision=0.
    /// nextCursor=0 marks the end. Entries are candidates, not guarantees of present fillability.
    function candidates(bytes32 scope, uint256 cursor, uint256 expectedRevision, uint256 limit)
        external
        view
        returns (address[] memory offers, uint256 nextCursor, uint256 revision, bool stale)
    {
        if (limit == 0 || limit > MAX_PAGE_SIZE) revert InvalidPageSize();
        revision = scopeRevision[scope];
        address[] storage entries = _candidates[scope];
        if (
            (expectedRevision == 0 && cursor != 0) || (expectedRevision != 0 && expectedRevision != revision)
                || cursor > entries.length
        ) return (new address[](0), 0, revision, true);
        uint256 size = entries.length - cursor;
        if (size > limit) size = limit;
        offers = new address[](size);
        for (uint256 i; i < size; ++i) offers[i] = entries[cursor + i];
        uint256 end = cursor + size;
        nextCursor = end == entries.length ? 0 : end;
    }

    /// @notice Remove only irreversible closure or elapsed expiry. Insufficient funding and a
    /// future price window do not qualify. Activation is never mistaken for a terminal state.
    function prune(address offer) external returns (bool removed) {
        IOfferAccount a = _read(offer);
        AccountState s = a.state();
        if (
            s == AccountState.Completed || s == AccountState.Canceled || s == AccountState.Expired
                || (s == AccountState.Active && a.isExpired())
        ) return _remove(offer);
        return false;
    }

    function _snapshotFee(uint16 expectedFeeBps) private view returns (bytes memory) {
        (uint16 rate, address recipient) = _currentFee();
        if (rate != expectedFeeBps) revert FeeRateChanged(expectedFeeBps, rate);
        return abi.encode(rate, recipient);
    }

    function _currentFee() private view returns (uint16 rate, address recipient) {
        (rate, recipient) = NFTTradeEconomics.currentFee(feePolicy, _payoutRelay);
        if (recipient != feeRecipient) revert InvalidFee();
    }

    function _decodeFeeTerms(bytes memory terms) private view returns (uint16 rate, address recipient) {
        (rate, recipient) = NFTTradeEconomics.decodeFeeTerms(terms, _payoutRelay);
        if (recipient != feeRecipient) revert InvalidFee();
    }

    function _deductions(IERC721 nft, uint256 tokenId, uint256 price, uint16 committedFeeBps)
        private
        view
        returns (Deductions memory d)
    {
        d.price = price;
        (d.fee, d.royaltyTo, d.royalty, d.proceeds) = NFTTradeEconomics.deductions(nft, tokenId, price, committedFeeBps);
    }

    function _validPayout(address offer, address beneficiary, uint256 amount) private view {
        NFTTradeEconomics.validPayout(offer, beneficiary, amount, _payoutRelay);
    }

    function _eligible(Config memory c, uint256 tokenId) private view returns (bool) {
        return address(c.nft) != address(market) && (c.anyToken || tokenId == c.tokenId);
    }

    function _remaining(address offer, Config memory c) private view returns (uint64) {
        return c.maxFills - fills[offer];
    }

    function _add(address offer, bytes32 scope) private {
        scopeOf[offer] = scope;
        _candidates[scope].push(offer);
        _indexPlusOne[offer] = _candidates[scope].length;
        emit CandidateAdded(scope, offer, ++scopeRevision[scope]);
    }

    function _remove(address offer) private returns (bool) {
        uint256 position = _indexPlusOne[offer];
        if (position == 0) return false;
        bytes32 scope = scopeOf[offer];
        address[] storage entries = _candidates[scope];
        uint256 index = position - 1;
        uint256 last = entries.length - 1;
        if (index != last) {
            address moved = entries[last];
            entries[index] = moved;
            _indexPlusOne[moved] = position;
        }
        entries.pop();
        delete _indexPlusOne[offer];
        emit CandidateRemoved(scope, offer, ++scopeRevision[scope]);
        return true;
    }
}
