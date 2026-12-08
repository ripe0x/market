// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {Order, OrderSpec, OrderState} from "../src/Order.sol";
import {Actions} from "../src/Actions.sol";
import {ExchangeAction} from "../actions/ExchangeAction.sol";
import {ReservedAction} from "../actions/ReservedAction.sol";
import {Artwork} from "../examples/Artwork.sol";
import {TestNFT, RoyaltyNFT} from "../test/utils/Mocks.sol";
import {Addresses} from "./Deploy.s.sol";
import {console} from "forge-std/Script.sol";

/// @notice A contract wallet controlled by one EOA: the second party (buyer, bidder) when only one
/// key signs. Anything it holds can be sent back by its controller.
contract ControlledWallet {
    address public immutable controller;

    constructor(address c) {
        controller = c;
    }

    function exec(address target, uint256 value, bytes calldata data) external returns (bytes memory r) {
        require(msg.sender == controller, "controller");
        bool ok;
        (ok, r) = target.call{value: value}(data);
        if (!ok) {
            assembly {
                revert(add(r, 32), mload(r))
            }
        }
    }

    function onERC721Received(address, address, uint256, bytes calldata) external pure returns (bytes4) {
        return this.onERC721Received.selector;
    }

    receive() external payable {}
}

/// @title SepoliaLifecycle
/// @notice Drives every user-facing path against the deployed contracts with real transactions,
/// signed by one keystore. The signer is seller, issuer, artist and metadata admin; a
/// `ControlledWallet` it deploys is the buyer and bidder. Test collections and a fresh Artwork are
/// deployed by the run. Prices are a few thousandths of an ETH.
///
///   forge script script/SepoliaLifecycle.s.sol --rpc-url https://sepolia.gateway.tenderly.co --account ripe0x --broadcast --slow -g 750
///
/// `run` ends with two sales whose deadline is five minutes out. Once that has passed:
///
///   forge script script/SepoliaLifecycle.s.sol --sig 'finish(address,address,address)' <expiring> <inner> <outer> ...
contract SepoliaLifecycle is Addresses {
    uint256 constant FEE_BPS = 100;
    uint96 constant ROYALTY_BPS = 500;

    address me;
    ExchangeAction x;
    Actions actions;
    ControlledWallet w;
    TestNFT nft;
    RoyaltyNFT rnft;
    Artwork art;

    function run() external {
        x = exchange();
        actions = market().actions();
        me = ARTIST;
        require(me == METADATA_ADMIN, "signer");
        vm.startBroadcast(me);
        require(address(x).code.length != 0 && address(scores()).code.length != 0, "deploy first");

        // 0. Metadata: point ActionsMetadata at ActionsRenderer.
        if (address(metadata().renderer()) != address(renderer())) {
            metadata().setRenderer(renderer());
            actions.refreshMetadata();
        }

        // Parties and assets.
        w = new ControlledWallet(me);
        nft = new TestNFT();
        rnft = new RoyaltyNFT();
        rnft.setRoyalty(me, ROYALTY_BPS);
        art = new Artwork(me);
        (bool ok,) = address(w).call{value: 0.03 ether}("");
        require(ok, "fund wallet");

        Order sold = _sale();
        _bid();
        _resaleAndClaim();
        _askBuyThenClaim();
        _reserved();
        _cancelAndRelease();
        _scores(sold);
        (Order expiring, Order inner, Order outer) = _expiringSetup();

        w.exec(me, address(w).balance, "");
        vm.stopBroadcast();
        console.log("finish after", block.timestamp + 300);
        console.log("expiring", address(expiring));
        console.log("inner", address(inner));
        console.log("outer", address(outer));
    }

    /// Step 8 alone, against a wallet and NFT collection an earlier `run` deployed, for when
    /// `run` stopped before step 8 and its deadline has since passed.
    function expiringOnly(ControlledWallet w_, TestNFT nft_) external {
        x = exchange();
        actions = market().actions();
        me = ARTIST;
        (w, nft) = (w_, nft_);
        require(w.controller() == me, "wallet");
        vm.startBroadcast(me);
        (Order expiring, Order inner, Order outer) = _expiringSetup();
        if (address(w).balance != 0) w.exec(me, address(w).balance, "");
        vm.stopBroadcast();
        console.log("finish after", block.timestamp + 300);
        console.log("expiring", address(expiring));
        console.log("inner", address(inner));
        console.log("outer", address(outer));
    }

    /// Past the deadline: finalize and release the expiring sale; end the outer sale, whose
    /// release finalizes the expired inner sale and returns its NFT; forward the inner order's ETH
    /// to the outer one and withdraw it.
    function finish(Order expiring, Order inner, Order outer) external {
        me = ARTIST;
        x = exchange();
        vm.startBroadcast(me);
        require(expiring.isExpired() && inner.isExpired(), "not yet");
        ExchangeAction.SaleConfig memory e = x.saleConfigOf(expiring);
        ExchangeAction.SaleConfig memory i = x.saleConfigOf(inner);

        expiring.finalizeExpiry();
        expiring.release(me, "");
        require(e.nft.ownerOf(e.tokenId) == me && expiring.state() == OrderState.Expired, "expiry release");

        outer.cancel();
        outer.release(me, "");
        require(i.nft.ownerOf(i.tokenId) == me && inner.state() == OrderState.Expired, "nested release");
        require(inner.residual() == address(outer), "inner residual");

        uint256 forwarded = inner.freeBalance();
        inner.forwardSurplus();
        require(inner.freeBalance() == 0 && outer.freeBalance() == forwarded, "forward");
        uint256 before = me.balance;
        outer.withdrawSurplus(me, forwarded);
        vm.stopBroadcast();
        require(me.balance == before + forwarded, "withdraw");
        console.log("forwarded and withdrawn", forwarded);
    }

    // 1. Sale with a 5% royalty, BuyAndClaim by the wallet, which overpays and is refunded.
    function _sale() internal returns (Order o) {
        rnft.mint(me, 1);
        uint256 price = 0.01 ether;
        o = _list(address(rnft), 1, price, 0);
        uint256 before = me.balance;
        _buy(o, ExchangeAction.SaleMode.BuyAndClaim, price, price + 0.001 ether);
        uint256 fee = price * FEE_BPS / 10_000;
        uint256 royalty = price * ROYALTY_BPS / 10_000;
        // The signer is both seller and royalty receiver.
        require(me.balance - before == price - fee, "seller and royalty");
        require(rnft.ownerOf(1) == address(w) && o.state() == OrderState.Completed, "sale");
        console.log("1 sale: fee, royalty", fee, royalty);
    }

    // 2. Bid for any TestNFT, funded, topped up, filled twice by the signer.
    function _bid() internal {
        uint256 price = 0.002 ether;
        bytes memory config = abi.encode(
            ExchangeAction.BidConfig(ExchangeAction.Side.Bid, IERC721(address(nft)), true, 0, _fixed(price), 100, 2, 0)
        );
        Order o = Order(
            payable(abi.decode(
                    w.exec(
                        address(market()), price, abi.encodeCall(market().create, (OrderSpec(address(x), 0, config), address(0)))
                    ),
                    (address)
                ))
        );
        w.exec(address(o), price, ""); // top up

        require(address(o).balance == 2 * price, "bid funded");
        for (uint256 id = 1; id <= 2; ++id) {
            nft.mint(me, id);
            nft.approve(address(x), id);
            uint256 before = me.balance;
            o.execute(abi.encode(id, price - price / 100, me));
            require(me.balance - before == price - price / 100 && nft.ownerOf(id) == address(w), "bid fill");
        }
        require(o.state() == OrderState.Completed && address(o).balance == 0, "bid done");
        console.log("2 bid: two fills of", price);
    }

    // 3. A sale order's Actions token escrowed in a second sale; the wallet buys it, then claims.
    function _resaleAndClaim() internal {
        rnft.mint(me, 2);
        Order und = _list(address(rnft), 2, 0.008 ether, 0);
        uint256 tokenId = uint256(uint160(address(und)));
        Order listing = _list(address(actions), tokenId, 0.002 ether, 0);
        _buy(listing, ExchangeAction.SaleMode.BuyAndClaim, 0.002 ether, 0.002 ether);
        require(actions.ownerOf(tokenId) == address(w), "token resold");
        w.exec(address(und), 0, abi.encodeCall(Order.execute, (_saleInput(ExchangeAction.SaleMode.Claim, 0))));
        require(rnft.ownerOf(2) == address(w) && und.state() == OrderState.Completed, "claim");
        console.log("3 Actions token resale and claim");
    }

    // 4. Asking price: the signer reprices; the wallet buys only the Actions token, then claims.
    function _askBuyThenClaim() internal {
        nft.mint(me, 3);
        Order o = _list(address(nft), 3, 0.005 ether, 0);
        x.setAsk(o, _fixed(0.004 ether), 0, 10_000);
        _buy(o, ExchangeAction.SaleMode.Buy, 0.004 ether, 0.004 ether);
        require(o.owner() == address(w) && o.isLive(), "bought");
        w.exec(address(o), 0, abi.encodeCall(Order.execute, (_saleInput(ExchangeAction.SaleMode.Claim, 0))));
        require(nft.ownerOf(3) == address(w) && o.state() == OrderState.Completed, "claimed");
        console.log("4 ask, buy, claim");
    }

    // 5. Reserved Artwork palette change: the wallet pays; the owner withdraws its credit.
    function _reserved() internal {
        art.mint(me, 1);
        uint256 price = 0.003 ether;
        uint256 targetValue = 0.001 ether;
        bytes memory config =
            abi.encode(ReservedAction.Config(art, art.operation(1, art.PALETTE(), type(uint256).max), price, targetValue, false));
        art.approve(address(reserved()), 1);
        Order o = market().create(OrderSpec(address(reserved()), 0, config), address(0));
        w.exec(address(o), price, abi.encodeCall(Order.execute, (abi.encode(uint8(42)))));
        require(art.colorOf(1) == 42 && address(art).balance == targetValue, "palette");
        require(o.creditOf(me) == price - targetValue, "credit");
        uint256 before = me.balance;
        o.withdrawCredit(me);
        require(me.balance - before == price - targetValue, "credit withdrawn");
        console.log("5 reserved action, credit", price - targetValue);
    }

    // 6. Cancel and release.
    function _cancelAndRelease() internal {
        nft.mint(me, 4);
        Order o = _list(address(nft), 4, 0.004 ether, 0);
        o.cancel();
        o.release(me, "");
        require(nft.ownerOf(4) == me && o.state() == OrderState.Canceled, "cancel release");
        console.log("6 cancel and release");
    }

    // 7. Scores: the signer's own score, and the archive of the executed sale by its claimant.
    function _scores(Order sold) internal {
        scores().claim(me);
        require(scores().ownerOf(uint160(me)) == me, "own score");
        address claimant = scores().archiveClaimant(address(sold));
        if (claimant == me) {
            scores().claimExecutedAction(address(sold), me);
        } else {
            require(claimant == address(w), "claimant");
            w.exec(address(scores()), 0, abi.encodeCall(scores().claimExecutedAction, (address(sold), address(w))));
        }
        require(scores().ownerOf(uint160(address(sold))) == claimant, "archive");
        console.log("7 scores: own and archive");
    }

    // 8. Two sales ending in five minutes: a plain one, and an inner one held by an outer sale,
    //    with 0.001 ETH sent to the inner order.
    function _expiringSetup() internal returns (Order expiring, Order inner, Order outer) {
        uint64 deadline = uint64(block.timestamp + 300);
        nft.mint(me, 5);
        expiring = _list(address(nft), 5, 0.004 ether, deadline);
        nft.mint(me, 6);
        inner = _list(address(nft), 6, 0.006 ether, deadline);
        (bool ok,) = address(inner).call{value: 0.001 ether}("");
        require(ok, "send to inner");
        outer = _list(address(actions), uint256(uint160(address(inner))), 0.007 ether, 0);
        require(actions.ownerOf(uint160(address(inner))) == address(outer), "escrowed");
    }

    // ---- helpers ----

    function _fixed(uint256 price) internal view returns (ExchangeAction.Schedule memory) {
        return ExchangeAction.Schedule(price, price, uint64(block.timestamp), uint64(block.timestamp));
    }

    function _list(address token, uint256 id, uint256 price, uint64 deadline) internal returns (Order) {
        bytes memory config = abi.encode(
            ExchangeAction.SaleConfig(ExchangeAction.Side.Sale, IERC721(token), id, _fixed(price), 100, 10_000)
        );
        IERC721(token).approve(address(x), id);
        return market().create(OrderSpec(address(x), deadline, config), address(0));
    }

    function _saleInput(ExchangeAction.SaleMode mode, uint256 maxPrice) internal view returns (bytes memory) {
        return abi.encode(mode, address(w), maxPrice, uint64(0));
    }

    function _buy(Order o, ExchangeAction.SaleMode mode, uint256 maxPrice, uint256 value) internal {
        uint256 before = address(w).balance;
        w.exec(address(o), value, abi.encodeCall(Order.execute, (_saleInput(mode, maxPrice))));
        require(before - address(w).balance == maxPrice, "buyer paid the price");
    }
}
