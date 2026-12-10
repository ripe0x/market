// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {MarketDeploy} from "./helpers/MarketDeploy.sol";

import {StaticFeePolicy} from "./helpers/StaticFeePolicy.sol";

import {Test} from "forge-std/Test.sol";
import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {Base64} from "@openzeppelin/contracts/utils/Base64.sol";
import {Bytes} from "@openzeppelin/contracts/utils/Bytes.sol";
import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";
import {NFTDeliveryAction} from "../../contracts/actions/NFTDeliveryAction.sol";
import {RepriseRenderer} from "../../periphery/RepriseRenderer.sol";
import {ActionsRenderer} from "../../contracts/metadata/ActionsRenderer.sol";
import {ScoreRenderer} from "../../scores/ScoreRenderer.sol";
import {ActionAccount} from "../../contracts/ActionAccount.sol";
import {IActionRenderer} from "../../contracts/IActionModule.sol";
import {IMarket} from "../../contracts/IMarket.sol";
import {Market} from "../../contracts/Market.sol";
import {CreateSpec, AccountState, ExecutionAccess, EthRecoveryMode} from "../../contracts/MarketTypes.sol";

contract MetadataNFT is ERC721 {
    constructor() ERC721("Metadata fixture", "META") {}

    function mint(address owner, uint256 id) external {
        _mint(owner, id);
    }
}

/// @dev Exercises the production Market metadata path with real account creation and NFT delivery.
contract RepriseMetadataTest is Test {
    using Strings for address;
    using Strings for uint256;

    string private constant ACTIVE_DESCRIPTION =
        "A transferable Market action with committed onchain execution rules. Execution is subject to its current state, module, and target conditions.";
    string private constant COMPLETED_DESCRIPTION =
        "A transferable historical receipt of a completed Market action. Receipt ownership grants no live execution authority, previously allocated credits, or frozen recovery rights.";
    string private constant EXPIRED_DESCRIPTION =
        "An expired Market action awaiting finalization. It cannot be executed or transferred. Finalization burns the ownership token.";

    RepriseRenderer private artwork;
    ScoreRenderer private score;
    ActionsRenderer private renderer;
    ActionsRenderer private scoreRenderer;
    Market private market;
    NFTDeliveryAction private delivery;
    MetadataNFT private nft;
    address private issuer;
    address private holder;
    address private recipient;

    function setUp() public {
        vm.warp(1_000_000);
        issuer = makeAddr("Reprise issuer");
        holder = makeAddr("Reprise holder");
        recipient = makeAddr("Reprise recipient");
        artwork = new RepriseRenderer();
        score = new ScoreRenderer();
        renderer = new ActionsRenderer(address(artwork));
        scoreRenderer = new ActionsRenderer(address(score));
        market = MarketDeploy.deploy(address(renderer));
        delivery = new NFTDeliveryAction(
            IMarket(address(market)), new StaticFeePolicy(100, makeAddr("Reprise fee recipient"))
        );
        nft = new MetadataNFT();
        vm.prank(issuer);
        nft.setApprovalForAll(address(delivery), true);
    }

    function testArtworkBindingRejectsMissingCodeAndSupportsBothRenderers() public {
        assertEq(address(renderer.artwork()), address(artwork));
        assertEq(address(scoreRenderer.artwork()), address(score));
        assertEq(market.renderer(), address(renderer));
        assertEq(artwork.VERSION(), "reprise-neutral-solidity-v1");
        vm.expectRevert(ActionsRenderer.InvalidArtworkRenderer.selector);
        new ActionsRenderer(address(0));
        vm.expectRevert(ActionsRenderer.InvalidArtworkRenderer.selector);
        new ActionsRenderer(issuer);
    }

    /// Both adapters read the identical real account. Every JSON byte outside the image stays
    /// the same while Reprise remains the SVG of that account through each lifecycle change.
    function testOnlyImageChangesThroughCreationTransferCompletionAndReceiptTransfer() public {
        ActionAccount account = _create(1, uint64(block.timestamp + 1 days));
        uint256 id = account.tokenId();
        string memory expectedSvg = artwork.svg(address(account));
        string memory active = _assertMetadata(account, "active", ACTIVE_DESCRIPTION, expectedSvg);
        assertEq(nft.ownerOf(1), address(account));
        assertEq(market.ownerOf(id), issuer);
        assertEq(account.controller(), issuer);

        vm.prank(issuer);
        market.safeTransferFrom(issuer, holder, id, 1, "");
        assertEq(market.ownerOf(id), holder);
        assertEq(account.controller(), holder);
        assertEq(
            _assertMetadata(account, "active", ACTIVE_DESCRIPTION, expectedSvg), active, "transfer preserves metadata"
        );

        vm.prank(holder);
        account.execute(abi.encode(recipient));
        assertEq(nft.ownerOf(1), recipient);
        assertEq(uint256(account.state()), uint256(AccountState.Completed));
        assertEq(market.ownerOf(id), holder);
        assertEq(account.controller(), address(0));
        string memory completed = _assertMetadata(account, "completed", COMPLETED_DESCRIPTION, expectedSvg);
        assertNotEq(completed, active, "completion changes the receipt description");

        vm.prank(holder);
        market.safeTransferFrom(holder, recipient, id, 1, "");
        assertEq(market.ownerOf(id), recipient);
        assertEq(
            _assertMetadata(account, "completed", COMPLETED_DESCRIPTION, expectedSvg),
            completed,
            "receipt transfer preserves metadata"
        );

        vm.warp(1_000_000 + 2 days);
        assertEq(
            _assertMetadata(account, "completed", COMPLETED_DESCRIPTION, expectedSvg),
            completed,
            "completion survives the deadline"
        );
    }

    function testExpiryUpdatesLifecycleTextAndLeavesAddressArtworkIntact() public {
        ActionAccount account = _create(2, uint64(block.timestamp + 1 hours));
        string memory expectedSvg = artwork.svg(address(account));
        _assertMetadata(account, "active", ACTIVE_DESCRIPTION, expectedSvg);
        vm.warp(1_000_000 + 1 hours);
        _assertMetadata(account, "expired", EXPIRED_DESCRIPTION, expectedSvg);
        assertEq(uint256(account.state()), uint256(AccountState.Active), "expiry precedes finalization");
        assertEq(account.controller(), address(0));
        uint256 id = account.tokenId();
        account.finalizeExpiry();
        vm.expectRevert();
        market.tokenURI(id);
    }

    /// Calls start with cold account, implementation, renderer and artwork accesses. Direct
    /// rendering fits Market's eight-million allowance; Market returns that exact result with
    /// its existing one-million reserve and 196608-byte ABI response cap.
    function testRealAccountTokenURIsFitTheExistingMarketBudget() public {
        uint256 maxRenderGas;
        uint256 maxTokenURIGas;
        uint256 maxResponseBytes;
        assertEq(market.MAX_RENDER_BYTES(), 196_608);
        for (uint256 i = 1; i <= 24; ++i) {
            ActionAccount account = _create(i, 0);
            bytes memory renderQuery = abi.encodeCall(IActionRenderer.tokenURI, (address(account)));
            _coolMetadata(account);
            uint256 start = gasleft();
            (bool rendered, bytes memory renderData) = address(renderer).staticcall{gas: 8_000_000}(renderQuery);
            uint256 renderGas = start - gasleft();
            assertTrue(rendered, "Reprise must fit the rendering allowance");
            assertLe(renderData.length, market.MAX_RENDER_BYTES());

            bytes memory marketQuery = abi.encodeCall(Market.tokenURI, (account.tokenId()));
            _coolMetadata(account);
            start = gasleft();
            (bool ok, bytes memory marketData) = address(market).staticcall{gas: 9_200_000}(marketQuery);
            uint256 tokenURIGas = start - gasleft();
            assertTrue(ok, "tokenURI must fit a realistic caller budget");
            assertEq(marketData, renderData, "Market must return Reprise metadata without fallback");
            assertEq(_svg(_json(abi.decode(marketData, (string)))), artwork.svg(address(account)), "actual account SVG");
            if (renderGas > maxRenderGas) maxRenderGas = renderGas;
            if (tokenURIGas > maxTokenURIGas) maxTokenURIGas = tokenURIGas;
            if (marketData.length > maxResponseBytes) maxResponseBytes = marketData.length;
        }
        emit log_named_uint("max cold Market renderer gas across 24 real accounts", maxRenderGas);
        emit log_named_uint("max cold Market tokenURI gas across 24 real accounts", maxTokenURIGas);
        emit log_named_uint("max Market tokenURI ABI response bytes across 24 real accounts", maxResponseBytes);
    }

    function testProductionArtworkAndAdapterFitDeploymentLimits() public {
        assertLe(address(artwork).code.length, 24_576, "Reprise runtime size");
        assertLe(address(renderer).code.length, 24_576, "adapter runtime size");
        assertLe(type(RepriseRenderer).creationCode.length, 49_152, "Reprise initcode size");
        assertLe(
            abi.encodePacked(type(ActionsRenderer).creationCode, abi.encode(address(artwork))).length,
            49_152,
            "adapter initcode size"
        );
        emit log_named_uint("Reprise runtime bytes", address(artwork).code.length);
        emit log_named_uint("Market metadata adapter runtime bytes", address(renderer).code.length);
    }

    function _create(uint256 nftId, uint64 deadline) private returns (ActionAccount) {
        nft.mint(issuer, nftId);
        CreateSpec memory spec = CreateSpec({
            module: address(delivery),
            deadline: deadline,
            executionAccess: ExecutionAccess.OwnerOnly,
            holderMayCancel: true,
            ethRecoveryMode: EthRecoveryMode.HolderAtClose,
            fixedEthRecoveryBeneficiary: address(0),
            config: abi.encode(NFTDeliveryAction.Config(nft, nftId, 100))
        });
        vm.prank(issuer);
        return market.create(spec, issuer);
    }

    function _assertMetadata(
        ActionAccount account,
        string memory status,
        string memory description,
        string memory expectedSvg
    ) private view returns (string memory json) {
        json = _json(market.tokenURI(account.tokenId()));
        assertEq(_svg(json), expectedSvg, "Reprise image is the account address artwork");
        assertEq(vm.parseJsonString(json, ".name"), string.concat("Market Action ", address(account).toHexString()));
        assertEq(vm.parseJsonString(json, ".description"), description);
        assertEq(vm.parseJsonString(json, ".attributes[0].value"), address(market).toHexString());
        assertEq(vm.parseJsonString(json, ".attributes[1].value"), issuer.toHexString());
        assertEq(vm.parseJsonString(json, ".attributes[2].value"), address(delivery).toHexString());
        assertEq(vm.parseJsonString(json, ".attributes[3].value"), uint256(account.commitmentHash()).toHexString(32));
        assertEq(vm.parseJsonString(json, ".attributes[4].value"), status);
        string memory fallbackJson = _json(market.defaultURI(account.tokenId()));
        assertEq(vm.parseJsonString(fallbackJson, ".description"), description, "fallback lifecycle description");
        assertEq(vm.parseJsonString(fallbackJson, ".attributes[8].value"), status, "fallback lifecycle status");

        string memory scoreJson = _json(scoreRenderer.tokenURI(address(account)));
        string memory image = vm.parseJsonString(json, ".image");
        string memory scoreImage = vm.parseJsonString(scoreJson, ".image");
        assertNotEq(image, scoreImage, "Reprise replaces the original Score artwork");
        assertEq(
            vm.replace(json, image, ""),
            vm.replace(scoreJson, scoreImage, ""),
            "all JSON bytes outside the image remain identical"
        );
    }

    function _coolMetadata(ActionAccount account) private {
        vm.cool(market.implementation());
        vm.cool(address(account));
        vm.cool(address(artwork));
        vm.cool(address(renderer));
        vm.cool(address(market));
    }

    function _json(string memory uri) private pure returns (string memory) {
        return _decodeDataUri(uri, "data:application/json;base64,");
    }

    function _svg(string memory json) private pure returns (string memory) {
        return _decodeDataUri(vm.parseJsonString(json, ".image"), "data:image/svg+xml;base64,");
    }

    function _decodeDataUri(string memory uri, string memory prefix) private pure returns (string memory) {
        bytes memory data = bytes(uri);
        uint256 prefixLength = bytes(prefix).length;
        assertGt(data.length, prefixLength, "encoded metadata is present");
        assertEq(Bytes.slice(data, 0, prefixLength), bytes(prefix), "data URI prefix");
        return string(Base64.decode(string(Bytes.slice(data, prefixLength))));
    }
}
