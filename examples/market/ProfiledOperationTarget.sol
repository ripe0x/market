// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {ActionAccount} from "../../contracts/ActionAccount.sol";
import {IMarket} from "../../contracts/IMarket.sol";
import {AccountPhase, ExecutionAccess} from "../../contracts/MarketTypes.sol";
import {IProfiledOperation} from "../../contracts/execution/IProfiledOperation.sol";
import {
    ExecutionIdentity,
    ExecutionProfileConfig,
    ExecutionProfileInput,
    ExecutionProfileReceipt
} from "../../contracts/execution/ExecutionProfileTypes.sol";

/// @notice Resource capacity is granted once to a specific native account and actual executor.
/// Canonical provenance alone conveys no target authority. The resource controller can grant
/// new combinations, but cannot revoke, replenish or edit an established grant.
contract ProfiledOperationTarget is IProfiledOperation {
    struct Permission {
        bool granted;
        uint256 capacity;
        uint256 remaining;
        uint256 price;
        uint256 maxChoice;
    }

    IMarket public immutable market;
    address public immutable resourceController;
    mapping(address account => mapping(bytes32 operation => mapping(address executor => Permission))) public
        permissions;
    mapping(address account => mapping(bytes32 operation => mapping(address executor => uint256))) private _counts;
    mapping(address account => mapping(bytes32 operation => mapping(address executor => bytes32))) private _receipts;
    mapping(bytes32 operation => mapping(address beneficiary => uint256)) public outputCount;
    address public lastAccount;
    address public lastExecutor;
    address public lastBeneficiary;
    uint256 public lastChoice;

    event PermissionGranted(
        address indexed account,
        bytes32 indexed operation,
        address indexed executor,
        uint256 capacity,
        uint256 price,
        uint256 maxChoice
    );
    event RevenueWithdrawn(address indexed recipient, uint256 amount);

    error NotResourceController();
    error InvalidGrant();
    error PermissionAlreadyGranted();
    error InvalidContext();
    error UnavailableOperation();
    error InvalidRecipient();
    error RevenuePaymentFailed();

    constructor(IMarket market_, address controller) {
        if (address(market_).code.length == 0 || controller == address(0)) revert InvalidGrant();
        market = market_;
        resourceController = controller;
    }

    function grantPermission(
        address account,
        bytes32 operation,
        address executor,
        uint256 capacity,
        uint256 price,
        uint256 maxChoice
    ) external {
        if (msg.sender != resourceController) revert NotResourceController();
        if (permissions[account][operation][executor].granted) revert PermissionAlreadyGranted();
        if (!market.isAccount(account) || executor.code.length == 0 || capacity == 0) revert InvalidGrant();
        ActionAccount a = ActionAccount(payable(account));
        ExecutionProfileConfig memory config = abi.decode(a.config(), (ExecutionProfileConfig));
        if (
            a.market() != address(market) || a.phase() != AccountPhase.Idle || !a.isActive()
                || a.executionAccess() != ExecutionAccess.OwnerOnly || config.target != address(this)
                || config.operation != operation || config.executionValue != price || config.maxChoice != maxChoice
                || (config.identity == ExecutionIdentity.Account && executor != account)
        ) revert InvalidGrant();
        permissions[account][operation][executor] = Permission(true, capacity, capacity, price, maxChoice);
        emit PermissionGranted(account, operation, executor, capacity, price, maxChoice);
    }

    function executionState(address account, bytes32 operation, address executor)
        external
        view
        returns (uint256 count, bytes32 receipt)
    {
        return (_counts[account][operation][executor], _receipts[account][operation][executor]);
    }

    function perform(address account, bytes32 operation, uint256 choice, address beneficiary)
        external
        payable
        returns (bytes32 receipt)
    {
        Permission storage permission = permissions[account][operation][msg.sender];
        if (
            !permission.granted || permission.remaining == 0 || msg.value != permission.price
                || choice > permission.maxChoice || beneficiary == address(0)
        ) revert UnavailableOperation();
        _requireContext(account, operation, choice, beneficiary);
        --permission.remaining;
        uint256 count = ++_counts[account][operation][msg.sender];
        receipt = ExecutionProfileReceipt.hash(
            address(this), account, operation, msg.sender, beneficiary, choice, count, msg.value
        );
        _receipts[account][operation][msg.sender] = receipt;
        ++outputCount[operation][beneficiary];
        lastAccount = account;
        lastExecutor = msg.sender;
        lastBeneficiary = beneficiary;
        lastChoice = choice;
    }

    /// @notice Exercise payments are this resource's earned revenue. This target holds no
    /// Market credits or refund reserves, and withdrawal never changes a grant or operation.
    function withdrawRevenue(address payable recipient, uint256 amount) external {
        if (msg.sender != resourceController) revert NotResourceController();
        if (recipient == address(0)) revert InvalidRecipient();
        (bool ok,) = recipient.call{value: amount}("");
        if (!ok) revert RevenuePaymentFailed();
        emit RevenueWithdrawn(recipient, amount);
    }

    /// @dev A wallet cannot bypass native exercise by supplying an account address directly.
    function _requireContext(address account, bytes32 operation, uint256 choice, address beneficiary) private view {
        if (!market.isAccount(account)) revert InvalidContext();
        ActionAccount a = ActionAccount(payable(account));
        if (
            a.market() != address(market) || a.phase() != AccountPhase.Executing || !a.isActive()
                || a.executionAccess() != ExecutionAccess.OwnerOnly || a.holder() == address(0)
                || a.holder() != a.controller() || a.actor() != a.holder() || a.payer() != a.actor()
                || a.beneficiary() != beneficiary || a.suppliedValue() != msg.value
                || a.inputHash() != keccak256(abi.encode(ExecutionProfileInput(choice)))
        ) revert InvalidContext();
        ExecutionProfileConfig memory config = abi.decode(a.config(), (ExecutionProfileConfig));
        if (
            config.target != address(this) || config.operation != operation || config.executionValue != msg.value
                || choice > config.maxChoice || (config.identity == ExecutionIdentity.Account && msg.sender != account)
                || (config.identity == ExecutionIdentity.HolderWallet && msg.sender != a.holder())
        ) revert InvalidContext();
    }
}
