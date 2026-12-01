// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {IERC2981} from "@openzeppelin/contracts/interfaces/IERC2981.sol";
import {ERC165Checker} from "@openzeppelin/contracts/utils/introspection/ERC165Checker.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {Market} from "../src/Market.sol";
import {Actions} from "../src/Actions.sol";
import {Order} from "../src/Order.sol";
import {ActionBase} from "./ActionBase.sol";
import {FeeConfig} from "./FeeConfig.sol";

/// @title ExchangeAction
/// @notice ERC721 for native ETH, as a sale or a bid. Anyone may execute; the order's owner is
/// the maker. A sale pays its proceeds to the owner at execution; a bid delivers each bought token
/// to the owner at execution. Transferring the order's Actions token transfers both.
///
/// Money terms, for both sides: `price` is all the buyer spends. `fee` is the rate the order
/// snapshotted at activation, at most its `maxFeeBps`, rounded down, paid to the fee recipient
/// current at execution. `royalty` is the collection's ERC2981 answer for the price, capped at
/// `price - fee` so a large royalty cannot block trading; a reverting lookup or a royalty with no
/// receiver reverts. `proceeds = price - fee - royalty`. Settlement, refunds and delivery are immediate and
/// atomic with the execution.
///
/// Sale: the order holds one token from activation and completes on delivery. If the issuer
/// still holds it at activation, this contract moves it into the order (see Approvals). Input
/// `abi.encode(address recipient, uint256 maxPrice, uint64 minActionTimeLeft)`; ETH above the
/// price returns to the actor.
///
/// Bid: the order pays from its free ETH balance, which anyone may top up. Each execution buys
/// one token, up to `maxExecutions`. Input `abi.encode(uint256 tokenId, uint256 minProceeds,
/// address proceedsTo)`.
///
/// Approvals go to this contract, never to an order. It uses one in exactly two places: during a
/// sale order's genuine activation it moves the issuer's named token into that order, and during
/// a bid order's genuine execution it moves the executing actor's selected token to the bid
/// order's owner. Both results are checked by ownerOf. It has no other way to use an approval.
///
/// Actions tokens: trading one requires its underlying order to be live, with at least the
/// requested time left before its deadline. Collection-wide bids on Actions are refused. The
/// resale price of an Actions token is separate from any price its own action charges.
contract ExchangeAction is ActionBase {
    enum Side {
        Sale,
        Bid
    }

    /// @notice Moves linearly from startPrice at startTime to endPrice at endTime and holds
    /// there. Executions before startTime revert. Between the endpoints the movement rounds
    /// down, so the price never moves further from startPrice than the line.
    struct Schedule {
        uint256 startPrice;
        uint256 endPrice;
        uint64 startTime;
        uint64 endTime;
    }

    /// @dev Fixed-size layouts with the side first, so the encoding has no nested dynamic data.
    struct SaleConfig {
        Side side;
        IERC721 nft;
        uint256 tokenId;
        Schedule schedule;
        uint16 maxFeeBps;
        uint16 maxRoyaltyBps;
    }

    struct BidConfig {
        Side side;
        IERC721 nft;
        bool anyToken;
        /// Zero when anyToken.
        uint256 tokenId;
        Schedule schedule;
        uint16 maxFeeBps;
        uint64 maxExecutions;
        /// Zero unless nft is the Actions collection.
        uint64 minActionTimeLeft;
    }

    struct Quote {
        uint256 price;
        uint256 fee;
        address feeTo;
        uint256 royalty;
        address royaltyTo;
        uint256 proceeds;
    }

    FeeConfig public immutable fees;
    Actions public immutable actions;
    /// @notice Tokens bought by each bid order.
    mapping(address order => uint256) public executions;

    event Exchanged(
        address indexed order,
        uint256 indexed tokenId,
        Side side,
        address actor,
        address nftRecipient,
        address proceedsTo,
        uint256 price,
        uint256 fee,
        uint256 royalty
    );

    error Unsupported();
    error InvalidConfig();
    error FeeAboveMax(uint256 bps, uint256 maxBps);
    error NotStarted(uint256 startTime);
    error AboveMaxPrice(uint256 price, uint256 maxPrice);
    error Underpaid(uint256 price, uint256 value);
    error RoyaltyAboveLimit(uint256 royalty, uint256 limit);
    error BadRoyalty();
    error WrongToken(uint256 tokenId);
    error BelowMinProceeds(uint256 proceeds, uint256 minProceeds);
    error InsufficientFunds(uint256 price, uint256 available);
    error UnexpectedValue();
    error ZeroAddress();
    error NotHeld();
    error NotDelivered();
    error ActionNotLive();
    error ActionTimeLeft(uint256 left, uint256 required);
    error InvalidLifetime();

    constructor(Market market_, FeeConfig fees_) ActionBase(market_) {
        fees = fees_;
        actions = market_.actions();
    }

    function onActivate(address order, bytes calldata config) external returns (bytes memory) {
        Order o = _activating(order);
        uint256 bps = fees.feeBps();
        uint256 end = o.deadline();
        if (_side(config) == Side.Sale) {
            SaleConfig memory c = abi.decode(config, (SaleConfig));
            _checkCommon(c.nft, c.schedule, end, bps, c.maxFeeBps);
            if (c.maxRoyaltyBps > 10_000) revert InvalidConfig();
            if (address(c.nft) == address(actions) && !actions.isLive(c.tokenId)) revert ActionNotLive();
            _escrow(o, c.nft, c.tokenId);
        } else {
            BidConfig memory c = abi.decode(config, (BidConfig));
            _checkCommon(c.nft, c.schedule, end, bps, c.maxFeeBps);
            if (c.maxExecutions == 0 || (c.anyToken && c.tokenId != 0)) revert InvalidConfig();
            if (address(c.nft) == address(actions) ? c.anyToken : c.minActionTimeLeft != 0) revert InvalidConfig();
        }
        return abi.encode(bps);
    }

    function _side(bytes calldata config) private pure returns (Side) {
        return abi.decode(config[:32], (Side));
    }

    function _checkCommon(IERC721 nft, Schedule memory s, uint256 end, uint256 bps, uint16 maxFeeBps) private view {
        if (address(nft).code.length == 0 || s.startTime > s.endTime || (end != 0 && end <= s.startTime)) {
            revert InvalidConfig();
        }
        if (bps > maxFeeBps) revert FeeAboveMax(bps, maxFeeBps);
    }

    function onExecute(
        address actor,
        uint256 value,
        bytes calldata config,
        bytes calldata terms,
        bytes calldata input
    ) external returns (bool, bytes memory) {
        Order o = _executing(actor, value, config, terms);
        uint256 bps = abi.decode(terms, (uint256));
        return _side(config) == Side.Sale
            ? _sell(o, actor, value, abi.decode(config, (SaleConfig)), bps, input)
            : _buy(o, actor, value, abi.decode(config, (BidConfig)), bps, input);
    }

    /// @notice Return an ended sale's escrowed token to the recipient its ending owner chooses.
    /// Only that owner may trigger it. A canonical Actions token whose order is no longer live
    /// cannot move, and reverts ActionNotLive.
    function onRelease(address actor, address recipient, bytes calldata config, bytes calldata terms, bytes calldata)
        external
        returns (bytes memory)
    {
        Order o = _releasing(actor, recipient, config, terms);
        if (_side(config) != Side.Sale) revert NothingToRelease();
        if (actor != o.residual()) revert NotAuthorized();
        SaleConfig memory c = abi.decode(config, (SaleConfig));
        if (address(c.nft) == address(actions) && !actions.isLive(c.tokenId)) revert ActionNotLive();
        _sendHeld(o, c.nft, c.tokenId, recipient);
        return "";
    }

    /// @notice Sale or bid, read from the first word of the order's config.
    function sideOf(Order order) external view returns (Side) {
        return abi.decode(order.config(), (Side));
    }

    function saleConfigOf(Order order) external view returns (SaleConfig memory) {
        return abi.decode(order.config(), (SaleConfig));
    }

    function bidConfigOf(Order order) external view returns (BidConfig memory) {
        return abi.decode(order.config(), (BidConfig));
    }

    /// @notice Who may execute: false, anyone.
    function ownerExecutes(Order) external pure returns (bool) {
        return false;
    }

    /// @notice Advisory price and split for executing `order` now with `input`. Does not check
    /// custody, funding, approvals, remaining executions or order liveness.
    function quote(Order order, bytes calldata input) external view returns (Quote memory) {
        bytes memory config = order.config();
        uint256 bps = abi.decode(order.activationTerms(), (uint256));
        if (abi.decode(config, (Side)) == Side.Sale) {
            SaleConfig memory c = abi.decode(config, (SaleConfig));
            return _quote(c.nft, c.schedule, bps, c.tokenId);
        }
        BidConfig memory b = abi.decode(config, (BidConfig));
        (uint256 id,,) = abi.decode(input, (uint256, uint256, address));
        return _quote(b.nft, b.schedule, bps, id);
    }

    function priceAt(Schedule memory s, uint256 t) public pure returns (uint256) {
        if (t >= s.endTime) return s.endPrice;
        if (t <= s.startTime) return s.startPrice;
        uint256 elapsed = t - s.startTime;
        uint256 duration = s.endTime - s.startTime;
        return s.endPrice < s.startPrice
            ? s.startPrice - Math.mulDiv(s.startPrice - s.endPrice, elapsed, duration)
            : s.startPrice + Math.mulDiv(s.endPrice - s.startPrice, elapsed, duration);
    }

    /// @notice The collection's ERC2981 royalty for `price`. Collections that do not report
    /// ERC2981 through ERC165 pay none.
    function royaltyOf(IERC721 nft, uint256 tokenId, uint256 price) public view returns (address to, uint256 amount) {
        if (!ERC165Checker.supportsInterface(address(nft), type(IERC2981).interfaceId)) return (address(0), 0);
        (to, amount) = IERC2981(address(nft)).royaltyInfo(tokenId, price);
        if (amount != 0 && to == address(0)) revert BadRoyalty();
    }

    function _sell(Order o, address actor, uint256 value, SaleConfig memory c, uint256 bps, bytes calldata input)
        private
        returns (bool, bytes memory)
    {
        (address recipient, uint256 maxPrice, uint64 minLeft) = abi.decode(input, (address, uint256, uint64));
        if (recipient == address(0) || recipient == address(o)) revert ZeroAddress();
        _requireLifetime(c.nft, c.tokenId, minLeft);
        Quote memory q = _quote(c.nft, c.schedule, bps, c.tokenId);
        if (q.price > maxPrice) revert AboveMaxPrice(q.price, maxPrice);
        if (value < q.price) revert Underpaid(q.price, value);
        uint256 limit = Math.mulDiv(q.price, c.maxRoyaltyBps, 10_000);
        if (q.royalty > limit) revert RoyaltyAboveLimit(q.royalty, limit);

        address owner = o.owner();
        _sendHeld(o, c.nft, c.tokenId, recipient);
        _settle(o, q, owner);
        _pay(o, actor, value - q.price);
        emit Exchanged(address(o), c.tokenId, Side.Sale, actor, recipient, owner, q.price, q.fee, q.royalty);
        return (true, abi.encode(q));
    }

    function _buy(Order o, address actor, uint256 value, BidConfig memory t, uint256 bps, bytes calldata input)
        private
        returns (bool complete, bytes memory)
    {
        if (value != 0) revert UnexpectedValue();
        (uint256 id, uint256 minProceeds, address proceedsTo) = abi.decode(input, (uint256, uint256, address));
        if (proceedsTo == address(0)) revert ZeroAddress();
        if (!t.anyToken && id != t.tokenId) revert WrongToken(id);
        _requireLifetime(t.nft, id, t.minActionTimeLeft);
        complete = ++executions[address(o)] >= t.maxExecutions;
        Quote memory q = _quote(t.nft, t.schedule, bps, id);
        if (q.proceeds < minProceeds) revert BelowMinProceeds(q.proceeds, minProceeds);
        uint256 available = o.freeBalance();
        if (q.price > available) revert InsufficientFunds(q.price, available);

        address owner = o.owner();
        if (t.nft.ownerOf(id) != actor) revert NotHeld();
        t.nft.transferFrom(actor, owner, id);
        if (t.nft.ownerOf(id) != owner) revert NotDelivered();
        _settle(o, q, proceedsTo);
        emit Exchanged(address(o), id, Side.Bid, actor, owner, proceedsTo, q.price, q.fee, q.royalty);
        return (complete, abi.encode(q));
    }

    function _quote(IERC721 nft, Schedule memory s, uint256 bps, uint256 tokenId) private view returns (Quote memory q) {
        if (block.timestamp < s.startTime) revert NotStarted(s.startTime);
        q.price = priceAt(s, block.timestamp);
        q.fee = q.price * bps / 10_000;
        q.feeTo = fees.recipient();
        (q.royaltyTo, q.royalty) = royaltyOf(nft, tokenId, q.price);
        if (q.royalty > q.price - q.fee) q.royalty = q.price - q.fee;
        q.proceeds = q.price - q.fee - q.royalty;
    }

    function _settle(Order o, Quote memory q, address proceedsTo) private {
        _pay(o, q.royaltyTo, q.royalty);
        _pay(o, q.feeTo, q.fee);
        _pay(o, proceedsTo, q.proceeds);
    }

    /// @dev The order transfers a token it holds and the result is checked by ownerOf.
    function _sendHeld(Order o, IERC721 nft, uint256 id, address to) private {
        if (nft.ownerOf(id) != address(o)) revert NotHeld();
        o.call(address(nft), 0, abi.encodeCall(IERC721.transferFrom, (address(o), to, id)));
        if (nft.ownerOf(id) != to) revert NotDelivered();
    }

    function _requireLifetime(IERC721 nft, uint256 id, uint64 minLeft) private view {
        if (address(nft) != address(actions)) {
            if (minLeft != 0) revert InvalidLifetime();
            return;
        }
        Order u = actions.orderOf(id);
        if (!u.isLive()) revert ActionNotLive();
        uint256 end = u.deadline();
        if (end != 0 && end - block.timestamp < minLeft) revert ActionTimeLeft(end - block.timestamp, minLeft);
    }
}
