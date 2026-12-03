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

/// Writes what the deployed contracts return, for inspection and for the offchain parity check
/// (scores/web/test/contract-parity.test.mjs). Local simulation only; nothing is broadcast.
///
///   forge script script/ScorePreviews.s.sol
///   forge script script/ScorePreviews.s.sol --sig "random()"
///
/// scores/previews/contract/<address>-<mode>.svg   ScoreRenderer.svg for the 12 corpus samples
///                                                 and boundary addresses, all three treatments
/// scores/previews/contract/random.tsv           400 addresses with their neutral SVG
/// scores/previews/contract/<collection>-*.json    decoded tokenURI JSON of real Actions and Scores
contract ScorePreviews is Script {
    string constant DIR = "scores/previews/contract/";

    function run() external {
        ScoreRenderer r = new ScoreRenderer();
        string memory corpus = vm.readFile("scores/reference/corpus.json");
        string[3] memory modes = ["neutral", "bw", "wb"];
        address[18] memory xs;
        for (uint256 i; i < 12; ++i) {
            xs[i] = vm.parseJsonAddress(corpus, string.concat(".[", vm.toString(i), "].address"));
        }
        xs[12] = address(0);
        xs[13] = address(type(uint160).max);
        xs[14] = address(uint160(1));
        xs[15] = address(uint160(1) << 159);
        xs[16] = 0xC62be73469b3C101e68475257D98922CebF3A67c;
        xs[17] = 0x0900000000000000000000000000000000000000;
        for (uint256 i; i < xs.length; ++i) {
            for (uint8 t; t < 3; ++t) {
                vm.writeFile(string.concat(DIR, _lower(xs[i]), "-", modes[t], ".svg"), r.svg(xs[i], t));
            }
        }

        _tokens(r);
    }

    /// 400 pseudo-random addresses with their neutral SVG, one tab-separated pair per line. Separate
    /// from `run` to stay inside one call's gas.
    function random() external {
        ScoreRenderer r = new ScoreRenderer();
        string memory lines = string.concat(DIR, "random.tsv");
        vm.writeFile(lines, "");
        for (uint256 i; i < 400; ++i) {
            address a = address(uint160(uint256(keccak256(abi.encode("scores.preview", i)))));
            vm.writeLine(lines, string.concat(_lower(a), "\t", r.svg(a)));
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
        meta.setRenderer(new ActionsRenderer(market.actions(), exchange, reserved, r));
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
