// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {console} from "forge-std/Test.sol";
import {Base} from "./utils/Base.sol";
import {Market} from "../src/Market.sol";
import {IActionsMetadata} from "../src/Actions.sol";
import {Order} from "../src/Order.sol";
import {ExchangeAction} from "../actions/ExchangeAction.sol";
import {ReservedAction} from "../actions/ReservedAction.sol";
import {ActionsMetadata} from "../periphery/ActionsMetadata.sol";
import {ActionsRenderer} from "../periphery/ActionsRenderer.sol";
import {ScoreRenderer} from "../scores/ScoreRenderer.sol";
import {Scores} from "../scores/Scores.sol";

/// Measured costs, logged with -vv and recorded in docs/STATUS.md. Each figure is the gas of one
/// external call from the test, at gas price 0 (reads only; claims are the full call). Every
/// figure includes the external call into the renderer, cold on its first touch in each test.
contract ScoresGasTest is Base {
    ScoreRenderer score;
    Scores scores;
    ActionsMetadata meta;

    function setUp() public override {
        super.setUp();
        meta = new ActionsMetadata(address(this));
        market = new Market(IActionsMetadata(address(meta)));
        actions = market.actions();
        exchange = new ExchangeAction(market, fees);
        reserved = new ReservedAction(market);
        score = new ScoreRenderer();
        scores = new Scores(market, score);
        meta.setRenderer(new ActionsRenderer(actions, score));
    }

    function _render(string memory label, address a) internal view {
        uint256[4] memory gas;
        uint256 len;
        for (uint8 t; t < 4; ++t) {
            uint256 g = gasleft();
            string memory out = score.svg(a, t);
            gas[t] = g - gasleft();
            if (t == 0) len = bytes(out).length;
        }
        console.log(label);
        console.log("  canonical, neutral, bw, wb gas:", gas[0], gas[1], gas[2]);
        console.log("  ", gas[3], "canonical bytes:", len);
    }

    function test_gas_render() public view {
        _render("zero address", address(0));
        _render("0xffff..", address(type(uint160).max));
        _render("0x5fa6.. (first fixture)", 0x5fA643273120AEBA3445Ef690dB6222FdE97A7c2);
        for (uint256 i; i < 4; ++i) _render("random", address(uint160(uint256(keccak256(abi.encode(i))))));
    }

    /// Observed maxima over the 986 fixture addresses (canonical): render gas and SVG bytes.
    /// These are measurements, not a bound; the bound is 648 marks and 15,828 bytes.
    function test_gas_fixtureMaxima() public view {
        bytes memory b = vm.readFileBinary("test/fixtures/scores/shared-phrases.bin");
        uint256 maxGas;
        uint256 maxLen;
        uint256 sumGas;
        address heaviest;
        for (uint256 i; i < b.length / 278; ++i) {
            uint256 v;
            for (uint256 k; k < 20; ++k) v = (v << 8) | uint8(b[i * 278 + k]);
            address a = address(uint160(v));
            uint256 g = gasleft();
            uint256 len = bytes(score.svg(a)).length;
            g -= gasleft();
            sumGas += g;
            if (g > maxGas) (maxGas, heaviest) = (g, a);
            if (len > maxLen) maxLen = len;
        }
        console.log("fixtures: max render gas, mean, max canonical bytes", maxGas, sumGas / (b.length / 278), maxLen);
        console.log("heaviest", heaviest);
    }

    function test_gas_deploy_and_size() public {
        uint256 g = gasleft();
        ScoreRenderer fresh = new ScoreRenderer();
        console.log("ScoreRenderer deploy gas, runtime bytes", g - gasleft(), address(fresh).code.length);
        g = gasleft();
        Scores s2 = new Scores(market, fresh);
        console.log("Scores deploy gas, runtime bytes", g - gasleft(), address(s2).code.length);
        g = gasleft();
        ActionsRenderer ar = new ActionsRenderer(actions, fresh);
        console.log("ActionsRenderer deploy gas, runtime bytes", g - gasleft(), address(ar).code.length);
    }

    function test_gas_claims_and_uris() public {
        uint256 g = gasleft();
        vm.prank(alice());
        scores.claim(alice());
        console.log("claim (self, EOA recipient)", g - gasleft());

        (uint8 v, bytes32 r, bytes32 s) = vm.sign(0xB0B, _digest(vm.addr(0xB0B), holder, 0, block.timestamp + 1));
        bytes memory sig = abi.encodePacked(r, s, v);
        address bob = vm.addr(0xB0B);
        uint256 deadline = block.timestamp + 1;
        g = gasleft();
        scores.claimWithSignature(bob, holder, 0, deadline, sig);
        console.log("claimWithSignature (ECDSA)", g - gasleft());

        nft.mint(seller, 1);
        Order o = _listToken(seller, address(nft), 1, _fixed(1 ether), 0);
        g = gasleft();
        actions.tokenURI(_id(o));
        uint256 liveUri = g - gasleft();
        vm.prank(buyer);
        o.execute{value: 1 ether}(abi.encode(ExchangeAction.SaleMode.BuyAndClaim, buyer, 1 ether, uint64(0)));
        g = gasleft();
        vm.prank(buyer);
        scores.claimExecutedAction(address(o), buyer);
        console.log("claimExecutedAction", g - gasleft());
        console.log("Actions tokenURI (live listing)", liveUri);
        g = gasleft();
        string memory u = scores.tokenURI(_id(o));
        console.log("Scores tokenURI (archive), uri bytes", g - gasleft(), bytes(u).length);
        g = gasleft();
        u = scores.tokenURI(uint160(alice()));
        console.log("Scores tokenURI (address), uri bytes", g - gasleft(), bytes(u).length);
        g = gasleft();
        u = scores.tokenURI(uint160(bob));
        console.log("Scores tokenURI (address 2), uri bytes", g - gasleft(), bytes(u).length);
    }

    function alice() internal pure returns (address) {
        return address(0xA11CE);
    }

    function _digest(address subject, address recipient, uint256 nonce, uint256 deadline) internal view returns (bytes32) {
        (, string memory name, string memory version, uint256 chainId, address verifying,,) = scores.eip712Domain();
        bytes32 domain = keccak256(
            abi.encode(
                keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)"),
                keccak256(bytes(name)),
                keccak256(bytes(version)),
                chainId,
                verifying
            )
        );
        return keccak256(
            abi.encodePacked(
                "\x19\x01",
                domain,
                keccak256(abi.encode(scores.CLAIM_TYPEHASH(), subject, recipient, nonce, deadline))
            )
        );
    }
}
