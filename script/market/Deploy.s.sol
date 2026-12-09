// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Script, console} from "forge-std/Script.sol";
import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";
import {Market} from "../../contracts/Market.sol";
import {IMarket} from "../../contracts/IMarket.sol";
import {ActionAccount} from "../../contracts/ActionAccount.sol";
import {OfferAccount} from "../../contracts/OfferAccount.sol";
import {IOfferMarket} from "../../contracts/IOfferMarket.sol";
import {IOfferModule} from "../../contracts/IOfferModule.sol";
import {IMarketPublic} from "../../contracts/interfaces/IMarketPublic.sol";
import {IActionModule, IActionRoyalty} from "../../contracts/IActionModule.sol";
import {NFTDeliveryAction} from "../../contracts/actions/NFTDeliveryAction.sol";
import {NFTBidOffer} from "../../contracts/offers/NFTBidOffer.sol";
import {ReservedAction} from "../../contracts/actions/ReservedAction.sol";
import {ActionsRenderer} from "../../contracts/metadata/ActionsRenderer.sol";
import {RepriseRenderer} from "../../periphery/RepriseRenderer.sol";

/// @notice Fresh immutable generation. No mutable fee source, metadata bootstrap, or Scores
/// collection is deployed. run() reads only the explicit public release configuration:
/// MARKET_FEE_RECIPIENT and MARKET_SOURCE_REVISION (the actual 40-character source SHA).
/// Foundry simulates unless --broadcast is deliberately supplied. This file grants no permission
/// to broadcast: retain the repository's signer, review, and main-branch deployment requirements.
contract Deploy is Script {
    using Strings for address;
    using Strings for uint256;

    bytes32 public constant SALT = keccak256("market.actions.1.0.0");
    uint16 public constant NFT_FEE_BPS = 100;

    struct Release {
        RepriseRenderer artwork;
        ActionsRenderer renderer;
        Market market;
        NFTDeliveryAction delivery;
        NFTBidOffer bids;
        ReservedAction reserved;
    }

    event ReleaseManifest(uint256 indexed chainId, address indexed market, string sourceRevision, string manifest);

    function run() external returns (Release memory) {
        return _run(vm.envAddress("MARKET_FEE_RECIPIENT"), vm.envString("MARKET_SOURCE_REVISION"));
    }

    /// @notice Explicit arguments are useful for a reproducible dry run before publication.
    function run(address feeRecipient, string calldata sourceRevision) external returns (Release memory) {
        return _run(feeRecipient, sourceRevision);
    }

    function addresses(address feeRecipient) public pure returns (Release memory r) {
        require(feeRecipient != address(0), "zero fee recipient");
        r.artwork = RepriseRenderer(_at(type(RepriseRenderer).creationCode));
        r.renderer =
            ActionsRenderer(_at(abi.encodePacked(type(ActionsRenderer).creationCode, abi.encode(address(r.artwork)))));
        r.market = Market(_at(abi.encodePacked(type(Market).creationCode, abi.encode(address(r.renderer)))));
        r.delivery = NFTDeliveryAction(
            _at(
                abi.encodePacked(
                    type(NFTDeliveryAction).creationCode,
                    abi.encode(IMarket(address(r.market)), NFT_FEE_BPS, feeRecipient)
                )
            )
        );
        r.bids = NFTBidOffer(
            _at(
                abi.encodePacked(
                    type(NFTBidOffer).creationCode,
                    abi.encode(IOfferMarket(address(r.market)), NFT_FEE_BPS, feeRecipient)
                )
            )
        );
        r.reserved = ReservedAction(
            _at(abi.encodePacked(type(ReservedAction).creationCode, abi.encode(IMarket(address(r.market)))))
        );
    }

    function _run(address feeRecipient, string memory sourceRevision) private returns (Release memory r) {
        _requireRevision(sourceRevision);
        r = addresses(feeRecipient);
        vm.startBroadcast();
        if (address(r.artwork).code.length == 0) new RepriseRenderer{salt: SALT}();
        if (address(r.renderer).code.length == 0) new ActionsRenderer{salt: SALT}(address(r.artwork));
        if (address(r.market).code.length == 0) new Market{salt: SALT}(address(r.renderer));
        if (address(r.delivery).code.length == 0) {
            new NFTDeliveryAction{salt: SALT}(IMarket(address(r.market)), NFT_FEE_BPS, feeRecipient);
        }
        if (address(r.bids).code.length == 0) {
            new NFTBidOffer{salt: SALT}(IOfferMarket(address(r.market)), NFT_FEE_BPS, feeRecipient);
        }
        if (address(r.reserved).code.length == 0) new ReservedAction{salt: SALT}(IMarket(address(r.market)));
        vm.stopBroadcast();
        require(address(r.market).code.length != 0 && address(r.renderer).code.length != 0, "missing core");
        require(address(r.delivery).code.length != 0 && address(r.bids).code.length != 0, "missing NFT modules");
        require(address(r.reserved).code.length != 0 && address(r.artwork).code.length != 0, "missing dependency");
        require(r.market.renderer() == address(r.renderer), "renderer binding");
        require(r.market.implementation().code.length != 0, "missing implementation");
        require(r.market.offerImplementation().code.length != 0, "missing offer implementation");
        require(address(r.market.payoutRelay()).code.length != 0, "missing relay");
        _verifyBindings(r, feeRecipient);
        string memory manifest = _manifest(r, feeRecipient, sourceRevision);
        emit ReleaseManifest(block.chainid, address(r.market), sourceRevision, manifest);
        console.log(manifest);
    }

    function _verifyBindings(Release memory r, address feeRecipient) private view {
        require(keccak256(bytes(r.market.VERSION())) == keccak256("1.0.0"), "core version");
        require(r.market.supportsInterface(type(IMarket).interfaceId), "core interface");
        require(r.market.supportsInterface(type(IMarketPublic).interfaceId), "public core interface");
        ActionAccount implementation = ActionAccount(payable(r.market.implementation()));
        require(implementation.market() == address(r.market), "implementation Market binding");
        require(implementation.payoutRelay() == r.market.payoutRelay(), "implementation relay binding");
        require(implementation.implementation() == address(implementation), "implementation identity");
        OfferAccount offerImplementation = OfferAccount(payable(r.market.offerImplementation()));
        require(offerImplementation.market() == address(r.market), "offer implementation Market binding");
        require(address(offerImplementation.payoutRelay()) == address(r.market.payoutRelay()), "offer relay binding");
        require(offerImplementation.implementation() == address(offerImplementation), "offer implementation identity");
        require(address(r.renderer.artwork()) == address(r.artwork), "artwork renderer binding");
        require(address(r.delivery.market()) == address(r.market), "delivery Market binding");
        require(address(r.bids.market()) == address(r.market), "bid Market binding");
        require(address(r.reserved.market()) == address(r.market), "reservation Market binding");
        require(r.delivery.feeBps() == NFT_FEE_BPS && r.bids.feeBps() == NFT_FEE_BPS, "fee rate binding");
        require(
            r.delivery.feeRecipient() == feeRecipient && r.bids.feeRecipient() == feeRecipient, "fee recipient binding"
        );
        require(r.delivery.SCHEMA_ID() == keccak256("market.nft-delivery.config.1"), "delivery schema");
        require(r.bids.SCHEMA_ID() == keccak256("market.nft-bid-offer.config.1"), "bid schema");
        require(r.reserved.SCHEMA_ID() == keccak256("market.reserved-operation.config.1"), "reservation schema");
        require(r.delivery.supportsInterface(type(IActionModule).interfaceId), "delivery module interface");
        require(r.bids.supportsInterface(type(IOfferModule).interfaceId), "bid module interface");
        require(r.reserved.supportsInterface(type(IActionModule).interfaceId), "reservation module interface");
        require(r.delivery.supportsInterface(type(IActionRoyalty).interfaceId), "delivery royalty interface");
        require(r.reserved.supportsInterface(type(IActionRoyalty).interfaceId), "reservation royalty interface");
    }

    function _manifest(Release memory r, address feeRecipient, string memory sourceRevision)
        private
        view
        returns (string memory)
    {
        bytes memory data = abi.encodePacked(
            '{"version":"',
            r.market.VERSION(),
            '","chainId":',
            block.chainid.toString(),
            ',"sourceRevision":"',
            sourceRevision,
            '","compiler":"0.8.30","evmVersion":"prague","optimizerRuns":200,"viaIR":true,',
            '"market":"',
            address(r.market).toHexString(),
            '","collection":"',
            address(r.market).toHexString(),
            '","implementation":"',
            r.market.implementation().toHexString(),
            '","offerImplementation":"',
            r.market.offerImplementation().toHexString(),
            '","payoutRelay":"',
            address(r.market.payoutRelay()).toHexString(),
            '","renderer":"',
            address(r.renderer).toHexString(),
            '","artworkRenderer":"',
            address(r.artwork).toHexString()
        );
        data = abi.encodePacked(
            data,
            '","delivery":"',
            address(r.delivery).toHexString(),
            '","bid":"',
            address(r.bids).toHexString(),
            '","reserved":"',
            address(r.reserved).toHexString(),
            '","nftFeeBps":100,"feeRecipient":"',
            feeRecipient.toHexString()
        );
        data = abi.encodePacked(
            data,
            '","marketCodehash":"',
            uint256(address(r.market).codehash).toHexString(32),
            '","implementationCodehash":"',
            uint256(r.market.implementation().codehash).toHexString(32),
            '","offerImplementationCodehash":"',
            uint256(r.market.offerImplementation().codehash).toHexString(32),
            '","relayCodehash":"',
            uint256(address(r.market.payoutRelay()).codehash).toHexString(32),
            '","deliveryCodehash":"',
            uint256(address(r.delivery).codehash).toHexString(32),
            '","bidCodehash":"',
            uint256(address(r.bids).codehash).toHexString(32),
            '","reservedCodehash":"',
            uint256(address(r.reserved).codehash).toHexString(32),
            '","rendererCodehash":"',
            uint256(address(r.renderer).codehash).toHexString(32),
            '","artworkCodehash":"',
            uint256(address(r.artwork).codehash).toHexString(32),
            '","artworkVersion":"',
            r.artwork.VERSION()
        );
        data = abi.encodePacked(
            data,
            '","accountInterfaceVersion":"1.0.0","moduleInterfaceVersion":"1.0.0",',
            '"coreInterfaceId":"',
            uint256(uint32(type(IMarket).interfaceId)).toHexString(4),
            '","publicCoreInterfaceId":"',
            uint256(uint32(type(IMarketPublic).interfaceId)).toHexString(4),
            '","moduleInterfaceId":"',
            uint256(uint32(type(IActionModule).interfaceId)).toHexString(4),
            '","offerModuleInterfaceId":"',
            uint256(uint32(type(IOfferModule).interfaceId)).toHexString(4),
            '","royaltyInterfaceId":"',
            uint256(uint32(type(IActionRoyalty).interfaceId)).toHexString(4)
        );
        data = abi.encodePacked(
            data,
            '","deliverySchema":"',
            uint256(r.delivery.SCHEMA_ID()).toHexString(32),
            '","bidSchema":"',
            uint256(r.bids.SCHEMA_ID()).toHexString(32),
            '","reservedSchema":"',
            uint256(r.reserved.SCHEMA_ID()).toHexString(32)
        );
        data = abi.encodePacked(
            data,
            '","bindingReadback":"passed",',
            '"sourceVerificationStatus":"not-submitted","sourceVerificationReferences":[],',
            '"sourceReference":"https://github.com/ripe0x/market/tree/',
            sourceRevision,
            '","mutableDeploymentDependencies":[],',
            '"dependencyScope":"Only the contracts listed in this release are fixed. ',
            "NFT implementations, NFT royalty policies and reservation targets can change independently; ",
            'module runtime hashes do not freeze those systems.",',
            '"economicCore":["market","implementation","offerImplementation","payoutRelay"],',
            '"firstPartyModules":["delivery","bid","reserved"],',
            '"presentation":["renderer","artworkRenderer"],"optionalPeriphery":[]}'
        );
        return string(data);
    }

    function _at(bytes memory initCode) private pure returns (address) {
        return vm.computeCreate2Address(SALT, keccak256(initCode));
    }

    function _requireRevision(string memory revision) private pure {
        bytes memory value = bytes(revision);
        require(value.length == 40, "source revision must be a full commit SHA");
        for (uint256 i; i < value.length; ++i) {
            bytes1 c = value[i];
            require((c >= 0x30 && c <= 0x39) || (c >= 0x61 && c <= 0x66), "invalid source revision");
        }
    }
}
