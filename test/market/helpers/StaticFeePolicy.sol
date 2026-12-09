// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {INFTFeePolicy} from "../../../contracts/interfaces/INFTFeePolicy.sol";

/// @dev Immutable local fixture for module constructor and settlement tests.
contract StaticFeePolicy is INFTFeePolicy {
    uint16 private immutable _rate;
    address private immutable _recipient;

    constructor(uint16 rate, address recipient) {
        _rate = rate;
        _recipient = recipient;
    }

    function currentFee() external view returns (uint16, address) {
        return (_rate, _recipient);
    }
}
