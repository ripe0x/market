// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {
    AccountState,
    AccountPhase,
    ExecutionAccess,
    EthRecoveryMode,
    AskParams,
    Offer,
    BuyLimits,
    Payout,
    OwnershipQuote
} from "./MarketTypes.sol";
import {IMarket} from "./IMarket.sol";
import {SeriesBuyLimits, SeriesQuote} from "./SeriesTypes.sol";
import {INativeMarketAccount} from "./interfaces/INativeMarketAccount.sol";
import {IActionModule} from "./IActionModule.sol";
import {IActionAccount} from "./interfaces/IActionAccount.sol";
import {IAccountMetadata} from "./interfaces/IAccountMetadata.sol";
import {PayoutRelay} from "./PayoutRelay.sol";
import {BoundedCall} from "./BoundedCall.sol";
import {IERC165} from "@openzeppelin/contracts/utils/introspection/IERC165.sol";
import {IERC1155Receiver} from "@openzeppelin/contracts/token/ERC1155/IERC1155Receiver.sol";

/// @notice One immutable action commitment and its isolated assets, liabilities and native ask.
/// Modules make ordinary calls in explicit phases. Ownership and terminal changes belong to
/// the kernel. Existing credits never become execution capital or a later owner's property.
contract ActionAccount {
    uint256 private constant ARGS = 0x2d;
    uint256 private constant FIXED_ARGS = 103;
    uint256 public constant MAX_PAYOUTS = 8;
    uint256 public constant POLICY_GAS = 500_000;

    address public immutable market;
    PayoutRelay public immutable payoutRelay;
    address public immutable implementation = address(this);

    AccountState public state;
    bytes public activationTerms;
    bytes32 public activationTermsHash;
    address public closingHolder;
    address public resolvedEthRecoveryBeneficiary;
    mapping(address beneficiary => uint256) public creditOf;
    uint256 public totalCredits;
    uint256 public ownershipEpoch;
    uint256 public offerRevision;
    Offer private _ask;

    AccountPhase public transient phase;
    /// @notice Authenticated actor during activation, acquisition, execution and release.
    /// Withdrawal and direct cancellation or expiry finalization do not set an actor.
    address public transient actor;
    address public transient holder;
    address public transient payer;
    /// @notice Requested output beneficiary. The bound module enforces its declared output policy.
    address public transient beneficiary;
    uint256 public transient suppliedValue;
    bytes32 public transient inputHash;
    address public transient activationOwner;
    uint256 public transient activationValue;
    address public transient pendingFrom;
    address public transient pendingTo;
    uint256 public transient reservedBudget;

    event Activated(address indexed controller, bytes activationTerms);
    event AskSet(address indexed seller, uint256 indexed revision, bytes32 offerHash, AskParams terms);
    event OfferInvalidated(uint256 indexed revision);
    event Purchased(
        address indexed buyer, address indexed seller, uint256 price, uint256 sellerProceeds, uint256 refundCredit
    );
    event Executed(address indexed actor, uint256 suppliedValue, bool complete);
    event Closed(AccountState state, address indexed closingHolder, address indexed ethRecoveryBeneficiary);
    event Released(address indexed actor);
    event Credited(address indexed beneficiary, uint256 amount);
    event CreditWithdrawn(address indexed beneficiary, address indexed recipient, uint256 amount);
    event UnallocatedEthWithdrawn(address indexed beneficiary, address indexed recipient, uint256 amount);

    error NotAnAccount();
    error Unauthorized();
    error Busy();
    error WrongState();
    error DeadlinePassed();
    error NotExpired();
    error ModuleCodeChanged();
    error InvalidBeneficiary();
    error InvalidRecipient();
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

    // Fixed clone arguments: issuer20, module20, hash32, deadline8, access1,
    // cancellation1, recovery1, fixed beneficiary20, then complete module config.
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

    function holderMayCancel() public view returns (bool) {
        return uint8(bytes1(_word(81))) != 0;
    }

    function ethRecoveryMode() public view returns (EthRecoveryMode) {
        return EthRecoveryMode(uint8(bytes1(_word(82))));
    }

    function fixedEthRecoveryBeneficiary() public view returns (address) {
        return address(bytes20(_word(83)));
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
                "MARKET_COMMITMENT",
                block.chainid,
                market,
                implementation,
                address(this),
                issuer(),
                module(),
                moduleCodehash(),
                deadline(),
                executionAccess(),
                holderMayCancel(),
                ethRecoveryMode(),
                fixedEthRecoveryBeneficiary(),
                keccak256(config()),
                activationTermsHash
            )
        );
    }

    function tokenOwner() public view returns (address) {
        return IMarket(market).tokenOwner(address(this));
    }

    function controller() public view returns (address) {
        return isActive() ? tokenOwner() : address(0);
    }

    function isExpired() public view returns (bool) {
        uint64 end = deadline();
        return end != 0 && block.timestamp >= end;
    }

    /// @notice Lifecycle and time only. Inspect phase separately for operation availability.
    function isActive() public view returns (bool) {
        return state == AccountState.Active && !isExpired();
    }

    function availableCapital() public view returns (uint256) {
        return address(this).balance - totalCredits - reservedBudget;
    }

    function checkModuleCode() public view {
        if (module().codehash != moduleCodehash()) revert ModuleCodeChanged();
    }

    // Creation is orchestrated by the factory; no account-call phase authorizes minting.
    function beginActivation(address owner_, uint256 value_) external {
        _requireClone();
        if (msg.sender != market || state != AccountState.None || phase != AccountPhase.Idle) revert Unauthorized();
        checkModuleCode();
        phase = AccountPhase.Activating;
        actor = issuer();
        holder = owner_;
        payer = issuer();
        beneficiary = owner_;
        suppliedValue = value_;
        activationValue = value_;
        activationOwner = owner_;
        bytes memory c = config();
        inputHash = keccak256(c);
        bytes memory terms = IActionModule(module()).onActivate(address(this), c);
        activationTerms = terms;
        activationTermsHash = keccak256(terms);
        phase = AccountPhase.Finalizing;
    }

    function initializeAsk(AskParams calldata terms) external {
        if (
            msg.sender != market || state != AccountState.None || phase != AccountPhase.Finalizing
                || activationOwner != issuer() || tokenOwner() != activationOwner
        ) revert Unauthorized();
        _setAsk(activationOwner, terms);
    }

    function finishActivation() external {
        if (
            msg.sender != market || state != AccountState.None || phase != AccountPhase.Finalizing
                || tokenOwner() != activationOwner || activationOwner == address(0)
        ) revert Unauthorized();
        address owner_ = activationOwner;
        state = AccountState.Active;
        _clearContext();
        emit Activated(owner_, activationTerms);
    }

    /// @notice Called by the fixed ledger after every ownership update and before receiver hooks.
    function onOwnershipChanged(address from, address to) external {
        if (msg.sender != market || to == address(this)) revert Unauthorized();
        AccountPhase p = phase;
        if (p == AccountPhase.Idle) {
            if (from == address(0) || to == address(0) || !(isActive() || state == AccountState.Completed)) {
                revert Unauthorized();
            }
        } else if (p == AccountPhase.Acquiring) {
            if (from == address(0) || to == address(0) || from != pendingFrom || to != pendingTo || !isActive()) {
                revert Unauthorized();
            }
        } else if (p == AccountPhase.Finalizing) {
            if (state == AccountState.None) {
                if (from != address(0) || to != activationOwner || to == address(0)) revert Unauthorized();
            } else if (
                (state == AccountState.Canceled || state == AccountState.Expired) && from == closingHolder
                    && to == address(0)
            ) {
                // Exact terminal burn; frozen entitlements are already recorded.
            } else {
                revert Unauthorized();
            }
        } else {
            revert Busy();
        }
        ++ownershipEpoch;
        _invalidateOffer();
    }

    function setAsk(AskParams calldata terms) external {
        _requireIdle();
        _requireActive();
        if (msg.sender != controller()) revert Unauthorized();
        _setAsk(msg.sender, terms);
    }

    function cancelAsk() external {
        _requireIdle();
        if (state != AccountState.Active) revert WrongState();
        if (msg.sender != tokenOwner()) revert Unauthorized();
        _invalidateOffer();
    }

    function offer() external view returns (Offer memory terms, bool available, bytes32 offerHash) {
        terms = _ask;
        available = phase == AccountPhase.Idle && _offerEligible();
        offerHash = terms.seller == address(0) ? bytes32(0) : _offerHash(terms);
    }

    function quoteOwnershipSale(address buyer) public view returns (OwnershipQuote memory q) {
        Offer memory terms = _ask;
        q.seller = terms.seller;
        q.price = terms.price;
        q.offerHash = terms.seller == address(0) ? bytes32(0) : _offerHash(terms);
        q.available = phase == AccountPhase.Idle && _offerEligible();
        if (!q.available) return q;
        (q.payouts, q.sellerProceeds) = _salePayouts(terms, buyer);
    }

    function buy(BuyLimits calldata limits) external payable {
        _acquire(limits, 0, bytes32(0));
        _clearContext();
    }

    function buyAndExecute(BuyLimits calldata limits, uint256 executionValue, bytes calldata input)
        external
        payable
        returns (bytes memory result)
    {
        _acquire(limits, executionValue, keccak256(input));
        // Only this designated budget becomes execution capital. All purchase money is credited.
        if (reservedBudget != executionValue) revert InsufficientPayment();
        reservedBudget = 0;
        return _executeFor(msg.sender, executionValue, msg.sender, input);
    }

    function execute(bytes calldata input) external payable returns (bytes memory result) {
        _requireIdle();
        return _executeFor(msg.sender, msg.value, msg.sender, input);
    }

    /// @notice Execute with a kernel-authenticated requested output beneficiary.
    function executeTo(address beneficiary_, bytes calldata input) external payable returns (bytes memory result) {
        _requireIdle();
        return _executeFor(msg.sender, msg.value, beneficiary_, input);
    }

    function quoteUnits(address seller, uint256 quantity, address buyer) external view returns (SeriesQuote memory q) {
        if (quantity != 1) return q;
        OwnershipQuote memory original = quoteOwnershipSale(buyer);
        q = SeriesQuote(
            original.available && original.seller == seller,
            original.offerHash,
            original.seller,
            1,
            original.price,
            original.sellerProceeds,
            original.payouts
        );
    }

    function buyUnits(address seller, uint256 quantity, SeriesBuyLimits calldata limits) external payable {
        _requireUnitOrder(seller, quantity);
        _acquire(BuyLimits(limits.expectedOffer, limits.maxTotalPrice, limits.validUntil), 0, bytes32(0));
        _clearContext();
    }

    function buyUnitsAndExecute(
        address seller,
        uint256 quantity,
        SeriesBuyLimits calldata limits,
        uint256 executionValue,
        address beneficiary_,
        bytes calldata input
    ) external payable returns (bytes memory result) {
        _requireUnitOrder(seller, quantity);
        _acquire(
            BuyLimits(limits.expectedOffer, limits.maxTotalPrice, limits.validUntil), executionValue, keccak256(input)
        );
        if (reservedBudget != executionValue) revert InsufficientPayment();
        reservedBudget = 0;
        return _executeFor(msg.sender, executionValue, beneficiary_, input);
    }

    function _requireUnitOrder(address seller, uint256 quantity) private view {
        if (quantity != 1 || seller == address(0) || seller != _ask.seller) revert NotForSale();
    }

    function cancel() external {
        _requireIdle();
        _requireActive();
        if (msg.sender != controller()) revert Unauthorized();
        if (!holderMayCancel()) revert CancellationDisabled();
        _close(AccountState.Canceled);
        _clearContext();
    }

    function finalizeExpiry() external {
        _requireIdle();
        if (state != AccountState.Active) revert WrongState();
        if (!isExpired()) revert NotExpired();
        _close(AccountState.Expired);
        _clearContext();
    }

    /// @notice Asset cleanup uses its module's committed beneficiary rules, independently of ETH.
    function release(bytes calldata input) external returns (bytes memory result) {
        _requireIdle();
        _requireTerminal();
        checkModuleCode();
        phase = AccountPhase.Releasing;
        actor = msg.sender;
        inputHash = keccak256(input);
        result = IActionModule(module()).onRelease(msg.sender, config(), activationTerms, input);
        _clearContext();
        emit Released(msg.sender);
    }

    /// @notice Bounded module authority. A cleanup call cannot carry value or use a credit.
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

    function credit(address beneficiary_, uint256 amount) external {
        if (msg.sender != module() || phase != AccountPhase.Executing) revert Unauthorized();
        if (amount > availableCapital()) revert InsufficientCapital();
        _recordCredit(beneficiary_, amount);
    }

    function withdrawCredit(address recipient) external {
        _withdrawCredit(msg.sender, recipient);
    }

    function releaseCredit(address beneficiary_) external {
        _withdrawCredit(beneficiary_, beneficiary_);
    }

    function withdrawUnallocatedEth(address recipient, uint256 amount) external {
        _requireIdle();
        _requireTerminal();
        address beneficiary_ = resolvedEthRecoveryBeneficiary;
        if (msg.sender != beneficiary_) revert Unauthorized();
        if (amount > availableCapital()) revert InsufficientCapital();
        _pay(recipient, amount);
        emit UnallocatedEthWithdrawn(beneficiary_, recipient, amount);
    }

    function releaseUnallocatedEth() external {
        _requireIdle();
        _requireTerminal();
        address beneficiary_ = resolvedEthRecoveryBeneficiary;
        uint256 amount = availableCapital();
        _pay(beneficiary_, amount);
        emit UnallocatedEthWithdrawn(beneficiary_, beneficiary_, amount);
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

    /// @notice Receipt is passive in every phase; asset management still requires a suitable module.
    function supportsInterface(bytes4 id) external view returns (bool) {
        _requireClone();
        return id == type(IERC165).interfaceId || id == type(IERC1155Receiver).interfaceId
            || id == type(IActionAccount).interfaceId || id == type(INativeMarketAccount).interfaceId
            || id == type(IAccountMetadata).interfaceId;
    }

    function _setAsk(address seller, AskParams calldata terms) private {
        if (terms.minSellerProceeds > terms.price || (terms.expiry != 0 && terms.expiry <= block.timestamp)) {
            revert InvalidAsk();
        }
        ++offerRevision;
        _ask = Offer(
            seller, terms.price, terms.expiry, terms.minSellerProceeds, ownershipEpoch, offerRevision, terms.sellerTerms
        );
        emit AskSet(seller, offerRevision, _offerHash(_ask), terms);
    }

    function _invalidateOffer() private {
        ++offerRevision;
        delete _ask;
        emit OfferInvalidated(offerRevision);
    }

    function _offerEligible() private view returns (bool) {
        return isActive() && _ask.seller != address(0) && _ask.seller == tokenOwner()
            && _ask.ownershipEpoch == ownershipEpoch && _ask.revision == offerRevision
            && (_ask.expiry == 0 || block.timestamp < _ask.expiry);
    }

    function _offerHash(Offer memory terms) private view returns (bytes32) {
        return keccak256(abi.encode("MARKET_OFFER", block.chainid, market, address(this), terms));
    }

    function _salePayouts(Offer memory terms, address buyer)
        private
        view
        returns (Payout[] memory payouts, uint256 net)
    {
        checkModuleCode();
        (bool ok, bytes memory data) = BoundedCall.query(
            module(),
            abi.encodeCall(
                IActionModule.ownershipSalePayouts, (address(this), terms.seller, buyer, terms.price, terms.sellerTerms)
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
            if (p.amount > terms.price - deductions) revert InvalidPayouts();
            deductions += p.amount;
        }
        net = terms.price - deductions;
        if (net != 0) _validBeneficiary(terms.seller);
        if (net < terms.minSellerProceeds) revert BelowMinimumProceeds();
    }

    function _acquire(BuyLimits memory limits, uint256 executionValue, bytes32 executionInput) private {
        _requireIdle();
        _requireActive();
        // Reserve BEFORE the first external read, including the canonical owner lookup.
        phase = AccountPhase.Acquiring;
        actor = msg.sender;
        suppliedValue = executionValue;
        inputHash = executionInput;
        reservedBudget = msg.value;
        if (!_offerEligible()) revert NotForSale();
        Offer memory terms = _ask;
        if (_offerHash(terms) != limits.expectedOffer) revert OfferChanged();
        if (terms.price > limits.maxPrice) revert PriceAboveMaximum();
        if (limits.validUntil != 0 && block.timestamp > limits.validUntil) revert BuyerDeadlinePassed();
        if (msg.value < terms.price || msg.value - terms.price < executionValue) revert InsufficientPayment();
        uint256 refund = msg.value - terms.price - executionValue;
        (Payout[] memory payouts, uint256 net) = _salePayouts(terms, msg.sender);
        for (uint256 i; i < payouts.length; ++i) {
            _creditReserved(payouts[i].beneficiary, payouts[i].amount);
        }
        _creditReserved(terms.seller, net);
        _creditReserved(msg.sender, refund);
        pendingFrom = terms.seller;
        pendingTo = msg.sender;
        // The ledger's single update path invalidates the offer and advances both revisions.
        IMarket(market).coreTransfer(msg.sender);
        pendingFrom = address(0);
        pendingTo = address(0);
        emit Purchased(msg.sender, terms.seller, terms.price, net, refund);
    }

    function _executeFor(address executor, uint256 value, address beneficiary_, bytes calldata input)
        private
        returns (bytes memory result)
    {
        _requireActive();
        if (executionAccess() == ExecutionAccess.OwnerOnly && controller() != executor) revert Unauthorized();
        if (beneficiary_ == address(0) || beneficiary_ == address(this) || beneficiary_ == address(payoutRelay)) {
            revert InvalidBeneficiary();
        }
        checkModuleCode();
        phase = AccountPhase.Executing;
        holder = tokenOwner();
        payer = executor;
        beneficiary = beneficiary_;
        actor = executor;
        suppliedValue = value;
        inputHash = keccak256(input);
        _invalidateOffer();
        bool complete;
        (complete, result) = IActionModule(module()).onExecute(executor, value, config(), activationTerms, input);
        if (complete) _close(AccountState.Completed);
        _clearContext();
        emit Executed(executor, value, complete);
    }

    function _close(AccountState terminalState) private {
        address closingOwner = tokenOwner();
        if (closingOwner == address(0)) revert WrongState();
        phase = AccountPhase.Finalizing;
        closingHolder = closingOwner;
        pendingFrom = closingOwner;
        pendingTo = address(0);
        resolvedEthRecoveryBeneficiary =
            ethRecoveryMode() == EthRecoveryMode.HolderAtClose ? closingOwner : fixedEthRecoveryBeneficiary();
        state = terminalState;
        _invalidateOffer();
        IMarket(market).finalizeAccount();
        emit Closed(terminalState, closingOwner, resolvedEthRecoveryBeneficiary);
    }

    function _creditReserved(address beneficiary_, uint256 amount) private {
        if (amount > reservedBudget) revert InsufficientPayment();
        reservedBudget -= amount;
        _recordCredit(beneficiary_, amount);
    }

    function _recordCredit(address beneficiary_, uint256 amount) private {
        if (amount == 0) return;
        _validBeneficiary(beneficiary_);
        creditOf[beneficiary_] += amount;
        totalCredits += amount;
        emit Credited(beneficiary_, amount);
    }

    function _withdrawCredit(address beneficiary_, address recipient) private {
        _requireIdle();
        if (recipient == address(0)) revert InvalidRecipient();
        uint256 amount = creditOf[beneficiary_];
        if (amount == 0) return;
        creditOf[beneficiary_] = 0;
        totalCredits -= amount;
        _pay(recipient, amount);
        emit CreditWithdrawn(beneficiary_, recipient, amount);
    }

    function _pay(address recipient, uint256 amount) private {
        if (recipient == address(0)) revert InvalidRecipient();
        if (amount == 0) return;
        phase = AccountPhase.Withdrawing;
        payoutRelay.pay{value: amount}(recipient);
        phase = AccountPhase.Idle;
    }

    function _validBeneficiary(address beneficiary_) private view {
        if (beneficiary_ == address(0) || beneficiary_ == address(this) || beneficiary_ == address(payoutRelay)) {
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
        if (state != AccountState.Completed && state != AccountState.Canceled && state != AccountState.Expired) {
            revert WrongState();
        }
    }

    function _clearContext() private {
        if (reservedBudget != 0) revert InsufficientPayment();
        phase = AccountPhase.Idle;
        actor = address(0);
        holder = address(0);
        payer = address(0);
        beneficiary = address(0);
        suppliedValue = 0;
        inputHash = bytes32(0);
        activationOwner = address(0);
        activationValue = 0;
        pendingFrom = address(0);
        pendingTo = address(0);
    }

    function _requireClone() private view {
        if (address(this) == implementation) revert NotAnAccount();
    }

    function _word(uint256 offset) private view returns (bytes32 word) {
        _requireClone();
        assembly ("memory-safe") {
            extcodecopy(address(), 0, add(ARGS, offset), 0x20)
            word := mload(0)
        }
    }
}
