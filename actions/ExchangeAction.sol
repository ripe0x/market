// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {IERC2981} from "@openzeppelin/contracts/interfaces/IERC2981.sol";
import {ERC165Checker} from "@openzeppelin/contracts/utils/introspection/ERC165Checker.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {Market} from "../src/Market.sol";
import {Actions, IActionRoyalty} from "../src/Actions.sol";
import {Order, OrderState} from "../src/Order.sol";
import {ActionBase} from "./ActionBase.sol";
import {FeeConfig} from "./FeeConfig.sol";

/// @title ExchangeAction
/// @notice ERC721 for native ETH, as a sale or a bid.
///
/// Sale: the order holds one NFT from activation, and what is for sale is the order's Actions
/// token. If the issuer still holds the NFT at activation, this contract moves it into the order
/// (see Approvals). While the order is live its owner may claim the NFT for free, and anyone else
/// may buy the order's Actions token at its asking price. The order completes when the NFT is
/// delivered.
///
/// Asking price: the config's schedule is the initial asking price, bound to the owner named at
/// creation (the issuer by default); `setAsk` and `cancelAsk` let any later owner set or clear
/// their own. An asking price applies only while the account that set it owns the order's
/// Actions token, so a transfer by any other route leaves the new owner with none.
///
/// Sale input: `abi.encode(SaleMode mode, address recipient, uint256 maxPrice, uint64
/// minActionTimeLeft)`. Buy and BuyAndClaim charge the asking price (ETH above it returns to the
/// actor), pay the owner and move the order's Actions token to `recipient`; BuyAndClaim also
/// delivers the NFT to `recipient`. Claim is the owner's alone, takes no ETH and delivers the NFT
/// to `recipient`. The owner cannot buy. The royalty limit is the one set with the asking price
/// (the config's `maxRoyaltyBps` for the initial price). When the NFT is another order's Actions
/// token, a sale must claim (`ClaimRequired`).
///
/// Bid: anyone may execute by supplying a matching NFT, which goes to the owner of the bid
/// order's Actions token. The order pays from its free ETH balance, which anyone may top up.
/// Each execution buys one NFT, up to `maxExecutions`. Input `abi.encode(uint256 tokenId, uint256
/// minProceeds, address proceedsTo)`.
///
/// Money terms, for both sides: `price` is all the buyer spends. `fee` is the rate the order
/// snapshotted at activation, at most its `maxFeeBps`, rounded down, paid to the fee recipient
/// current at execution. `royalty` is the collection's ERC2981 answer for the price, capped at
/// `price - fee` so a large royalty cannot block trading; a reverting lookup, a royalty with no
/// receiver or one paid to a Market order reverts. For a live sale order's Actions token it is
/// the answer of the NFT that order holds, at any depth of nesting. `proceeds = price - fee -
/// royalty`. Settlement, refunds and delivery are immediate and atomic with the execution.
///
/// No NFT is delivered to a Market order: not to a sale's `recipient`, not on release, and not
/// to a bid whose Actions token another order holds (`OrderRecipient`). ETH may be paid to one.
///
/// Approvals go to this contract, never to an order. It uses one in exactly two places: during a
/// sale order's genuine activation it moves the issuer's named NFT into that order, and during
/// a bid order's genuine execution it moves the executing actor's selected NFT to the bid
/// order's owner. Both results are checked by ownerOf. It has no other way to use an approval.
///
/// Actions tokens: trading one requires its underlying order to be live, with at least the
/// requested time left before its deadline. Collection-wide bids on Actions are refused. The
/// resale price of an Actions token is separate from any price its own action charges.
contract ExchangeAction is ActionBase, IActionRoyalty {
    enum Side {
        Sale,
        Bid
    }

    enum SaleMode {
        BuyAndClaim,
        Buy,
        Claim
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

    /// @dev A stored asking price. Until one is stored, the config's schedule applies, for the
    /// owner named at creation, with no expiry. A stored zero seller means not for sale.
    struct Ask {
        Schedule schedule;
        address seller;
        uint64 expiry;
        bool set;
        /// The setter's royalty limit for sales at this price.
        uint16 maxRoyaltyBps;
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
    mapping(address order => Ask) private asks;
    /// @dev The owner named at creation, stored only when it is not the issuer: the config's
    /// asking price belongs to that owner.
    mapping(address order => address) private initialSeller;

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
    event AskSet(address indexed order, address indexed seller, Schedule schedule, uint64 expiry, uint16 maxRoyaltyBps);
    event AskCanceled(address indexed order, address indexed seller);
    event Claimed(address indexed order, address indexed owner, address recipient);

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
    error NotForSale();
    error OwnerBuys();
    error NotSale();
    error ClaimRequired();
    error OrderRecipient();
    error NothingToRelease();

    constructor(Market market_, FeeConfig fees_) ActionBase(market_) {
        fees = fees_;
        actions = market_.actions();
    }

    /// @return abi.encode(uint256 feeBps), the fee rate the order keeps.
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
            address first = o.activationOwner();
            if (first != o.issuer()) initialSeller[order] = first;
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

    /// @notice Return an ended sale's escrowed NFT to the recipient its residual chooses. Only
    /// the residual may trigger it. A held Actions token returns while its order is live or
    /// executed. If that order expired while held here, it is finalized if needed and released
    /// instead: this order is its residual, so the NFT it holds goes to the recipient.
    function onRelease(address actor, address recipient, bytes calldata config, bytes calldata terms, bytes calldata)
        external
        returns (bytes memory)
    {
        Order o = _releasing(actor, recipient, config, terms);
        if (_side(config) != Side.Sale) revert NothingToRelease();
        if (actor != o.residual()) revert NotAuthorized();
        SaleConfig memory c = abi.decode(config, (SaleConfig));
        if (address(c.nft) == address(actions)) {
            Order u = Order(payable(address(uint160(c.tokenId))));
            if (u.state() == OrderState.Live && u.deadline() != 0 && u.isExpired()) u.finalizeExpiry();
            if (u.state() == OrderState.Expired) {
                o.call(address(u), 0, abi.encodeCall(Order.release, (recipient, "")));
                return "";
            }
        }
        _sendHeld(o, c.nft, c.tokenId, recipient);
        return "";
    }

    // ---- asking prices ----

    /// @notice The owner of a live sale order's Actions token sets its asking price, ending at
    /// `expiry` (zero: at the order's deadline), refusing sales whose royalty exceeds
    /// `maxRoyaltyBps` of the price.
    function setAsk(Order order, Schedule calldata schedule, uint64 expiry, uint16 maxRoyaltyBps) external {
        _requireSaleOwner(order);
        if (
            schedule.startTime > schedule.endTime || (expiry != 0 && expiry <= block.timestamp)
                || maxRoyaltyBps > 10_000
        ) revert InvalidConfig();
        asks[address(order)] = Ask(schedule, msg.sender, expiry, true, maxRoyaltyBps);
        emit AskSet(address(order), msg.sender, schedule, expiry, maxRoyaltyBps);
    }

    /// @notice The owner of a live sale order's Actions token takes it off sale.
    function cancelAsk(Order order) external {
        _requireSaleOwner(order);
        Ask storage a = asks[address(order)];
        a.seller = address(0);
        a.set = true;
        emit AskCanceled(address(order), msg.sender);
    }

    /// @notice The asking price that applies now, and whether one does: set by the current owner,
    /// unexpired, and not after the order's deadline. Does not check the schedule's start.
    /// Meaningful only for a sale order of this action.
    function askOf(Order order)
        public
        view
        returns (Schedule memory schedule, address seller, uint64 expiry, bool active, uint16 maxRoyaltyBps)
    {
        SaleConfig memory c = abi.decode(order.config(), (SaleConfig));
        (schedule, seller, expiry, active, maxRoyaltyBps) = _ask(order, c, order.owner());
        active = active && order.isLive();
    }

    /// @dev As askOf, without the liveness check, which an executing order fails. Reads the
    /// stored price only when one was set; otherwise the config's.
    function _ask(Order order, SaleConfig memory c, address owner)
        private
        view
        returns (Schedule memory schedule, address seller, uint64 expiry, bool active, uint16 maxRoyaltyBps)
    {
        Ask storage a = asks[address(order)];
        if (a.set) (schedule, seller, expiry, maxRoyaltyBps) = (a.schedule, a.seller, a.expiry, a.maxRoyaltyBps);
        else (schedule, seller, maxRoyaltyBps) = (c.schedule, _initialSeller(order), c.maxRoyaltyBps);
        active = seller != address(0) && owner == seller && (expiry == 0 || block.timestamp < expiry);
    }

    /// @notice ERC-2981 for a sale order's Actions token: the escrowed NFT's royalty for `price`.
    /// Bids and unknown orders report none.
    function royaltyOf(address order, uint256 price) external view returns (address receiver, uint256 amount) {
        if (!market.isOrder(order) || Order(payable(order)).action() != address(this)) return (address(0), 0);
        bytes memory config = Order(payable(order)).config();
        if (abi.decode(config, (Side)) != Side.Sale) return (address(0), 0);
        SaleConfig memory c = abi.decode(config, (SaleConfig));
        return royaltyOf(c.nft, c.tokenId, price);
    }

    function _initialSeller(Order order) private view returns (address s) {
        s = initialSeller[address(order)];
        if (s == address(0)) s = order.issuer();
    }

    function _requireSaleOwner(Order order) private view {
        if (!market.isOrder(address(order)) || order.action() != address(this)) revert NotAuthorized();
        if (abi.decode(order.config(), (Side)) != Side.Sale) revert NotSale();
        if (!order.isLive()) revert ActionNotLive();
        if (order.owner() != msg.sender) revert NotOwner();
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

    /// @notice Advisory price and split for executing `order` now with `input`. Does not check
    /// custody, funding, approvals, remaining executions or order liveness.
    function quote(Order order, bytes calldata input) external view returns (Quote memory) {
        bytes memory config = order.config();
        uint256 bps = abi.decode(order.activationTerms(), (uint256));
        if (abi.decode(config, (Side)) == Side.Sale) {
            SaleConfig memory c = abi.decode(config, (SaleConfig));
            (Schedule memory s,,,,) = _ask(order, c, order.owner());
            return _quote(c.nft, s, bps, c.tokenId);
        }
        BidConfig memory b = abi.decode(config, (BidConfig));
        (uint256 id,,) = abi.decode(input, (uint256, uint256, address));
        return _quote(b.nft, b.schedule, bps, id);
    }

    /// @notice The schedule's price at time `t`: startPrice at or before startTime, endPrice at or
    /// after endTime. Executions check the start separately.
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
    /// ERC2981 through ERC165 pay none. For a live sale order of this action's Actions token, the
    /// answer of the NFT it holds, descending through nested sale orders without the gas limit
    /// Actions puts on its own ERC2981 answer. The descent ends: a sale order escrows an Actions
    /// token that already exists, and orders are created with CREATE, so nesting has no cycles.
    function royaltyOf(IERC721 nft, uint256 tokenId, uint256 price) public view returns (address to, uint256 amount) {
        while (address(nft) == address(actions)) {
            Order u = actions.orderOf(tokenId);
            if (u.action() != address(this) || u.state() != OrderState.Live) break;
            bytes memory config = u.config();
            if (abi.decode(config, (Side)) != Side.Sale) break;
            SaleConfig memory c = abi.decode(config, (SaleConfig));
            (nft, tokenId) = (c.nft, c.tokenId);
        }
        if (!ERC165Checker.supportsInterface(address(nft), type(IERC2981).interfaceId)) return (address(0), 0);
        (to, amount) = IERC2981(address(nft)).royaltyInfo(tokenId, price);
        if (amount != 0 && to == address(0)) revert BadRoyalty();
    }

    function _sell(Order o, address actor, uint256 value, SaleConfig memory c, uint256 bps, bytes calldata input)
        private
        returns (bool, bytes memory)
    {
        (SaleMode mode, address recipient, uint256 maxPrice, uint64 minLeft) =
            abi.decode(input, (SaleMode, address, uint256, uint64));
        if (recipient == address(0)) revert ZeroAddress();
        if (market.isOrder(recipient)) revert OrderRecipient();
        address owner = o.owner();
        if (mode == SaleMode.Claim) {
            _requireOwner(o, actor);
            if (value != 0) revert UnexpectedValue();
            _sendHeld(o, c.nft, c.tokenId, recipient);
            emit Claimed(address(o), owner, recipient);
            return (true, "");
        }
        if (actor == owner) revert OwnerBuys();
        // A nested sale must hand the other order's Actions token to the buyer, making the buyer
        // that order's owner and, if it ends, its residual. Left inside this order, it could
        // expire and leave the NFT behind it releasable only by this order.
        if (mode == SaleMode.Buy && address(c.nft) == address(actions)) revert ClaimRequired();
        _requireLifetime(c.nft, c.tokenId, minLeft);
        (Schedule memory s,,, bool active, uint16 maxRoyaltyBps) = _ask(o, c, owner);
        if (!active) revert NotForSale();
        Quote memory q = _quote(c.nft, s, bps, c.tokenId);
        if (q.price > maxPrice) revert AboveMaxPrice(q.price, maxPrice);
        if (value < q.price) revert Underpaid(q.price, value);
        uint256 limit = Math.mulDiv(q.price, maxRoyaltyBps, 10_000);
        if (q.royalty > limit) revert RoyaltyAboveLimit(q.royalty, limit);

        bool claim = mode == SaleMode.BuyAndClaim;
        if (claim) _sendHeld(o, c.nft, c.tokenId, recipient);
        // `recipient` always receives the order's Actions token: with `Buy` it owns the live
        // order; with `BuyAndClaim` it holds the executed record and becomes the residual of the
        // completed order. Proceeds go to `owner`, read before the move.
        o.transferOwnership(recipient);
        _settle(o, q, owner);
        _pay(o, actor, value - q.price);
        // nftRecipient is zero when only the order's Actions token was sold (Actions emits Transfer).
        emit Exchanged(
            address(o), c.tokenId, Side.Sale, actor, claim ? recipient : address(0), owner, q.price, q.fee, q.royalty
        );
        return (claim, abi.encode(q));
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
        // Delivered to an order (this bid's Actions token held by another order), the NFT would
        // rest where nothing can release it. The bid can fill again once its owner is not an order.
        if (market.isOrder(owner)) revert OrderRecipient();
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
        // Paid to an order, a royalty would rest in its balance for its residual: on a sale, the
        // buyer, refunding part of the price.
        if (q.royalty != 0 && market.isOrder(q.royaltyTo)) revert BadRoyalty();
        q.proceeds = q.price - q.fee - q.royalty;
    }

    function _settle(Order o, Quote memory q, address proceedsTo) private {
        _pay(o, q.royaltyTo, q.royalty);
        _pay(o, q.feeTo, q.fee);
        _pay(o, proceedsTo, q.proceeds);
    }

    /// @dev The order transfers a token it holds and the result is checked by ownerOf. Never to an
    /// order: an NFT there has no release path unless that order's action was built for it.
    function _sendHeld(Order o, IERC721 nft, uint256 id, address to) private {
        if (market.isOrder(to)) revert OrderRecipient();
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
