// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {AccountState, AccountPhase} from "./MarketTypes.sol";
import {IOfferMarket} from "./IOfferMarket.sol";
import {IOfferModule} from "./IOfferModule.sol";
import {IOfferAccount} from "./interfaces/IOfferAccount.sol";
import {IAccountMetadata} from "./interfaces/IAccountMetadata.sol";
import {PayoutRelay} from "./PayoutRelay.sol";
import {IERC165} from "@openzeppelin/contracts/utils/introspection/IERC165.sol";
import {IERC1155Receiver} from "@openzeppelin/contracts/token/ERC1155/IERC1155Receiver.sol";

/// @notice An immutable maker-controlled offer with isolated capital and protected credits.
/// Its module accepts fills under committed conditions. The maker can claim a historical receipt
/// after completion. Receipt ownership carries no cancellation, proceeds, or recovery authority.
contract OfferAccount is IOfferAccount {
    uint256 private constant ARGS = 0x2d;
    uint256 private constant FIXED_ARGS = 100;

    address public immutable override market;
    PayoutRelay public immutable payoutRelay;
    address public immutable override implementation = address(this);

    AccountState public override state;
    bytes public override activationTerms;
    bytes32 public override activationTermsHash;
    mapping(address beneficiary => uint256) public override creditOf;
    uint256 public override totalCredits;

    AccountPhase public transient override phase;
    /// @notice Authenticated callback actor. Direct cancellation, expiry, and withdrawal leave it unset.
    address public transient override actor;
    uint256 public transient override suppliedValue;
    bytes32 public transient override inputHash;
    uint256 public transient override activationValue;

    event Activated(address indexed maker, address indexed recipient, bytes activationTerms);
    event Filled(address indexed actor, uint256 suppliedValue, bool complete);
    event Closed(AccountState state, address indexed maker);
    event Released(address indexed actor);
    event Credited(address indexed beneficiary, uint256 amount);
    event CreditWithdrawn(address indexed beneficiary, address indexed recipient, uint256 amount);
    event UnallocatedEthWithdrawn(address indexed beneficiary, address indexed recipient, uint256 amount);

    error NotAnOffer();
    error Unauthorized();
    error Busy();
    error WrongState();
    error DeadlinePassed();
    error NotExpired();
    error ModuleCodeChanged();
    error InvalidBeneficiary();
    error InvalidRecipient();
    error InsufficientCapital();

    constructor(address market_, PayoutRelay payoutRelay_) {
        market = market_;
        payoutRelay = payoutRelay_;
    }

    // Fixed clone arguments: maker20, recipient20, module20, hash32, deadline8,
    // then the complete module config. These identities never follow a receipt transfer.
    function maker() public view override returns (address) {
        return address(bytes20(_word(0)));
    }

    /// @notice The maker is also the immutable issuer recorded by common metadata.
    function issuer() external view override returns (address) {
        return maker();
    }

    function recipient() public view override returns (address) {
        return address(bytes20(_word(20)));
    }

    function module() public view override returns (address) {
        return address(bytes20(_word(40)));
    }

    function moduleCodehash() public view override returns (bytes32) {
        return _word(60);
    }

    function deadline() public view override returns (uint64) {
        return uint64(bytes8(_word(92)));
    }

    function config() public view override returns (bytes memory result) {
        _requireClone();
        uint256 size;
        assembly ("memory-safe") { size := sub(extcodesize(address()), add(ARGS, FIXED_ARGS)) }
        result = new bytes(size);
        assembly ("memory-safe") { extcodecopy(address(), add(result, 0x20), add(ARGS, FIXED_ARGS), size) }
    }

    function commitmentHash() external view override returns (bytes32) {
        return keccak256(
            abi.encode(
                "MARKET_OFFER_COMMITMENT",
                block.chainid,
                market,
                implementation,
                address(this),
                maker(),
                recipient(),
                module(),
                moduleCodehash(),
                deadline(),
                keccak256(config()),
                activationTermsHash
            )
        );
    }

    function isExpired() public view override returns (bool) {
        uint64 end = deadline();
        return end != 0 && block.timestamp >= end;
    }

    /// @notice Lifecycle and time only. Inspect phase separately for fill availability.
    function isActive() public view override returns (bool) {
        return state == AccountState.Active && !isExpired();
    }

    function availableCapital() public view override returns (uint256) {
        return address(this).balance - totalCredits;
    }

    function checkModuleCode() public view override {
        if (module().codehash != moduleCodehash()) revert ModuleCodeChanged();
    }

    /// @notice The factory sets up the offer atomically without creating an ownership token.
    function beginActivation(uint256 value_) external {
        _requireClone();
        if (msg.sender != market || state != AccountState.None || phase != AccountPhase.Idle) revert Unauthorized();
        checkModuleCode();
        phase = AccountPhase.Activating;
        actor = maker();
        suppliedValue = value_;
        activationValue = value_;
        bytes memory c = config();
        inputHash = keccak256(c);
        bytes memory terms = IOfferModule(module()).onActivate(address(this), c);
        activationTerms = terms;
        activationTermsHash = keccak256(terms);
        phase = AccountPhase.Finalizing;
    }

    function finishActivation() external {
        if (msg.sender != market || state != AccountState.None || phase != AccountPhase.Finalizing) {
            revert Unauthorized();
        }
        state = AccountState.Active;
        _clearContext();
        emit Activated(maker(), recipient(), activationTerms);
    }

    /// @notice Anyone may submit a fill; the committed module validates its terms and actor.
    function fill(bytes calldata input) external payable override returns (bytes memory result) {
        _requireIdle();
        _requireActive();
        checkModuleCode();
        phase = AccountPhase.Executing;
        actor = msg.sender;
        suppliedValue = msg.value;
        inputHash = keccak256(input);
        bool complete;
        (complete, result) = IOfferModule(module()).onFill(msg.sender, msg.value, config(), activationTerms, input);
        if (complete) _close(AccountState.Completed);
        _clearContext();
        emit Filled(msg.sender, msg.value, complete);
    }

    function claimReceipt(address recipient_) external override {
        _requireIdle();
        if (msg.sender != maker()) revert Unauthorized();
        if (state != AccountState.Completed) revert WrongState();
        // Guard the offer until the selected recipient accepts the receipt.
        phase = AccountPhase.Finalizing;
        IOfferMarket(market).mintOfferReceipt(recipient_);
        phase = AccountPhase.Idle;
    }

    function cancel() external override {
        _requireIdle();
        _requireActive();
        if (msg.sender != maker()) revert Unauthorized();
        _close(AccountState.Canceled);
        _clearContext();
    }

    function finalizeExpiry() external override {
        _requireIdle();
        if (state != AccountState.Active) revert WrongState();
        if (!isExpired()) revert NotExpired();
        _close(AccountState.Expired);
        _clearContext();
    }

    /// @notice Terminal asset cleanup remains subject to the module's committed beneficiary rules.
    function release(bytes calldata input) external override returns (bytes memory result) {
        _requireIdle();
        _requireTerminal();
        checkModuleCode();
        phase = AccountPhase.Releasing;
        actor = msg.sender;
        inputHash = keccak256(input);
        result = IOfferModule(module()).onRelease(msg.sender, config(), activationTerms, input);
        _clearContext();
        emit Released(msg.sender);
    }

    /// @notice Bounded module authority. Cleanup cannot carry ETH or spend protected credits.
    function call(address target, uint256 value, bytes calldata data) external override returns (bytes memory result) {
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

    function credit(address beneficiary, uint256 amount) external override {
        if (msg.sender != module() || phase != AccountPhase.Executing) revert Unauthorized();
        if (amount > availableCapital()) revert InsufficientCapital();
        if (amount == 0) return;
        if (beneficiary == address(0) || beneficiary == address(this) || beneficiary == address(payoutRelay)) {
            revert InvalidBeneficiary();
        }
        creditOf[beneficiary] += amount;
        totalCredits += amount;
        emit Credited(beneficiary, amount);
    }

    function withdrawCredit(address recipient_) external override {
        _withdrawCredit(msg.sender, recipient_);
    }

    function releaseCredit(address beneficiary) external override {
        _withdrawCredit(beneficiary, beneficiary);
    }

    function withdrawUnallocatedEth(address recipient_, uint256 amount) external override {
        _requireIdle();
        _requireTerminal();
        address beneficiary = maker();
        if (msg.sender != beneficiary) revert Unauthorized();
        if (amount > availableCapital()) revert InsufficientCapital();
        _pay(recipient_, amount);
        emit UnallocatedEthWithdrawn(beneficiary, recipient_, amount);
    }

    function releaseUnallocatedEth() external override {
        _requireIdle();
        _requireTerminal();
        address beneficiary = maker();
        uint256 amount = availableCapital();
        _pay(beneficiary, amount);
        emit UnallocatedEthWithdrawn(beneficiary, beneficiary, amount);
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

    /// @notice Asset receipt is passive in every phase; a suitable module still governs asset movement.
    function supportsInterface(bytes4 id) external view returns (bool) {
        _requireClone();
        return id == type(IERC165).interfaceId || id == type(IERC1155Receiver).interfaceId
            || id == type(IOfferAccount).interfaceId || id == type(IAccountMetadata).interfaceId;
    }

    function _close(AccountState terminalState) private {
        phase = AccountPhase.Finalizing;
        state = terminalState;
        emit Closed(terminalState, maker());
    }

    function _withdrawCredit(address beneficiary, address recipient_) private {
        _requireIdle();
        if (recipient_ == address(0)) revert InvalidRecipient();
        uint256 amount = creditOf[beneficiary];
        if (amount == 0) return;
        creditOf[beneficiary] = 0;
        totalCredits -= amount;
        _pay(recipient_, amount);
        emit CreditWithdrawn(beneficiary, recipient_, amount);
    }

    function _pay(address recipient_, uint256 amount) private {
        if (recipient_ == address(0)) revert InvalidRecipient();
        if (amount == 0) return;
        phase = AccountPhase.Withdrawing;
        payoutRelay.pay{value: amount}(recipient_);
        phase = AccountPhase.Idle;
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
        phase = AccountPhase.Idle;
        actor = address(0);
        suppliedValue = 0;
        inputHash = bytes32(0);
        activationValue = 0;
    }

    function _requireClone() private view {
        if (address(this) == implementation) revert NotAnOffer();
    }

    function _word(uint256 offset) private view returns (bytes32 word) {
        _requireClone();
        assembly ("memory-safe") {
            extcodecopy(address(), 0, add(ARGS, offset), 0x20)
            word := mload(0)
        }
    }
}
