// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {ISeriesMarket} from "../../contracts/ISeriesMarket.sol";
import {SeriesAccount} from "../../contracts/SeriesAccount.sol";
import {AccountState, AccountPhase, ExecutionAccess} from "../../contracts/MarketTypes.sol";
import {UsageMode} from "../../contracts/SeriesTypes.sol";
import {IReservedMintTarget, MintReservation} from "../../contracts/series/IReservedMintTarget.sol";

/// @notice A finite collection that irrevocably reserves aggregate mint capacity to a series.
/// Its issuer chooses new reservations by creating a canonical series. Existing capacity,
/// price and deadline cannot be revoked or edited by that issuer.
contract ReservedMintTarget is ERC721, IReservedMintTarget {
    ISeriesMarket public immutable market;
    address public immutable resourceIssuer;
    uint256 public immutable maxSupply;
    uint256 public immutable override unitPrice;
    uint256 public constant MAX_MINT_BATCH = 128;
    uint256 public totalReserved;
    uint256 public totalMinted;
    mapping(address series => MintReservation) private _reservations;

    event CapacityReserved(address indexed series, uint256 capacity, uint64 deadline);
    event CapacityReleased(address indexed series, uint256 capacity);
    event ReservedMint(address indexed series, address indexed beneficiary, uint256 quantity);

    error NotAuthorized();
    error InvalidReservation();
    error CapacityUnavailable();
    error InvalidMint();
    error PaymentFailed();

    constructor(ISeriesMarket market_, address issuer_, uint256 maxSupply_, uint256 unitPrice_)
        ERC721("Reserved Market Mints", "RMM")
    {
        if (address(market_).code.length == 0 || issuer_ == address(0) || maxSupply_ == 0) revert InvalidReservation();
        market = market_;
        resourceIssuer = issuer_;
        maxSupply = maxSupply_;
        unitPrice = unitPrice_;
    }

    function reservation(address series) external view override returns (MintReservation memory) {
        return _reservations[series];
    }

    function reserve(uint256 capacity, uint64 end) external override {
        SeriesAccount a = _series();
        if (
            a.phase() != AccountPhase.Activating || a.state() != AccountState.None || a.issuer() != resourceIssuer
                || a.actor() != resourceIssuer || a.executionAccess() != ExecutionAccess.OwnerOnly
                || a.usageMode() != UsageMode.Consumable || a.initialSupply() != capacity || capacity == 0
                || a.deadline() != end || end <= block.timestamp || a.refundPerUnit() != unitPrice
                || _reservations[msg.sender].capacity != 0
        ) revert InvalidReservation();
        if (capacity > maxSupply - totalMinted - totalReserved) revert CapacityUnavailable();
        _reservations[msg.sender] = MintReservation(capacity, capacity, 0, unitPrice, end, false);
        totalReserved += capacity;
        emit CapacityReserved(msg.sender, capacity, end);
    }

    function mintReserved(uint256 quantity, address beneficiary)
        external
        payable
        override
        returns (uint256[] memory ids)
    {
        SeriesAccount a = _series();
        MintReservation storage r = _reservations[msg.sender];
        if (
            a.phase() != AccountPhase.Executing || !a.isActive() || a.quantity() != quantity
                || a.beneficiary() != beneficiary || quantity == 0 || quantity > MAX_MINT_BATCH
                || a.consumedQuantity() != r.minted + quantity || quantity > r.remaining || r.released
                || block.timestamp >= r.deadline || beneficiary == address(0) || msg.value != quantity * r.unitPrice
        ) revert InvalidMint();
        r.remaining -= quantity;
        r.minted += quantity;
        totalReserved -= quantity;
        uint256 firstId = totalMinted + 1;
        totalMinted += quantity;
        ids = new uint256[](quantity);
        for (uint256 i; i < quantity; ++i) {
            uint256 id = firstId + i;
            ids[i] = id;
            _safeMint(beneficiary, id);
        }
        emit ReservedMint(msg.sender, beneficiary, quantity);
    }

    function releaseReservation() external override {
        SeriesAccount a = _series();
        MintReservation storage r = _reservations[msg.sender];
        AccountState state = a.state();
        if (
            a.phase() != AccountPhase.Releasing || (state != AccountState.Completed && state != AccountState.Expired)
                || r.capacity == 0
        ) revert NotAuthorized();
        if (r.released) return;
        uint256 remaining = r.remaining;
        r.remaining = 0;
        r.released = true;
        totalReserved -= remaining;
        emit CapacityReleased(msg.sender, remaining);
    }

    /// @notice This balance is earned mint revenue. Refund reserves remain in their series.
    function withdrawRevenue(address payable recipient, uint256 amount) external {
        if (msg.sender != resourceIssuer || recipient == address(0)) revert NotAuthorized();
        (bool ok,) = recipient.call{value: amount}("");
        if (!ok) revert PaymentFailed();
    }

    function ownerOf(uint256 id) public view override(ERC721, IReservedMintTarget) returns (address) {
        return super.ownerOf(id);
    }

    function _series() private view returns (SeriesAccount a) {
        if (!market.isSeries(msg.sender)) revert NotAuthorized();
        a = SeriesAccount(payable(msg.sender));
        if (a.market() != address(market)) revert NotAuthorized();
    }
}
