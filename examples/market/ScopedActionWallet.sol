// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {ERC1155Holder} from "@openzeppelin/contracts/token/ERC1155/utils/ERC1155Holder.sol";
import {IERC1155} from "@openzeppelin/contracts/token/ERC1155/IERC1155.sol";
import {ActionAccount} from "../../contracts/ActionAccount.sol";
import {IMarket} from "../../contracts/IMarket.sol";
import {AccountPhase, ExecutionAccess, BuyLimits, AskParams} from "../../contracts/MarketTypes.sol";
import {
    ExecutionIdentity,
    ExecutionProfileConfig,
    ExecutionProfileInput
} from "../../contracts/execution/ExecutionProfileTypes.sol";
import {IProfiledOperation, IScopedActionWallet} from "../../contracts/execution/IProfiledOperation.sol";

/// @notice A concrete supported wallet for the typed HolderWallet profile.
/// Its owner authorizes a module deliberately, then initiates each scoped operation.
/// Buying or receiving a Market token never grants callback authority by itself.
/// This minimal example is neither a general wallet nor an ERC7579 implementation.
contract ScopedActionWallet is ERC1155Holder, IScopedActionWallet {
    IMarket public immutable market;
    address public immutable owner;
    mapping(address module => bool) public moduleAuthorized;

    bool private transient _busy;
    address private transient _pendingAccount;
    address private transient _pendingModule;
    address private transient _pendingBeneficiary;
    uint256 private transient _pendingEpoch;
    uint256 private transient _pendingValue;
    bytes32 private transient _pendingInputHash;
    bool private transient _performed;

    event ModuleAuthorization(address indexed module, bool authorized);

    error NotOwner();
    error Busy();
    error ModuleNotAuthorized();
    error InvalidAccount();
    error InvalidOperation();
    error MissingCallback();

    constructor(IMarket market_, address owner_) {
        if (address(market_).code.length == 0 || owner_ == address(0)) revert InvalidAccount();
        market = market_;
        owner = owner_;
    }

    modifier ownerOperation() {
        if (msg.sender != owner) revert NotOwner();
        if (_busy) revert Busy();
        _busy = true;
        _;
        _busy = false;
    }

    function setModuleAuthorization(address module, bool authorized) external ownerOperation {
        if (authorized && module.code.length == 0) revert ModuleNotAuthorized();
        moduleAuthorized[module] = authorized;
        emit ModuleAuthorization(module, authorized);
    }

    function executeAction(ActionAccount account, address beneficiary, uint256 choice)
        external
        payable
        ownerOperation
        returns (bytes memory)
    {
        return _exercise(account, beneficiary, choice, msg.value);
    }

    /// @notice Native acquisition and wallet execution form one atomic transaction.
    /// Acquisition refunds and sale proceeds remain protected credits in the account.
    function buyAndExecuteAction(
        ActionAccount account,
        BuyLimits calldata limits,
        uint256 executionValue,
        address beneficiary,
        uint256 choice
    ) external payable ownerOperation returns (bytes memory) {
        if (msg.value < executionValue || !market.isAccount(address(account))) revert InvalidAccount();
        if (!moduleAuthorized[account.module()]) revert ModuleNotAuthorized();
        account.buy{value: msg.value - executionValue}(limits);
        return _exercise(account, beneficiary, choice, executionValue);
    }

    function transferPosition(address recipient, uint256 tokenId) external ownerOperation {
        IERC1155(address(market)).safeTransferFrom(address(this), recipient, tokenId, 1, "");
    }

    function setAsk(ActionAccount account, AskParams calldata ask) external ownerOperation {
        if (!market.isAccount(address(account)) || account.controller() != address(this)) revert InvalidAccount();
        account.setAsk(ask);
    }

    function cancelAsk(ActionAccount account) external ownerOperation {
        if (!market.isAccount(address(account))) revert InvalidAccount();
        account.cancelAsk();
    }

    /// @notice Refund and sale credits belong to this wallet even after its token has moved.
    function withdrawAccountCredit(ActionAccount account, address recipient) external ownerOperation {
        if (!market.isAccount(address(account))) revert InvalidAccount();
        account.withdrawCredit(recipient);
    }

    /// @notice Frozen recovery remains this wallet's entitlement after a receipt transfer.
    function withdrawAccountUnallocated(ActionAccount account, address recipient, uint256 amount)
        external
        ownerOperation
    {
        if (!market.isAccount(address(account))) revert InvalidAccount();
        account.withdrawUnallocatedEth(recipient, amount);
    }

    function cancelAccount(ActionAccount account) external ownerOperation {
        if (!market.isAccount(address(account))) revert InvalidAccount();
        account.cancel();
    }

    /// @notice Cleanup remains bounded by the account's fixed module and recovery policy.
    function releaseAccount(ActionAccount account, bytes calldata input)
        external
        ownerOperation
        returns (bytes memory)
    {
        if (!market.isAccount(address(account))) revert InvalidAccount();
        return account.release(input);
    }

    /// @notice Called by the account through its bounded ordinary-call interface.
    function performMarketOperation(uint256 choice) external payable override returns (bytes32 receipt) {
        if (!_busy || msg.sender != _pendingAccount || _performed) revert InvalidOperation();
        ActionAccount account = ActionAccount(payable(msg.sender));
        if (
            !market.isAccount(msg.sender) || account.market() != address(market) || account.module() != _pendingModule
                || !moduleAuthorized[_pendingModule] || account.phase() != AccountPhase.Executing || !account.isActive()
                || account.executionAccess() != ExecutionAccess.OwnerOnly || account.controller() != address(this)
                || account.holder() != address(this) || account.actor() != address(this)
                || account.payer() != address(this) || account.beneficiary() != _pendingBeneficiary
                || account.ownershipEpoch() != _pendingEpoch || account.inputHash() != _pendingInputHash
                || account.inputHash() != keccak256(abi.encode(ExecutionProfileInput(choice)))
                || account.suppliedValue() != _pendingValue || msg.value != _pendingValue
        ) revert InvalidOperation();
        ExecutionProfileConfig memory config = abi.decode(account.config(), (ExecutionProfileConfig));
        if (
            config.identity != ExecutionIdentity.HolderWallet || config.executionValue != msg.value
                || choice > config.maxChoice
        ) revert InvalidOperation();
        _performed = true;
        // The target grant is scoped to this authenticated Market account as well as this wallet.
        return IProfiledOperation(config.target).perform{value: msg.value}(
            msg.sender, config.operation, choice, _pendingBeneficiary
        );
    }

    function _exercise(ActionAccount account, address beneficiary, uint256 choice, uint256 value)
        private
        returns (bytes memory result)
    {
        if (!market.isAccount(address(account)) || account.controller() != address(this)) {
            revert InvalidAccount();
        }
        address module = account.module();
        if (!moduleAuthorized[module]) revert ModuleNotAuthorized();
        ExecutionProfileConfig memory config = abi.decode(account.config(), (ExecutionProfileConfig));
        if (
            config.identity != ExecutionIdentity.HolderWallet || beneficiary == address(0)
                || config.executionValue != value || choice > config.maxChoice
        ) revert InvalidOperation();
        bytes memory input = abi.encode(ExecutionProfileInput(choice));
        _pendingAccount = address(account);
        _pendingModule = module;
        _pendingBeneficiary = beneficiary;
        _pendingEpoch = account.ownershipEpoch();
        _pendingValue = value;
        _pendingInputHash = keccak256(input);
        result = account.executeTo{value: value}(beneficiary, input);
        if (!_performed) revert MissingCallback();
        _pendingAccount = address(0);
        _pendingModule = address(0);
        _pendingBeneficiary = address(0);
        _pendingEpoch = 0;
        _pendingValue = 0;
        _pendingInputHash = bytes32(0);
        _performed = false;
    }
}
