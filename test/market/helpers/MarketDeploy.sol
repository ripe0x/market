// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Vm} from "forge-std/Vm.sol";
import {Market} from "../../../contracts/Market.sol";
// Keep production imports so focused builds emit every deployment artifact.
import {StructuralMetadata} from "../../../contracts/metadata/StructuralMetadata.sol";
import {ActionKernelDeployer} from "../../../contracts/deployment/ActionKernelDeployer.sol";
import {OfferKernelDeployer} from "../../../contracts/deployment/OfferKernelDeployer.sol";
import {SeriesKernelDeployer} from "../../../contracts/deployment/SeriesKernelDeployer.sol";

library MarketDeploy {
    Vm private constant VM = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));

    function deployMetadata() internal returns (address) {
        return _create("contracts/metadata/StructuralMetadata.sol:StructuralMetadata", "");
    }

    function deployers() internal returns (address action, address offer, address series) {
        action = _create("contracts/deployment/ActionKernelDeployer.sol:ActionKernelDeployer", "");
        offer = _create("contracts/deployment/OfferKernelDeployer.sol:OfferKernelDeployer", "");
        series = _create("contracts/deployment/SeriesKernelDeployer.sol:SeriesKernelDeployer", "");
    }

    function deploy(address renderer_) internal returns (Market) {
        address metadata = deployMetadata();
        (address action, address offer, address series) = deployers();
        return deploy(renderer_, metadata, action, offer, series);
    }

    function deploy(address renderer_, address metadata, address action, address offer, address series)
        internal
        returns (Market)
    {
        return Market(_create("contracts/Market.sol:Market", abi.encode(renderer_, metadata, action, offer, series)));
    }

    /// @dev Read the compiled creation code without embedding it into each test contract.
    /// Ordinary CREATE preserves the calling test's creation nonce and constructor context.
    function _create(string memory artifact, bytes memory arguments) private returns (address deployed) {
        bytes memory creationCode = abi.encodePacked(VM.getCode(artifact), arguments);
        assembly ("memory-safe") {
            deployed := create(0, add(creationCode, 0x20), mload(creationCode))
            if iszero(deployed) {
                let output := mload(0x40)
                returndatacopy(output, 0, returndatasize())
                revert(output, returndatasize())
            }
        }
    }
}
