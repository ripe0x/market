// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Market} from "../../../contracts/Market.sol";
import {StructuralMetadata} from "../../../contracts/metadata/StructuralMetadata.sol";
import {ActionKernelDeployer} from "../../../contracts/deployment/ActionKernelDeployer.sol";
import {OfferKernelDeployer} from "../../../contracts/deployment/OfferKernelDeployer.sol";
import {SeriesKernelDeployer} from "../../../contracts/deployment/SeriesKernelDeployer.sol";

library MarketDeploy {
    function deployMetadata() internal returns (address) {
        return address(new StructuralMetadata());
    }

    function deployers() internal returns (address action, address offer, address series) {
        return
            (
                address(new ActionKernelDeployer()),
                address(new OfferKernelDeployer()),
                address(new SeriesKernelDeployer())
            );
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
        return new Market(renderer_, metadata, action, offer, series);
    }
}
