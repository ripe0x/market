// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {ERC1155} from "@openzeppelin/contracts/token/ERC1155/ERC1155.sol";
import {IERC2981} from "@openzeppelin/contracts/interfaces/IERC2981.sol";
import {ERC1155Utils} from "@openzeppelin/contracts/token/ERC1155/utils/ERC1155Utils.sol";
import {Clones} from "@openzeppelin/contracts/proxy/Clones.sol";
import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";
import {Base64} from "@openzeppelin/contracts/utils/Base64.sol";
import {Bounded} from "./Bounded.sol";
import {Action} from "./Action.sol";
import {Payments} from "./Payments.sol";
import {Spec, Context, Payout} from "./Types.sol";
import {OrderBook, Order} from "./OrderBook.sol";

interface IScopedMetadata {
    function uri(address market, uint256 id) external view returns (string memory);
}

/// @notice Replacement prototype. Native action IDs only; no external NFT orders or privileged modules.
/// @dev Do not deploy before the scoped-actions qualification gates are satisfied.
contract ScopedMarket is ERC1155 {
    using OrderBook for OrderBook.Book;

    Payments public immutable payments;
    address public immutable metadata;
    bytes32 public immutable metadataHash;
    Action public immutable implementation;
    mapping(uint256 => bool) public isAction;
    mapping(address => uint256) public creationNonce;
    mapping(uint256 => uint256) public totalSupply;
    mapping(uint256 => bool) private locked;
    mapping(uint256 => OrderBook.Book) private asks;
    mapping(uint256 => OrderBook.Book) private bids;
    uint256 public totalBidEscrow;
    uint256 private sequence;
    uint256 public nextReceiptId = uint256(1) << 160;

    struct Receipt {
        uint256 actionId;
        address holder;
        address beneficiary;
        uint256 quantity;
        bytes32 resultHash;
        bool claimed;
    }
    mapping(uint256 => Receipt) public receipts;
    error UnknownAction();
    error Unavailable();
    error InvalidQuantity();
    error InvalidParty();
    error Busy();
    error WrongValue();
    error StaleOrder();
    error LimitExceeded();
    error ExistingBid();
    error InvalidPayout();
    error InvalidTransition();
    error NotClaimable();

    event Created(uint256 indexed id, address indexed issuer, address indexed owner, bytes32 commitment);
    event AskSet(uint256 indexed id, address indexed seller, uint256 quantity, uint256 price, uint256 revision);
    event AskRemoved(uint256 indexed id, address indexed seller);
    event BidSet(uint256 indexed id, address indexed bidder, uint256 quantity, uint256 price, uint256 revision);
    event BidCanceled(uint256 indexed id, address indexed bidder, uint256 amount);
    event Traded(uint256 indexed id, address indexed seller, address indexed buyer, uint256 quantity, uint256 gross, uint256 net, bool againstBid);
    event Executed(uint256 indexed id, address indexed holder, address indexed beneficiary, uint256 units, bytes32 resultHash, uint256 receiptId);
    event Surrendered(uint256 indexed id, address indexed holder, uint256 units);
    event ReceiptClaimed(uint256 indexed receiptId, address indexed recipient);

    constructor(address metadata_) ERC1155("") {
        if (metadata_ != address(0) && !Bounded.codeMatches(metadata_, metadata_.codehash)) revert Unavailable();
        metadata = metadata_;
        metadataHash = metadata_ == address(0) ? bytes32(0) : metadata_.codehash;
        Payments p = new Payments();
        payments = p;
        implementation = new Action(p);
    }

    function supportsInterface(bytes4 interfaceId) public view override returns (bool) {
        return interfaceId == type(IERC2981).interfaceId || super.supportsInterface(interfaceId);
    }

    /// @notice External marketplaces may voluntarily honor the committed royalty, not the native fee.
    function royaltyInfo(uint256 id, uint256 salePrice) external view returns (address, uint256) {
        if (!live(id)) return (address(0), 0);
        return actionOf(id).royaltyInfo(salePrice);
    }

    function uri(uint256 id) public view override returns (string memory) {
        if (!isAction[id] && !receipts[id].claimed) revert UnknownAction();
        if (metadata != address(0) && Bounded.codeMatches(metadata, metadataHash)) {
            (bool ok, string memory rendered) = Bounded.stringQuery(
                metadata, abi.encodeCall(IScopedMetadata.uri,(address(this),id)), 9_200_000, 65_536, 600_000
            );
            if (ok) return rendered;
        }
        return defaultURI(id);
    }
    function defaultURI(uint256 id) public view returns (string memory) {
        if (!isAction[id] && !receipts[id].claimed) revert UnknownAction();
        string memory status = !isAction[id] ? "receipt" : (live(id) ? "live" : (totalSupply[id] == 0 ? "exhausted" : "expired"));
        return string.concat("data:application/json;base64,", Base64.encode(abi.encodePacked(
            '{"name":"Market ',isAction[id] ? "Action " : "Receipt ",Strings.toString(id),
            '","description":"Inspect committed terms and authority before trading.","attributes":[{"trait_type":"status","value":"',
            status,'"}]}'
        )));
    }

    function actionOf(uint256 id) public view returns (Action a) {
        if (!isAction[id]) revert UnknownAction();
        return Action(payable(address(uint160(id))));
    }
    function live(uint256 id) public view returns (bool) {
        return isAction[id] && totalSupply[id] != 0 && !actionOf(id).expired();
    }
    function busy(uint256 id) external view returns (bool) { return locked[id]; }
    // Predictions bind the actual issuer and the entire spec. Another issuer cannot front-run
    // CREATE to substitute different authority at a pre-announced address.
    function _salt(address issuer, address owner, Spec calldata spec, uint256 nonce) private pure returns (bytes32) {
        return keccak256(abi.encode(issuer, owner, nonce, keccak256(abi.encode(spec))));
    }
    function _listedSalt(bytes32 salt, uint256 price, uint256 minNetPerUnit) private pure returns (bytes32) {
        return keccak256(abi.encode("MARKET_INITIAL_ASK", salt, price, minNetPerUnit));
    }
    function predictListedAction(address issuer, address owner, Spec calldata spec, uint256 nonce, uint256 price, uint256 minNetPerUnit)
        external view returns (address)
    {
        return Clones.predictDeterministicAddressWithImmutableArgs(address(implementation), abi.encode(issuer, block.chainid, spec),
            _listedSalt(_salt(issuer, owner, spec, nonce), price, minNetPerUnit), address(this));
    }
    function predictAction(address issuer, address owner, Spec calldata spec, uint256 nonce) external view returns (address) {
        return Clones.predictDeterministicAddressWithImmutableArgs(address(implementation), abi.encode(issuer, block.chainid, spec), _salt(issuer, owner, spec, nonce), address(this));
    }
    function create(Spec calldata spec, address owner) external payable returns (uint256 id) {
        id = _create(spec, owner, _salt(msg.sender, owner, spec, creationNonce[msg.sender]));
        _unlock(id);
    }

    /// @notice Issue fresh units with an initial ask. Issuer selects the initial terms only
    /// for the newly minted supply, never an existing holder's balance. A third-party helper
    /// must obtain its recipient's consent. After issuance only the holder controls the ask.
    function createAndAsk(Spec calldata spec, address owner, uint256 price, uint256 minNetPerUnit)
        external payable returns (uint256 id)
    {
        id = _create(spec, owner, _listedSalt(_salt(msg.sender, owner, spec, creationNonce[msg.sender]), price, minNetPerUnit));
        _setAsk(id, owner, spec.supply, price, minNetPerUnit);
        _unlock(id);
    }

    function _create(Spec calldata spec, address owner, bytes32 salt) private returns (uint256 id) {
        _party(owner);
        ++creationNonce[msg.sender];
        Action a = Action(payable(Clones.cloneDeterministicWithImmutableArgs(address(implementation), abi.encode(msg.sender, block.chainid, spec), salt)));
        id = uint256(uint160(address(a)));
        if (owner == address(a)) revert InvalidParty();
        isAction[id] = true;
        _lock(id);
        a.validateCreation{value: msg.value}();
        _move(id, address(0), owner, spec.supply, false);
        emit Created(id, msg.sender, owner, a.commitment());
    }

    function askOf(uint256 id, address seller) external view returns (Order memory) { return asks[id].get(seller); }
    function bidOf(uint256 id, address bidder) external view returns (Order memory) { return bids[id].get(bidder); }
    // Raw funded/listed roots. Live status, backing and receiver acceptance are separate.
    function bestAsk(uint256 id) external view returns (address, Order memory) { return asks[id].best(); }
    function bestBid(uint256 id) external view returns (address, Order memory) { return bids[id].best(); }
    // Heap order is not sorted; pages are snapshots, not a stable cursor across mutations.
    function sellers(uint256 id, uint256 cursor, uint256 limit) external view returns (address[] memory, uint256) {
        return asks[id].page(cursor, limit);
    }
    function bidders(uint256 id, uint256 cursor, uint256 limit) external view returns (address[] memory, uint256) {
        return bids[id].page(cursor, limit);
    }
    function ask(uint256 id, uint256 q, uint256 price, uint256 minNetPerUnit) external {
        _lock(id);
        _setAsk(id, msg.sender, q, price, minNetPerUnit);
        _unlock(id);
    }
    function _setAsk(uint256 id, address seller, uint256 q, uint256 price, uint256 minNetPerUnit) private {
        Action a = _requireLive(id);
        _balance(id, seller, q);
        _party(seller);
        if (minNetPerUnit > price || (price != 0 && q > type(uint256).max / price)) revert LimitExceeded();
        a.requireBacked();
        uint256 rev = ++sequence;
        asks[id].put(seller, Order(q, price, minNetPerUnit, rev, rev), false);
        emit AskSet(id, seller, q, price, rev);
    }
    function cancelAsk(uint256 id) external {
        actionOf(id);
        _lock(id);
        _removeAsk(id, msg.sender);
        _unlock(id);
    }
    function bid(uint256 id, uint256 q, uint256 price) external payable {
        _lock(id);
        _requireLive(id);
        _party(msg.sender);
        if (q == 0 || q > totalSupply[id] || price == 0 || q > type(uint256).max / price) revert InvalidQuantity();
        if (bids[id].get(msg.sender).quantity != 0) revert ExistingBid();
        if (msg.value != q * price) revert WrongValue();
        uint256 rev = ++sequence;
        bids[id].put(msg.sender, Order(q, price, 0, rev, rev), true);
        totalBidEscrow += msg.value;
        _unlock(id);
        emit BidSet(id, msg.sender, q, price, rev);
    }
    function cancelBid(uint256 id) external {
        actionOf(id);
        _lock(id);
        Order memory o = bids[id].get(msg.sender);
        if (o.quantity == 0) revert StaleOrder();
        uint256 amount = o.quantity * o.price;
        bids[id].remove(msg.sender, true);
        totalBidEscrow -= amount;
        payments.depositFor{value: amount}(msg.sender);
        _unlock(id);
        emit BidCanceled(id, msg.sender, amount);
    }

    function quoteBuy(uint256 id, address seller, address buyer, uint256 q)
        external view returns (uint256 gross, uint256 net, uint256 revision)
    {
        Action a = _requireLive(id);
        Order memory o = asks[id].get(seller);
        _balance(id, seller, q);
        if (q > o.quantity || seller == buyer) revert StaleOrder();
        _party(buyer);
        gross = q * o.price;
        (, net) = _payouts(a, seller, buyer, q, gross);
        if (net < q * o.minNetPerUnit) revert LimitExceeded();
        revision = o.revision;
    }
    function quoteSell(uint256 id, address seller, address bidder, uint256 q)
        external view returns (uint256 gross, uint256 net, uint256 revision)
    {
        Action a = _requireLive(id);
        Order memory o = bids[id].get(bidder);
        _balance(id, seller, q);
        if (q > o.quantity || seller == bidder) revert StaleOrder();
        gross = q * o.price;
        (, net) = _payouts(a, seller, bidder, q, gross);
        revision = o.revision;
    }
    function buy(uint256 id, address seller, uint256 q, uint256 revision, uint256 maxGross, uint64 validUntil)
        external payable
    {
        _lock(id);
        _buy(id, seller, q, revision, maxGross, validUntil, 0);
        actionOf(id).requireBacked(); // receiver hook may have changed external authority
        _unlock(id);
    }
    function buyAndExecute(
        uint256 id, address seller, uint256 q, uint256 revision, uint256 maxGross, uint64 validUntil,
        uint256 useUnits, address beneficiary, uint256 number
    ) external payable returns (uint256 receiptId) {
        _lock(id);
        if (useUnits == 0 || useUnits > q) revert InvalidQuantity();
        (uint256 value,) = actionOf(id).funding(useUnits);
        _buy(id, seller, q, revision, maxGross, validUntil, value);
        receiptId = _execute(id, Context(msg.sender, beneficiary, useUnits, number), value);
        _unlock(id);
    }
    function _buy(uint256 id, address seller, uint256 q, uint256 revision, uint256 maxGross, uint64 validUntil, uint256 exerciseValue)
        private
    {
        Action a = _requireLive(id);
        _balance(id, seller, q);
        _party(msg.sender);
        Order memory o = asks[id].get(seller);
        if (seller == msg.sender || o.revision != revision || q > o.quantity) revert StaleOrder();
        uint256 gross = q * o.price;
        _limit(validUntil);
        if (gross > maxGross) revert LimitExceeded();
        if (msg.value != gross + exerciseValue) revert WrongValue();
        (Payout[2] memory p, uint256 net) = _payouts(a, seller, msg.sender, q, gross);
        if (net < q * o.minNetPerUnit) revert LimitExceeded();
        asks[id].fill(seller, q, ++sequence, false);
        _creditSale(seller, net, p);
        _move(id, seller, msg.sender, q, true);
        emit Traded(id, seller, msg.sender, q, gross, net, false);
    }
    function sell(uint256 id, address bidder, uint256 q, uint256 revision, uint256 minNet, uint64 validUntil)
        external
    {
        _lock(id);
        Action a = _requireLive(id);
        _balance(id, msg.sender, q);
        _party(msg.sender);
        Order memory o = bids[id].get(bidder);
        if (bidder == msg.sender || o.revision != revision || q > o.quantity) revert StaleOrder();
        _limit(validUntil);
        uint256 gross = q * o.price;
        (Payout[2] memory p, uint256 net) = _payouts(a, msg.sender, bidder, q, gross);
        if (net < minNet) revert LimitExceeded();
        bids[id].fill(bidder, q, ++sequence, true);
        totalBidEscrow -= gross;
        _creditSale(msg.sender, net, p);
        _move(id, msg.sender, bidder, q, false);
        a.requireBacked(); // same post-receipt guarantee as a standalone buy
        _unlock(id);
        emit Traded(id, msg.sender, bidder, q, gross, net, true);
    }
    function _payouts(Action a, address seller, address buyer, uint256 q, uint256 gross)
        private view returns (Payout[2] memory p, uint256 net)
    {
        a.requireBacked();
        p = a.salePayouts(seller, buyer, q, gross);
        net = gross;
        for (uint256 i; i < 2; ++i) {
            if (p[i].amount > net || (p[i].amount != 0 && !payments.validRecipient(p[i].recipient))) revert InvalidPayout();
            net -= p[i].amount;
        }
    }
    function _creditSale(address seller, uint256 net, Payout[2] memory p) private {
        if (net != 0) payments.depositFor{value: net}(seller);
        for (uint256 i; i < 2; ++i) {
            if (p[i].amount != 0) payments.depositFor{value: p[i].amount}(p[i].recipient);
        }
    }

    function execute(uint256 id, uint256 q, address beneficiary, uint256 number)
        external payable returns (uint256 receiptId)
    {
        _lock(id);
        receiptId = _execute(id, Context(msg.sender, beneficiary, q, number), msg.value);
        _unlock(id);
    }
    function _execute(uint256 id, Context memory c, uint256 value) private returns (uint256 receiptId) {
        Action a = _requireLive(id);
        _balance(id, c.holder, c.units);
        (uint256 expected,) = a.funding(c.units);
        if (value != expected) revert WrongValue();
        a.requireBacked();
        Spec memory s = a.spec();
        if (s.consumable) _move(id, c.holder, address(0), c.units, false);
        else _removeAsk(id, c.holder);
        bytes32 result = a.perform{value: value}(c);
        if (s.consumable) {
            receiptId = nextReceiptId++;
            receipts[receiptId] = Receipt(id, c.holder, c.beneficiary, c.units, result, false);
        }
        emit Executed(id, c.holder, c.beneficiary, c.units, result, receiptId);
    }
    function cancel(uint256 id, uint256 q) external {
        _lock(id);
        Action a = _requireLive(id);
        if (!a.spec().cancelable) revert Unavailable();
        _surrender(a, id, q);
        _unlock(id);
    }
    function claim(uint256 id, uint256 q) external {
        _lock(id);
        Action a = actionOf(id);
        if (!a.expired()) revert Unavailable();
        _surrender(a, id, q);
        _unlock(id);
    }
    function _surrender(Action a, uint256 id, uint256 q) private {
        _balance(id, msg.sender, q);
        _move(id, msg.sender, address(0), q, false);
        a.refund(msg.sender, q);
        emit Surrendered(id, msg.sender, q);
    }
    function sweepSurplus(uint256 id) external {
        _lock(id);
        actionOf(id).sweepSurplus();
        _unlock(id);
    }
    function claimReceipt(uint256 id, address recipient) external {
        _lock(id);
        Receipt storage r = receipts[id];
        if (r.holder != msg.sender || r.claimed) revert NotClaimable();
        _party(recipient);
        r.claimed = true;
        _move(id, address(0), recipient, 1, false);
        _unlock(id);
        emit ReceiptClaimed(id, recipient);
    }

    // Native movements are private, reachable only from authenticated, per-ID locked
    // lifecycle and settlement operations. Direct ERC1155 transfers use _update below.
    // No persistent or transient bypass flag, pending transition or external mover.
    function _move(uint256 id, address from, address to, uint256 q, bool keepAsk) private {
        if (!locked[id] || q == 0 || (from == address(0) && to == address(0))) revert InvalidTransition();
        if (!isAction[id] && !receipts[id].claimed) revert UnknownAction();
        if (to != address(0)) _party(to);
        uint256[] memory ids = new uint256[](1);
        uint256[] memory amounts = new uint256[](1);
        ids[0] = id; amounts[0] = q;
        // The pinned ERC1155 balance/event update contains no external interactions.
        super._update(from, to, ids, amounts);
        if (from == address(0)) totalSupply[id] += q;
        else {
            if (to == address(0)) totalSupply[id] -= q;
            if (isAction[id] && !keepAsk) _removeAsk(id, from);
        }
        // Supply, balances and orders are coherent before the standard receiver hook.
        if (to != address(0)) ERC1155Utils.checkOnERC1155Received(_msgSender(), from, to, id, q, "");
    }

    // Only ordinary holder/operator transfers arrive here; the inherited
    // _updateWithAcceptanceCheck performs the standard single or batch receiver hook.
    function _update(address from, address to, uint256[] memory ids, uint256[] memory amounts) internal override {
        if (ids.length != amounts.length || from == address(0) || to == address(0)) revert InvalidTransition();
        _party(to);
        for (uint256 i; i < ids.length; ++i) {
            uint256 id = ids[i];
            if (locked[id]) revert Busy();
            if (!isAction[id] && !receipts[id].claimed) revert UnknownAction();
        }
        super._update(from, to, ids, amounts);
        for (uint256 i; i < ids.length; ++i) {
            if (amounts[i] != 0 && isAction[ids[i]]) _removeAsk(ids[i], from);
        }
    }
    function _removeAsk(uint256 id, address seller) private {
        if (asks[id].get(seller).quantity != 0) {
            asks[id].remove(seller, false);
            emit AskRemoved(id, seller);
        }
    }
    function _requireLive(uint256 id) private view returns (Action a) {
        a = actionOf(id);
        if (totalSupply[id] == 0 || a.expired()) revert Unavailable();
    }
    function _balance(uint256 id, address who, uint256 q) private view {
        if (q == 0 || q > balanceOf(who, id)) revert InvalidQuantity();
    }
    function _party(address who) private view {
        if (!payments.validRecipient(who) || who == address(implementation) || isAction[uint256(uint160(who))]) revert InvalidParty();
    }
    function _limit(uint64 validUntil) private view {
        if (validUntil != 0 && block.timestamp > validUntil) revert LimitExceeded();
    }
    function _lock(uint256 id) private {
        if (locked[id]) revert Busy();
        locked[id] = true;
    }
    function _unlock(uint256 id) private { locked[id] = false; }
}
