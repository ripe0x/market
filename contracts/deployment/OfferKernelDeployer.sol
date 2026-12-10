// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {OfferAccount} from "../OfferAccount.sol";
import {PayoutRelay} from "../PayoutRelay.sol";

/// @notice Deploys an offer kernel bound to its caller and the supplied payout relay.
contract OfferKernelDeployer {
    function deploy(PayoutRelay relay) external returns (address) {
        return address(new OfferAccount{salt: keccak256(abi.encode(msg.sender, address(relay)))}(msg.sender, relay));
    }
}
