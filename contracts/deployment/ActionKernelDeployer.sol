// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {ActionAccount} from "../ActionAccount.sol";
import {PayoutRelay} from "../PayoutRelay.sol";

/// @notice Deploys an action kernel bound to its caller and the supplied payout relay.
contract ActionKernelDeployer {
    function deploy(PayoutRelay relay) external returns (address) {
        return address(new ActionAccount{salt: keccak256(abi.encode(msg.sender, address(relay)))}(msg.sender, relay));
    }
}
