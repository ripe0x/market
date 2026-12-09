// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {CreateSpec, OfferSpec, AskParams} from "../MarketTypes.sol";
import {IActionAccount} from "./IActionAccount.sol";
import {IOfferAccount} from "./IOfferAccount.sol";

/// @notice Factories, immutable dependencies and provenance for Market integrations.
/// @dev ERC721 ownership transport and privileged account callbacks are separate surfaces.
/// A right account is registered by isAccount; an ordinary offer is registered by isOffer.
interface IMarketPublic {
    function VERSION() external view returns (string memory);
    function implementation() external view returns (address);
    function offerImplementation() external view returns (address);
    function payoutRelay() external view returns (address);
    function renderer() external view returns (address);
    function isAccount(address account) external view returns (bool);
    function isOffer(address offer) external view returns (bool);
    function accountOf(uint256 id) external view returns (IActionAccount);
    function offerOf(uint256 id) external view returns (IOfferAccount);

    /// @notice Authenticated right or offer address encoded by an ID, independent of token existence.
    function recordOf(uint256 id) external view returns (address);

    /// @notice Zero without a live token. Offer receipt ownership never controls offer capital.
    function tokenOwner(address account) external view returns (address);

    function create(CreateSpec calldata spec, address owner) external payable returns (IActionAccount);
    function createAndList(CreateSpec calldata spec, address owner, AskParams calldata ask)
        external
        payable
        returns (IActionAccount);

    /// @notice Create an offer for msg.sender. A zero recipient resolves to that maker.
    /// No ownership token is minted until the offer completes.
    function createOffer(OfferSpec calldata spec) external payable returns (IOfferAccount);
}
