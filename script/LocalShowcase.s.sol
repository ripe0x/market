// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {console} from "forge-std/Script.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {Addresses} from "./Deploy.s.sol";
import {Order, OrderSpec} from "../src/Order.sol";
import {ExchangeAction} from "../actions/ExchangeAction.sol";
import {ReservedAction} from "../actions/ReservedAction.sol";
import {IReservedActionTarget} from "../reservations/IReservedActionTarget.sol";
import {Artwork} from "../examples/Artwork.sol";

/// The market-client test collections: anyone may mint `count` new tokens.
interface IMintable is IERC721 {
    function mint(address to, uint256 count) external returns (uint256 first);
}

/// Local Anvil only: one of every kind of order, in every state the UI shows, owned partly by
/// `me` so it appears under Yours. Senders must be unlocked (impersonated) on the node.
///
///   forge script script/LocalShowcase.s.sol --sig "run(address,address,address,address,address,address,address)" \
///     <me> <seller> <buyer> <bidder> <collectionA> <collectionB> <collectionC> \
///     --rpc-url http://127.0.0.1:8545 --broadcast --unlocked --sender <me>
contract LocalShowcase is Addresses {
    uint256 sellerC;
    uint256 myB;

    struct Cast {
        address me;
        address seller;
        address buyer;
        address bidder;
    }

    function run(address me, address seller, address buyer, address bidder, IMintable a, IMintable b, IMintable c)
        external
    {
        require(block.chainid == 31337, "local only");
        Cast memory p = Cast(me, seller, buyer, bidder);
        _listings(p, a, b, c);
        _offers(p, a, b, c);
        _reserved(p);
    }

    function _listings(Cast memory p, IMintable a, IMintable b, IMintable c) internal {
        uint64 t = uint64(block.timestamp);

        // Yours: a fixed-price listing and a declining one.
        vm.startBroadcast(p.me);
        uint256 id = a.mint(p.me, 3);
        _log("live listing, fixed 0.05 (yours)", _list(a, id, _fixed(0.05 ether), 0));
        uint256 mid = b.mint(p.me, 2);
        myB = mid + 1;
        _log(
            "live listing, declining 0.5 to 0.1 over 3 days (yours)",
            _list(b, mid, ExchangeAction.Schedule(0.5 ether, 0.1 ether, t, t + 3 days), 0)
        );
        vm.stopBroadcast();

        vm.startBroadcast(p.seller);
        uint256 s = c.mint(p.seller, 6);
        sellerC = s;
        uint256 sa = a.mint(p.seller, 2);
        uint256 sb = b.mint(p.seller, 2);
        Order bought = _list(c, s, _fixed(0.08 ether), 0);
        Order held = _list(a, sa, _fixed(0.02 ether), 0);
        Order canceled = _list(b, sb, _fixed(0.3 ether), 0);
        canceled.cancel();
        _log("listing, canceled", canceled);
        _log("live listing, expires about an hour after this run", _list(c, s + 1, _fixed(0.04 ether), t + 1 hours));
        _log("live listing, rising 0.01 to 0.2 over a day", _list(c, s + 2, ExchangeAction.Schedule(0.01 ether, 0.2 ether, t, t + 1 days), 0));
        vm.stopBroadcast();

        vm.startBroadcast(p.buyer);
        bought.execute{value: 0.08 ether}(abi.encode(ExchangeAction.SaleMode.BuyAndClaim, p.buyer, 0.08 ether, uint64(0)));
        vm.stopBroadcast();
        _log("listing, bought and claimed by buyer (executed)", bought);

        // You buy only the listing's Actions token: the NFT stays inside, waiting for your claim.
        vm.startBroadcast(p.me);
        held.execute{value: 0.02 ether}(abi.encode(ExchangeAction.SaleMode.Buy, p.me, 0.02 ether, uint64(0)));
        vm.stopBroadcast();
        _log("listing bought as an Actions token by you (NFT inside, yours to claim)", held);
    }

    function _offers(Cast memory p, IMintable a, IMintable b, IMintable c) internal {
        vm.startBroadcast(p.bidder);
        // Offers on NFTs you hold: they wait for you to accept.
        _log("collection offer, 2 x 0.03 (any NFT you hold)", _bid(a, true, 0, 0.03 ether, 2));
        _log("token offer 0.25 on your NFT", _bid(b, false, myB, 0.25 ether, 1));
        Order someFilled = _bid(c, true, 0, 0.02 ether, 3);
        Order tokenOffer = _bid(c, false, sellerC + 3, 0.06 ether, 1);
        vm.stopBroadcast();

        // The seller fills one of three, and accepts a token offer.
        vm.startBroadcast(p.seller);
        c.setApprovalForAll(address(exchange()), true);
        tokenOffer.execute(abi.encode(sellerC + 3, uint256(0), p.seller));
        someFilled.execute(abi.encode(sellerC + 4, uint256(0), p.seller));
        vm.stopBroadcast();
        _log("token offer, accepted (executed)", tokenOffer);
        _log("collection offer, 1 of 3 filled", someFilled);
    }

    function _reserved(Cast memory p) internal {
        Artwork art = artwork();
        require(address(art).code.length != 0, "deploy the Artwork example first");
        uint256 base = uint256(keccak256(abi.encode(block.number))) % 1_000_000;
        vm.startBroadcast(p.me); // the artist on the local fork
        art.mint(p.me, base);
        art.mint(p.me, base + 1);
        art.approve(address(reserved()), base);
        Order open = market().create{value: 0}(_reservedSpec(art, base, 0, 0.01 ether, false), p.me);
        art.approve(address(reserved()), base + 1);
        Order ownerOnly = market().create(_reservedSpec(art, base + 1, 1, 0.02 ether, true), p.me);
        vm.stopBroadcast();
        _log("reserved action, owner-only renderer change for 0.02 (yours)", ownerOnly);

        vm.startBroadcast(p.buyer);
        open.execute{value: 0.01 ether}(abi.encode(uint8(3)));
        vm.stopBroadcast();
        _log("reserved action, open to anyone for 0.01, used by buyer (executed)", open);
    }

    // ---- helpers ----

    function _fixed(uint256 price) internal view returns (ExchangeAction.Schedule memory) {
        return ExchangeAction.Schedule(price, price, uint64(block.timestamp), uint64(block.timestamp));
    }

    function _list(IMintable nft, uint256 id, ExchangeAction.Schedule memory s, uint64 deadline) internal returns (Order) {
        nft.approve(address(exchange()), id);
        return market().create(
            OrderSpec(
                address(exchange()),
                deadline,
                abi.encode(ExchangeAction.SaleConfig(ExchangeAction.Side.Sale, nft, id, s, 100, 10_000))
            ),
            address(0)
        );
    }

    function _bid(IMintable nft, bool anyToken, uint256 id, uint256 price, uint64 count) internal returns (Order) {
        return market().create{value: price * count}(
            OrderSpec(
                address(exchange()),
                0,
                abi.encode(ExchangeAction.BidConfig(ExchangeAction.Side.Bid, nft, anyToken, id, _fixed(price), 100, count, 0))
            ),
            address(0)
        );
    }

    function _reservedSpec(Artwork art, uint256 id, uint8 kind, uint256 price, bool ownerOnly)
        internal
        view
        returns (OrderSpec memory)
    {
        return OrderSpec(
            address(reserved()),
            uint64(block.timestamp + 30 days),
            abi.encode(
                ReservedAction.Config(IReservedActionTarget(address(art)), art.operation(id, kind, 0xff), price, 0, ownerOnly)
            )
        );
    }

    function _log(string memory what, Order o) internal pure {
        console.log(what, address(o));
    }
}
