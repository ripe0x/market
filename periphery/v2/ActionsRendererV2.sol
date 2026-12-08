// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Base64} from "@openzeppelin/contracts/utils/Base64.sol";
import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";
import {ActionAccountV2} from "../../src/v2/ActionAccountV2.sol";
import {IActionRendererV2} from "../../src/v2/IActionModule.sol";
import {AccountState, AccountPhase} from "../../src/v2/MarketTypes.sol";
import {ScoreRenderer} from "../../scores/ScoreRenderer.sol";

/// @notice Stateless generation-independent adapter for the unchanged canonical score renderer.
/// Market passes its authenticated account; rendering carries no account authority.
contract ActionsRendererV2 is IActionRendererV2 {
    using Strings for address;
    using Strings for uint256;

    ScoreRenderer public immutable score;
    error InvalidScoreRenderer();

    constructor(ScoreRenderer score_) {
        if (address(score_).code.length == 0) revert InvalidScoreRenderer();
        score = score_;
    }

    function tokenURI(address account_) external view returns (string memory) {
        ActionAccountV2 account = ActionAccountV2(payable(account_));
        bytes memory json = abi.encodePacked(
            '{"name":"Market Action ',
            account_.toHexString(),
            '","description":"A transferable position with committed onchain execution rules.",',
            '"image":"data:image/svg+xml;base64,',
            Base64.encode(bytes(score.svg(account_))),
            '","attributes":[{"trait_type":"core","value":"',
            account.market().toHexString(),
            '"},{"trait_type":"issuer","value":"',
            account.issuer().toHexString(),
            '"},{"trait_type":"module","value":"',
            account.module().toHexString(),
            '"},{"trait_type":"commitment","value":"',
            uint256(account.commitmentHash()).toHexString(32),
            '"},{"trait_type":"status","value":"',
            _status(account),
            '"}]}'
        );
        return string.concat("data:application/json;base64,", Base64.encode(json));
    }

    function _status(ActionAccountV2 account) private view returns (string memory) {
        AccountState state = account.state();
        if (state == AccountState.Completed) return "completed";
        if (state == AccountState.Canceled) return "canceled";
        if (state == AccountState.Expired || account.isExpired()) return "expired";
        if (state == AccountState.None) return "activating";
        return account.phase() == AccountPhase.Idle ? "active" : "busy";
    }
}
