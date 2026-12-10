// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Test} from "forge-std/Test.sol";
import {Market} from "../../contracts/Market.sol";
import {ActionAccount} from "../../contracts/ActionAccount.sol";
import {OfferAccount} from "../../contracts/OfferAccount.sol";
import {SeriesAccount} from "../../contracts/SeriesAccount.sol";
import {PayoutRelay} from "../../contracts/PayoutRelay.sol";
import {IMarket} from "../../contracts/IMarket.sol";
import {CreateSpec, ExecutionAccess, EthRecoveryMode} from "../../contracts/MarketTypes.sol";
import {StructuralMetadata} from "../../contracts/metadata/StructuralMetadata.sol";
import {ActionKernelDeployer} from "../../contracts/deployment/ActionKernelDeployer.sol";
import {OfferKernelDeployer} from "../../contracts/deployment/OfferKernelDeployer.sol";
import {SeriesKernelDeployer} from "../../contracts/deployment/SeriesKernelDeployer.sol";
import {KernelCodehashes} from "../../contracts/deployment/KernelCodehashes.sol";
import {MarketDeploy} from "./helpers/MarketDeploy.sol";
import {CoreProbe} from "./helpers/CoreFixtures.sol";

contract DeploymentTest is Test {
    address private metadata;
    address private actionDeployer;
    address private offerDeployer;
    address private seriesDeployer;

    function setUp() public {
        (actionDeployer, offerDeployer, seriesDeployer) = MarketDeploy.deployers();
        metadata = MarketDeploy.deployMetadata();
    }

    function testConstructionBindsFixedMetadataKernelsAndRelay() public {
        Market market = MarketDeploy.deploy(address(0), metadata, actionDeployer, offerDeployer, seriesDeployer);
        assertEq(metadata.codehash, KernelCodehashes.METADATA);
        assertEq(actionDeployer.codehash, KernelCodehashes.ACTION);
        assertEq(offerDeployer.codehash, KernelCodehashes.OFFER);
        assertEq(seriesDeployer.codehash, KernelCodehashes.SERIES);
        _assertBoundGraph(market);
        assertEq(vm.getNonce(address(market)), 2, "only the relay uses Market CREATE during construction");

        // Exercise the actual external metadata helper through a genuine active position.
        CoreProbe module = new CoreProbe(IMarket(address(market)));
        CoreProbe.Config memory config;
        CreateSpec memory spec = CreateSpec({
            module: address(module),
            deadline: 0,
            executionAccess: ExecutionAccess.OwnerOnly,
            holderMayCancel: true,
            ethRecoveryMode: EthRecoveryMode.HolderAtClose,
            fixedEthRecoveryBeneficiary: address(0),
            config: abi.encode(config)
        });
        address expectedAccount = vm.computeCreateAddress(address(market), 2);
        ActionAccount account = market.create(spec, makeAddr("deployment holder"));
        assertEq(address(account), expectedAccount);
        string memory rendered = market.uri(account.tokenId());
        assertTrue(bytes(rendered).length != 0);
        assertEq(rendered, StructuralMetadata(metadata).tokenURI(address(market), account.tokenId()));
        assertEq(rendered, market.defaultURI(account.tokenId()));
    }

    function testConstructionRejectsMissingAndWrongMetadataRuntime() public {
        vm.expectRevert(Market.InvalidStructuralMetadata.selector);
        new Market(address(0), address(0), actionDeployer, offerDeployer, seriesDeployer);
        address empty = makeAddr("metadata without code");
        vm.expectRevert(Market.InvalidStructuralMetadata.selector);
        new Market(address(0), empty, actionDeployer, offerDeployer, seriesDeployer);
        PayoutRelay otherCode = new PayoutRelay();
        vm.expectRevert(Market.InvalidStructuralMetadata.selector);
        new Market(address(0), address(otherCode), actionDeployer, offerDeployer, seriesDeployer);
    }

    function testConstructionRejectsMissingOrWrongFactoryInEverySlot() public {
        vm.expectRevert(Market.InvalidKernelDeployer.selector);
        new Market(address(0), metadata, address(0), offerDeployer, seriesDeployer);
        vm.expectRevert(Market.InvalidKernelDeployer.selector);
        new Market(address(0), metadata, actionDeployer, address(0), seriesDeployer);
        vm.expectRevert(Market.InvalidKernelDeployer.selector);
        new Market(address(0), metadata, actionDeployer, offerDeployer, address(0));

        vm.expectRevert(Market.InvalidKernelDeployer.selector);
        new Market(address(0), metadata, offerDeployer, offerDeployer, seriesDeployer);
        vm.expectRevert(Market.InvalidKernelDeployer.selector);
        new Market(address(0), metadata, actionDeployer, seriesDeployer, seriesDeployer);
        vm.expectRevert(Market.InvalidKernelDeployer.selector);
        new Market(address(0), metadata, actionDeployer, offerDeployer, actionDeployer);
    }

    function testPriorSharedFactoryUseDoesNotChangeKernelAddressDerivation() public {
        PayoutRelay priorRelay = new PayoutRelay();
        address priorCaller = makeAddr("earlier factory caller");
        vm.startPrank(priorCaller);
        address priorAction = ActionKernelDeployer(actionDeployer).deploy(priorRelay);
        address priorOffer = OfferKernelDeployer(offerDeployer).deploy(priorRelay);
        address priorSeries = SeriesKernelDeployer(seriesDeployer).deploy(priorRelay);
        vm.stopPrank();
        assertEq(ActionAccount(payable(priorAction)).market(), priorCaller);
        assertEq(OfferAccount(payable(priorOffer)).market(), priorCaller);
        assertEq(SeriesAccount(payable(priorSeries)).market(), priorCaller);
        assertEq(vm.getNonce(actionDeployer), 2);
        assertEq(vm.getNonce(offerDeployer), 2);
        assertEq(vm.getNonce(seriesDeployer), 2);

        Market market = MarketDeploy.deploy(address(0), metadata, actionDeployer, offerDeployer, seriesDeployer);
        _assertBoundGraph(market);
        assertNotEq(market.implementation(), priorAction);
        assertNotEq(market.offerImplementation(), priorOffer);
        assertNotEq(market.seriesImplementation(), priorSeries);
        assertNotEq(address(market.payoutRelay()), address(priorRelay));
        assertEq(vm.getNonce(actionDeployer), 3);
        assertEq(vm.getNonce(offerDeployer), 3);
        assertEq(vm.getNonce(seriesDeployer), 3);
        // Existing factory products retain their original binding after another Market is built.
        assertEq(ActionAccount(payable(priorAction)).market(), priorCaller);
        assertEq(address(ActionAccount(payable(priorAction)).payoutRelay()), address(priorRelay));
    }

    function _assertBoundGraph(Market market) private view {
        address relay = address(market.payoutRelay());
        assertEq(address(market.structuralMetadata()), metadata);
        assertEq(market.renderer(), address(0));
        assertEq(relay, vm.computeCreateAddress(address(market), 1));
        assertEq(relay.codehash, keccak256(type(PayoutRelay).runtimeCode));
        ActionAccount action = ActionAccount(payable(market.implementation()));
        OfferAccount offer = OfferAccount(payable(market.offerImplementation()));
        SeriesAccount series = SeriesAccount(payable(market.seriesImplementation()));
        assertEq(action.market(), address(market));
        assertEq(offer.market(), address(market));
        assertEq(series.market(), address(market));
        assertEq(address(action.payoutRelay()), relay);
        assertEq(address(offer.payoutRelay()), relay);
        assertEq(address(series.payoutRelay()), relay);
        assertEq(action.implementation(), address(action));
        assertEq(offer.implementation(), address(offer));
        assertEq(series.implementation(), address(series));
        assertEq(address(action), _kernelAddress(actionDeployer, market, relay, type(ActionAccount).creationCode));
        assertEq(address(offer), _kernelAddress(offerDeployer, market, relay, type(OfferAccount).creationCode));
        assertEq(address(series), _kernelAddress(seriesDeployer, market, relay, type(SeriesAccount).creationCode));
        assertNotEq(address(action), address(offer));
        assertNotEq(address(action), address(series));
        assertNotEq(address(offer), address(series));
    }

    function _kernelAddress(address factory, Market market, address relay, bytes memory creationCode)
        private
        pure
        returns (address)
    {
        bytes32 salt = keccak256(abi.encode(address(market), relay));
        bytes32 initHash = keccak256(abi.encodePacked(creationCode, abi.encode(address(market), relay)));
        return address(uint160(uint256(keccak256(abi.encodePacked(bytes1(0xff), factory, salt, initHash)))));
    }
}
