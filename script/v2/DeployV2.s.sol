// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Script, console} from "forge-std/Script.sol";
import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";
import {MarketV2} from "../../src/v2/MarketV2.sol";
import {IMarketV2} from "../../src/v2/IMarketV2.sol";
import {ActionAccountV2} from "../../src/v2/ActionAccountV2.sol";
import {IActionModule, IActionRoyaltyV2} from "../../src/v2/IActionModule.sol";
import {NFTDeliveryAction} from "../../actions/v2/NFTDeliveryAction.sol";
import {NFTBidAction} from "../../actions/v2/NFTBidAction.sol";
import {ReservedActionV2} from "../../actions/v2/ReservedActionV2.sol";
import {ActionsRendererV2} from "../../periphery/v2/ActionsRendererV2.sol";
import {RepriseRenderer} from "../../periphery/RepriseRenderer.sol";

/// @notice Fresh immutable generation. No mutable fee source, metadata bootstrap, or Scores
/// collection is deployed. run() reads only the explicit public release configuration:
/// MARKET_V2_FEE_RECIPIENT and MARKET_V2_SOURCE_REVISION (the actual 40-character source SHA).
/// Foundry simulates unless --broadcast is deliberately supplied. This file grants no permission
/// to broadcast: retain the repository's signer, review, and main-branch deployment requirements.
contract DeployV2 is Script {
    using Strings for address;
    using Strings for uint256;

    bytes32 public constant SALT = keccak256("market.actions.v2.0.0");
    uint16 public constant NFT_FEE_BPS = 100;

    struct Release {
        RepriseRenderer artwork;
        ActionsRendererV2 renderer;
        MarketV2 market;
        NFTDeliveryAction delivery;
        NFTBidAction bids;
        ReservedActionV2 reserved;
    }

    event ReleaseManifest(uint256 indexed chainId, address indexed market, string sourceRevision, string manifest);

    function run() external returns (Release memory) {
        return _run(vm.envAddress("MARKET_V2_FEE_RECIPIENT"), vm.envString("MARKET_V2_SOURCE_REVISION"));
    }

    /// @notice Explicit arguments are useful for a reproducible dry run before publication.
    function run(address feeRecipient, string calldata sourceRevision) external returns (Release memory) {
        return _run(feeRecipient, sourceRevision);
    }

    function addresses(address feeRecipient) public pure returns (Release memory r) {
        require(feeRecipient != address(0), "zero fee recipient");
        r.artwork = RepriseRenderer(_at(type(RepriseRenderer).creationCode));
        r.renderer = ActionsRendererV2(
            _at(abi.encodePacked(type(ActionsRendererV2).creationCode, abi.encode(address(r.artwork))))
        );
        r.market = MarketV2(_at(abi.encodePacked(type(MarketV2).creationCode, abi.encode(address(r.renderer)))));
        r.delivery = NFTDeliveryAction(
            _at(
                abi.encodePacked(
                    type(NFTDeliveryAction).creationCode,
                    abi.encode(IMarketV2(address(r.market)), NFT_FEE_BPS, feeRecipient)
                )
            )
        );
        r.bids = NFTBidAction(
            _at(
                abi.encodePacked(
                    type(NFTBidAction).creationCode, abi.encode(IMarketV2(address(r.market)), NFT_FEE_BPS, feeRecipient)
                )
            )
        );
        r.reserved = ReservedActionV2(
            _at(abi.encodePacked(type(ReservedActionV2).creationCode, abi.encode(IMarketV2(address(r.market)))))
        );
    }

    function _run(address feeRecipient, string memory sourceRevision) private returns (Release memory r) {
        _requireRevision(sourceRevision);
        r = addresses(feeRecipient);
        vm.startBroadcast();
        if (address(r.artwork).code.length == 0) new RepriseRenderer{salt: SALT}();
        if (address(r.renderer).code.length == 0) new ActionsRendererV2{salt: SALT}(address(r.artwork));
        if (address(r.market).code.length == 0) new MarketV2{salt: SALT}(address(r.renderer));
        if (address(r.delivery).code.length == 0) {
            new NFTDeliveryAction{salt: SALT}(IMarketV2(address(r.market)), NFT_FEE_BPS, feeRecipient);
        }
        if (address(r.bids).code.length == 0) {
            new NFTBidAction{salt: SALT}(IMarketV2(address(r.market)), NFT_FEE_BPS, feeRecipient);
        }
        if (address(r.reserved).code.length == 0) new ReservedActionV2{salt: SALT}(IMarketV2(address(r.market)));
        vm.stopBroadcast();
        require(address(r.market).code.length != 0 && address(r.renderer).code.length != 0, "missing core");
        require(address(r.delivery).code.length != 0 && address(r.bids).code.length != 0, "missing NFT modules");
        require(address(r.reserved).code.length != 0 && address(r.artwork).code.length != 0, "missing dependency");
        require(r.market.renderer() == address(r.renderer), "renderer binding");
        require(r.market.implementation().code.length != 0, "missing implementation");
        require(address(r.market.payoutRelay()).code.length != 0, "missing relay");
        _verifyBindings(r, feeRecipient);
        string memory manifest = _manifest(r, feeRecipient, sourceRevision);
        emit ReleaseManifest(block.chainid, address(r.market), sourceRevision, manifest);
        console.log(manifest);
    }

    function _verifyBindings(Release memory r, address feeRecipient) private view {
        require(r.market.supportsInterface(type(IMarketV2).interfaceId), "core interface");
        ActionAccountV2 implementation = ActionAccountV2(payable(r.market.implementation()));
        require(implementation.market() == address(r.market), "implementation Market binding");
        require(implementation.payoutRelay() == r.market.payoutRelay(), "implementation relay binding");
        require(implementation.implementation() == address(implementation), "implementation identity");
        require(address(r.renderer.artwork()) == address(r.artwork), "artwork renderer binding");
        require(address(r.delivery.market()) == address(r.market), "delivery Market binding");
        require(address(r.bids.market()) == address(r.market), "bid Market binding");
        require(address(r.reserved.market()) == address(r.market), "reservation Market binding");
        require(r.delivery.feeBps() == NFT_FEE_BPS && r.bids.feeBps() == NFT_FEE_BPS, "fee rate binding");
        require(
            r.delivery.feeRecipient() == feeRecipient && r.bids.feeRecipient() == feeRecipient, "fee recipient binding"
        );
        require(r.delivery.SCHEMA_ID() == keccak256("market.v2.nft-delivery.config.1"), "delivery schema");
        require(r.bids.SCHEMA_ID() == keccak256("market.v2.nft-bid.config.2"), "bid schema");
        require(r.reserved.SCHEMA_ID() == keccak256("market.v2.reserved-operation.config.1"), "reservation schema");
        require(r.delivery.supportsInterface(type(IActionModule).interfaceId), "delivery module interface");
        require(r.bids.supportsInterface(type(IActionModule).interfaceId), "bid module interface");
        require(r.reserved.supportsInterface(type(IActionModule).interfaceId), "reservation module interface");
        require(r.delivery.supportsInterface(type(IActionRoyaltyV2).interfaceId), "delivery royalty interface");
        require(r.bids.supportsInterface(type(IActionRoyaltyV2).interfaceId), "bid royalty interface");
        require(r.reserved.supportsInterface(type(IActionRoyaltyV2).interfaceId), "reservation royalty interface");
    }

    function _manifest(Release memory r, address feeRecipient, string memory sourceRevision)
        private
        view
        returns (string memory)
    {
        bytes memory data = abi.encodePacked(
            '{"version":"2.0.0","chainId":',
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
            feeRecipient.toHexString(),
            '","marketCodehash":"',
            uint256(address(r.market).codehash).toHexString(32),
            '","implementationCodehash":"',
            uint256(r.market.implementation().codehash).toHexString(32),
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
            r.artwork.VERSION(),
            '","accountInterfaceVersion":"2.0.0","moduleInterfaceVersion":"2.0.0",',
            '"coreInterfaceId":"',
            uint256(uint32(type(IMarketV2).interfaceId)).toHexString(4),
            '","moduleInterfaceId":"',
            uint256(uint32(type(IActionModule).interfaceId)).toHexString(4),
            '","royaltyInterfaceId":"',
            uint256(uint32(type(IActionRoyaltyV2).interfaceId)).toHexString(4),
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
            '"economicCore":["market","implementation","payoutRelay"],',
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
