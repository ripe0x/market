// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Script} from "forge-std/Script.sol";
import {Market} from "../src/Market.sol";
import {IActionsMetadata} from "../src/Actions.sol";
import {Order, OrderSpec} from "../src/Order.sol";
import {FeeConfig} from "../actions/FeeConfig.sol";
import {ExchangeAction} from "../actions/ExchangeAction.sol";
import {ReservedAction} from "../actions/ReservedAction.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {ActionsMetadata} from "../periphery/ActionsMetadata.sol";
import {ActionsRenderer} from "../periphery/ActionsRenderer.sol";
import {ScoreRenderer} from "../scores/ScoreRenderer.sol";
import {Scores} from "../scores/Scores.sol";
import {TestNFT} from "../test/utils/Mocks.sol";

/// Writes what the contracts return, for inspection and for the offchain parity check against the
/// approved reference (scores/web/test/contract-parity.test.mjs). Local simulation only; nothing is
/// broadcast.
///
///   forge script script/ScorePreviews.s.sol
///   forge script script/ScorePreviews.s.sol --sig "random()"
///
/// scores/previews/contract/<address>-<treatment>.svg  ScoreRenderer.svg for the handoff examples
///                                                     and boundary addresses, all four treatments
/// scores/previews/contract/random.tsv                 400 addresses: address, treatment, SVG
/// scores/previews/contract/<collection>-*.uri.txt     real Actions and Scores tokenURIs
contract ScorePreviews is Script {
    string constant DIR = "scores/previews/contract/";

    function _modes() internal pure returns (string[4] memory) {
        return ["canonical", "neutral", "bw", "wb"];
    }

    function run() external {
        ScoreRenderer r = new ScoreRenderer();
        string memory reg = vm.readFile("docs/actions-scores-handoff/fixtures/numeric-regressions.json");
        address[] memory regs = vm.parseJsonAddressArray(reg, ".addresses");
        address[12] memory xs = [
            0x5fA643273120AEBA3445Ef690dB6222FdE97A7c2,
            0xd8c4e28b775ce7556B59f628a2f6928Fa8d93DD6,
            address(0),
            address(type(uint160).max),
            address(uint160(1)),
            address(uint160(1) << 159),
            0x1111111111111111111111111111111111111111,
            0x0000000000000000190000000000000000000000,
            regs[0],
            regs[1],
            regs[2],
            regs[3]
        ];
        for (uint256 i; i < xs.length; ++i) {
            for (uint8 t; t < 4; ++t) {
                vm.writeFile(string.concat(DIR, _lower(xs[i]), "-", _modes()[t], ".svg"), r.svg(xs[i], t));
            }
        }

        _tokens(r);
    }

    /// 400 pseudo-random addresses cycling through the four treatments, one tab-separated line
    /// each. Separate from `run` to stay inside one call's gas.
    function random() external {
        ScoreRenderer r = new ScoreRenderer();
        string memory lines = string.concat(DIR, "random.tsv");
        vm.writeFile(lines, "");
        for (uint256 i; i < 400; ++i) {
            address a = address(uint160(uint256(keccak256(abi.encode("scores.preview", i)))));
            uint8 t = uint8(i % 4);
            vm.writeLine(lines, string.concat(_lower(a), "\t", _modes()[t], "\t", r.svg(a, t)));
        }
    }

    /// Real Actions and Scores tokenURIs: a funded offer, an executed listing and its archive.
    function _tokens(ScoreRenderer r) internal {
        address me = address(0xA11CE);
        vm.deal(me, 10 ether);
        vm.startPrank(me);
        ActionsMetadata meta = new ActionsMetadata(me);
        Market market = new Market(IActionsMetadata(address(meta)));
        ExchangeAction exchange = new ExchangeAction(market, new FeeConfig(me, me));
        ReservedAction reserved = new ReservedAction(market);
        meta.setRenderer(new ActionsRenderer(market.actions(), r));
        Scores scores = new Scores(market, r);

        ExchangeAction.Schedule memory s = ExchangeAction.Schedule(0.5 ether, 0.5 ether, uint64(block.timestamp), uint64(block.timestamp));
        TestNFT nft = new TestNFT();
        Order bid = market.create{value: 0.5 ether}(
            OrderSpec(
                address(exchange),
                0,
                abi.encode(ExchangeAction.BidConfig(ExchangeAction.Side.Bid, IERC721(address(nft)), true, 0, s, 100, 1, 0))
            ),
            me
        );
        _uri("actions-offer", market.actions().tokenURI(uint160(address(bid))));

        // A listing, bought and claimed by another account, then archived by that buyer.
        nft.mint(me, 1);
        nft.approve(address(exchange), 1);
        Order sale = market.create(
            OrderSpec(address(exchange), 0, abi.encode(ExchangeAction.SaleConfig(ExchangeAction.Side.Sale, nft, 1, s, 100, 10_000))),
            me
        );
        _uri("actions-listing-live", market.actions().tokenURI(uint160(address(sale))));
        address buyer = address(0xB0B);
        vm.deal(buyer, 1 ether);
        vm.stopPrank();
        vm.startPrank(buyer);
        sale.execute{value: 0.5 ether}(abi.encode(ExchangeAction.SaleMode.BuyAndClaim, buyer, 0.5 ether, uint64(0)));
        _uri("actions-listing-executed", market.actions().tokenURI(uint160(address(sale))));
        scores.claimExecutedAction(address(sale), buyer);
        _uri("scores-archive", scores.tokenURI(uint160(address(sale))));
        vm.stopPrank();

        vm.prank(me);
        scores.claim(me);
        _uri("scores-address", scores.tokenURI(uint160(me)));
    }

    function _uri(string memory name, string memory uri) internal {
        vm.writeFile(string.concat(DIR, name, ".uri.txt"), uri);
    }

    function _lower(address a) internal pure returns (string memory) {
        bytes memory s = bytes(vm.toString(a));
        for (uint256 i = 2; i < s.length; ++i) {
            if (s[i] >= "A" && s[i] <= "Z") s[i] = bytes1(uint8(s[i]) + 32);
        }
        return string(s);
    }
}
