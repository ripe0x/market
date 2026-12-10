// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {IERC165} from "@openzeppelin/contracts/utils/introspection/IERC165.sol";
import {ActionAccount} from "../ActionAccount.sol";
import {IMarket} from "../IMarket.sol";
import {IActionModule, IActionRoyalty} from "../IActionModule.sol";
import {CreateSpec, ExecutionAccess, EthRecoveryMode} from "../MarketTypes.sol";
import {IMarketPublic} from "../interfaces/IMarketPublic.sol";
import {IActionAccount} from "../interfaces/IActionAccount.sol";
import {INFTFeePolicy} from "../interfaces/INFTFeePolicy.sol";
import {ActionBase} from "./ActionBase.sol";

/// @notice Two native Market rights: collecting assigned NFT module income and setting
/// the bounded fee offered to new accounts. Both rights remain active after exercise.
/// Existing trading accounts retain their accepted fee terms. Neither right can change
/// the fee ceiling, income account, implementation, or another account's commitments.
contract NFTFeeRights is ActionBase, INFTFeePolicy {
    bytes32 public constant SCHEMA_ID = keccak256("market.nft-fee-rights.config.1");
    uint16 public constant MAX_FEE_BPS = 100;
    uint256 public constant MAX_SOURCES = 32;

    enum Role {
        Income,
        Rate
    }

    address public immutable initialIncomeOwner;
    address public immutable initialRateOwner;
    address public incomeAccount;
    address public rateAccount;
    uint16 public feeBps;
    bool public initialized;

    bool private _initializing;
    Role private _issuingRole;

    error AlreadyInitialized();
    error NotInitialized();
    error InvalidConfig();
    error InvalidFee();
    error InvalidInput();
    error InvalidSource();
    error TooManySources();
    error BelowMinimumIncome(uint256 actual, uint256 minimum);
    error WrongPayment(uint256 expected, uint256 actual);

    event RightsInitialized(
        address indexed incomeAccount, address indexed rateAccount, address incomeOwner, address rateOwner
    );
    event FeeChanged(address indexed actor, uint16 previousFeeBps, uint16 feeBps);
    event IncomeCollected(address indexed actor, address indexed recipient, uint256 amount, uint256 sourceCount);

    constructor(IMarket market_, uint16 initialFeeBps, address incomeOwner, address rateOwner) ActionBase(market_) {
        if (initialFeeBps > MAX_FEE_BPS) revert InvalidFee();
        address relay = address(market_.payoutRelay());
        if (
            incomeOwner == address(0) || rateOwner == address(0) || incomeOwner == relay || rateOwner == relay
                || incomeOwner == address(this) || rateOwner == address(this)
        ) revert InvalidRecipient();
        initialIncomeOwner = incomeOwner;
        initialRateOwner = rateOwner;
        feeBps = initialFeeBps;
    }

    function supportsInterface(bytes4 interfaceId) external pure override returns (bool) {
        return interfaceId == type(INFTFeePolicy).interfaceId || interfaceId == type(IActionModule).interfaceId
            || interfaceId == type(IActionRoyalty).interfaceId || interfaceId == type(IERC165).interfaceId;
    }

    /// @notice Anyone may finish issuance for the fixed initial owners. Both accounts are
    /// created atomically, once, with no deadline, cancellation or activation capital.
    function initialize() external returns (address income, address rate) {
        if (initialized || _initializing) revert AlreadyInitialized();
        _initializing = true;
        _issuingRole = Role.Income;
        CreateSpec memory spec = CreateSpec({
            module: address(this),
            deadline: 0,
            executionAccess: ExecutionAccess.OwnerOnly,
            holderMayCancel: false,
            ethRecoveryMode: EthRecoveryMode.HolderAtClose,
            fixedEthRecoveryBeneficiary: address(0),
            config: abi.encode(Role.Income)
        });
        income = address(IMarketPublic(address(market)).create(spec, initialIncomeOwner));
        if (income != incomeAccount) revert NotAuthorized();

        _issuingRole = Role.Rate;
        spec.config = abi.encode(Role.Rate);
        rate = address(IMarketPublic(address(market)).create(spec, initialRateOwner));
        if (rate != rateAccount) revert NotAuthorized();

        _initializing = false;
        initialized = true;
        emit RightsInitialized(income, rate, initialIncomeOwner, initialRateOwner);
    }

    /// @notice Current default for future NFT trading accounts and the fixed income account.
    /// A later rate change never changes an existing account's accepted activation terms.
    function currentFee() external view override returns (uint16, address) {
        if (!initialized) revert NotInitialized();
        return (feeBps, incomeAccount);
    }

    /// @return terms abi.encode(Role role, uint16 maximumFeeBps).
    function onActivate(address account, bytes calldata config) external callback returns (bytes memory terms) {
        ActionAccount a = _activating(account, config);
        if (!_initializing || initialized || a.issuer() != address(this)) revert NotAuthorized();
        if (config.length != 32) revert InvalidConfig();
        Role role = abi.decode(config, (Role));
        if (role != _issuingRole) revert NotAuthorized();
        if (
            a.deadline() != 0 || a.executionAccess() != ExecutionAccess.OwnerOnly || a.holderMayCancel()
                || a.ethRecoveryMode() != EthRecoveryMode.HolderAtClose || a.fixedEthRecoveryBeneficiary() != address(0)
                || a.activationValue() != 0
        ) revert InvalidPolicy();

        if (role == Role.Income) {
            if (incomeAccount != address(0) || a.activationOwner() != initialIncomeOwner) revert NotAuthorized();
            incomeAccount = account;
        } else {
            if (rateAccount != address(0) || a.activationOwner() != initialRateOwner) revert NotAuthorized();
            rateAccount = account;
        }
        return abi.encode(role, MAX_FEE_BPS);
    }

    /// @param input Income: abi.encode(address recipient, uint256 minimumAmount, address[] sources).
    /// Rate: abi.encode(uint16 newFeeBps). Both operations require zero supplied ETH.
    /// @return complete Always false. The fixed income destination and bounded rate authority persist.
    /// @return result Income: abi.encode(uint256 creditedAmount). Rate: abi.encode(uint16 newFeeBps).
    function onExecute(
        address actor,
        uint256 suppliedValue,
        bytes calldata config,
        bytes calldata terms,
        bytes calldata input
    ) external callback returns (bool complete, bytes memory result) {
        ActionAccount a = _executing(actor, suppliedValue, config, terms, input);
        if (!initialized) revert NotInitialized();
        _requireOwner(a, actor);
        if (suppliedValue != 0) revert WrongPayment(0, suppliedValue);
        if (config.length != 32) revert InvalidConfig();
        Role role = abi.decode(config, (Role));

        if (role == Role.Income) {
            if (address(a) != incomeAccount) revert NotAuthorized();
            return (false, abi.encode(_collect(a, actor, input)));
        }
        if (address(a) != rateAccount) revert NotAuthorized();
        if (input.length != 32) revert InvalidInput();
        uint16 nextFeeBps = abi.decode(input, (uint16));
        if (nextFeeBps > MAX_FEE_BPS) revert InvalidFee();
        uint16 previousFeeBps = feeBps;
        feeBps = nextFeeBps;
        emit FeeChanged(actor, previousFeeBps, nextFeeBps);
        return (false, abi.encode(nextFeeBps));
    }

    /// @notice These perpetual rights have no terminal lifecycle or release operation.
    function onRelease(address, bytes calldata, bytes calldata, bytes calldata) external pure returns (bytes memory) {
        revert InvalidPolicy();
    }

    function _collect(ActionAccount a, address actor, bytes calldata input) private returns (uint256 amount) {
        if (input.length < 128) revert InvalidInput();
        if (input.length > 128 + MAX_SOURCES * 32) revert TooManySources();
        (address recipient, uint256 minimumAmount, address[] memory sources) =
            abi.decode(input, (address, uint256, address[]));
        if (sources.length > MAX_SOURCES) revert TooManySources();
        if (keccak256(input) != keccak256(abi.encode(recipient, minimumAmount, sources))) revert InvalidInput();
        if (recipient == address(0) || recipient == address(a) || recipient == address(market.payoutRelay())) {
            revert InvalidRecipient();
        }

        IMarketPublic registry = IMarketPublic(address(market));
        for (uint256 i; i < sources.length; ++i) {
            address source = sources[i];
            if (
                source == address(a)
                    || (!registry.isAccount(source) && !registry.isOffer(source) && !registry.isSeries(source))
            ) {
                revert InvalidSource();
            }
            // Every canonical account kind exposes this selector. The account is the
            // beneficiary and receives through its passive ETH path, including during execution.
            a.call(source, 0, abi.encodeCall(IActionAccount.withdrawCredit, (address(a))));
        }

        // Existing claims, including the seller's native sale proceeds, remain liabilities.
        // Only unallocated income becomes a new credit for the selected beneficiary.
        amount = a.availableCapital();
        if (amount < minimumAmount) revert BelowMinimumIncome(amount, minimumAmount);
        _credit(a, recipient, amount);
        emit IncomeCollected(actor, recipient, amount, sources.length);
    }
}
