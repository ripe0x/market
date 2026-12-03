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
/// external call from the test, at gas price 0 (reads only; claims are the full call).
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
        meta.setRenderer(new ActionsRenderer(actions, exchange, reserved, score));
    }

    function _render(string memory label, address a) internal view {
        uint256 g = gasleft();
        string memory n = score.svg(a);
        uint256 used = g - gasleft();
        g = gasleft();
        score.svg(a, 1);
        console.log(label, used, g - gasleft(), bytes(n).length);
    }

    function test_gas_render() public view {
        console.log("svg: label, neutral gas, bw gas, neutral bytes");
        _render("zero (sparsest, 22.5%)", address(0));
        _render("0x0900.. (smallest svg)", 0x0900000000000000000000000000000000000000);
        _render("0xc62b.. (heaviest, 82.5%)", 0xC62be73469b3C101e68475257D98922CebF3A67c);
        _render("0xffff.. (largest svg)", address(type(uint160).max));
        for (uint256 i; i < 8; ++i) _render("random", address(uint160(uint256(keccak256(abi.encode(i))))));
    }

    function test_gas_claims_and_uris() public {
        uint256 g = gasleft();
        vm.prank(alice());
        scores.claim(alice());
        console.log("claim (self, EOA recipient)", g - gasleft());

        (uint8 v, bytes32 r, bytes32 s) = vm.sign(0xB0B, _digest(vm.addr(0xB0B), holder, block.timestamp + 1));
        bytes memory sig = abi.encodePacked(r, s, v);
        address bob = vm.addr(0xB0B);
        uint256 deadline = block.timestamp + 1;
        g = gasleft();
        scores.claimWithSignature(bob, holder, deadline, sig);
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

    function _digest(address subject, address recipient, uint256 deadline) internal view returns (bytes32) {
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
                keccak256(abi.encode(scores.CLAIM_TYPEHASH(), subject, recipient, deadline))
            )
        );
    }
}
