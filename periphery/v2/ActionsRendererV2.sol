// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Base64} from "@openzeppelin/contracts/utils/Base64.sol";
import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";
import {ActionAccountV2} from "../../src/v2/ActionAccountV2.sol";
import {ActionMetadataV2} from "../../src/v2/ActionMetadataV2.sol";
import {IActionRendererV2} from "../../src/v2/IActionModule.sol";
import {IAddressArtworkV2} from "./IAddressArtworkV2.sol";

/// @notice Stateless metadata adapter with immutable address-derived artwork.
/// Market passes its authenticated account; rendering carries no account authority.
contract ActionsRendererV2 is IActionRendererV2 {
    using Strings for address;
    using Strings for uint256;

    IAddressArtworkV2 public immutable artwork;
    error InvalidArtworkRenderer();

    constructor(address artwork_) {
        if (artwork_.code.length == 0) revert InvalidArtworkRenderer();
        artwork = IAddressArtworkV2(artwork_);
    }

    function tokenURI(address account_) external view returns (string memory) {
        ActionAccountV2 account = ActionAccountV2(payable(account_));
        (string memory status, string memory description) =
            ActionMetadataV2.describe(account.state(), account.phase(), account.isExpired());
        bytes memory json = abi.encodePacked(
            '{"name":"Market Action ',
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
}
