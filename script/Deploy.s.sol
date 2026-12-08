// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Script, console} from "forge-std/Script.sol";
import {Market} from "../src/Market.sol";
import {FeeConfig} from "../actions/FeeConfig.sol";
import {ExchangeAction} from "../actions/ExchangeAction.sol";
import {ReservedAction} from "../actions/ReservedAction.sol";
import {FillVerifier} from "../periphery/FillVerifier.sol";
import {ActionsMetadata} from "../periphery/ActionsMetadata.sol";
import {ActionsRenderer} from "../periphery/ActionsRenderer.sol";
import {ScoreRenderer} from "../scores/ScoreRenderer.sol";
import {RepriseRenderer} from "../periphery/RepriseRenderer.sol";
import {Scores} from "../scores/Scores.sol";
import {IActionsMetadata} from "../src/Actions.sol";
import {Artwork} from "../examples/Artwork.sol";

/// @notice CREATE2 addresses of the deployable contracts. They depend only on the bytecode, the
/// salt and the standard CREATE2 deployer (0x4e59b44847b379578588920cA78FbF26c0B4956C), so they
/// are the same on every chain.
abstract contract Addresses is Script {
    bytes32 constant SALT = keccak256("market.actions.v1");
    /// @notice First FeeConfig admin: sets the fee rate (at most 1%) and recipient, and can hand
    /// the role on.
    address constant FEE_ADMIN = 0xCB43078C32423F5348Cab5885911C3B5faE217F9;
    /// @notice First fee recipient; the admin can change it.
    address constant FEE_TO = 0xD4ba7cA95f3983514DDa317C4428CDb8F59c7e72;
    /// @notice First ActionsMetadata admin: may replace the token renderer until it freezes it.
    address constant METADATA_ADMIN = 0xCB43078C32423F5348Cab5885911C3B5faE217F9;
    /// @notice Artist of the example Artwork.
    address constant ARTIST = 0xCB43078C32423F5348Cab5885911C3B5faE217F9;

    function _at(bytes memory initCode) internal pure returns (address) {
        return vm.computeCreate2Address(SALT, keccak256(initCode));
    }

    function metadata() internal pure returns (ActionsMetadata) {
        return ActionsMetadata(_at(abi.encodePacked(type(ActionsMetadata).creationCode, abi.encode(METADATA_ADMIN))));
    }

    function market() internal pure returns (Market) {
        return Market(_at(abi.encodePacked(type(Market).creationCode, abi.encode(metadata()))));
    }

    function renderer() internal view returns (ActionsRenderer) {
        return ActionsRenderer(
            _at(
                abi.encodePacked(
                    type(ActionsRenderer).creationCode,
                    abi.encode(market().actions(), scoreRenderer())
                )
            )
        );
    }

    function scoreRenderer() internal pure returns (ScoreRenderer) {
        return ScoreRenderer(_at(type(ScoreRenderer).creationCode));
    }

    /// @notice The neutral Reprise artwork (`reprise-neutral-solidity-v1`), stateless and ownerless.
    function reprise() internal pure returns (RepriseRenderer) {
        return RepriseRenderer(_at(type(RepriseRenderer).creationCode));
    }

    /// @notice The unchanged ActionsRenderer card, drawing its image with RepriseRenderer in the
    /// place of ScoreRenderer: both answer `svg(address)`.
    function repriseCard() internal view returns (ActionsRenderer) {
        return ActionsRenderer(
            _at(
                abi.encodePacked(
                    type(ActionsRenderer).creationCode, abi.encode(market().actions(), address(reprise()))
                )
            )
        );
    }

    function scores() internal pure returns (Scores) {
        return Scores(_at(abi.encodePacked(type(Scores).creationCode, abi.encode(market(), scoreRenderer()))));
    }

    function feeConfig() internal pure returns (FeeConfig) {
        return FeeConfig(_at(abi.encodePacked(type(FeeConfig).creationCode, abi.encode(FEE_ADMIN, FEE_TO))));
    }

    function exchange() internal pure returns (ExchangeAction) {
        return ExchangeAction(
            _at(abi.encodePacked(type(ExchangeAction).creationCode, abi.encode(market(), feeConfig())))
        );
    }

    function reserved() internal pure returns (ReservedAction) {
        return ReservedAction(_at(abi.encodePacked(type(ReservedAction).creationCode, abi.encode(market()))));
    }

    function fillVerifier() internal pure returns (FillVerifier) {
        return FillVerifier(_at(type(FillVerifier).creationCode));
    }

    function artwork() internal pure returns (Artwork) {
        return Artwork(_at(abi.encodePacked(type(Artwork).creationCode, abi.encode(ARTIST))));
    }
}

/// @notice Deploys ActionsMetadata, Market (which deploys Actions and the Order implementation),
/// FeeConfig, ExchangeAction, ReservedAction, FillVerifier, ScoreRenderer, Scores and
/// ActionsRenderer. Only FeeConfig and ActionsMetadata have an admin; ScoreRenderer and Scores have
/// none. A contract already at its address is skipped, so a partial run resumes and a repeat run
/// sends nothing.
///
/// `run` never repoints ActionsMetadata. `useScoreArt` does, as its own step: it replaces the image
/// of every existing Actions token of that deployment, so it needs the owner's decision for each
/// chain that already has Actions tokens.
///
///   forge script script/Deploy.s.sol --rpc-url <rpc>                         # simulate
///   forge script script/Deploy.s.sol --sig "useScoreArt()" --rpc-url <rpc>   # metadata admin only
///   forge script script/Deploy.s.sol --sig "examples()" --rpc-url <rpc>      # Artwork example
///   forge script script/Deploy.s.sol --sig "neutralArt()" --rpc-url <rpc>    # RepriseRenderer + its card
///   forge script script/Deploy.s.sol --sig "useNeutralArt()" --rpc-url <rpc> # metadata admin only
///
/// Broadcasting adds `--broadcast --verify` and a signer; see docs/DEPLOYMENT.md. Any public
/// broadcast needs the owner's explicit approval.
contract Deploy is Addresses {
    function run() external {
        vm.startBroadcast();
        if (_absent(address(metadata()))) new ActionsMetadata{salt: SALT}(METADATA_ADMIN);
        if (_absent(address(market()))) new Market{salt: SALT}(IActionsMetadata(address(metadata())));
        if (_absent(address(feeConfig()))) new FeeConfig{salt: SALT}(FEE_ADMIN, FEE_TO);
        if (_absent(address(exchange()))) new ExchangeAction{salt: SALT}(market(), feeConfig());
        if (_absent(address(reserved()))) new ReservedAction{salt: SALT}(market());
        if (_absent(address(fillVerifier()))) new FillVerifier{salt: SALT}();
        if (_absent(address(scoreRenderer()))) new ScoreRenderer{salt: SALT}();
        if (_absent(address(scores()))) new Scores{salt: SALT}(market(), scoreRenderer());
        if (_absent(address(renderer()))) {
            new ActionsRenderer{salt: SALT}(market().actions(), scoreRenderer());
        }
        vm.stopBroadcast();
        if (address(metadata().renderer()) != address(renderer())) {
            console.log("ActionsMetadata does not use ActionsRenderer yet: see useScoreArt()");
        }

        _log("Market", address(market()));
        _log("Order implementation", market().implementation());
        _log("Actions ERC721", address(market().actions()));
        _log("FeeConfig", address(feeConfig()));
        _log("ExchangeAction", address(exchange()));
        _log("ReservedAction", address(reserved()));
        _log("FillVerifier", address(fillVerifier()));
        _log("ActionsMetadata", address(metadata()));
        _log("ActionsRenderer", address(renderer()));
        _log("ScoreRenderer", address(scoreRenderer()));
        _log("Scores ERC721", address(scores()));
        console.log("ScoreRenderer.VERSION", scoreRenderer().VERSION());
        console.logBytes32(address(scoreRenderer()).codehash);
        console.logBytes32(address(scores()).codehash);
        console.logBytes32(address(renderer()).codehash);
    }

    /// @notice Points ActionsMetadata at ActionsRenderer and refreshes every Actions token. Changes
    /// the image of all existing Actions tokens in this deployment. The signer must be the
    /// metadata admin.
    function useScoreArt() external {
        require(address(renderer()).code.length != 0, "deploy first");
        vm.startBroadcast();
        metadata().setRenderer(renderer());
        market().actions().refreshMetadata();
        vm.stopBroadcast();
        _log("ActionsMetadata renderer", address(metadata().renderer()));
    }

    /// @notice Deploys RepriseRenderer and an ActionsRenderer that draws with it. Repoints nothing.
    function neutralArt() external {
        vm.startBroadcast();
        if (_absent(address(reprise()))) new RepriseRenderer{salt: SALT}();
        if (_absent(address(repriseCard()))) {
            new ActionsRenderer{salt: SALT}(market().actions(), ScoreRenderer(address(reprise())));
        }
        vm.stopBroadcast();
        _log("RepriseRenderer", address(reprise()));
        _log("ActionsRenderer (Reprise)", address(repriseCard()));
        console.log("RepriseRenderer.VERSION", reprise().VERSION());
        console.logBytes32(address(reprise()).codehash);
        console.logBytes32(address(repriseCard()).codehash);
    }

    /// @notice Points ActionsMetadata at the Reprise card and refreshes every Actions token.
    /// Changes the image of all existing Actions tokens in this deployment; names, descriptions
    /// and traits stay as they are. The signer must be the metadata admin.
    function useNeutralArt() external {
        require(address(repriseCard()).code.length != 0, "deploy first: neutralArt()");
        vm.startBroadcast();
        metadata().setRenderer(repriseCard());
        market().actions().refreshMetadata();
        vm.stopBroadcast();
        _log("ActionsMetadata renderer", address(metadata().renderer()));
    }

    function examples() external {
        vm.startBroadcast();
        if (_absent(address(artwork()))) new Artwork{salt: SALT}(ARTIST);
        vm.stopBroadcast();
        _log("Artwork (example)", address(artwork()));
    }

    function _absent(address at) internal view returns (bool) {
        return at.code.length == 0;
    }

    function _log(string memory name, address at) internal view {
        require(at.code.length != 0, name);
        console.log(name, at);
    }
}
