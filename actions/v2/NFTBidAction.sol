// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {ActionAccountV2} from "../../src/v2/ActionAccountV2.sol";
import {IMarketV2} from "../../src/v2/IMarketV2.sol";
import {AccountState, ExecutionAccess} from "../../src/v2/MarketTypes.sol";
import {NFTTradeBaseV2} from "./NFTTradeBaseV2.sol";

/// @notice A funded offer to buy eligible NFTs for its current controller. Sellers approve
/// this module and execute their chosen account. The account allocates ETH credits; NFTs
/// use callback free transferFrom. Resale of the bid position itself has no module payouts.
contract NFTBidAction is NFTTradeBaseV2 {
    bytes32 public constant SCHEMA_ID = keccak256("market.v2.nft-bid.config.1");
    uint256 public constant MAX_PAGE_SIZE = 64;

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
        uint64 maxExecutions;
        uint64 minActionTimeLeft;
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

    struct ExecutionQuote {
        Deductions deductions;
        bool active;
        bool started;
        bool tokenEligible;
        uint64 remaining;
        uint256 capital;
        address deliveryRecipient;
    }

    mapping(address account => uint64) public executions;
    mapping(bytes32 scope => address[]) private _candidates;
    mapping(address account => uint256) private _indexPlusOne;
    mapping(address account => bytes32) public scopeOf;
    mapping(bytes32 scope => uint256) public scopeRevision;

    error InvalidConfig();
    error IneligibleToken();
    error NotStarted();
    error NoCapacity();
    error InsufficientFunding();
    error BelowMinimumProceeds(uint256 proceeds, uint256 minimum);
    error InvalidInput();
    error InvalidPageSize();

    event Filled(
        address indexed account,
        address indexed actor,
        uint256 indexed tokenId,
        address recipient,
        address proceedsTo,
        uint256 price,
        uint256 fee,
        uint256 royalty,
        uint64 remaining
    );
    event CandidateAdded(bytes32 indexed scope, address indexed account, uint256 revision);
    event CandidateRemoved(bytes32 indexed scope, address indexed account, uint256 revision);

    constructor(IMarketV2 market_, uint16 feeBps_, address feeRecipient_)
        NFTTradeBaseV2(market_, feeBps_, feeRecipient_)
    {}

    function configOf(address account) external view returns (Config memory) {
        return abi.decode(_read(account).config(), (Config));
    }

    /// @notice Structural facts do not query token ownership or royalties. Underfunded and
    /// future bids remain candidates because their availability may change without recreation.
    function viewOf(address account) external view returns (BidView memory v) {
        ActionAccountV2 a = _read(account);
        v.config = abi.decode(a.config(), (Config));
        v.state = a.state();
        v.active = a.isActive();
        v.started = block.timestamp >= v.config.schedule.startTime;
        v.remaining = _remaining(account, v.config);
        v.capital = a.availableCapital();
        v.currentPrice = priceAt(v.config.schedule, block.timestamp);
        v.feeBps = feeBps;
        v.feeRecipient = feeRecipient;
        v.scope = scopeOf[account];
    }

    /// @notice Advisory execution economics, distinct from a native ownership quote. Eligibility
    /// covers committed criteria and live Action lifetime, not a particular seller's ownership
    /// or approval. Required royalty failures revert rather than producing a zero deduction.
    function quoteExecution(address account, uint256 tokenId) external view returns (ExecutionQuote memory q) {
        ActionAccountV2 a = _read(account);
        Config memory c = abi.decode(a.config(), (Config));
        q.deductions = _deductions(c.nft, tokenId, priceAt(c.schedule, block.timestamp));
        _validPayout(account, feeRecipient, q.deductions.fee);
        _validPayout(account, q.deductions.royaltyTo, q.deductions.royalty);
        q.active = a.isActive();
        q.started = block.timestamp >= c.schedule.startTime;
        q.tokenEligible = _eligible(c, tokenId);
        q.remaining = _remaining(account, c);
        q.capital = a.availableCapital();
        q.deliveryRecipient = a.controller();
    }

    function remaining(address account) external view returns (uint64) {
        Config memory c = abi.decode(_read(account).config(), (Config));
        return _remaining(account, c);
    }

    /// @return terms abi.encode(uint16 feeBps, address feeRecipient).
    function onActivate(address account, bytes calldata config) external callback returns (bytes memory terms) {
        ActionAccountV2 a = _activating(account, config);
        _requirePolicies(a, ExecutionAccess.ModuleControlled);
        Config memory c = abi.decode(config, (Config));
        if (
            address(c.nft).code.length == 0 || c.schedule.startTime > c.schedule.endTime
                || (a.deadline() != 0 && a.deadline() <= c.schedule.startTime) || c.maxExecutions == 0
                || (c.anyToken && c.tokenId != 0)
        ) revert InvalidConfig();
        if (address(c.nft) == address(market)) {
            if (c.anyToken || !_eligible(c, c.tokenId)) revert IneligibleToken();
        } else if (c.minActionTimeLeft != 0) {
            revert InvalidConfig();
        }
        _add(account, scopeFor(c.nft, c.anyToken, c.tokenId));
        return _feeTerms();
    }

    /// @param input abi.encode(uint256 tokenId, uint256 minProceeds, address proceedsTo).
    function onExecute(
        address actor,
        uint256 suppliedValue,
        bytes calldata config,
        bytes calldata terms,
        bytes calldata input
    ) external callback returns (bool complete, bytes memory result) {
        ActionAccountV2 a = _executing(actor, suppliedValue, config, terms, input);
        if (suppliedValue != 0) revert WrongPayment(0, suppliedValue);
        if (input.length != 96) revert InvalidInput();
        (uint256 tokenId, uint256 minProceeds, address proceedsTo) = abi.decode(input, (uint256, uint256, address));
        if (proceedsTo == address(0) || proceedsTo == address(a)) revert InvalidRecipient();
        Config memory c = abi.decode(config, (Config));
        if (!_eligible(c, tokenId)) revert IneligibleToken();
        if (block.timestamp < c.schedule.startTime) revert NotStarted();
        uint64 capacity = _remaining(address(a), c);
        if (capacity == 0) revert NoCapacity();
        (bool known, address owner) = _ownerOf(c.nft, tokenId);
        if (!known || owner != actor) revert NotAuthorized();

        Deductions memory d = _deductions(c.nft, tokenId, priceAt(c.schedule, block.timestamp));
        if (a.availableCapital() < d.price) revert InsufficientFunding();
        if (d.proceeds < minProceeds) revert BelowMinimumProceeds(d.proceeds, minProceeds);
        _validPayout(address(a), feeRecipient, d.fee);
        _validPayout(address(a), d.royaltyTo, d.royalty);
        address recipient = a.controller();
        if (recipient == actor) revert InvalidRecipient();

        // Consume capacity and allocate the whole gross payment before the token's external
        // transfer. A failed transfer or failed ownership verification rolls everything back.
        ++executions[address(a)];
        complete = capacity == 1;
        if (complete) _remove(address(a));
        _credit(a, proceedsTo, d.proceeds);
        _credit(a, d.royaltyTo, d.royalty);
        _credit(a, feeRecipient, d.fee);
        c.nft.transferFrom(actor, recipient, tokenId);
        (known, owner) = _ownerOf(c.nft, tokenId);
        if (!known || owner != recipient) revert NotEscrowed();
        emit Filled(address(a), actor, tokenId, recipient, proceedsTo, d.price, d.fee, d.royalty, capacity - 1);
        return (complete, abi.encode(tokenId, recipient, d.proceeds));
    }

    /// @notice This module retains no NFT backing. Cleanup only removes a terminal index entry.
    /// ETH recovery is handled independently by the account. Repetition returns false.
    function onRelease(address actor, bytes calldata config, bytes calldata terms, bytes calldata input)
        external
        callback
        returns (bytes memory result)
    {
        ActionAccountV2 a = _releasing(actor, config, terms, input);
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

    /// @notice Bounded current-membership pagination. Start with cursor=0, expectedRevision=0;
    /// continue with the returned revision and cursor. Any insertion or swap-and-pop removal
    /// changes the revision and returns stale=true on an old continuation. Restart then.
    /// nextCursor=0 marks the end. Entries are candidates, not guarantees of present fillability.
    function candidates(bytes32 scope, uint256 cursor, uint256 expectedRevision, uint256 limit)
        external
        view
        returns (address[] memory accounts, uint256 nextCursor, uint256 revision, bool stale)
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
        accounts = new address[](size);
        for (uint256 i; i < size; ++i) accounts[i] = entries[cursor + i];
        uint256 end = cursor + size;
        nextCursor = end == entries.length ? 0 : end;
    }

    /// @notice Remove only irreversible closure or elapsed expiry. Insufficient funding and a
    /// future price window do not qualify. Activation is never mistaken for a terminal state.
    function prune(address account) external returns (bool removed) {
        ActionAccountV2 a = _read(account);
        AccountState s = a.state();
        if (
            s == AccountState.Completed || s == AccountState.Canceled || s == AccountState.Expired
                || (s == AccountState.Active && a.isExpired())
        ) return _remove(account);
        return false;
    }

    function _eligible(Config memory c, uint256 tokenId) private view returns (bool) {
        if (!c.anyToken && tokenId != c.tokenId) return false;
        if (address(c.nft) != address(market)) return true;
        if (c.anyToken || tokenId > type(uint160).max) return false;
        address candidate = address(uint160(tokenId));
        if (!market.isAccount(candidate)) return false;
        ActionAccountV2 underlying = ActionAccountV2(payable(candidate));
        if (!underlying.isActive()) return false;
        uint64 end = underlying.deadline();
        return end == 0 || end - block.timestamp >= c.minActionTimeLeft;
    }

    function _remaining(address account, Config memory c) private view returns (uint64) {
        return c.maxExecutions - executions[account];
    }

    function _add(address account, bytes32 scope) private {
        scopeOf[account] = scope;
        _candidates[scope].push(account);
        _indexPlusOne[account] = _candidates[scope].length;
        emit CandidateAdded(scope, account, ++scopeRevision[scope]);
    }

    function _remove(address account) private returns (bool) {
        uint256 position = _indexPlusOne[account];
        if (position == 0) return false;
        bytes32 scope = scopeOf[account];
        address[] storage entries = _candidates[scope];
        uint256 index = position - 1;
        uint256 last = entries.length - 1;
        if (index != last) {
            address moved = entries[last];
            entries[index] = moved;
            _indexPlusOne[moved] = position;
        }
        entries.pop();
        delete _indexPlusOne[account];
        emit CandidateRemoved(scope, account, ++scopeRevision[scope]);
        return true;
    }
}
