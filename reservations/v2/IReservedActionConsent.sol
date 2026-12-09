// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

/// @notice Executor consent for one exact reservation request. This extension complements
/// the resource owner's authorization required by IReservedActionTarget.reserve.
interface IReservedActionConsent {
    event ReservationApprovalChanged(address indexed executor, bytes32 requestHash);

    /// @notice Approve one request for msg.sender to become its executor. The target stores
    /// keccak256(abi.encode(owner, operator, operationHash, deadline, value)) for that executor.
    /// A matching reserve call consumes the approval. A replacement approval supersedes it.
    function approveReservation(address owner, address operator, bytes32 operationHash, uint64 deadline, uint256 value)
        external;

    /// @notice Revoke a pending approval. This does not change an already granted reservation.
    function clearReservationApproval() external;

    /// @notice Exact request hash approved by the executor, or zero when no approval remains.
    function reservationApproval(address executor) external view returns (bytes32 requestHash);
}
