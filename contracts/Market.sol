// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {IERC165} from "@openzeppelin/contracts/utils/introspection/IERC165.sol";
import {IERC2981} from "@openzeppelin/contracts/interfaces/IERC2981.sol";
import {Clones} from "@openzeppelin/contracts/proxy/Clones.sol";
import {Base64} from "@openzeppelin/contracts/utils/Base64.sol";
import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";
import {ActionAccount} from "./ActionAccount.sol";
import {OfferAccount} from "./OfferAccount.sol";
import {PayoutRelay} from "./PayoutRelay.sol";
import {BoundedCall} from "./BoundedCall.sol";
import {ActionMetadata} from "./ActionMetadata.sol";
import {IMarket} from "./IMarket.sol";
import {IOfferMarket} from "./IOfferMarket.sol";
import {IAccountMetadata} from "./interfaces/IAccountMetadata.sol";
import {IMarketPublic} from "./interfaces/IMarketPublic.sol";
import {IActionRoyalty, IActionRenderer} from "./IActionModule.sol";
import {CreateSpec, OfferSpec, AskParams, AccountState, AccountPhase, EthRecoveryMode} from "./MarketTypes.sol";

/// @title Market
/// @notice Immutable rights and offers factory, provenance registry, and ERC721 ledger. Accounts retain
/// their fixed implementation and module commitments; new core releases use new deployments.
/// No administrator, protocol fee, upgrade path, or shared execution lock exists.
contract Market is ERC721, IERC2981, IMarket {
    using Strings for address;
    using Strings for uint256;

    string public constant VERSION = "1.0.0";
    uint256 public constant ROYALTY_GAS = 500_000;
    uint256 public constant MAX_RENDER_BYTES = 196_608;
    uint256 private constant RENDER_GAS = 8_000_000;
    // Covers copying, decoding and returning a maximum accepted response, or fallback.
    uint256 private constant RENDER_RESERVE_GAS = 1_000_000;

    address public immutable implementation;
    address public immutable offerImplementation;
    PayoutRelay public immutable override payoutRelay;
    address public immutable renderer;
    mapping(address account => bool) public override isAccount;
    mapping(address offer => bool) public isOffer;

    event Created(address indexed account, address indexed issuer, address indexed module, CreateSpec spec);
    event OfferCreated(address indexed offer, address indexed maker, address indexed module, OfferSpec spec);
    event MetadataUpdate(uint256 _tokenId);
    event BatchMetadataUpdate(uint256 _fromTokenId, uint256 _toTokenId);

    error NoModuleCode();
    error DelegatedModule();
    error BadDeadline();
    error InvalidRecoveryPolicy();
    error InvalidOwner();
    error InvalidInitialAsk();
    error NotAccount();
    error NotOffer();
    error NotRecord();
    error InvalidTransition();
    error InvalidTransfer();
    error InvalidRenderer();
    error RoyaltyUnavailable();

    constructor(address renderer_) ERC721("Market Actions", "ACTION") {
        if (renderer_ != address(0) && renderer_.code.length == 0) revert InvalidRenderer();
        renderer = renderer_;
        PayoutRelay relay = new PayoutRelay();
        payoutRelay = relay;
        implementation = address(new ActionAccount(address(this), relay));
        offerImplementation = address(new OfferAccount(address(this), relay));
    }

    /// @notice The caller is the immutable issuer. A zero owner means that same caller.
    /// Any failure undoes deployment, setup, registration, and token minting together.
    function create(CreateSpec calldata spec, address owner) external payable returns (ActionAccount account) {
        AskParams memory empty;
        return _create(spec, owner, false, empty);
    }

    /// @notice List during issuance only when the issuer is also the initial controller.
    /// Creating a gift cannot also list the recipient's position without its consent.
    function createAndList(CreateSpec calldata spec, address owner, AskParams calldata ask)
        external
        payable
        returns (ActionAccount account)
    {
        if (owner != address(0) && owner != msg.sender) revert InvalidInitialAsk();
        return _create(spec, owner, true, ask);
    }

    /// @notice Create an offer with the caller as its immutable maker. A zero recipient means maker.
    /// Creation establishes no ERC721 ownership; completion alone mints a receipt to the maker.
    function createOffer(OfferSpec calldata spec) external payable returns (OfferAccount offer) {
        if (spec.deadline != 0 && spec.deadline <= block.timestamp) revert BadDeadline();
        uint256 size = spec.module.code.length;
        if (size == 0) revert NoModuleCode();
        if (size == 23 && bytes3(spec.module.code) == 0xef0100) revert DelegatedModule();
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

        // Offers have distinct provenance, so a rights module cannot authenticate this callback.
        isOffer[address(offer)] = true;
        emit OfferCreated(address(offer), msg.sender, spec.module, spec);
        offer.beginActivation(msg.value);
        offer.finishActivation();
    }

    function _create(CreateSpec calldata spec, address owner, bool listed, AskParams memory ask)
        private
        returns (ActionAccount account)
    {
        if (spec.deadline != 0 && spec.deadline <= block.timestamp) revert BadDeadline();
        uint256 size = spec.module.code.length;
        if (size == 0) revert NoModuleCode();
        if (size == 23 && bytes3(spec.module.code) == 0xef0100) revert DelegatedModule();
        if (
            (spec.ethRecoveryMode == EthRecoveryMode.HolderAtClose && spec.fixedEthRecoveryBeneficiary != address(0))
                || (spec.ethRecoveryMode == EthRecoveryMode.FixedBeneficiary
                    && (spec.fixedEthRecoveryBeneficiary == address(0)
                        || spec.fixedEthRecoveryBeneficiary == address(payoutRelay)))
        ) revert InvalidRecoveryPolicy();

        if (owner == address(0)) owner = msg.sender;
        if (owner == address(0)) revert InvalidOwner();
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

        // Membership authenticates setup callbacks. It does not claim activation is complete.
        isAccount[address(account)] = true;
        emit Created(address(account), msg.sender, spec.module, spec);
        account.beginActivation(owner, msg.value);
        // No external receiver hook or public mint authority exists in this interval.
        _mint(owner, uint256(uint160(address(account))));
        if (listed) account.initializeAsk(ask);
        account.finishActivation();
    }

    function accountOf(uint256 id) public view returns (ActionAccount account) {
        if (id > type(uint160).max || !isAccount[address(uint160(id))]) revert NotAccount();
        return ActionAccount(payable(address(uint160(id))));
    }

    function offerOf(uint256 id) public view returns (OfferAccount offer) {
        if (id > type(uint160).max || !isOffer[address(uint160(id))]) revert NotOffer();
        return OfferAccount(payable(address(uint160(id))));
    }

    /// @notice Authenticated structural record for a right or offer, including records without a token.
    function recordOf(uint256 id) public view returns (address record) {
        record = address(uint160(id));
        if (id > type(uint160).max || (!isAccount[record] && !isOffer[record])) revert NotRecord();
    }

    /// @notice Zero for an unissued offer receipt or burned right. Ownership implies no offer authority.
    function tokenOwner(address account) external view override returns (address) {
        if (!isAccount[account] && !isOffer[account]) return address(0);
        return _ownerOf(uint256(uint160(account)));
    }

    /// @notice Narrow kernel endpoint for exactly the pending native acquisition.
    function coreTransfer(address to) external override {
        ActionAccount account = _callingAccount();
        uint256 id = uint256(uint160(msg.sender));
        if (
            account.phase() != AccountPhase.Acquiring || account.state() != AccountState.Active || !account.isActive()
                || to == address(0) || to == msg.sender || account.pendingFrom() != _ownerOf(id)
                || account.pendingTo() != to
        ) revert InvalidTransition();
        _update(to, id, address(0));
    }

    /// @notice Core closure only. Completed tokens remain receipts; canceled/expired tokens burn.
    function finalizeAccount() external override {
        ActionAccount account = _callingAccount();
        AccountState s = account.state();
        uint256 id = uint256(uint160(msg.sender));
        address holder = _ownerOf(id);
        if (
            account.phase() != AccountPhase.Finalizing || holder == address(0) || account.closingHolder() != holder
                || account.pendingFrom() != holder || account.pendingTo() != address(0)
        ) revert InvalidTransition();
        if (s == AccountState.Completed) {
            emit MetadataUpdate(id);
        } else if (s == AccountState.Canceled || s == AccountState.Expired) {
            _burn(id);
        } else {
            revert InvalidTransition();
        }
    }

    /// @notice Only the fixed offer kernel can mint its single completion receipt.
    function finalizeOffer() external {
        if (!isOffer[msg.sender]) revert NotOffer();
        OfferAccount offer = OfferAccount(payable(msg.sender));
        uint256 id = uint256(uint160(msg.sender));
        if (
            offer.phase() != AccountPhase.Finalizing || offer.state() != AccountState.Completed
                || _ownerOf(id) != address(0)
        ) revert InvalidTransition();
        _mint(offer.maker(), id);
    }

    /// @dev All ownership changes reach this path, including native acquisition and self transfer.
    /// The account hook clears the previous offer before an ERC721 receiver callback can run.
    function _update(address to, uint256 id, address auth) internal override returns (address from) {
        if (isOffer[recordOf(id)]) return _updateOffer(to, id, auth);
        ActionAccount account = accountOf(id);
        from = _ownerOf(id);
        AccountPhase phase = account.phase();
        AccountState state = account.state();
        if (to == address(account) || to == address(payoutRelay)) revert InvalidTransfer();

        if (from == address(0)) {
            if (
                to == address(0) || phase != AccountPhase.Finalizing || state != AccountState.None
                    || account.activationOwner() != to
            ) revert InvalidTransition();
        } else if (to == address(0)) {
            if (
                msg.sender != address(account) || phase != AccountPhase.Finalizing
                    || (state != AccountState.Canceled && state != AccountState.Expired)
                    || account.closingHolder() != from || account.pendingFrom() != from
                    || account.pendingTo() != address(0)
            ) revert InvalidTransition();
        } else if (phase == AccountPhase.Acquiring) {
            if (
                msg.sender != address(account) || !account.isActive() || account.pendingFrom() != from
                    || account.pendingTo() != to
            ) revert InvalidTransition();
        } else if (phase != AccountPhase.Idle || !(account.isActive() || state == AccountState.Completed)) {
            revert InvalidTransfer();
        }

        from = super._update(to, id, auth);
        account.onOwnershipChanged(from, to);
        emit MetadataUpdate(id);
    }

    /// @dev Receipts have ordinary ownership after completion, with no offer ownership hook.
    function _updateOffer(address to, uint256 id, address auth) private returns (address from) {
        OfferAccount offer = offerOf(id);
        from = _ownerOf(id);
        if (to == address(0) || to == address(offer) || to == address(payoutRelay)) revert InvalidTransfer();
        if (from == address(0)) {
            if (
                msg.sender != address(offer) || offer.phase() != AccountPhase.Finalizing
                    || offer.state() != AccountState.Completed || to != offer.maker()
            ) revert InvalidTransition();
        } else if (offer.phase() != AccountPhase.Idle || offer.state() != AccountState.Completed) {
            revert InvalidTransfer();
        }
        from = super._update(to, id, auth);
        emit MetadataUpdate(id);
    }

    /// @notice Explicit module royalty advertisement. Unavailable answers are never fabricated as zero.
    /// Native sale settlement uses the account's separate mandatory payout policy and seller limits.
    function royaltyInfo(uint256 id, uint256 price) external view override returns (address receiver, uint256 amount) {
        if (isOffer[recordOf(id)]) return (address(0), 0);
        ActionAccount account = accountOf(id);
        if (!account.isActive()) return (address(0), 0);
        account.checkModuleCode();
        (bool ok, bytes memory data) = BoundedCall.query(
            account.module(),
            abi.encodeCall(IActionRoyalty.ownershipRoyalty, (address(account), price)),
            ROYALTY_GAS,
            64
        );
        if (!ok || data.length != 64) revert RoyaltyUnavailable();
        (uint256 rawReceiver, uint256 rawAmount) = abi.decode(data, (uint256, uint256));
        if (rawReceiver > type(uint160).max) revert RoyaltyUnavailable();
        receiver = address(uint160(rawReceiver));
        // This advertises a royalty to an outside payer. Self-credit rejection belongs to
        // the account actually settling it, which may differ from the represented account.
        if (rawAmount != 0 && receiver == address(0)) revert RoyaltyUnavailable();
        amount = rawAmount > price ? price : rawAmount;
    }

    function supportsInterface(bytes4 id) public view override(ERC721, IERC165) returns (bool) {
        return id == type(IMarket).interfaceId || id == type(IOfferMarket).interfaceId
            || id == type(IMarketPublic).interfaceId || id == type(IERC2981).interfaceId || id == bytes4(0x49064906)
            || super.supportsInterface(id);
    }

    function refreshMetadata() external {
        emit BatchMetadataUpdate(0, type(uint256).max);
    }

    function tokenURI(uint256 id) public view override returns (string memory) {
        _requireOwned(id);
        if (renderer != address(0) && gasleft() > RENDER_RESERVE_GAS + 15_000) {
            uint256 budget = gasleft() - RENDER_RESERVE_GAS;
            if (budget > RENDER_GAS) budget = RENDER_GAS;
            (bool ok, bytes memory data) = BoundedCall.query(
                renderer, abi.encodeCall(IActionRenderer.tokenURI, (recordOf(id))), budget, MAX_RENDER_BYTES
            );
            if (ok && data.length >= 64) {
                uint256 offset;
                uint256 length;
                assembly ("memory-safe") {
                    offset := mload(add(data, 32))
                    length := mload(add(data, 64))
                }
                if (offset == 32 && length != 0 && length <= data.length - 64) {
                    return abi.decode(data, (string));
                }
            }
        }
        return defaultURI(id);
    }

    /// @notice Structural metadata uses only fixed kernel commitments and lifecycle state.
    function defaultURI(uint256 id) public view returns (string memory) {
        _requireOwned(id);
        address record = recordOf(id);
        IAccountMetadata account = IAccountMetadata(record);
        bool offerReceipt = isOffer[record];
        // The owned-token check implies completion for an offer. Other offer lifecycle
        // descriptions belong to structural previews, not ERC721 token metadata.
        (string memory status, string memory description) = offerReceipt
            ? ActionMetadata.completedOffer()
            : ActionMetadata.describe(account.state(), account.phase(), account.isExpired());
        bytes memory json = abi.encodePacked(
            '{"name":"',
            offerReceipt ? "Market Offer Receipt " : "Market Action ",
            record.toHexString(),
            '","description":"',
            description,
            '",',
            '"attributes":[{"trait_type":"core","value":"',
            address(this).toHexString(),
            '"},{"trait_type":"issuer","value":"',
            account.issuer().toHexString(),
            '"},{"trait_type":"module","value":"',
            account.module().toHexString(),
            '"},{"trait_type":"moduleCodehash","value":"',
            uint256(account.moduleCodehash()).toHexString(32),
            '"},{"trait_type":"configHash","value":"',
            uint256(keccak256(account.config())).toHexString(32),
            '"},{"trait_type":"activationTermsHash","value":"',
            uint256(account.activationTermsHash()).toHexString(32)
        );
        json = abi.encodePacked(
            json,
            '"},{"trait_type":"deadline","value":"',
            uint256(account.deadline()).toString(),
            offerReceipt ? '"},{"trait_type":"maker","value":"' : '"},{"trait_type":"controller","value":"',
            offerReceipt
                ? OfferAccount(payable(record)).maker().toHexString()
                : ActionAccount(payable(record)).controller().toHexString(),
            offerReceipt
                ? string.concat(
                    '"},{"trait_type":"recipient","value":"', OfferAccount(payable(record)).recipient().toHexString()
                )
                : "",
            '"},{"trait_type":"status","value":"',
            status,
            '"}]}'
        );
        return string.concat("data:application/json;base64,", Base64.encode(json));
    }

    function _callingAccount() private view returns (ActionAccount) {
        if (!isAccount[msg.sender]) revert NotAccount();
        return ActionAccount(payable(msg.sender));
    }
}
