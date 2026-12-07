// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Actions, IOrderRegistry} from "./Actions.sol";

enum OrderState {
    None,
    Live,
    Completed,
    Canceled,
    Expired
}

/// @notice What the order is doing within the current transaction. Execution, cancel, expiry,
/// release and withdrawals each require Idle, so an order never runs two operations at once.
enum Phase {
    Idle,
    Activating,
    Executing,
    Releasing,
    Withdrawing
}

/// @notice Everything the core uses. The issuer is the caller of `Market.create`; the action's
/// runtime code hash is read at creation.
struct OrderSpec {
    address action;
    /// Exclusive: the order cannot execute at or after this timestamp. Zero never expires.
    uint64 deadline;
    /// Opaque to the core; only the action reads it.
    bytes config;
}

/// @notice An action implementation, shared by many orders. Each callback comes from the order
/// it concerns; an implementation must authenticate it (ActionBase) before relying on it. Who
/// may execute is the action's rule.
interface IAction {
    /// @notice Bring in and check backing, then return the activation terms. Called once, by the
    /// order, inside its creation. A revert undoes the whole creation.
    function onActivate(address order, bytes calldata config) external returns (bytes memory activationTerms);

    /// @notice Perform one execution through the calling order. `input` is untrusted. Return
    /// `complete` to end the order.
    function onExecute(
        address actor,
        uint256 suppliedValue,
        bytes calldata config,
        bytes calldata activationTerms,
        bytes calldata input
    ) external returns (bool complete, bytes memory result);

    /// @notice Clean up backing of an ended order. `recipient` is the order's residual unless the
    /// residual itself called and chose another. The action decides whose asset goes where.
    function onRelease(
        address actor,
        address recipient,
        bytes calldata config,
        bytes calldata activationTerms,
        bytes calldata input
    ) external returns (bytes memory result);
}

/// @title Order
/// @notice An isolated account for one action, owned through its Actions token. Market deploys
/// it with CREATE as a clone with the issuer, action, action code hash, deadline and config
/// appended to its code, and activates it in the same call.
contract Order {
    uint256 private constant ARGS = 0x2d;
    /// @dev issuer 20, action 20, code hash 32, deadline 8.
    uint256 private constant FIXED_ARGS = 80;

    address public immutable market;
    Actions public immutable actions;
    address private immutable implementation = address(this);

    OrderState public state;
    /// @notice The owner when the order ended, stored only when it is not the issuer.
    address private endOwner;
    bytes public activationTerms;
    mapping(address beneficiary => uint256) public creditOf;
    uint256 public totalCredits;

    Phase public transient phase;
    address public transient actor;
    uint256 public transient suppliedValue;
    address public transient releaseRecipient;
    /// @notice The owner this order is being activated for; zero outside activation.
    address public transient activationOwner;

    event Activated(address indexed owner, bytes activationTerms);
    event Executed(address indexed actor, uint256 suppliedValue, bool complete);
    event Canceled(address indexed owner);
    event Expired();
    event Released(address indexed actor, address indexed recipient);
    event Credited(address indexed beneficiary, uint256 amount);
    event CreditWithdrawn(address indexed beneficiary, address indexed recipient, uint256 amount);
    event SurplusWithdrawn(address indexed recipient, uint256 amount);

    error NotAnOrder();
    error Unauthorized();
    error WrongState();
    error Busy();
    error DeadlinePassed();
    error NotExpired();
    error ActionCodeChanged();
    error EncumberedBalance();
    error ZeroAddress();
    error TransferFailed();

    constructor(address market_, Actions actions_) {
        market = market_;
        actions = actions_;
    }

    // ---- commitments ----

    function issuer() public view returns (address) {
        return address(bytes20(_word(0)));
    }

    function action() public view returns (address) {
        return address(bytes20(_word(20)));
    }

    function actionCodehash() public view returns (bytes32) {
        return _word(40);
    }

    function deadline() public view returns (uint64) {
        return uint64(bytes8(_word(72)));
    }

    function config() public view returns (bytes memory c) {
        _requireClone();
        uint256 size;
        assembly ("memory-safe") {
            size := sub(extcodesize(address()), add(ARGS, FIXED_ARGS))
        }
        c = new bytes(size);
        assembly ("memory-safe") {
            extcodecopy(address(), add(c, 0x20), add(ARGS, FIXED_ARGS), size)
        }
    }

    function tokenId() public view returns (uint256) {
        _requireClone();
        return uint256(uint160(address(this)));
    }

    // ---- views ----

    /// @notice Current owner of a live order. After execution, the holder of its Actions token,
    /// which gives no authority: the residual is fixed when the order ends. Reverts for a canceled
    /// or expired order, whose Actions token is burned.
    function owner() public view returns (address) {
        return actions.ownerOf(tokenId());
    }

    /// @notice Who controls leftovers once the order has ended: the owner when it ended.
    function residual() public view returns (address) {
        if (state == OrderState.Live || state == OrderState.None) revert WrongState();
        address e = endOwner;
        return e == address(0) ? issuer() : e;
    }

    /// @notice ETH held that is not credited to anyone.
    function freeBalance() public view returns (uint256) {
        return address(this).balance - totalCredits;
    }

    function isExpired() public view returns (bool) {
        uint256 end = deadline();
        return end != 0 && block.timestamp >= end;
    }

    function isLive() public view returns (bool) {
        return state == OrderState.Live && phase == Phase.Idle && !isExpired();
    }

    // ---- lifecycle ----

    /// @notice Market only, once, inside `create`. Mints the token to `owner_` without a receiver
    /// callback.
    function activate(address owner_) external {
        if (msg.sender != market || state != OrderState.None) revert Unauthorized();
        _checkCode();
        phase = Phase.Activating;
        activationOwner = owner_;
        bytes memory terms = IAction(action()).onActivate(address(this), config());
        activationOwner = address(0);
        activationTerms = terms;
        // Mint before going Live: until then Actions derives no owner, so a stored mint to a
        // non-issuer starts from no owner. Live makes the lazily minted issuer the owner.
        actions.mint(owner_, tokenId());
        state = OrderState.Live;
        phase = Phase.Idle;
        emit Activated(owner_, terms);
    }

    /// @notice Run the action once for the caller. Anyone may call; the action decides who may
    /// execute. ETH sent joins the order's balance. The order ends when the action reports
    /// completion.
    function execute(bytes calldata input) external payable returns (bytes memory result) {
        _requireIdle();
        if (state != OrderState.Live) revert WrongState();
        if (isExpired()) revert DeadlinePassed();
        _checkCode();

        phase = Phase.Executing;
        actor = msg.sender;
        suppliedValue = msg.value;
        bool complete;
        (complete, result) = IAction(action()).onExecute(msg.sender, msg.value, config(), activationTerms, input);
        if (complete) _end(OrderState.Completed);
        phase = Phase.Idle;
        actor = address(0);
        suppliedValue = 0;
        emit Executed(msg.sender, msg.value, complete);
    }

    /// @notice The owner ends a live order before its deadline.
    function cancel() external {
        _requireIdle();
        if (state != OrderState.Live) revert WrongState();
        if (isExpired()) revert DeadlinePassed();
        if (owner() != msg.sender) revert Unauthorized();
        _end(OrderState.Canceled);
        emit Canceled(msg.sender);
    }

    /// @notice Anyone ends a live order whose deadline has passed.
    function finalizeExpiry() external {
        _requireIdle();
        if (state != OrderState.Live) revert WrongState();
        if (!isExpired()) revert NotExpired();
        _end(OrderState.Expired);
        emit Expired();
    }

    /// @notice Have the action clean up an ended order's backing. Anyone may call with the residual
    /// as `recipient`; only the residual may name another.
    function release(address recipient, bytes calldata input) external returns (bytes memory result) {
        _requireIdle();
        address r = residual();
        if (recipient == address(0)) revert ZeroAddress();
        if (msg.sender != r && recipient != r) revert Unauthorized();
        _checkCode();
        phase = Phase.Releasing;
        actor = msg.sender;
        releaseRecipient = recipient;
        result = IAction(action()).onRelease(msg.sender, recipient, config(), activationTerms, input);
        phase = Phase.Idle;
        actor = address(0);
        releaseRecipient = address(0);
        emit Released(msg.sender, recipient);
    }

    // ---- action authority ----

    /// @notice The bound action makes a call from this order, during an execution or a release. A
    /// release sends no ETH; an execution sends at most the free balance. A failed call reverts
    /// with the target's revert data.
    function call(address target, uint256 value, bytes calldata data) external returns (bytes memory ret) {
        Phase p = phase;
        if (msg.sender != action() || (p != Phase.Executing && p != Phase.Releasing)) revert Unauthorized();
        if (p == Phase.Releasing && value != 0) revert Unauthorized();
        if (value > freeBalance()) revert EncumberedBalance();
        bool ok;
        (ok, ret) = target.call{value: value}(data);
        if (!ok) {
            assembly ("memory-safe") {
                revert(add(ret, 0x20), mload(ret))
            }
        }
    }

    /// @notice The bound action moves this order's Actions token to `to` during an execution: a
    /// sale action sells the order's Actions token this way. No approval is needed and the order's
    /// state does not change; `to` may not be zero or the order itself.
    function transferOwnership(address to) external {
        if (msg.sender != action() || phase != Phase.Executing) revert Unauthorized();
        actions.move(tokenId(), to);
    }

    /// @notice The bound action sets aside `amount` of the free balance for `beneficiary`, during
    /// an execution. A credit leaves only through `releaseCredit` or `withdrawCredit`.
    function credit(address beneficiary, uint256 amount) external {
        if (msg.sender != action() || phase != Phase.Executing) revert Unauthorized();
        if (beneficiary == address(0)) revert ZeroAddress();
        if (amount > freeBalance()) revert EncumberedBalance();
        creditOf[beneficiary] += amount;
        totalCredits += amount;
        emit Credited(beneficiary, amount);
    }

    // ---- withdrawals ----

    /// @notice Anyone sends `beneficiary` its whole credit.
    function releaseCredit(address beneficiary) external {
        _withdrawCredit(beneficiary, beneficiary);
    }

    /// @notice The caller sends its whole credit to `recipient`.
    function withdrawCredit(address recipient) external {
        _withdrawCredit(msg.sender, recipient);
    }

    /// @notice The residual of an ended order withdraws ETH that is not credited to anyone.
    function withdrawSurplus(address recipient, uint256 amount) external {
        _requireIdle();
        if (msg.sender != residual()) revert Unauthorized();
        if (recipient == address(0)) revert ZeroAddress();
        if (amount > freeBalance()) revert EncumberedBalance();
        _send(recipient, amount);
        emit SurplusWithdrawn(recipient, amount);
    }

    /// @notice Anyone may send an ended order's free ETH to its residual when that residual is
    /// itself an order: an order holding another order's Actions token cannot call
    /// `withdrawSurplus` itself, so the ETH moves up to where that order's own residual can reach
    /// it. Any other residual keeps choosing its recipient through `withdrawSurplus`.
    function forwardSurplus() external {
        _requireIdle();
        address r = residual();
        if (!IOrderRegistry(market).isOrder(r)) revert Unauthorized();
        uint256 amount = freeBalance();
        _send(r, amount);
        emit SurplusWithdrawn(r, amount);
    }

    function _withdrawCredit(address beneficiary, address recipient) private {
        _requireIdle();
        if (recipient == address(0)) revert ZeroAddress();
        uint256 amount = creditOf[beneficiary];
        if (amount == 0) return;
        creditOf[beneficiary] = 0;
        totalCredits -= amount;
        _send(recipient, amount);
        emit CreditWithdrawn(beneficiary, recipient, amount);
    }

    function _send(address to, uint256 amount) private {
        phase = Phase.Withdrawing;
        (bool ok,) = to.call{value: amount}("");
        if (!ok) revert TransferFailed();
        phase = Phase.Idle;
    }

    // ---- receiving ----

    receive() external payable {
        _requireClone();
    }

    function onERC721Received(address, address, uint256, bytes calldata) external view returns (bytes4) {
        _requireClone();
        return this.onERC721Received.selector;
    }

    // ---- internals ----

    /// @dev Records the ending owner when it is not the issuer, then enters the terminal state.
    /// An executed order keeps its Actions token, a transferable record left with that owner;
    /// cancel and expiry burn it while the order is still Live.
    function _end(OrderState s) private {
        address o = s == OrderState.Completed ? actions.executed(tokenId()) : actions.burn(tokenId());
        if (o != issuer()) endOwner = o;
        state = s;
    }

    function _requireIdle() private view {
        if (phase != Phase.Idle) revert Busy();
    }

    function _checkCode() private view {
        if (action().codehash != actionCodehash()) revert ActionCodeChanged();
    }

    function _requireClone() private view {
        if (address(this) == implementation) revert NotAnOrder();
    }

    function _word(uint256 offset) private view returns (bytes32 word) {
        _requireClone();
        assembly ("memory-safe") {
            extcodecopy(address(), 0, add(ARGS, offset), 0x20)
            word := mload(0)
        }
    }
}
