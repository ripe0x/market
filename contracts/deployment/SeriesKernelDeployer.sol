// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {SeriesAccount} from "../SeriesAccount.sol";
import {PayoutRelay} from "../PayoutRelay.sol";

/// @notice Deploys a series kernel bound to its caller and the supplied payout relay.
contract SeriesKernelDeployer {
    function deploy(PayoutRelay relay) external returns (address) {
        return address(new SeriesAccount{salt: keccak256(abi.encode(msg.sender, address(relay)))}(msg.sender, relay));
    }
}
