// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Base64} from "@openzeppelin/contracts/utils/Base64.sol";
import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";
import {IAccountMetadata} from "../interfaces/IAccountMetadata.sol";
import {ActionAccount} from "../ActionAccount.sol";
import {OfferAccount} from "../OfferAccount.sol";
import {SeriesAccount} from "../SeriesAccount.sol";
import {TokenKind, UseReceipt} from "../TokenTypes.sol";
import {AccountState, AccountPhase} from "../MarketTypes.sol";
import {IActionRoyalty, IActionRenderer} from "../IActionModule.sol";
import {BoundedCall} from "../BoundedCall.sol";
import {ActionMetadata} from "../ActionMetadata.sol";

interface IUnitsRenderer {
    function uri(address market, uint256 id) external view returns (string memory);
}

interface IMetadataMarket {
    function recordOf(uint256 id) external view returns (address);
    function kindOf(uint256 id) external view returns (TokenKind);
    function receiptOf(uint256 id) external view returns (UseReceipt memory);
}

/// @notice Fixed structural metadata, independent of optional artwork. The separate
/// royalty advertisement uses bounded module reads and never fabricates an unavailable answer.
contract StructuralMetadata {
    using Strings for address;
    using Strings for uint256;

    error RoyaltyUnavailable();

    function royaltyInfo(address market, uint256 id, uint256 price)
        external
        view
        returns (address receiver, uint256 amount)
    {
        IMetadataMarket m = IMetadataMarket(market);
        address record = m.recordOf(id);
        TokenKind kind = m.kindOf(id);
        if (kind == TokenKind.OfferReceipt || kind == TokenKind.UseReceipt) return (address(0), 0);
        // Both fixed right kernels expose these selectors with the same semantics.
        ActionAccount a = ActionAccount(payable(record));
        if (!a.isActive()) return (address(0), 0);
        a.checkModuleCode();
        (bool ok, bytes memory data) =
            BoundedCall.query(a.module(), abi.encodeCall(IActionRoyalty.ownershipRoyalty, (record, price)), 500_000, 64);
        if (!ok || data.length != 64) revert RoyaltyUnavailable();
        (uint256 rawReceiver, uint256 rawAmount) = abi.decode(data, (uint256, uint256));
        if (rawReceiver > type(uint160).max) revert RoyaltyUnavailable();
        receiver = address(uint160(rawReceiver));
        if (rawAmount != 0 && receiver == address(0)) revert RoyaltyUnavailable();
        amount = rawAmount > price ? price : rawAmount;
    }

    /// @notice Rendering budgets and fallback are fixed independently of economic execution.
    function render(address renderer, address market, uint256 id) external view returns (string memory) {
        if (renderer != address(0) && gasleft() > 1_015_000) {
            uint256 budget = gasleft() - 1_000_000;
            if (budget > 8_000_000) budget = 8_000_000;
            IMetadataMarket m = IMetadataMarket(market);
            TokenKind kind = m.kindOf(id);
            bytes memory query = kind == TokenKind.Series || kind == TokenKind.UseReceipt
                ? abi.encodeCall(IUnitsRenderer.uri, (market, id))
                : abi.encodeCall(IActionRenderer.tokenURI, (m.recordOf(id)));
            (bool ok, bytes memory data) = BoundedCall.query(renderer, query, budget, 196_608);
            if (ok && data.length >= 64) {
                uint256 offset;
                uint256 length;
                assembly ("memory-safe") {
                    offset := mload(add(data, 32))
                    length := mload(add(data, 64))
                }
                if (offset == 32 && length != 0 && length <= data.length - 64) return abi.decode(data, (string));
            }
        }
        return tokenURI(market, id);
    }

    function describe(address market, uint256 id)
        public
        view
        returns (string memory name, string memory status, string memory description, address artAddress)
    {
        IMetadataMarket m = IMetadataMarket(market);
        address record = m.recordOf(id);
        TokenKind kind = m.kindOf(id);
        IAccountMetadata a = IAccountMetadata(record);
        artAddress = record;
        if (kind == TokenKind.UseReceipt) {
            UseReceipt memory r = m.receiptOf(id);
            name = string.concat("Market Use Receipt ", id.toString());
            status = "completed";
            description = string.concat(
                "A historical receipt for ",
                r.quantity.toString(),
                " consumed Market permission units. Receipt ownership grants no execution authority, unused units, refund claims, or previously allocated credits."
            );
            artAddress = address(uint160(uint256(keccak256(abi.encode("MARKET_USE_ART", record, r.ordinal)))));
        } else if (kind == TokenKind.Series) {
            SeriesAccount s = SeriesAccount(payable(record));
            name = string.concat("Market Series ", record.toHexString());
            if (s.outstandingSupply() == 0 && s.state() != AccountState.None) {
                status = "exhausted";
                description =
                    "All units have been consumed or claimed. Existing use receipts and allocated credits retain their separate ownership.";
            } else if (s.isExpired() || s.state() == AccountState.Expired) {
                status = "expired";
                description =
                    "Unused units cannot be executed. They remain transferable claims to their fixed reserve until their holders claim them.";
            } else {
                status = s.state() == AccountState.None
                    ? "activating"
                    : (s.phase() == AccountPhase.Idle ? "active" : "busy");
                description =
                    "A fixed supply of equivalent Market permissions with independently held units, native quantity asks and committed execution and claim rules.";
            }
        } else if (kind == TokenKind.OfferReceipt) {
            name = string.concat("Market Offer Receipt ", record.toHexString());
            (status, description) = ActionMetadata.completedOffer();
        } else {
            name = string.concat("Market Action ", record.toHexString());
            (status, description) = ActionMetadata.describe(a.state(), a.phase(), a.isExpired());
        }
    }

    function tokenURI(address market, uint256 id) public view returns (string memory) {
        IMetadataMarket m = IMetadataMarket(market);
        address record = m.recordOf(id);
        IAccountMetadata a = IAccountMetadata(record);
        TokenKind kind = m.kindOf(id);
        (string memory name, string memory status, string memory description,) = describe(market, id);
        bytes memory json = abi.encodePacked(
            '{"name":"',
            name,
            '","description":"',
            description,
            '","attributes":[{"trait_type":"core","value":"',
            market.toHexString(),
            '"},{"trait_type":"issuer","value":"',
            a.issuer().toHexString(),
            '"},{"trait_type":"module","value":"',
            a.module().toHexString(),
            '"},{"trait_type":"moduleCodehash","value":"',
            uint256(a.moduleCodehash()).toHexString(32),
            '"},{"trait_type":"configHash","value":"',
            uint256(keccak256(a.config())).toHexString(32),
            '"},{"trait_type":"activationTermsHash","value":"',
            uint256(a.activationTermsHash()).toHexString(32),
            '"},{"trait_type":"deadline","value":"',
            uint256(a.deadline()).toString()
        );
        if (kind == TokenKind.Unique) {
            json = abi.encodePacked(
                json,
                '"},{"trait_type":"controller","value":"',
                ActionAccount(payable(record)).controller().toHexString()
            );
        } else if (kind == TokenKind.OfferReceipt) {
            OfferAccount o = OfferAccount(payable(record));
            json = abi.encodePacked(
                json,
                '"},{"trait_type":"maker","value":"',
                o.maker().toHexString(),
                '"},{"trait_type":"recipient","value":"',
                o.recipient().toHexString()
            );
        } else if (kind == TokenKind.Series) {
            SeriesAccount s = SeriesAccount(payable(record));
            json = abi.encodePacked(
                json,
                '"},{"trait_type":"initialSupply","value":"',
                s.initialSupply().toString(),
                '"},{"trait_type":"outstandingSupply","value":"',
                s.outstandingSupply().toString(),
                '"},{"trait_type":"refundPerUnit","value":"',
                s.refundPerUnit().toString()
            );
        } else if (kind == TokenKind.UseReceipt) {
            UseReceipt memory r = m.receiptOf(id);
            json = abi.encodePacked(
                json,
                '"},{"trait_type":"series","value":"',
                r.series.toHexString(),
                '"},{"trait_type":"quantity","value":"',
                r.quantity.toString(),
                '"},{"trait_type":"holderAtUse","value":"',
                r.holder.toHexString(),
                '"},{"trait_type":"actor","value":"',
                r.actor.toHexString(),
                '"},{"trait_type":"beneficiary","value":"',
                r.beneficiary.toHexString()
            );
        }
        json = abi.encodePacked(json, '"},{"trait_type":"status","value":"', status, '"}]}');
        return string.concat("data:application/json;base64,", Base64.encode(json));
    }
}
