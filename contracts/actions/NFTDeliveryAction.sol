// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {IERC1155} from "@openzeppelin/contracts/token/ERC1155/IERC1155.sol";
import {IMarketPublic} from "../interfaces/IMarketPublic.sol";
import {TokenKind} from "../TokenTypes.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {ActionAccount} from "../ActionAccount.sol";
import {IMarket} from "../IMarket.sol";
import {IOfferMarket} from "../IOfferMarket.sol";
import {IAccountMetadata} from "../interfaces/IAccountMetadata.sol";
import {AccountState, ExecutionAccess, Payout, OwnershipQuote} from "../MarketTypes.sol";
import {NFTTradeBase} from "./NFTTradeBase.sol";
import {INFTFeePolicy} from "../interfaces/INFTFeePolicy.sol";

/// @notice Delivery of one escrowed ERC721 or one completed native ERC1155 receipt.
/// Native resale applies the accepted fee and collection royalty. ERC721 delivery uses
/// transferFrom; native receipts use ERC1155 safe transfer and its required receiver check.
contract NFTDeliveryAction is NFTTradeBase {
    bytes32 public constant SCHEMA_ID = keccak256("market.nft-delivery.config.fee-terms.1");

    struct Config {
        IERC721 nft;
        uint256 tokenId;
        uint16 expectedFeeBps; // Activation requires this exact current rate.
    }

    struct DeliveryView {
        Config config;
        AccountState state;
        bool active;
        bool custodyKnown;
        bool escrowed;
        uint16 feeBps;
        address feeRecipient;
        address closingHolder;
    }

    error InvalidConfig();
    error LiveActionBacking();
    error InvalidSellerTerms();
    error RoyaltyAboveLimit(uint256 royalty, uint256 limit);

    event Delivered(address indexed account, address indexed recipient, address indexed nft, uint256 tokenId);
    event CustodyReleased(address indexed account, address indexed recipient, address indexed nft, uint256 tokenId);

    constructor(IMarket market_, INFTFeePolicy feePolicy_) NFTTradeBase(market_, feePolicy_) {}

    function configOf(address account) external view returns (Config memory) {
        return abi.decode(_read(account).config(), (Config));
    }

    /// @notice Structural facts remain readable even when a collection's ownership query fails.
    /// Royalty economics are queried separately, through quoteOwnershipSale.
    function viewOf(address account) external view returns (DeliveryView memory v) {
        ActionAccount a = _read(account);
        v.config = abi.decode(a.config(), (Config));
        v.state = a.state();
        v.active = a.isActive();
        address owner;
        (v.custodyKnown, owner) = _ownerOf(v.config.nft, v.config.tokenId);
        v.escrowed = v.custodyKnown && owner == account;
        (v.feeBps, v.feeRecipient) = _decodeFeeTerms(a.activationTerms());
        v.closingHolder = a.closingHolder();
    }

    function quoteOwnershipSale(address account, address buyer) external view returns (OwnershipQuote memory) {
        return _read(account).quoteOwnershipSale(buyer);
    }

    /// @notice Find the active entitlement from custody, whether listed or unlisted. Returns
    /// zero for no matching active entitlement; a failed underlying ownerOf query reverts.
    function accountForToken(IERC721 nft, uint256 tokenId) external view returns (address account) {
        (bool known, address candidate) = _ownerOf(nft, tokenId);
        if (!known) revert DiscoveryUnavailable();
        if (!market.isAccount(candidate)) return address(0);
        ActionAccount a = ActionAccount(payable(candidate));
        if (a.module() != address(this) || !a.isActive()) return address(0);
        Config memory c = abi.decode(a.config(), (Config));
        if (c.nft != nft || c.tokenId != tokenId) return address(0);
        return candidate;
    }

    /// @return terms abi.encode(uint16 feeBps, address feeRecipient).
    function onActivate(address account, bytes calldata config) external callback returns (bytes memory terms) {
        ActionAccount a = _activating(account, config);
        _requirePolicies(a, ExecutionAccess.OwnerOnly);
        Config memory c = abi.decode(config, (Config));
        if (address(c.nft).code.length == 0) revert InvalidConfig();
        terms = _snapshotFee(c.expectedFeeBps);
        _validateBacking(c);
        (bool known, address owner) = _ownerOf(c.nft, c.tokenId);
        if (!known || owner != a.issuer()) revert NotEscrowed();
        if (address(c.nft) == address(market)) {
            IERC1155(address(market)).safeTransferFrom(owner, account, c.tokenId, 1, "");
        } else {
            c.nft.transferFrom(owner, account, c.tokenId);
        }
        (known, owner) = _ownerOf(c.nft, c.tokenId);
        if (!known || owner != account) revert NotEscrowed();
        return terms;
    }

    /// @param input abi.encode(address recipient). Zero supplied ETH is required.
    function onExecute(
        address actor,
        uint256 suppliedValue,
        bytes calldata config,
        bytes calldata terms,
        bytes calldata input
    ) external callback returns (bool complete, bytes memory result) {
        ActionAccount a = _executing(actor, suppliedValue, config, terms, input);
        _requireOwner(a, actor);
        if (suppliedValue != 0) revert WrongPayment(0, suppliedValue);
        if (input.length != 32) revert InvalidRecipient();
        address recipient = abi.decode(input, (address));
        if (recipient == address(0) || recipient == address(a)) revert InvalidRecipient();
        Config memory c = abi.decode(config, (Config));
        _deliver(a, c, recipient);
        emit Delivered(address(a), recipient, address(c.nft), c.tokenId);
        return (true, abi.encode(recipient));
    }

    /// @notice Empty input returns custody to the frozen closing holder. That holder may
    /// instead encode another recipient. Cleanup is a no-op while this NFT is absent. If it
    /// returns to the account, the frozen closing holder retains its cleanup entitlement.
    function onRelease(address actor, bytes calldata config, bytes calldata terms, bytes calldata input)
        external
        callback
        returns (bytes memory result)
    {
        ActionAccount a = _releasing(actor, config, terms, input);
        address recipient = _cleanupRecipient(a, actor, input);
        Config memory c = abi.decode(config, (Config));
        (bool known, address owner) = _ownerOf(c.nft, c.tokenId);
        if (!known) revert DiscoveryUnavailable();
        if (owner != address(a)) return abi.encode(false);
        _deliver(a, c, recipient);
        emit CustodyReleased(address(a), recipient, address(c.nft), c.tokenId);
        return abi.encode(true);
    }

    /// @notice sellerTerms is empty (10000 bps maximum royalty) or abi.encode(uint16 maxRoyaltyBps).
    /// Current readable custody is required for quotes and settlement. Seller base proceeds
    /// are enforced independently by the account's native ask.
    function ownershipSalePayouts(address account, address seller, address, uint256 price, bytes calldata sellerTerms)
        external
        view
        override
        returns (Payout[] memory payouts)
    {
        ActionAccount a = _read(account);
        _requireSeller(a, seller);
        Config memory c = abi.decode(a.config(), (Config));
        (bool known, address owner) = _ownerOf(c.nft, c.tokenId);
        if (!known) revert DiscoveryUnavailable();
        if (owner != account) revert NotEscrowed();
        (uint16 committedRate, address committedRecipient) = _decodeFeeTerms(a.activationTerms());
        Deductions memory d = _deductions(c.nft, c.tokenId, price, committedRate);
        uint16 maxRoyaltyBps = 10_000;
        if (sellerTerms.length != 0) {
            if (sellerTerms.length != 32) revert InvalidSellerTerms();
            maxRoyaltyBps = abi.decode(sellerTerms, (uint16));
            if (maxRoyaltyBps > 10_000) revert InvalidSellerTerms();
        }
        uint256 royaltyLimit = Math.mulDiv(price, maxRoyaltyBps, 10_000);
        if (d.royalty > royaltyLimit) revert RoyaltyAboveLimit(d.royalty, royaltyLimit);
        _validPayout(account, committedRecipient, d.fee);
        _validPayout(account, d.royaltyTo, d.royalty);
        payouts = new Payout[](2);
        payouts[0] = Payout(committedRecipient, d.fee);
        payouts[1] = Payout(d.royaltyTo, d.royalty);
    }

    function ownershipRoyalty(address account, uint256 price)
        external
        view
        override
        returns (address receiver, uint256 amount)
    {
        Config memory c = abi.decode(_read(account).config(), (Config));
        (receiver, amount) = _royalty(c.nft, c.tokenId, price);
        if (amount > price) amount = price;
    }

    function _validateBacking(Config memory c) private view {
        if (address(c.nft) != address(market)) return;
        IMarketPublic registry = IMarketPublic(address(market));
        TokenKind kind = registry.kindOf(c.tokenId);
        if (kind == TokenKind.UseReceipt) return;
        if (kind != TokenKind.Unique && kind != TokenKind.OfferReceipt) revert InvalidConfig();
        address underlying = registry.recordOf(c.tokenId);
        // Only completed historical evidence is eligible. Live rights retain their native asks.
        if (IAccountMetadata(underlying).state() != AccountState.Completed) revert LiveActionBacking();
    }

    function _deliver(ActionAccount a, Config memory c, address recipient) private {
        (bool known, address owner) = _ownerOf(c.nft, c.tokenId);
        if (!known || owner != address(a)) revert NotEscrowed();
        bytes memory data = address(c.nft) == address(market)
            ? abi.encodeCall(IERC1155.safeTransferFrom, (address(a), recipient, c.tokenId, 1, bytes("")))
            : abi.encodeCall(IERC721.transferFrom, (address(a), recipient, c.tokenId));
        a.call(address(c.nft), 0, data);
        (known, owner) = _ownerOf(c.nft, c.tokenId);
        if (!known || owner != recipient) revert NotEscrowed();
    }
}
