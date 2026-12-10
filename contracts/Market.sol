// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {ERC1155} from "@openzeppelin/contracts/token/ERC1155/ERC1155.sol";
import {IERC165} from "@openzeppelin/contracts/utils/introspection/IERC165.sol";
import {IERC2981} from "@openzeppelin/contracts/interfaces/IERC2981.sol";
import {Clones} from "@openzeppelin/contracts/proxy/Clones.sol";
import {ActionAccount} from "./ActionAccount.sol";
import {OfferAccount} from "./OfferAccount.sol";
import {SeriesAccount} from "./SeriesAccount.sol";
import {PayoutRelay} from "./PayoutRelay.sol";
import {IMarket} from "./IMarket.sol";
import {IOfferMarket} from "./IOfferMarket.sol";
import {ISeriesMarket} from "./ISeriesMarket.sol";
import {IMarketPublic} from "./interfaces/IMarketPublic.sol";
import {IAccountMetadata} from "./interfaces/IAccountMetadata.sol";
import {StructuralMetadata} from "./metadata/StructuralMetadata.sol";
import {KernelCodehashes} from "./deployment/KernelCodehashes.sol";
import {CreateSpec, OfferSpec, AskParams, AccountState, AccountPhase, EthRecoveryMode} from "./MarketTypes.sol";
import {SeriesSpec, SeriesAskParams, UsageMode} from "./SeriesTypes.sol";
import {TokenKind, UseReceipt} from "./TokenTypes.sol";

interface IKernelDeployer {
    function deploy(PayoutRelay relay) external returns (address);
}

/// @title Market
/// @notice Immutable factory, provenance and ERC1155 ownership for unique rights, quantity
/// series and historical receipts. There is no administrator, admission list or protocol fee.
contract Market is ERC1155, IERC2981, IMarket, ISeriesMarket {
    string public constant VERSION = "1.0.0";
    string public constant name = "Market Actions";
    string public constant symbol = "ACTION";
    uint256 public constant ROYALTY_GAS = 500_000;
    uint256 public constant MAX_RENDER_BYTES = 196_608;

    address public immutable implementation;
    address public immutable offerImplementation;
    address public immutable seriesImplementation;
    PayoutRelay public immutable override(IMarket, ISeriesMarket) payoutRelay;
    address public immutable renderer;
    StructuralMetadata public immutable structuralMetadata;
    mapping(address => bool) public override isAccount;
    mapping(address => bool) public isOffer;
    mapping(address => bool) public override isSeries;
    mapping(uint256 => uint256) public override totalSupply;
    mapping(uint256 => TokenKind) public kindOf;
    mapping(uint256 => address) private _uniqueOwners;
    mapping(uint256 => UseReceipt) private _receipts;
    mapping(address => uint256) private _receiptOrdinal;
    uint256 public nextReceiptId = uint256(1) << 160;

    event Created(address indexed account, address indexed issuer, address indexed module, CreateSpec spec);
    event OfferCreated(address indexed offer, address indexed maker, address indexed module, OfferSpec spec);
    event SeriesCreated(address indexed series, address indexed issuer, address indexed module, SeriesSpec spec);
    event SeriesReceiptCreated(
        uint256 indexed id, address indexed series, address indexed holder, uint256 quantity, uint256 ordinal
    );
    event RecordMetadataUpdate(uint256 indexed id);
    event AllMetadataUpdated();

    error NoModuleCode();
    error DelegatedModule();
    error BadDeadline();
    error InvalidRecoveryPolicy();
    error InvalidOwner();
    error InvalidInitialAsk();
    error NotAccount();
    error NotOffer();
    error NotSeries();
    error NotRecord();
    error NotToken();
    error NotUnique();
    error InvalidTransition();
    error InvalidTransfer();
    error InvalidRenderer();
    error InvalidKernelDeployer();
    error InvalidStructuralMetadata();
    error InvalidSupply();
    error RoyaltyUnavailable();

    /// @notice Core helpers have exact source-bound runtimes and no mutable state. Their
    /// separate deployment transactions leave room under the transaction gas limit.
    /// None gains authority over the resulting Market.
    constructor(
        address renderer_,
        address structuralMetadata_,
        address actionDeployer_,
        address offerDeployer_,
        address seriesDeployer_
    ) ERC1155("") {
        if (renderer_ != address(0) && renderer_.code.length == 0) revert InvalidRenderer();
        if (structuralMetadata_.codehash != KernelCodehashes.METADATA) revert InvalidStructuralMetadata();
        if (
            actionDeployer_.codehash != KernelCodehashes.ACTION || offerDeployer_.codehash != KernelCodehashes.OFFER
                || seriesDeployer_.codehash != KernelCodehashes.SERIES
        ) revert InvalidKernelDeployer();
        renderer = renderer_;
        PayoutRelay relay = new PayoutRelay();
        payoutRelay = relay;
        implementation = IKernelDeployer(actionDeployer_).deploy(relay);
        offerImplementation = IKernelDeployer(offerDeployer_).deploy(relay);
        seriesImplementation = IKernelDeployer(seriesDeployer_).deploy(relay);
        structuralMetadata = StructuralMetadata(structuralMetadata_);
    }

    function create(CreateSpec calldata spec, address owner) external payable returns (ActionAccount account) {
        AskParams memory empty;
        return _create(spec, owner, false, empty);
    }

    function createAndList(CreateSpec calldata spec, address owner, AskParams calldata ask)
        external
        payable
        returns (ActionAccount account)
    {
        _initialAskOwner(owner);
        return _create(spec, owner, true, ask);
    }

    function createOffer(OfferSpec calldata spec) external payable returns (OfferAccount offer) {
        _checkModule(spec.module, spec.deadline);
        address recipient = spec.recipient == address(0) ? msg.sender : spec.recipient;
        if (msg.sender == address(payoutRelay) || recipient == address(payoutRelay)) revert InvalidOwner();
        offer = OfferAccount(
            payable(Clones.cloneWithImmutableArgs(
                    offerImplementation,
                    abi.encodePacked(
                        msg.sender, recipient, spec.module, spec.module.codehash, spec.deadline, spec.config
                    ),
                    msg.value
                ))
        );
        if (msg.sender == address(offer) || recipient == address(offer)) revert InvalidOwner();
        isOffer[address(offer)] = true;
        kindOf[uint256(uint160(address(offer)))] = TokenKind.OfferReceipt;
        emit OfferCreated(address(offer), msg.sender, spec.module, spec);
        offer.beginActivation(msg.value);
        offer.finishActivation();
    }

    function createSeries(SeriesSpec calldata spec, address owner) external payable returns (SeriesAccount series) {
        SeriesAskParams memory empty;
        return _createSeries(spec, owner, false, empty);
    }

    function createSeriesAndList(SeriesSpec calldata spec, address owner, SeriesAskParams calldata ask)
        external
        payable
        returns (SeriesAccount series)
    {
        _initialAskOwner(owner);
        return _createSeries(spec, owner, true, ask);
    }

    function _create(CreateSpec calldata spec, address owner, bool listed, AskParams memory ask)
        private
        returns (ActionAccount account)
    {
        _checkModule(spec.module, spec.deadline);
        if (
            (spec.ethRecoveryMode == EthRecoveryMode.HolderAtClose && spec.fixedEthRecoveryBeneficiary != address(0))
                || (spec.ethRecoveryMode == EthRecoveryMode.FixedBeneficiary
                    && (spec.fixedEthRecoveryBeneficiary == address(0)
                        || spec.fixedEthRecoveryBeneficiary == address(payoutRelay)))
        ) {
            revert InvalidRecoveryPolicy();
        }
        owner = _initialOwner(owner);
        account = ActionAccount(
            payable(Clones.cloneWithImmutableArgs(
                    implementation,
                    abi.encodePacked(
                        msg.sender,
                        spec.module,
                        spec.module.codehash,
                        spec.deadline,
                        uint8(spec.executionAccess),
                        uint8(spec.holderMayCancel ? 1 : 0),
                        uint8(spec.ethRecoveryMode),
                        spec.fixedEthRecoveryBeneficiary,
                        spec.config
                    ),
                    msg.value
                ))
        );
        if (owner == address(account)) revert InvalidOwner();
        if (spec.fixedEthRecoveryBeneficiary == address(account)) revert InvalidRecoveryPolicy();
        isAccount[address(account)] = true;
        uint256 id = uint256(uint160(address(account)));
        kindOf[id] = TokenKind.Unique;
        emit Created(address(account), msg.sender, spec.module, spec);
        account.beginActivation(owner, msg.value);
        _mint(owner, id, 1, "");
        if (listed) account.initializeAsk(ask);
        account.finishActivation();
    }

    function _createSeries(SeriesSpec calldata spec, address owner, bool listed, SeriesAskParams memory ask)
        private
        returns (SeriesAccount series)
    {
        _checkModule(spec.module, spec.deadline);
        if (spec.supply == 0 || (spec.refundPerUnit != 0 && spec.supply > type(uint256).max / spec.refundPerUnit)) {
            revert InvalidSupply();
        }
        if (
            spec.residualBeneficiary == address(0) || spec.residualBeneficiary == address(payoutRelay)
                || (spec.refundPerUnit != 0 && spec.deadline == 0 && !spec.holderMayCancel)
        ) revert InvalidRecoveryPolicy();
        owner = _initialOwner(owner);
        series = SeriesAccount(
            payable(Clones.cloneWithImmutableArgs(
                    seriesImplementation,
                    abi.encodePacked(
                        msg.sender,
                        spec.module,
                        spec.module.codehash,
                        spec.deadline,
                        uint8(spec.executionAccess),
                        uint8(spec.usageMode),
                        uint8(spec.holderMayCancel ? 1 : 0),
                        spec.supply,
                        spec.refundPerUnit,
                        spec.residualBeneficiary,
                        spec.config
                    ),
                    msg.value
                ))
        );
        if (owner == address(series)) revert InvalidOwner();
        if (spec.residualBeneficiary == address(series)) revert InvalidRecoveryPolicy();
        isSeries[address(series)] = true;
        uint256 id = uint256(uint160(address(series)));
        kindOf[id] = TokenKind.Series;
        emit SeriesCreated(address(series), msg.sender, spec.module, spec);
        series.beginActivation(owner, msg.value);
        _mint(owner, id, spec.supply, "");
        if (listed) series.initializeAsk(ask);
        series.finishActivation();
    }

    function _checkModule(address module, uint64 end) private view {
        if (end != 0 && end <= block.timestamp) revert BadDeadline();
        uint256 size = module.code.length;
        if (size == 0) revert NoModuleCode();
        if (size == 23 && bytes3(module.code) == 0xef0100) revert DelegatedModule();
    }

    function _initialOwner(address owner) private view returns (address) {
        if (owner == address(0)) owner = msg.sender;
        if (owner == address(0) || owner == address(payoutRelay)) revert InvalidOwner();
        return owner;
    }

    function _initialAskOwner(address owner) private view {
        if (owner != address(0) && owner != msg.sender) revert InvalidInitialAsk();
    }

    function accountOf(uint256 id) public view returns (ActionAccount) {
        if (kindOf[id] != TokenKind.Unique) revert NotAccount();
        return ActionAccount(payable(address(uint160(id))));
    }

    function offerOf(uint256 id) public view returns (OfferAccount) {
        if (kindOf[id] != TokenKind.OfferReceipt) revert NotOffer();
        return OfferAccount(payable(address(uint160(id))));
    }

    function seriesOf(uint256 id) public view returns (SeriesAccount) {
        if (kindOf[id] != TokenKind.Series) revert NotSeries();
        return SeriesAccount(payable(address(uint160(id))));
    }

    function recordOf(uint256 id) public view returns (address) {
        TokenKind kind = kindOf[id];
        if (kind == TokenKind.None) revert NotRecord();
        return kind == TokenKind.UseReceipt ? _receipts[id].series : address(uint160(id));
    }

    function receiptOf(uint256 id) external view returns (UseReceipt memory) {
        if (kindOf[id] != TokenKind.UseReceipt) revert NotRecord();
        return _receipts[id];
    }

    /// @notice Convenience for exclusive IDs only. This is not an ERC721 ownership surface.
    function ownerOf(uint256 id) public view returns (address owner) {
        if (kindOf[id] == TokenKind.Series) revert NotUnique();
        owner = _uniqueOwners[id];
        if (owner == address(0)) revert NotToken();
    }

    function tokenOwner(address record) external view override returns (address) {
        if (!isAccount[record] && !isOffer[record]) return address(0);
        return _uniqueOwners[uint256(uint160(record))];
    }

    function balanceOf(address holder, uint256 id) public view override(ERC1155, ISeriesMarket) returns (uint256) {
        return super.balanceOf(holder, id);
    }

    function coreTransfer(address to) external override {
        if (!isAccount[msg.sender]) revert NotAccount();
        ActionAccount a = ActionAccount(payable(msg.sender));
        uint256 id = uint256(uint160(msg.sender));
        if (
            a.phase() != AccountPhase.Acquiring || !a.isActive() || a.pendingFrom() != _uniqueOwners[id]
                || a.pendingTo() != to
        ) {
            revert InvalidTransition();
        }
        _safeTransferFrom(_uniqueOwners[id], to, id, 1, "");
    }

    function finalizeAccount() external override {
        if (!isAccount[msg.sender]) revert NotAccount();
        ActionAccount a = ActionAccount(payable(msg.sender));
        uint256 id = uint256(uint160(msg.sender));
        address owner = _uniqueOwners[id];
        if (
            a.phase() != AccountPhase.Finalizing || owner == address(0) || a.closingHolder() != owner
                || a.pendingFrom() != owner || a.pendingTo() != address(0)
        ) revert InvalidTransition();
        AccountState state = a.state();
        if (state == AccountState.Completed) emit RecordMetadataUpdate(id);
        else if (state == AccountState.Canceled || state == AccountState.Expired) _burn(owner, id, 1);
        else revert InvalidTransition();
    }

    function mintOfferReceipt(address recipient) external {
        if (!isOffer[msg.sender]) revert NotOffer();
        OfferAccount o = OfferAccount(payable(msg.sender));
        uint256 id = uint256(uint160(msg.sender));
        if (o.phase() != AccountPhase.Finalizing || o.state() != AccountState.Completed || totalSupply[id] != 0) {
            revert InvalidTransition();
        }
        _mint(recipient, id, 1, "");
    }

    function coreSeriesTransfer(address from, address to, uint256 amount) external override {
        if (!isSeries[msg.sender]) revert NotSeries();
        SeriesAccount s = SeriesAccount(payable(msg.sender));
        if (
            s.phase() != AccountPhase.Acquiring || !s.isActive() || s.pendingFrom() != from || s.pendingTo() != to
                || s.pendingQuantity() != amount
        ) revert InvalidTransition();
        _safeTransferFrom(from, to, uint256(uint160(msg.sender)), amount, "");
    }

    function coreSeriesBurn(address holder, uint256 amount) external override {
        if (!isSeries[msg.sender]) revert NotSeries();
        SeriesAccount s = SeriesAccount(payable(msg.sender));
        if (
            s.phase() != AccountPhase.Finalizing || s.pendingFrom() != holder || s.pendingTo() != address(0)
                || amount == 0 || s.pendingQuantity() != amount
        ) revert InvalidTransition();
        _burn(holder, uint256(uint160(msg.sender)), amount);
    }

    function mintSeriesReceipt(address recipient, uint256 amount) external override returns (uint256 id) {
        if (!isSeries[msg.sender]) revert NotSeries();
        SeriesAccount s = SeriesAccount(payable(msg.sender));
        uint256 ordinal = s.completedUses();
        if (
            s.phase() != AccountPhase.Finalizing || s.usageMode() != UsageMode.Consumable || recipient == address(0)
                || amount == 0 || s.receiptRecipient() != recipient || s.receiptQuantity() != amount
                || s.holder() != recipient || ordinal != _receiptOrdinal[msg.sender] + 1
        ) revert InvalidTransition();
        _receiptOrdinal[msg.sender] = ordinal;
        id = nextReceiptId++;
        kindOf[id] = TokenKind.UseReceipt;
        _receipts[id] = UseReceipt(msg.sender, recipient, s.actor(), s.beneficiary(), amount, ordinal);
        _mint(recipient, id, 1, "");
        emit SeriesReceiptCreated(id, msg.sender, recipient, amount, ordinal);
    }

    /// @dev All balances update before any receiver hook. Hooks are fixed kernel calls; they
    /// clear stale asks and update claim supply without invoking third party modules.
    function _update(address from, address to, uint256[] memory ids, uint256[] memory amounts) internal override {
        if (ids.length != amounts.length) revert ERC1155InvalidArrayLength(ids.length, amounts.length);
        if (to == address(payoutRelay)) revert InvalidTransfer();
        for (uint256 i; i < ids.length; ++i) {
            _validateUpdate(from, to, ids[i], amounts[i]);
        }
        super._update(from, to, ids, amounts);
        for (uint256 i; i < ids.length; ++i) {
            uint256 amount = amounts[i];
            if (amount == 0) continue;
            uint256 id = ids[i];
            if (from == address(0)) totalSupply[id] += amount;
            if (to == address(0)) totalSupply[id] -= amount;
            TokenKind kind = kindOf[id];
            if (kind == TokenKind.Series) {
                SeriesAccount(payable(address(uint160(id)))).onBalanceChanged(from, to, amount);
            } else {
                _uniqueOwners[id] = to;
                if (kind == TokenKind.Unique) {
                    ActionAccount(payable(address(uint160(id)))).onOwnershipChanged(from, to);
                }
            }
            emit RecordMetadataUpdate(id);
        }
    }

    function _validateUpdate(address from, address to, uint256 id, uint256 amount) private view {
        address record = recordOf(id);
        TokenKind kind = kindOf[id];
        if (to == record) revert InvalidTransfer();
        if (kind != TokenKind.Series && amount > 1) revert InvalidTransfer();
        if (amount == 0) {
            if (from == address(0) || to == address(0)) revert InvalidTransfer();
            if (kind != TokenKind.UseReceipt && IAccountMetadata(record).phase() != AccountPhase.Idle) {
                revert InvalidTransfer();
            }
            return;
        }
        if (kind == TokenKind.UseReceipt) {
            if (to == address(0)) revert InvalidTransfer();
            if (from == address(0)) {
                SeriesAccount s = SeriesAccount(payable(record));
                if (
                    msg.sender != record || totalSupply[id] != 0 || s.phase() != AccountPhase.Finalizing
                        || s.receiptRecipient() != to
                ) revert InvalidTransition();
            } else if (_uniqueOwners[id] != from) {
                revert InvalidTransfer();
            }
            return;
        }
        if (kind == TokenKind.Series) {
            SeriesAccount s = SeriesAccount(payable(record));
            AccountPhase p = s.phase();
            if (from == address(0)) {
                if (
                    totalSupply[id] != 0 || p != AccountPhase.Finalizing || s.state() != AccountState.None
                        || s.activationOwner() != to || amount != s.initialSupply()
                ) revert InvalidTransition();
            } else if (to == address(0)) {
                if (
                    msg.sender != record || p != AccountPhase.Finalizing || s.pendingFrom() != from
                        || s.pendingTo() != address(0) || s.pendingQuantity() != amount
                ) revert InvalidTransition();
            } else if (p == AccountPhase.Acquiring) {
                if (
                    msg.sender != record || !s.isActive() || s.pendingFrom() != from || s.pendingTo() != to
                        || s.pendingQuantity() != amount
                ) revert InvalidTransition();
            } else if (
                p != AccountPhase.Idle || (s.state() != AccountState.Active && s.state() != AccountState.Expired)
            ) {
                revert InvalidTransfer();
            }
            return;
        }
        if (kind == TokenKind.OfferReceipt) {
            OfferAccount o = OfferAccount(payable(record));
            if (to == address(0)) revert InvalidTransfer();
            if (from == address(0)) {
                if (
                    msg.sender != record || totalSupply[id] != 0 || o.phase() != AccountPhase.Finalizing
                        || o.state() != AccountState.Completed
                ) revert InvalidTransition();
            } else if (
                _uniqueOwners[id] != from || o.phase() != AccountPhase.Idle || o.state() != AccountState.Completed
            ) {
                revert InvalidTransfer();
            }
            return;
        }
        ActionAccount a = ActionAccount(payable(record));
        AccountPhase phase = a.phase();
        AccountState state = a.state();
        if (from == address(0)) {
            if (
                totalSupply[id] != 0 || phase != AccountPhase.Finalizing || state != AccountState.None
                    || a.activationOwner() != to
            ) revert InvalidTransition();
        } else if (_uniqueOwners[id] != from) {
            revert InvalidTransfer();
        } else if (to == address(0)) {
            if (
                msg.sender != record || phase != AccountPhase.Finalizing
                    || (state != AccountState.Canceled && state != AccountState.Expired) || a.closingHolder() != from
                    || a.pendingFrom() != from || a.pendingTo() != address(0)
            ) revert InvalidTransition();
        } else if (phase == AccountPhase.Acquiring) {
            if (msg.sender != record || !a.isActive() || a.pendingFrom() != from || a.pendingTo() != to) {
                revert InvalidTransition();
            }
        } else if (phase != AccountPhase.Idle || !(a.isActive() || state == AccountState.Completed)) {
            revert InvalidTransfer();
        }
    }

    function royaltyInfo(uint256 id, uint256 price) external view override returns (address receiver, uint256 amount) {
        return structuralMetadata.royaltyInfo(address(this), id, price);
    }

    function supportsInterface(bytes4 id) public view override(ERC1155, IERC165) returns (bool) {
        return id == type(IMarket).interfaceId || id == type(IOfferMarket).interfaceId
            || id == type(ISeriesMarket).interfaceId || id == type(IMarketPublic).interfaceId
            || id == type(IERC2981).interfaceId || super.supportsInterface(id);
    }

    function refreshMetadata() external {
        emit AllMetadataUpdated();
    }

    /// @notice ERC1155 metadata. Series records remain inspectable after their last unit is used.
    function uri(uint256 id) public view override returns (string memory) {
        _requireToken(id);
        // Keep enough gas here to decode and return the largest accepted metadata response.
        // The fixed helper separately reserves its own decoding and fallback budget.
        if (gasleft() <= 600_000) return defaultURI(id);
        return structuralMetadata.render{gas: gasleft() - 600_000}(renderer, address(this), id);
    }

    /// @notice Optional read alias; Market does not advertise ERC721 or ERC4906 support.
    function tokenURI(uint256 id) external view returns (string memory) {
        return uri(id);
    }

    function defaultURI(uint256 id) public view returns (string memory) {
        _requireToken(id);
        return structuralMetadata.tokenURI(address(this), id);
    }

    function _requireToken(uint256 id) private view {
        if (kindOf[id] == TokenKind.None || (kindOf[id] != TokenKind.Series && totalSupply[id] == 0)) {
            revert NotToken();
        }
    }
}
