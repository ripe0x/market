// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {AccountState, AccountPhase, ExecutionAccess, Payout} from "./MarketTypes.sol";
import {
    UsageMode,
    SeriesAskParams,
    SeriesOffer,
    SeriesBuyLimits,
    SeriesQuote,
    SeriesExecutionContext
} from "./SeriesTypes.sol";
import {ISeriesMarket} from "./ISeriesMarket.sol";
import {ISeriesModule} from "./ISeriesModule.sol";
import {ISeriesAccount} from "./interfaces/ISeriesAccount.sol";
import {INativeMarketAccount} from "./interfaces/INativeMarketAccount.sol";
import {IAccountMetadata} from "./interfaces/IAccountMetadata.sol";
import {PayoutRelay} from "./PayoutRelay.sol";
import {BoundedCall} from "./BoundedCall.sol";
import {IERC165} from "@openzeppelin/contracts/utils/introspection/IERC165.sol";
import {IERC1155Receiver} from "@openzeppelin/contracts/token/ERC1155/IERC1155Receiver.sol";

/// @notice A fixed supply of equivalent permissions, isolated backing, per holder native asks
/// and protected settlement credits. Units never confer authority over another holder's claim.
contract SeriesAccount {
    uint256 private constant ARGS = 0x2d;
    uint256 private constant FIXED_ARGS = 167;
    uint256 public constant MAX_PAYOUTS = 8;
    uint256 public constant POLICY_GAS = 500_000;

    address public immutable market;
    PayoutRelay public immutable payoutRelay;
    address public immutable implementation = address(this);

    AccountState public state;
    bytes public activationTerms;
    bytes32 public activationTermsHash;
    uint256 public outstandingSupply;
    uint256 public consumedQuantity;
    uint256 public claimedQuantity;
    /// @notice Permanent allocation when unused units are surrendered or claimed. External
    /// backing modules may use this record; it does not itself promise an external asset payment.
    mapping(address claimant => uint256) public claimedUnitsOf;
    uint256 public completedUses;
    mapping(address beneficiary => uint256) public creditOf;
    uint256 public totalCredits;
    mapping(address seller => uint256) public offerRevision;
    mapping(address seller => SeriesOffer) private _asks;

    AccountPhase public transient phase;
    address public transient holder;
    address public transient actor;
    address public transient payer;
    address public transient beneficiary;
    uint256 public transient quantity;
    uint256 public transient suppliedValue;
    bytes32 public transient inputHash;
    address public transient activationOwner;
    uint256 public transient activationValue;
    address public transient pendingFrom;
    address public transient pendingTo;
    uint256 public transient pendingQuantity;
    address public transient receiptRecipient;
    uint256 public transient receiptQuantity;
    uint256 public transient reservedBudget;

    event Activated(address indexed owner, uint256 supply, bytes activationTerms);
    event AskSet(address indexed seller, uint256 indexed revision, bytes32 offerHash, SeriesAskParams terms);
    event OfferInvalidated(address indexed seller, uint256 indexed revision);
    event OfferPartiallyFilled(address indexed seller, uint256 indexed revision, uint256 remaining, bytes32 offerHash);
    event Purchased(
        address indexed buyer,
        address indexed seller,
        uint256 quantity,
        uint256 totalPrice,
        uint256 sellerProceeds,
        uint256 refundCredit
    );
    event Executed(
        address indexed holder, address indexed actor, address indexed beneficiary, uint256 quantity, uint256 receiptId
    );
    event UnitsClaimed(address indexed holder, uint256 quantity, uint256 refund, bool cancellation);
    event Expired();
    event Exhausted();
    event Released(address indexed actor);
    event Credited(address indexed beneficiary, uint256 amount);
    event CreditWithdrawn(address indexed beneficiary, address indexed recipient, uint256 amount);
    event UnallocatedEthWithdrawn(address indexed beneficiary, address indexed recipient, uint256 amount);

    error NotASeries();
    error Unauthorized();
    error Busy();
    error WrongState();
    error DeadlinePassed();
    error NotExpired();
    error ModuleCodeChanged();
    error InvalidBeneficiary();
    error InvalidRecipient();
    error InvalidQuantity();
    error InsufficientCapital();
    error NotForSale();
    error OfferChanged();
    error InvalidAsk();
    error PriceAboveMaximum();
    error BuyerDeadlinePassed();
    error InsufficientPayment();
    error SalePolicyUnavailable();
    error InvalidPayouts();
    error BelowMinimumProceeds();
    error CancellationDisabled();

    constructor(address market_, PayoutRelay payoutRelay_) {
        market = market_;
        payoutRelay = payoutRelay_;
    }

    // issuer20, module20, hash32, deadline8, access1, usage1, cancellation1,
    // initial supply32, refund per unit32, residual beneficiary20, then module config.
    function issuer() public view returns (address) {
        return address(bytes20(_word(0)));
    }

    function module() public view returns (address) {
        return address(bytes20(_word(20)));
    }

    function moduleCodehash() public view returns (bytes32) {
        return _word(40);
    }

    function deadline() public view returns (uint64) {
        return uint64(bytes8(_word(72)));
    }

    function executionAccess() public view returns (ExecutionAccess) {
        return ExecutionAccess(uint8(bytes1(_word(80))));
    }

    function usageMode() public view returns (UsageMode) {
        return UsageMode(uint8(bytes1(_word(81))));
    }

    function holderMayCancel() public view returns (bool) {
        return uint8(bytes1(_word(82))) != 0;
    }

    function initialSupply() public view returns (uint256) {
        return uint256(_word(83));
    }

    function refundPerUnit() public view returns (uint256) {
        return uint256(_word(115));
    }

    function residualBeneficiary() public view returns (address) {
        return address(bytes20(_word(147)));
    }

    function config() public view returns (bytes memory result) {
        _requireClone();
        uint256 size;
        assembly ("memory-safe") { size := sub(extcodesize(address()), add(ARGS, FIXED_ARGS)) }
        result = new bytes(size);
        assembly ("memory-safe") { extcodecopy(address(), add(result, 0x20), add(ARGS, FIXED_ARGS), size) }
    }

    function tokenId() public view returns (uint256) {
        _requireClone();
        return uint256(uint160(address(this)));
    }

    function commitmentHash() external view returns (bytes32) {
        return keccak256(
            abi.encode(
                "MARKET_SERIES_COMMITMENT",
                block.chainid,
                market,
                implementation,
                address(this),
                issuer(),
                module(),
                moduleCodehash(),
                deadline(),
                executionAccess(),
                usageMode(),
                holderMayCancel(),
                initialSupply(),
                refundPerUnit(),
                residualBeneficiary(),
                keccak256(config()),
                activationTermsHash
            )
        );
    }

    function balanceOf(address owner) public view returns (uint256) {
        return ISeriesMarket(market).balanceOf(owner, tokenId());
    }

    function isExpired() public view returns (bool) {
        uint64 end = deadline();
        return end != 0 && block.timestamp >= end;
    }

    function isActive() public view returns (bool) {
        return state == AccountState.Active && !isExpired();
    }

    /// @notice Every outstanding unit retains its fixed reserve, including after expiry.
    function refundLiability() public view returns (uint256) {
        return outstandingSupply * refundPerUnit();
    }

    function availableCapital() public view returns (uint256) {
        return address(this).balance - totalCredits - refundLiability() - reservedBudget;
    }

    function checkModuleCode() public view {
        if (module().codehash != moduleCodehash()) revert ModuleCodeChanged();
    }

    function executionContext() public view returns (SeriesExecutionContext memory) {
        return SeriesExecutionContext(holder, actor, payer, beneficiary, quantity, suppliedValue);
    }

    function beginActivation(address owner, uint256 value) external {
        _requireClone();
        if (msg.sender != market || state != AccountState.None || phase != AccountPhase.Idle) revert Unauthorized();
        if (owner == address(0) || initialSupply() == 0) revert InvalidQuantity();
        _validBeneficiary(residualBeneficiary());
        outstandingSupply = initialSupply();
        if (address(this).balance < refundLiability()) revert InsufficientCapital();
        checkModuleCode();
        phase = AccountPhase.Activating;
        actor = issuer();
        payer = issuer();
        suppliedValue = value;
        activationValue = value;
        activationOwner = owner;
        bytes memory c = config();
        inputHash = keccak256(c);
        bytes memory terms = ISeriesModule(module()).onActivate(address(this), c);
        activationTerms = terms;
        activationTermsHash = keccak256(terms);
        phase = AccountPhase.Finalizing;
    }

    function initializeAsk(SeriesAskParams calldata terms) external {
        if (
            msg.sender != market || state != AccountState.None || phase != AccountPhase.Finalizing
                || activationOwner != issuer() || balanceOf(activationOwner) != initialSupply()
        ) revert Unauthorized();
        _setAsk(activationOwner, terms);
    }

    function finishActivation() external {
        if (
            msg.sender != market || state != AccountState.None || phase != AccountPhase.Finalizing
                || activationOwner == address(0) || balanceOf(activationOwner) != initialSupply()
                || ISeriesMarket(market).totalSupply(tokenId()) != outstandingSupply
        ) revert Unauthorized();
        address owner = activationOwner;
        state = AccountState.Active;
        _clearContext();
        emit Activated(owner, initialSupply(), activationTerms);
    }

    /// @notice Ledger hook runs before any recipient callback. Incoming units preserve an
    /// existing ask; outgoing ordinary transfers and uses invalidate only that holder's ask.
    function onBalanceChanged(address from, address to, uint256 amount) external {
        if (msg.sender != market || to == address(this) || amount == 0) revert Unauthorized();
        AccountPhase p = phase;
        if (from == address(0)) {
            if (
                p != AccountPhase.Finalizing || state != AccountState.None || to != activationOwner || to == address(0)
                    || amount != initialSupply()
            ) revert Unauthorized();
        } else if (to == address(0)) {
            if (
                p != AccountPhase.Finalizing || from != pendingFrom || pendingTo != address(0)
                    || amount != pendingQuantity || (state != AccountState.Active && state != AccountState.Expired)
            ) revert Unauthorized();
            outstandingSupply -= amount;
            _invalidateOffer(from);
        } else if (p == AccountPhase.Acquiring) {
            if (from != pendingFrom || to != pendingTo || amount != pendingQuantity || !isActive()) {
                revert Unauthorized();
            }
            SeriesOffer storage ask = _asks[from];
            if (ask.seller != from || amount > ask.quantity) revert Unauthorized();
            ask.quantity -= amount;
            if (ask.quantity == 0) {
                _invalidateOffer(from);
            } else {
                ask.revision = ++offerRevision[from];
                emit OfferPartiallyFilled(from, ask.revision, ask.quantity, _offerHash(ask));
            }
        } else if (p == AccountPhase.Idle) {
            // Expired units remain transferable claims. No native ask remains executable then.
            if (state != AccountState.Active && state != AccountState.Expired) revert WrongState();
            _invalidateOffer(from);
        } else {
            revert Busy();
        }
    }

    function setAsk(SeriesAskParams calldata terms) external {
        _requireIdle();
        _requireActive();
        _setAsk(msg.sender, terms);
    }

    function cancelAsk() external {
        _requireIdle();
        if (state != AccountState.Active && state != AccountState.Expired) revert WrongState();
        _invalidateOffer(msg.sender);
    }

    function offer(address seller) external view returns (SeriesOffer memory terms, bool available, bytes32 offerHash) {
        terms = _asks[seller];
        available = phase == AccountPhase.Idle && _offerEligible(terms);
        offerHash = terms.seller == address(0) ? bytes32(0) : _offerHash(terms);
    }

    function quoteUnits(address seller, uint256 amount, address buyer) external view returns (SeriesQuote memory q) {
        SeriesOffer memory terms = _asks[seller];
        q.seller = seller;
        q.quantity = amount;
        q.offerHash = terms.seller == address(0) ? bytes32(0) : _offerHash(terms);
        q.available = phase == AccountPhase.Idle && _offerEligible(terms) && _fillEligible(terms, amount);
        if (!q.available) return q;
        q.totalPrice = terms.unitPrice * amount;
        (q.payouts, q.sellerProceeds) = _salePayouts(terms, buyer, amount, q.totalPrice);
    }

    function buyUnits(address seller, uint256 amount, SeriesBuyLimits calldata limits) external payable {
        _acquire(seller, amount, limits, 0, bytes32(0));
        _clearContext();
    }

    function buyUnitsAndExecute(
        address seller,
        uint256 amount,
        SeriesBuyLimits calldata limits,
        uint256 executionValue,
        address recipient,
        bytes calldata input
    ) external payable returns (bytes memory result) {
        _acquire(seller, amount, limits, executionValue, keccak256(input));
        if (reservedBudget != executionValue) revert InsufficientPayment();
        reservedBudget = 0;
        return _executeFor(msg.sender, amount, recipient, executionValue, input);
    }

    function execute(address owner, uint256 amount, address recipient, bytes calldata input)
        external
        payable
        returns (bytes memory result)
    {
        _requireIdle();
        return _executeFor(owner, amount, recipient, msg.value, input);
    }

    /// @notice Only the holder can abandon its units. No issuer can cancel other holders.
    function cancel(uint256 amount) external {
        _requireIdle();
        _requireActive();
        if (!holderMayCancel()) revert CancellationDisabled();
        _claim(msg.sender, amount, true);
    }

    /// @notice An unused unit's reserve remains claimable without a working module after expiry.
    function claim(uint256 amount) external {
        _requireIdle();
        if (state != AccountState.Active && state != AccountState.Expired) revert WrongState();
        if (!isExpired()) revert NotExpired();
        if (state == AccountState.Active) {
            state = AccountState.Expired;
            emit Expired();
        }
        _claim(msg.sender, amount, false);
    }

    function finalizeExpiry() external {
        _requireIdle();
        if (state != AccountState.Active) revert WrongState();
        if (!isExpired()) revert NotExpired();
        state = AccountState.Expired;
        emit Expired();
    }

    /// @notice Terminal asset cleanup cannot spend the ETH backing of outstanding claims.
    function release(bytes calldata input) external returns (bytes memory result) {
        _requireIdle();
        _requireTerminal();
        checkModuleCode();
        phase = AccountPhase.Releasing;
        actor = msg.sender;
        inputHash = keccak256(input);
        result = ISeriesModule(module()).onRelease(msg.sender, config(), activationTerms, input);
        _clearContext();
        emit Released(msg.sender);
    }

    function call(address target, uint256 value, bytes calldata data) external returns (bytes memory result) {
        AccountPhase p = phase;
        if (
            msg.sender != module()
                || (p != AccountPhase.Activating && p != AccountPhase.Executing && p != AccountPhase.Releasing)
        ) revert Unauthorized();
        if (p == AccountPhase.Releasing && value != 0) revert Unauthorized();
        if (value > availableCapital()) revert InsufficientCapital();
        bool ok;
        (ok, result) = target.call{value: value}(data);
        if (!ok) {
            assembly ("memory-safe") { revert(add(result, 0x20), mload(result)) }
        }
    }

    function credit(address recipient, uint256 amount) external {
        if (msg.sender != module() || phase != AccountPhase.Executing) revert Unauthorized();
        if (amount > availableCapital()) revert InsufficientCapital();
        _recordCredit(recipient, amount);
    }

    function withdrawCredit(address recipient) external {
        _withdrawCredit(msg.sender, recipient);
    }

    function releaseCredit(address recipient) external {
        _withdrawCredit(recipient, recipient);
    }

    function withdrawUnallocatedEth(address recipient, uint256 amount) external {
        _requireIdle();
        _requireTerminal();
        address owner = residualBeneficiary();
        if (msg.sender != owner) revert Unauthorized();
        if (amount > availableCapital()) revert InsufficientCapital();
        _pay(recipient, amount);
        emit UnallocatedEthWithdrawn(owner, recipient, amount);
    }

    function releaseUnallocatedEth() external {
        _requireIdle();
        _requireTerminal();
        address owner = residualBeneficiary();
        uint256 amount = availableCapital();
        _pay(owner, amount);
        emit UnallocatedEthWithdrawn(owner, owner, amount);
    }

    receive() external payable {
        _requireClone();
    }

    function onERC721Received(address, address, uint256, bytes calldata) external view returns (bytes4) {
        _requireClone();
        return this.onERC721Received.selector;
    }

    function onERC1155Received(address, address, uint256, uint256, bytes calldata) external view returns (bytes4) {
        _requireClone();
        return this.onERC1155Received.selector;
    }

    function onERC1155BatchReceived(address, address, uint256[] calldata, uint256[] calldata, bytes calldata)
        external
        view
        returns (bytes4)
    {
        _requireClone();
        return this.onERC1155BatchReceived.selector;
    }

    function supportsInterface(bytes4 id) external view returns (bool) {
        _requireClone();
        return id == type(IERC165).interfaceId || id == type(IERC1155Receiver).interfaceId
            || id == type(ISeriesAccount).interfaceId || id == type(INativeMarketAccount).interfaceId
            || id == type(IAccountMetadata).interfaceId;
    }

    function _setAsk(address seller, SeriesAskParams calldata terms) private {
        if (
            terms.quantity == 0 || terms.quantity > balanceOf(seller) || terms.minFill == 0
                || terms.minFill > terms.quantity || terms.minUnitProceeds > terms.unitPrice
                || (terms.expiry != 0 && terms.expiry <= block.timestamp)
                || (terms.unitPrice != 0 && terms.quantity > type(uint256).max / terms.unitPrice)
        ) revert InvalidAsk();
        uint256 revision = ++offerRevision[seller];
        _asks[seller] = SeriesOffer(
            seller,
            terms.quantity,
            terms.unitPrice,
            terms.minUnitProceeds,
            terms.minFill,
            terms.expiry,
            revision,
            terms.sellerTerms
        );
        emit AskSet(seller, revision, _offerHash(_asks[seller]), terms);
    }

    function _invalidateOffer(address seller) private {
        ++offerRevision[seller];
        delete _asks[seller];
        emit OfferInvalidated(seller, offerRevision[seller]);
    }

    function _offerEligible(SeriesOffer memory terms) private view returns (bool) {
        return isActive() && terms.seller != address(0) && terms.quantity != 0
            && terms.revision == offerRevision[terms.seller] && terms.quantity <= balanceOf(terms.seller)
            && (terms.expiry == 0 || block.timestamp < terms.expiry);
    }

    function _fillEligible(SeriesOffer memory terms, uint256 amount) private pure returns (bool) {
        // The final remaining quantity may be filled even below the original minimum fill.
        return amount != 0 && amount <= terms.quantity && (amount >= terms.minFill || amount == terms.quantity);
    }

    function _offerHash(SeriesOffer memory terms) private view returns (bytes32) {
        return keccak256(abi.encode("MARKET_SERIES_OFFER", block.chainid, market, address(this), terms));
    }

    function _salePayouts(SeriesOffer memory terms, address buyer, uint256 amount, uint256 price)
        private
        view
        returns (Payout[] memory payouts, uint256 net)
    {
        checkModuleCode();
        (bool ok, bytes memory data) = BoundedCall.query(
            module(),
            abi.encodeCall(
                ISeriesModule.quantitySalePayouts,
                (address(this), terms.seller, buyer, amount, price, terms.sellerTerms)
            ),
            POLICY_GAS,
            64 + MAX_PAYOUTS * 64
        );
        if (!ok || data.length < 64) revert SalePolicyUnavailable();
        uint256 offset;
        uint256 count;
        assembly ("memory-safe") {
            offset := mload(add(data, 0x20))
            count := mload(add(data, 0x40))
        }
        if (offset != 32 || count > MAX_PAYOUTS || data.length != 64 + count * 64) revert InvalidPayouts();
        payouts = abi.decode(data, (Payout[]));
        uint256 deductions;
        for (uint256 i; i < payouts.length; ++i) {
            Payout memory p = payouts[i];
            if (p.amount == 0) continue;
            _validBeneficiary(p.beneficiary);
            if (p.amount > price - deductions) revert InvalidPayouts();
            deductions += p.amount;
        }
        net = price - deductions;
        if (net != 0) _validBeneficiary(terms.seller);
        if (net < terms.minUnitProceeds * amount) revert BelowMinimumProceeds();
    }

    function _acquire(
        address seller,
        uint256 amount,
        SeriesBuyLimits calldata limits,
        uint256 value,
        bytes32 executionInput
    ) private {
        _requireIdle();
        _requireActive();
        phase = AccountPhase.Acquiring;
        actor = msg.sender;
        payer = msg.sender;
        holder = msg.sender;
        quantity = amount;
        suppliedValue = value;
        inputHash = executionInput;
        reservedBudget = msg.value;
        SeriesOffer memory terms = _asks[seller];
        if (!_offerEligible(terms) || !_fillEligible(terms, amount)) revert NotForSale();
        if (_offerHash(terms) != limits.expectedOffer) revert OfferChanged();
        uint256 price = terms.unitPrice * amount;
        if (price > limits.maxTotalPrice) revert PriceAboveMaximum();
        if (limits.validUntil != 0 && block.timestamp > limits.validUntil) revert BuyerDeadlinePassed();
        if (msg.value < price || msg.value - price < value) revert InsufficientPayment();
        uint256 refund = msg.value - price - value;
        (Payout[] memory payouts, uint256 net) = _salePayouts(terms, msg.sender, amount, price);
        for (uint256 i; i < payouts.length; ++i) {
            _creditReserved(payouts[i].beneficiary, payouts[i].amount);
        }
        _creditReserved(seller, net);
        _creditReserved(msg.sender, refund);
        pendingFrom = seller;
        pendingTo = msg.sender;
        pendingQuantity = amount;
        ISeriesMarket(market).coreSeriesTransfer(seller, msg.sender, amount);
        _clearPending();
        emit Purchased(msg.sender, seller, amount, price, net, refund);
    }

    function _executeFor(address owner, uint256 amount, address recipient, uint256 value, bytes calldata input)
        private
        returns (bytes memory result)
    {
        _requireActive();
        if (owner == address(0) || amount == 0 || amount > balanceOf(owner)) revert InvalidQuantity();
        if (executionAccess() == ExecutionAccess.OwnerOnly && msg.sender != owner) revert Unauthorized();
        if (recipient == address(0)) recipient = owner;
        _validBeneficiary(recipient);
        checkModuleCode();
        uint256 priorCapital = availableCapital() - value;
        holder = owner;
        actor = msg.sender;
        payer = msg.sender;
        beneficiary = recipient;
        quantity = amount;
        suppliedValue = value;
        inputHash = keccak256(input);
        bool consume = usageMode() == UsageMode.Consumable;
        uint256 releasedReserve;
        if (consume) {
            releasedReserve = amount * refundPerUnit();
            _burn(owner, amount);
            consumedQuantity += amount;
        } else {
            _invalidateOffer(owner);
        }
        phase = AccountPhase.Executing;
        result = ISeriesModule(module()).onExecute(executionContext(), config(), activationTerms, input);
        _refundExecutionBudget(owner, msg.sender, releasedReserve, value, priorCapital);
        uint256 receiptId;
        if (consume) {
            ++completedUses;
            _markExhausted();
            phase = AccountPhase.Finalizing;
            receiptRecipient = owner;
            receiptQuantity = amount;
            receiptId = ISeriesMarket(market).mintSeriesReceipt(owner, amount);
        }
        _clearContext();
        emit Executed(owner, msg.sender, recipient, amount, receiptId);
    }

    /// @dev Deterministic funding priority: supplied execution value funds spending first,
    /// then the consumed reserve, then existing unallocated capital. Remaining budget refunds
    /// reserve to its holder first and any remaining supplied value to its actual payer.
    /// This is an accounting rule, not tracing individual wei. Module credits count as spending.
    function _refundExecutionBudget(address owner, address paidBy, uint256 reserve, uint256 value, uint256 priorCapital)
        private
    {
        uint256 free = availableCapital();
        uint256 remaining = free > priorCapital ? free - priorCapital : 0;
        uint256 budget = reserve + value;
        if (remaining > budget) remaining = budget;
        uint256 holderRefund = remaining > reserve ? reserve : remaining;
        _recordCredit(owner, holderRefund);
        _recordCredit(paidBy, remaining - holderRefund);
    }

    function _claim(address owner, uint256 amount, bool cancellation) private {
        if (amount == 0 || amount > balanceOf(owner)) revert InvalidQuantity();
        uint256 refund = amount * refundPerUnit();
        _burn(owner, amount);
        claimedQuantity += amount;
        claimedUnitsOf[owner] += amount;
        _recordCredit(owner, refund);
        _markExhausted();
        _clearContext();
        emit UnitsClaimed(owner, amount, refund, cancellation);
    }

    function _burn(address owner, uint256 amount) private {
        phase = AccountPhase.Finalizing;
        pendingFrom = owner;
        pendingTo = address(0);
        pendingQuantity = amount;
        ISeriesMarket(market).coreSeriesBurn(owner, amount);
        _clearPending();
    }

    function _markExhausted() private {
        if (outstandingSupply == 0) {
            state = AccountState.Completed;
            emit Exhausted();
        }
    }

    function _creditReserved(address recipient, uint256 amount) private {
        if (amount > reservedBudget) revert InsufficientPayment();
        reservedBudget -= amount;
        _recordCredit(recipient, amount);
    }

    function _recordCredit(address recipient, uint256 amount) private {
        if (amount == 0) return;
        _validBeneficiary(recipient);
        creditOf[recipient] += amount;
        totalCredits += amount;
        emit Credited(recipient, amount);
    }

    function _withdrawCredit(address owner, address recipient) private {
        _requireIdle();
        if (recipient == address(0)) revert InvalidRecipient();
        uint256 amount = creditOf[owner];
        if (amount == 0) return;
        creditOf[owner] = 0;
        totalCredits -= amount;
        _pay(recipient, amount);
        emit CreditWithdrawn(owner, recipient, amount);
    }

    function _pay(address recipient, uint256 amount) private {
        if (recipient == address(0)) revert InvalidRecipient();
        if (amount == 0) return;
        phase = AccountPhase.Withdrawing;
        payoutRelay.pay{value: amount}(recipient);
        phase = AccountPhase.Idle;
    }

    function _validBeneficiary(address recipient) private view {
        if (recipient == address(0) || recipient == address(this) || recipient == address(payoutRelay)) {
            revert InvalidBeneficiary();
        }
    }

    function _requireIdle() private view {
        _requireClone();
        if (phase != AccountPhase.Idle) revert Busy();
    }

    function _requireActive() private view {
        if (state != AccountState.Active) revert WrongState();
        if (isExpired()) revert DeadlinePassed();
    }

    function _requireTerminal() private view {
        if (state != AccountState.Completed && state != AccountState.Expired) revert WrongState();
    }

    function _clearPending() private {
        pendingFrom = address(0);
        pendingTo = address(0);
        pendingQuantity = 0;
    }

    function _clearContext() private {
        if (reservedBudget != 0) revert InsufficientPayment();
        phase = AccountPhase.Idle;
        holder = address(0);
        actor = address(0);
        payer = address(0);
        beneficiary = address(0);
        quantity = 0;
        suppliedValue = 0;
        inputHash = bytes32(0);
        activationOwner = address(0);
        activationValue = 0;
        receiptRecipient = address(0);
        receiptQuantity = 0;
        _clearPending();
    }

    function _requireClone() private view {
        if (address(this) == implementation) revert NotASeries();
    }

    function _word(uint256 offset) private view returns (bytes32 word) {
        _requireClone();
        assembly ("memory-safe") {
            extcodecopy(address(), 0, add(ARGS, offset), 0x20)
            word := mload(0)
        }
    }
}
