// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {IActionsMetadata} from "../src/Actions.sol";

/// @title ActionsMetadata
/// @notice The Actions collection's metadata source. It forwards `tokenURI` to a renderer an
/// admin may replace, so the art and text can be fixed or improved after deployment, until the
/// admin freezes it for good. It holds no assets and no authority over orders: the worst a
/// compromised admin can do is make tokens display misleading metadata. Actions falls back to its
/// built-in metadata whenever the renderer is unset, reverts or answers empty. After changing the
/// renderer, call `Actions.refreshMetadata()` so marketplaces refetch.
contract ActionsMetadata is IActionsMetadata {
    address public admin;
    address public pendingAdmin;
    IActionsMetadata public renderer;
    /// @notice Once true, the renderer can never change again.
    bool public frozen;

    event AdminOffered(address pendingAdmin);
    event AdminSet(address admin);
    event RendererSet(address renderer);
    event Frozen();

    error NotAdmin();
    error ZeroAddress();
    error IsFrozen();

    constructor(address admin_) {
        if (admin_ == address(0)) revert ZeroAddress();
        admin = admin_;
        emit AdminSet(admin_);
    }

    modifier onlyAdmin() {
        if (msg.sender != admin) revert NotAdmin();
        _;
    }

    function tokenURI(uint256 id) external view returns (string memory) {
        IActionsMetadata r = renderer;
        return address(r) == address(0) ? "" : r.tokenURI(id);
    }

    /// @notice Zero returns every token to the built-in metadata.
    function setRenderer(IActionsMetadata renderer_) external onlyAdmin {
        if (frozen) revert IsFrozen();
        renderer = renderer_;
        emit RendererSet(address(renderer_));
    }

    /// @notice Permanently fix the current renderer. Cannot be undone.
    function freeze() external onlyAdmin {
        frozen = true;
        emit Frozen();
    }

    /// @notice Offer the role; zero withdraws the offer.
    function setAdmin(address admin_) external onlyAdmin {
        pendingAdmin = admin_;
        emit AdminOffered(admin_);
    }

    function acceptAdmin() external {
        if (msg.sender != pendingAdmin || msg.sender == address(0)) revert NotAdmin();
        admin = msg.sender;
        pendingAdmin = address(0);
        emit AdminSet(msg.sender);
    }
}
