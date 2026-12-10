// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Script, console} from "forge-std/Script.sol";
import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";
import {Market} from "../../contracts/Market.sol";
import {StructuralMetadata} from "../../contracts/metadata/StructuralMetadata.sol";
import {ActionKernelDeployer} from "../../contracts/deployment/ActionKernelDeployer.sol";
import {OfferKernelDeployer} from "../../contracts/deployment/OfferKernelDeployer.sol";
import {SeriesKernelDeployer} from "../../contracts/deployment/SeriesKernelDeployer.sol";
import {KernelCodehashes} from "../../contracts/deployment/KernelCodehashes.sol";
import {SeriesAccount} from "../../contracts/SeriesAccount.sol";
import {ISeriesMarket} from "../../contracts/ISeriesMarket.sol";
import {ISeriesModule} from "../../contracts/ISeriesModule.sol";
import {ReservedMintSeries} from "../../contracts/series/ReservedMintSeries.sol";
import {ReusableLicenseSeries} from "../../contracts/series/ReusableLicenseSeries.sol";
import {ProfiledAction} from "../../contracts/execution/ProfiledAction.sol";
import {SharedActionExecutor} from "../../contracts/execution/SharedActionExecutor.sol";
import {IERC1155} from "@openzeppelin/contracts/token/ERC1155/IERC1155.sol";
import {IMarket} from "../../contracts/IMarket.sol";
import {ActionAccount} from "../../contracts/ActionAccount.sol";
import {OfferAccount} from "../../contracts/OfferAccount.sol";
import {IOfferMarket} from "../../contracts/IOfferMarket.sol";
import {IOfferModule} from "../../contracts/IOfferModule.sol";
import {IMarketPublic} from "../../contracts/interfaces/IMarketPublic.sol";
import {IActionModule, IActionRoyalty} from "../../contracts/IActionModule.sol";
import {NFTDeliveryAction} from "../../contracts/actions/NFTDeliveryAction.sol";
import {NFTBidOffer} from "../../contracts/offers/NFTBidOffer.sol";
import {NFTFeeRights} from "../../contracts/actions/NFTFeeRights.sol";
import {INFTFeePolicy} from "../../contracts/interfaces/INFTFeePolicy.sol";
import {ExecutionAccess, EthRecoveryMode, AccountPhase} from "../../contracts/MarketTypes.sol";
import {ReservedAction} from "../../contracts/actions/ReservedAction.sol";
import {ActionsRenderer} from "../../contracts/metadata/ActionsRenderer.sol";
import {RepriseRenderer} from "../../periphery/RepriseRenderer.sol";

/// @notice Canonical immutable code and bindings, with two native rights controlling NFT
/// income and the bounded default fee for future activations. run() reads explicit public
/// configuration: MARKET_INCOME_OWNER, MARKET_RATE_OWNER and MARKET_SOURCE_REVISION.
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
        StructuralMetadata structuralMetadata;
        ActionKernelDeployer actionKernelDeployer;
        OfferKernelDeployer offerKernelDeployer;
        SeriesKernelDeployer seriesKernelDeployer;
        Market market;
        NFTFeeRights feeRights;
        NFTDeliveryAction delivery;
        NFTBidOffer bids;
        ReservedAction reserved;
        ReservedMintSeries mintSeriesModule;
        ReusableLicenseSeries licenseSeriesModule;
        ProfiledAction profiledAction;
        uint64 feeRightsInitializationNonce;
        bool initializedFeeRights;
    }

    event ReleaseManifest(uint256 indexed chainId, address indexed market, string sourceRevision, string manifest);

    function run() external returns (Release memory) {
        return _run(
            vm.envAddress("MARKET_INCOME_OWNER"),
            vm.envAddress("MARKET_RATE_OWNER"),
            vm.envString("MARKET_SOURCE_REVISION")
        );
    }

    /// @notice Explicit arguments are useful for a reproducible dry run before publication.
    function run(address incomeOwner, address rateOwner, string calldata sourceRevision)
        external
        returns (Release memory)
    {
        return _run(incomeOwner, rateOwner, sourceRevision);
    }

    /// @notice Predict the CREATE2 components. The permission accounts use Market's
    /// creation nonce and are read after initialization; this view does not predict them.
    function addresses(address incomeOwner, address rateOwner) public pure returns (Release memory r) {
        require(incomeOwner != address(0) && rateOwner != address(0), "zero permission owner");
        r.structuralMetadata = StructuralMetadata(_at(type(StructuralMetadata).creationCode));
        r.artwork = RepriseRenderer(_at(type(RepriseRenderer).creationCode));
        r.renderer =
            ActionsRenderer(_at(abi.encodePacked(type(ActionsRenderer).creationCode, abi.encode(address(r.artwork)))));
        r.actionKernelDeployer = ActionKernelDeployer(_at(type(ActionKernelDeployer).creationCode));
        r.offerKernelDeployer = OfferKernelDeployer(_at(type(OfferKernelDeployer).creationCode));
        r.seriesKernelDeployer = SeriesKernelDeployer(_at(type(SeriesKernelDeployer).creationCode));
        r.market = Market(
            _at(
                abi.encodePacked(
                    type(Market).creationCode,
                    abi.encode(
                        address(r.renderer),
                        address(r.structuralMetadata),
                        address(r.actionKernelDeployer),
                        address(r.offerKernelDeployer),
                        address(r.seriesKernelDeployer)
                    )
                )
            )
        );
        r.feeRights = NFTFeeRights(
            _at(
                abi.encodePacked(
                    type(NFTFeeRights).creationCode,
                    abi.encode(IMarket(address(r.market)), NFT_FEE_BPS, incomeOwner, rateOwner)
                )
            )
        );
        r.delivery = NFTDeliveryAction(
            _at(
                abi.encodePacked(
                    type(NFTDeliveryAction).creationCode,
                    abi.encode(IMarket(address(r.market)), INFTFeePolicy(address(r.feeRights)))
                )
            )
        );
        r.bids = NFTBidOffer(
            _at(
                abi.encodePacked(
                    type(NFTBidOffer).creationCode,
                    abi.encode(IOfferMarket(address(r.market)), INFTFeePolicy(address(r.feeRights)))
                )
            )
        );
        r.reserved = ReservedAction(
            _at(abi.encodePacked(type(ReservedAction).creationCode, abi.encode(IMarket(address(r.market)))))
        );
        r.mintSeriesModule = ReservedMintSeries(
            _at(abi.encodePacked(type(ReservedMintSeries).creationCode, abi.encode(ISeriesMarket(address(r.market)))))
        );
        r.licenseSeriesModule = ReusableLicenseSeries(
            _at(
                abi.encodePacked(type(ReusableLicenseSeries).creationCode, abi.encode(ISeriesMarket(address(r.market))))
            )
        );
        r.profiledAction = ProfiledAction(
            _at(abi.encodePacked(type(ProfiledAction).creationCode, abi.encode(IMarket(address(r.market)))))
        );
    }

    function _run(address incomeOwner, address rateOwner, string memory sourceRevision)
        private
        returns (Release memory r)
    {
        _requireRevision(sourceRevision);
        r = addresses(incomeOwner, rateOwner);
        vm.startBroadcast();
        if (address(r.structuralMetadata).code.length == 0) new StructuralMetadata{salt: SALT}();
        if (address(r.artwork).code.length == 0) new RepriseRenderer{salt: SALT}();
        if (address(r.renderer).code.length == 0) new ActionsRenderer{salt: SALT}(address(r.artwork));
        if (address(r.actionKernelDeployer).code.length == 0) new ActionKernelDeployer{salt: SALT}();
        if (address(r.offerKernelDeployer).code.length == 0) new OfferKernelDeployer{salt: SALT}();
        if (address(r.seriesKernelDeployer).code.length == 0) new SeriesKernelDeployer{salt: SALT}();
        if (address(r.market).code.length == 0) {
            new Market{salt: SALT}(
                address(r.renderer),
                address(r.structuralMetadata),
                address(r.actionKernelDeployer),
                address(r.offerKernelDeployer),
                address(r.seriesKernelDeployer)
            );
        }
        if (address(r.feeRights).code.length == 0) {
            new NFTFeeRights{salt: SALT}(IMarket(address(r.market)), NFT_FEE_BPS, incomeOwner, rateOwner);
        }
        if (!r.feeRights.initialized()) {
            r.feeRightsInitializationNonce = vm.getNonce(address(r.market));
            r.feeRights.initialize();
            r.initializedFeeRights = true;
        }
        if (address(r.delivery).code.length == 0) {
            new NFTDeliveryAction{salt: SALT}(IMarket(address(r.market)), INFTFeePolicy(address(r.feeRights)));
        }
        if (address(r.bids).code.length == 0) {
            new NFTBidOffer{salt: SALT}(IOfferMarket(address(r.market)), INFTFeePolicy(address(r.feeRights)));
        }
        if (address(r.reserved).code.length == 0) new ReservedAction{salt: SALT}(IMarket(address(r.market)));
        if (address(r.mintSeriesModule).code.length == 0) {
            new ReservedMintSeries{salt: SALT}(ISeriesMarket(address(r.market)));
        }
        if (address(r.licenseSeriesModule).code.length == 0) {
            new ReusableLicenseSeries{salt: SALT}(ISeriesMarket(address(r.market)));
        }
        if (address(r.profiledAction).code.length == 0) new ProfiledAction{salt: SALT}(IMarket(address(r.market)));
        vm.stopBroadcast();
        require(address(r.market).code.length != 0 && address(r.renderer).code.length != 0, "missing core");
        require(address(r.delivery).code.length != 0 && address(r.bids).code.length != 0, "missing NFT modules");
        require(address(r.reserved).code.length != 0 && address(r.artwork).code.length != 0, "missing dependency");
        require(r.market.renderer() == address(r.renderer), "renderer binding");
        require(r.market.implementation().code.length != 0, "missing implementation");
        require(r.market.offerImplementation().code.length != 0, "missing offer implementation");
        require(r.market.seriesImplementation().code.length != 0, "missing series implementation");
        require(address(r.market.structuralMetadata()).code.length != 0, "missing structural metadata");
        require(address(r.market.payoutRelay()).code.length != 0, "missing relay");
        _verifyBindings(r, incomeOwner, rateOwner);
        string memory manifest = _manifest(r, sourceRevision);
        emit ReleaseManifest(block.chainid, address(r.market), sourceRevision, manifest);
        console.log(manifest);
    }

    function _verifyBindings(Release memory r, address incomeOwner, address rateOwner) private view {
        require(keccak256(bytes(r.market.VERSION())) == keccak256("1.0.0"), "core version");
        require(r.market.supportsInterface(type(IMarket).interfaceId), "core interface");
        require(r.market.supportsInterface(type(IMarketPublic).interfaceId), "public core interface");
        require(r.market.supportsInterface(type(ISeriesMarket).interfaceId), "series core interface");
        require(r.market.supportsInterface(type(IERC1155).interfaceId), "ERC1155 collection interface");
        require(address(r.actionKernelDeployer).codehash == KernelCodehashes.ACTION, "action deployer codehash");
        require(address(r.offerKernelDeployer).codehash == KernelCodehashes.OFFER, "offer deployer codehash");
        require(address(r.seriesKernelDeployer).codehash == KernelCodehashes.SERIES, "series deployer codehash");
        require(address(r.market.payoutRelay()) == vm.computeCreateAddress(address(r.market), 1), "relay derivation");
        require(address(r.market.structuralMetadata()) == address(r.structuralMetadata), "metadata binding");
        require(address(r.structuralMetadata).codehash == KernelCodehashes.METADATA, "metadata helper codehash");
        require(
            r.market.implementation()
                == _kernelAt(type(ActionAccount).creationCode, address(r.actionKernelDeployer), r),
            "action kernel derivation"
        );
        require(
            r.market.offerImplementation()
                == _kernelAt(type(OfferAccount).creationCode, address(r.offerKernelDeployer), r),
            "offer kernel derivation"
        );
        require(
            r.market.seriesImplementation()
                == _kernelAt(type(SeriesAccount).creationCode, address(r.seriesKernelDeployer), r),
            "series kernel derivation"
        );
        ActionAccount implementation = ActionAccount(payable(r.market.implementation()));
        require(implementation.market() == address(r.market), "implementation Market binding");
        require(implementation.payoutRelay() == r.market.payoutRelay(), "implementation relay binding");
        require(implementation.implementation() == address(implementation), "implementation identity");
        OfferAccount offerImplementation = OfferAccount(payable(r.market.offerImplementation()));
        require(offerImplementation.market() == address(r.market), "offer implementation Market binding");
        require(address(offerImplementation.payoutRelay()) == address(r.market.payoutRelay()), "offer relay binding");
        require(offerImplementation.implementation() == address(offerImplementation), "offer implementation identity");
        SeriesAccount seriesImplementation = SeriesAccount(payable(r.market.seriesImplementation()));
        require(seriesImplementation.market() == address(r.market), "series implementation Market binding");
        require(seriesImplementation.payoutRelay() == r.market.payoutRelay(), "series relay binding");
        require(
            seriesImplementation.implementation() == address(seriesImplementation), "series implementation identity"
        );
        require(address(r.mintSeriesModule.market()) == address(r.market), "mint series Market binding");
        require(address(r.licenseSeriesModule.market()) == address(r.market), "license series Market binding");
        require(address(r.profiledAction.market()) == address(r.market), "profiled action Market binding");
        SharedActionExecutor executor = r.profiledAction.sharedExecutor();
        require(
            address(executor.market()) == address(r.market) && executor.module() == address(r.profiledAction),
            "shared executor binding"
        );
        require(
            address(executor) == vm.computeCreateAddress(address(r.profiledAction), 1), "shared executor derivation"
        );
        require(r.mintSeriesModule.supportsInterface(type(ISeriesModule).interfaceId), "mint series module interface");
        require(
            r.licenseSeriesModule.supportsInterface(type(ISeriesModule).interfaceId), "license series module interface"
        );
        require(r.profiledAction.supportsInterface(type(IActionModule).interfaceId), "profiled action module interface");
        require(address(r.renderer.artwork()) == address(r.artwork), "artwork renderer binding");
        require(address(r.delivery.market()) == address(r.market), "delivery Market binding");
        require(address(r.bids.market()) == address(r.market), "bid Market binding");
        require(address(r.reserved.market()) == address(r.market), "reservation Market binding");
        require(address(r.feeRights.market()) == address(r.market) && r.feeRights.initialized(), "fee rights binding");
        require(r.feeRights.initialIncomeOwner() == incomeOwner, "initial income owner");
        require(r.feeRights.initialRateOwner() == rateOwner, "initial rate owner");
        require(r.feeRights.MAX_FEE_BPS() == NFT_FEE_BPS, "fee ceiling");
        (uint16 rate, address feeRecipient) = r.feeRights.currentFee();
        require(feeRecipient == r.feeRights.incomeAccount() && rate <= NFT_FEE_BPS, "fee terms");
        require(r.delivery.feeBps() == rate && r.bids.feeBps() == rate, "fee rate binding");
        require(
            address(r.delivery.feePolicy()) == address(r.feeRights)
                && address(r.bids.feePolicy()) == address(r.feeRights),
            "fee policy binding"
        );
        require(
            r.delivery.feeRecipient() == feeRecipient && r.bids.feeRecipient() == feeRecipient, "fee recipient binding"
        );
        _verifyRight(r, r.feeRights.incomeAccount(), NFTFeeRights.Role.Income);
        _verifyRight(r, r.feeRights.rateAccount(), NFTFeeRights.Role.Rate);
        if (r.initializedFeeRights) {
            require(rate == NFT_FEE_BPS, "initial rate");
            require(r.market.ownerOf(uint256(uint160(feeRecipient))) == incomeOwner, "initial income NFT owner");
            require(
                r.market.ownerOf(uint256(uint160(r.feeRights.rateAccount()))) == rateOwner, "initial rate NFT owner"
            );
            require(
                feeRecipient == vm.computeCreateAddress(address(r.market), r.feeRightsInitializationNonce)
                    && r.feeRights.rateAccount()
                        == vm.computeCreateAddress(address(r.market), uint256(r.feeRightsInitializationNonce) + 1),
                "permission account derivation"
            );
        }
        require(r.delivery.SCHEMA_ID() == keccak256("market.nft-delivery.config.fee-terms.1"), "delivery schema");
        require(r.bids.SCHEMA_ID() == keccak256("market.nft-bid-offer.config.fee-terms.1"), "bid schema");
        require(r.reserved.SCHEMA_ID() == keccak256("market.reserved-operation.config.1"), "reservation schema");
        require(r.feeRights.SCHEMA_ID() == keccak256("market.nft-fee-rights.config.1"), "fee rights schema");
        require(r.delivery.supportsInterface(type(IActionModule).interfaceId), "delivery module interface");
        require(r.bids.supportsInterface(type(IOfferModule).interfaceId), "bid module interface");
        require(r.reserved.supportsInterface(type(IActionModule).interfaceId), "reservation module interface");
        require(r.delivery.supportsInterface(type(IActionRoyalty).interfaceId), "delivery royalty interface");
        require(r.reserved.supportsInterface(type(IActionRoyalty).interfaceId), "reservation royalty interface");
        require(r.feeRights.supportsInterface(type(IActionModule).interfaceId), "fee rights module interface");
        require(r.feeRights.supportsInterface(type(INFTFeePolicy).interfaceId), "fee policy interface");
    }

    function _verifyRight(Release memory r, address account, NFTFeeRights.Role role) private view {
        require(r.market.isAccount(account) && !r.market.isOffer(account), "permission provenance");
        ActionAccount a = ActionAccount(payable(account));
        require(a.issuer() == address(r.feeRights) && a.module() == address(r.feeRights), "permission module");
        require(a.moduleCodehash() == address(r.feeRights).codehash, "permission module hash");
        require(a.market() == address(r.market) && a.implementation() == r.market.implementation(), "permission core");
        require(a.isActive() && a.phase() == AccountPhase.Idle && a.controller() != address(0), "permission state");
        require(a.deadline() == 0 && !a.holderMayCancel(), "permission persistence");
        require(a.executionAccess() == ExecutionAccess.OwnerOnly, "permission access");
        require(
            a.ethRecoveryMode() == EthRecoveryMode.HolderAtClose && a.fixedEthRecoveryBeneficiary() == address(0),
            "permission recovery"
        );
        require(keccak256(a.config()) == keccak256(abi.encode(role)), "permission config");
        require(
            keccak256(a.activationTerms()) == keccak256(abi.encode(role, NFT_FEE_BPS)), "permission activation terms"
        );
    }

    function _kernelAt(bytes memory creationCode, address deployer, Release memory r) private view returns (address) {
        address relay = address(r.market.payoutRelay());
        bytes32 salt = keccak256(abi.encode(address(r.market), relay));
        bytes32 initCodeHash = keccak256(abi.encodePacked(creationCode, abi.encode(address(r.market), relay)));
        return vm.computeCreate2Address(salt, initCodeHash, deployer);
    }

    function _manifest(Release memory r, string memory sourceRevision) private view returns (string memory) {
        address feeRecipient = r.feeRights.incomeAccount();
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
            '","actionKernelDeployer":"',
            address(r.actionKernelDeployer).toHexString(),
            '","offerKernelDeployer":"',
            address(r.offerKernelDeployer).toHexString(),
            '","seriesKernelDeployer":"',
            address(r.seriesKernelDeployer).toHexString(),
            '","seriesImplementation":"',
            r.market.seriesImplementation().toHexString(),
            '","structuralMetadata":"',
            address(r.market.structuralMetadata()).toHexString()
        );
        data = abi.encodePacked(
            data,
            '","mintSeriesModule":"',
            address(r.mintSeriesModule).toHexString(),
            '","licenseSeriesModule":"',
            address(r.licenseSeriesModule).toHexString(),
            '","profiledAction":"',
            address(r.profiledAction).toHexString(),
            '","sharedExecutor":"',
            address(r.profiledAction.sharedExecutor()).toHexString(),
            '","collectionStandard":"ERC1155","kernelDeploymentScheme":"CREATE2","kernelDeploymentSalt":"',
            uint256(keccak256(abi.encode(address(r.market), address(r.market.payoutRelay())))).toHexString(32)
        );
        data = abi.encodePacked(
            data,
            '","actionKernelDeployerCodehash":"',
            uint256(address(r.actionKernelDeployer).codehash).toHexString(32),
            '","offerKernelDeployerCodehash":"',
            uint256(address(r.offerKernelDeployer).codehash).toHexString(32),
            '","seriesKernelDeployerCodehash":"',
            uint256(address(r.seriesKernelDeployer).codehash).toHexString(32),
            '","seriesImplementationCodehash":"',
            uint256(r.market.seriesImplementation().codehash).toHexString(32),
            '","structuralMetadataCodehash":"',
            uint256(address(r.market.structuralMetadata()).codehash).toHexString(32)
        );
        data = abi.encodePacked(
            data,
            '","mintSeriesModuleCodehash":"',
            uint256(address(r.mintSeriesModule).codehash).toHexString(32),
            '","licenseSeriesModuleCodehash":"',
            uint256(address(r.licenseSeriesModule).codehash).toHexString(32),
            '","profiledActionCodehash":"',
            uint256(address(r.profiledAction).codehash).toHexString(32),
            '","sharedExecutorCodehash":"',
            uint256(address(r.profiledAction.sharedExecutor()).codehash).toHexString(32)
        );
        data = abi.encodePacked(
            data,
            '","delivery":"',
            address(r.delivery).toHexString(),
            '","bid":"',
            address(r.bids).toHexString(),
            '","reserved":"',
            address(r.reserved).toHexString(),
            '","feeRights":"',
            address(r.feeRights).toHexString(),
            '","incomeAccount":"',
            feeRecipient.toHexString(),
            '","rateAccount":"',
            r.feeRights.rateAccount().toHexString()
        );
        data = abi.encodePacked(
            data,
            '","initialIncomeOwner":"',
            r.feeRights.initialIncomeOwner().toHexString(),
            '","initialRateOwner":"',
            r.feeRights.initialRateOwner().toHexString(),
            '","incomeOwner":"',
            r.market.ownerOf(uint256(uint160(feeRecipient))).toHexString(),
            '","rateOwner":"',
            r.market.ownerOf(uint256(uint160(r.feeRights.rateAccount()))).toHexString()
        );
        data = abi.encodePacked(
            data,
            '","feeRightsInitializedThisRun":',
            r.initializedFeeRights ? "true" : "false",
            ',"feeRightsInitializationNonce":',
            uint256(r.feeRightsInitializationNonce).toString(),
            ',"initialNFTFeeBps":100,"maxNFTFeeBps":100,"nftFeeBps":',
            uint256(r.feeRights.feeBps()).toString(),
            ',"feeRecipient":"',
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
            uint256(address(r.market.payoutRelay()).codehash).toHexString(32)
        );
        data = abi.encodePacked(
            data,
            '","deliveryCodehash":"',
            uint256(address(r.delivery).codehash).toHexString(32),
            '","bidCodehash":"',
            uint256(address(r.bids).codehash).toHexString(32),
            '","reservedCodehash":"',
            uint256(address(r.reserved).codehash).toHexString(32),
            '","feeRightsCodehash":"',
            uint256(address(r.feeRights).codehash).toHexString(32)
        );
        data = abi.encodePacked(
            data,
            '","incomeAccountCodehash":"',
            uint256(feeRecipient.codehash).toHexString(32),
            '","rateAccountCodehash":"',
            uint256(r.feeRights.rateAccount().codehash).toHexString(32),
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
            uint256(r.reserved.SCHEMA_ID()).toHexString(32),
            '","feeRightsSchema":"',
            uint256(r.feeRights.SCHEMA_ID()).toHexString(32),
            '","feePolicyInterfaceId":"',
            uint256(uint32(type(INFTFeePolicy).interfaceId)).toHexString(4)
        );
        data = abi.encodePacked(
            data,
            '","bindingReadback":"passed",',
            '"sourceVerificationStatus":"not-submitted","sourceVerificationReferences":[],',
            '"sourceReference":"https://github.com/ripe0x/market/tree/',
            sourceRevision,
            '","mutableDeploymentDependencies":[],',
            '"feePolicyMutableState":{"field":"feeBps","authority":"rateAccount holder",',
            '"maximumBps":100,"scope":"new activations only"},',
            '"dependencyScope":"Deployed code and dependency addresses are fixed. ',
            "The rate right controls a bounded future default; existing accounts retain accepted fee terms. ",
            "NFT implementations, NFT royalty policies and reservation targets can change independently; ",
            'module runtime hashes do not freeze those systems.",',
            '"economicCore":["market","implementation","offerImplementation","seriesImplementation","payoutRelay"],',
            '"firstPartyModules":["feeRights","delivery","bid","reserved","mintSeriesModule","licenseSeriesModule","profiledAction"],',
            '"nativePermissions":["incomeAccount","rateAccount"],',
            '"presentation":["renderer","artworkRenderer"],',
            '"readHelpers":["structuralMetadata"],"executionHelpers":["sharedExecutor"],',
            '"deploymentHelpers":["actionKernelDeployer","offerKernelDeployer","seriesKernelDeployer"],"optionalPeriphery":[]}'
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
