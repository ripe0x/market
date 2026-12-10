// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {ISeriesMarket} from "../../contracts/ISeriesMarket.sol";
import {SeriesAccount} from "../../contracts/SeriesAccount.sol";
import {AccountState, AccountPhase, ExecutionAccess} from "../../contracts/MarketTypes.sol";
import {UsageMode} from "../../contracts/SeriesTypes.sol";
import {ILicensedArtworkTarget} from "../../contracts/series/ILicensedArtworkTarget.sol";

/// @notice Shared artwork editing rights bound to one immutable series per artwork.
/// The artist can establish that series once. There is no edit override, revocation or replacement.
contract LicensedArtworkTarget is ILicensedArtworkTarget {
    ISeriesMarket public immutable market;
    address public immutable artist;
    mapping(bytes32 artwork => address) public override licenseSeries;
    mapping(bytes32 artwork => bytes32) public override currentValue;
    mapping(bytes32 artwork => uint256) public override updateCount;
    mapping(bytes32 artwork => address) public lastHolder;
    mapping(bytes32 artwork => address) public lastBeneficiary;

    event LicenseSeries(bytes32 indexed artwork, address indexed series);
    event ArtworkUpdated(bytes32 indexed artwork, address indexed holder, address indexed beneficiary, bytes32 value);

    error NotAuthorized();
    error AlreadyBound();

    constructor(ISeriesMarket market_, address artist_) {
        if (address(market_).code.length == 0 || artist_ == address(0)) revert NotAuthorized();
        market = market_;
        artist = artist_;
    }

    function authorizeSeries(bytes32 artwork) external override {
        SeriesAccount a = _series();
        if (
            artwork == bytes32(0) || a.phase() != AccountPhase.Activating || a.state() != AccountState.None
                || a.issuer() != artist || a.actor() != artist || a.usageMode() != UsageMode.Reusable
                || a.executionAccess() != ExecutionAccess.OwnerOnly || a.refundPerUnit() != 0
        ) revert NotAuthorized();
        if (licenseSeries[artwork] != address(0)) revert AlreadyBound();
        licenseSeries[artwork] = msg.sender;
        emit LicenseSeries(artwork, msg.sender);
    }

    function updateArtwork(bytes32 artwork, bytes32 value, address holder, address beneficiary)
        external
        override
        returns (uint256 revision)
    {
        if (licenseSeries[artwork] != msg.sender) revert NotAuthorized();
        SeriesAccount a = _series();
        if (
            a.phase() != AccountPhase.Executing || !a.isActive() || a.quantity() != 1 || a.holder() != holder
                || a.actor() != holder || a.payer() != holder || a.beneficiary() != beneficiary
                || a.balanceOf(holder) == 0
        ) revert NotAuthorized();
        currentValue[artwork] = value;
        revision = ++updateCount[artwork];
        lastHolder[artwork] = holder;
        lastBeneficiary[artwork] = beneficiary;
        emit ArtworkUpdated(artwork, holder, beneficiary, value);
    }

    function _series() private view returns (SeriesAccount a) {
        if (!market.isSeries(msg.sender)) revert NotAuthorized();
        a = SeriesAccount(payable(msg.sender));
        if (a.market() != address(market)) revert NotAuthorized();
    }
}
