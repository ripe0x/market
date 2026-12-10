// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Base64} from "@openzeppelin/contracts/utils/Base64.sol";
import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";
import {IAccountMetadata} from "../interfaces/IAccountMetadata.sol";
import {IOfferMarket} from "../IOfferMarket.sol";
import {AccountState} from "../MarketTypes.sol";
import {ActionMetadata} from "../ActionMetadata.sol";
import {IActionRenderer} from "../IActionModule.sol";
import {IAddressArtwork} from "./IAddressArtwork.sol";
import {StructuralMetadata} from "./StructuralMetadata.sol";
import {IMarketPublic} from "../interfaces/IMarketPublic.sol";

/// @notice Stateless metadata adapter with immutable address-derived artwork.
/// Market passes its authenticated account; rendering carries no account authority.
contract ActionsRenderer is IActionRenderer {
    using Strings for address;
    using Strings for uint256;

    IAddressArtwork public immutable artwork;
    error InvalidArtworkRenderer();

    constructor(address artwork_) {
        if (artwork_.code.length == 0) revert InvalidArtworkRenderer();
        artwork = IAddressArtwork(artwork_);
    }

    function tokenURI(address account_) external view returns (string memory) {
        IAccountMetadata account = IAccountMetadata(account_);
        bool isOffer = IOfferMarket(account.market()).isOffer(account_);
        (string memory status, string memory description) = isOffer
            ? ActionMetadata.describeOffer(account.state(), account.phase(), account.isExpired())
            : ActionMetadata.describe(account.state(), account.phase(), account.isExpired());
        bytes memory json = abi.encodePacked(
            '{"name":"',
            isOffer
                ? (account.state() == AccountState.Completed ? "Market Offer Receipt " : "Market Offer ")
                : "Market Action ",
            account_.toHexString(),
            '","description":"',
            description,
            '",',
            '"image":"data:image/svg+xml;base64,',
            Base64.encode(bytes(artwork.svg(account_))),
            '","attributes":[{"trait_type":"core","value":"',
            account.market().toHexString(),
            '"},{"trait_type":"issuer","value":"',
            account.issuer().toHexString(),
            '"},{"trait_type":"module","value":"',
            account.module().toHexString(),
            '"},{"trait_type":"commitment","value":"',
            uint256(account.commitmentHash()).toHexString(32),
            '"},{"trait_type":"status","value":"',
            status,
            '"}]}'
        );
        return string.concat("data:application/json;base64,", Base64.encode(json));
    }

    /// @notice Quantity series and use receipts share the unchanged address artwork mapping.
    /// Receipt art uses a stable domain-separated seed derived from its series and use ordinal.
    function uri(address market_, uint256 id) external view returns (string memory) {
        IMarketPublic m = IMarketPublic(market_);
        StructuralMetadata fallback_ = StructuralMetadata(m.structuralMetadata());
        (string memory name_, string memory status, string memory description, address artAddress) =
            fallback_.describe(market_, id);
        IAccountMetadata account = IAccountMetadata(m.recordOf(id));
        bytes memory json = abi.encodePacked(
            '{"name":"',
            name_,
            '","description":"',
            description,
            '","image":"data:image/svg+xml;base64,',
            Base64.encode(bytes(artwork.svg(artAddress))),
            '","attributes":[{"trait_type":"core","value":"',
            market_.toHexString(),
            '"},{"trait_type":"issuer","value":"',
            account.issuer().toHexString(),
            '"},{"trait_type":"module","value":"',
            account.module().toHexString(),
            '"},{"trait_type":"commitment","value":"',
            uint256(account.commitmentHash()).toHexString(32),
            '"},{"trait_type":"status","value":"',
            status,
            '"}]}'
        );
        return string.concat("data:application/json;base64,", Base64.encode(json));
    }
}
