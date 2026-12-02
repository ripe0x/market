// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {IActionsMetadata} from "../src/Actions.sol";
import {StdInvariant} from "forge-std/StdInvariant.sol";
import {Test, console} from "forge-std/Test.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {Market} from "../src/Market.sol";
import {Actions} from "../src/Actions.sol";
import {Order, OrderSpec, OrderState} from "../src/Order.sol";
import {FeeConfig} from "../actions/FeeConfig.sol";
import {ExchangeAction} from "../actions/ExchangeAction.sol";
import {ReservedAction} from "../actions/ReservedAction.sol";
import {Artwork} from "../examples/Artwork.sol";
import {TestNFT, RoyaltyNFT} from "./utils/Mocks.sol";

/// @title Handler
/// @notice Drives the whole owned-orders Market with valid-by-construction calls and keeps an
/// independent ghost model of every order's accounting, Actions-token ownership and NFT custody.
///
/// Redesign the model follows: `create(spec, owner)` deploys and activates a live order in one
/// call; every order mints one Actions token (lazily when owner == issuer); whoever holds that
/// token owns the order; the owner cancels a live order; terminal transitions burn the token;
/// `residual()` is the owner when the order ended; ExchangeAction pays sale proceeds and delivers
/// bid NFTs to the owner read at execution; a sale order's owner may claim its NFT for free (the
/// K_COVERED entries model that owner-only claim path).
///
/// Per order the model tracks the expected state, free balance, per-beneficiary credits, the
/// current token owner while live and the owner recorded at the end. Globally it tracks expected
/// NFT owners and asserts exact ETH conservation across the closed set {users, fee recipient,
/// artist, Artwork, every order}. Every state-changing path selects an account in the right state
/// so no call is expected to revert; the intentional rejections run under `vm.expectRevert`.
contract Handler is Test {
    // ---- system ----
    Market market;
    Actions actions;
    FeeConfig fees;
    ExchangeAction exchange;
    ReservedAction reserved;
    Artwork art;
    TestNFT nft;
    RoyaltyNFT rnft;

    // ---- actors (closed ETH set) ----
    /// users[0..3] issue/own/pay; users[4] is the royalty receiver only, so an order's proceeds
    /// credit and royalty credit never merge into one balance.
    address[5] public users;
    address feeAdmin = makeAddr("feeAdmin");
    address treasury = makeAddr("treasury"); // fee recipient
    address artist = makeAddr("artist");
    uint256 constant START = 10_000 ether;
    uint256 public totalDealt;
    uint16 constant ROYALTY_BPS = 500; // RoyaltyNFT default royalty, paid to users[4]

    // ---- time / ids ----
    uint256 public nowTs = 1_000_000;
    uint256 nextId = 1; // ids for nft/rnft
    uint256 nextArt = 1;

    // ---- order states (mirror OrderState) ----
    uint8 constant S_LIVE = 1;
    uint8 constant S_COMPLETED = 2;
    uint8 constant S_CANCELED = 3;
    uint8 constant S_EXPIRED = 4;

    // ---- order kinds ----
    uint8 constant K_SALE = 0;
    uint8 constant K_BID = 1;
    uint8 constant K_COVERED = 2; // a sale order settled by the owner's free Claim (not by a buyer)
    uint8 constant K_RESERVED = 3;
    uint8 constant K_LISTING = 4; // ExchangeAction sale whose NFT is another sale order's Actions token

    struct Entry {
        Order order;
        uint8 kind;
        uint8 state;
        uint64 deadline;
        address issuer;
        address modelOwner; // current token owner while live, or last owner once ended
        address endOwner; // owner recorded at the terminal transition (== residual())
        address nftAddr; // nft / rnft / art, or actions for a listing
        uint256 nftId; // real id, or the underlying order's token id for a listing
        uint16 royaltyBps; // K_SALE on rnft: ROYALTY_BPS, else 0
        uint256 royaltyAmt; // unused (kept for layout)
        uint256 price;
        uint16 feeBps; // fee snapshot at activation (exchange orders)
        uint64 maxExec;
        uint64 execCount;
        uint256 expFree; // ghost: free balance
        uint256 creditProceeds; // ghost: credit owed to proceedsBeneficiary
        address proceedsBeneficiary; // reserved: payee at execution
        uint256 creditRoyalty; // ghost: credit owed to users[4] (unused now; no flow credits royalty)
        bool escrowed; // sale/covered/listing: asset still inside; reserved: reservation outstanding
        bool parked; // underlying's token escrowed inside its listing (owner == the listing order)
        uint256 linked; // 1-based index of the underlying entry a listing escrows
        bool ownerOnly; // reserved
        uint256 targetValue; // reserved
    }

    Entry[] public entries;
    uint256 constant MAX_ENTRIES = 40;

    // ghost expected NFT owner, for real nft/rnft/art ids
    mapping(address => mapping(uint256 => address)) public expOwner;
    address[] trackNftAddr;
    uint256[] trackNftId;

    // ---- counters ----
    uint256 constant NACT = 20;
    uint256[NACT] public accepted;
    uint256[NACT] public skipped;
    uint256 public rejTerminalExec; // WrongState executing a terminal order
    uint256 public rejCancelNotOwner; // Unauthorized cancelling as a non-owner
    uint256 public rejSurplusLive; // WrongState withdrawing surplus from a live order

    // ---- reached transition bitmap (for the trace test) ----
    uint256 public reached;
    uint8 constant B_CREATE_SALE = 0;
    uint8 constant B_CREATE_BID = 1;
    uint8 constant B_CREATE_COVERED = 2;
    uint8 constant B_CREATE_RESERVED = 3;
    uint8 constant B_CREATE_LISTING = 4;
    uint8 constant B_BUY_SALE = 5;
    uint8 constant B_BUY_LISTING = 6;
    uint8 constant B_BID_PARTIAL = 7;
    uint8 constant B_BID_FINAL = 8;
    uint8 constant B_REPLENISH = 9;
    uint8 constant B_EXEC_COVERED = 10;
    uint8 constant B_EXEC_RESERVED_OWNER = 11;
    uint8 constant B_EXEC_RESERVED_ANY = 12;
    uint8 constant B_TRANSFER = 13;
    uint8 constant B_CANCEL_OTHER = 14;
    uint8 constant B_CANCEL_COVERED = 15;
    uint8 constant B_EXPIRE_OTHER = 16;
    uint8 constant B_EXPIRE_COVERED = 17;
    uint8 constant B_RELEASE_SALE = 18;
    uint8 constant B_RELEASE_COVERED = 19;
    uint8 constant B_RELEASE_RESERVED = 20;
    uint8 constant B_RELEASE_LISTING = 21;
    uint8 constant B_WITHDRAW_SURPLUS = 22;
    uint8 constant B_RELEASE_CREDIT = 23;
    uint8 constant B_WITHDRAW_CREDIT = 24;
    uint8 constant B_SET_FEE = 25;
    uint8 constant B_WARP = 26;
    uint8 constant B_PROBE = 27;

    constructor() {
        vm.warp(nowTs);
        market = new Market(IActionsMetadata(address(0)));
        actions = market.actions();
        fees = new FeeConfig(feeAdmin, treasury);
        exchange = new ExchangeAction(market, fees);
        reserved = new ReservedAction(market);
        art = new Artwork(artist);
        nft = new TestNFT();
        rnft = new RoyaltyNFT();
        for (uint256 i; i < 5; ++i) {
            users[i] = makeAddr(string.concat("user", vm.toString(i)));
            vm.deal(users[i], START);
            totalDealt += START;
        }
        rnft.setRoyalty(users[4], ROYALTY_BPS); // royalty receiver is a tracked user
    }

    // ================= helpers =================

    function entriesLength() external view returns (uint256) {
        return entries.length;
    }

    function _expired(Entry storage e) internal view returns (bool) {
        return e.deadline != 0 && nowTs >= e.deadline;
    }

    function _live(Entry storage e) internal view returns (bool) {
        return e.state == S_LIVE && !_expired(e);
    }

    function _richest() internal view returns (address who, uint256 bal) {
        for (uint256 i; i < 5; ++i) {
            if (users[i].balance >= bal) {
                bal = users[i].balance;
                who = users[i];
            }
        }
    }

    /// Richest user who is not `who`; used so a sale's own owner never tries to buy it (OwnerBuys).
    function _richestNot(address who) internal view returns (address best, uint256 bal) {
        for (uint256 i; i < 5; ++i) {
            if (users[i] == who) continue;
            if (users[i].balance >= bal) {
                bal = users[i].balance;
                best = users[i];
            }
        }
    }

    function _user(uint256 seed) internal view returns (address) {
        return users[seed % 5];
    }

    function _issuer(uint256 seed) internal view returns (address) {
        return users[seed % 4];
    }

    function _start(uint256 seed) internal view returns (uint256) {
        uint256 n = entries.length;
        return n == 0 ? 0 : seed % n;
    }

    function _hit(uint8 b) internal {
        reached |= (uint256(1) << b);
    }

    function _trackNft(address a, uint256 id) internal {
        trackNftAddr.push(a);
        trackNftId.push(id);
    }

    function _tokenExists(uint256 id) internal view returns (bool, address) {
        try actions.ownerOf(id) returns (address o) {
            return (true, o);
        } catch {
            return (false, address(0));
        }
    }

    function _id(Order o) internal pure returns (uint256) {
        return uint256(uint160(address(o)));
    }

    function _userIndex(address a) internal view returns (int256) {
        for (uint256 i; i < 5; ++i) {
            if (users[i] == a) return int256(i);
        }
        return -1;
    }

    function _spec(address action, uint64 dl, bytes memory config) internal pure returns (OrderSpec memory) {
        return OrderSpec(action, dl, config);
    }

    function _schedule(uint256 price) internal view returns (ExchangeAction.Schedule memory) {
        return ExchangeAction.Schedule(price, price, uint64(nowTs), uint64(nowTs));
    }

    function _saleConfig(address col, uint256 id, uint256 price) internal view returns (bytes memory) {
        return abi.encode(
            ExchangeAction.SaleConfig(ExchangeAction.Side.Sale, IERC721(col), id, _schedule(price), 100, 10_000)
        );
    }

    function _bidConfig(uint256 price, uint64 maxExec) internal view returns (bytes memory) {
        return abi.encode(
            ExchangeAction.BidConfig(
                ExchangeAction.Side.Bid, IERC721(address(nft)), true, 0, _schedule(price), 100, maxExec, 0
            )
        );
    }

    // ================= creation =================

    function createSale(uint256 seed) external {
        if (entries.length >= MAX_ENTRIES) {
            skipped[0]++;
            return;
        }
        address iss = _issuer(seed);
        bool royal = (seed >> 1) & 1 == 1;
        address col = royal ? address(rnft) : address(nft);
        uint256 id = nextId++;
        if (royal) rnft.mint(iss, id);
        else nft.mint(iss, id);
        uint64 dl = (seed >> 2) % 3 == 0 ? 0 : uint64(nowTs + _bound(seed, 1 days, 30 days));
        uint256 price = _bound(seed >> 8, 0.01 ether, 5 ether);
        vm.startPrank(iss);
        IERC721(col).approve(address(exchange), id);
        Order o = market.create(_spec(address(exchange), dl, _saleConfig(col, id, price)), address(0));
        vm.stopPrank();

        Entry storage e = entries.push();
        e.order = o;
        e.kind = K_SALE;
        e.state = S_LIVE;
        e.deadline = dl;
        e.issuer = iss;
        e.modelOwner = iss;
        e.nftAddr = col;
        e.nftId = id;
        e.royaltyBps = royal ? ROYALTY_BPS : 0;
        e.price = price;
        e.feeBps = fees.feeBps();
        e.escrowed = true;
        expOwner[col][id] = address(o);
        _trackNft(col, id);
        accepted[0]++;
        _hit(B_CREATE_SALE);
    }

    function createBid(uint256 seed) external {
        if (entries.length >= MAX_ENTRIES) {
            skipped[1]++;
            return;
        }
        address iss = _issuer(seed);
        // Sometimes hand a funded bid to another user at activation (D1 stored owner).
        address ownerArg = (seed >> 1) & 1 == 1 ? _user(seed >> 9) : address(0);
        address modelOwner = ownerArg == address(0) ? iss : ownerArg;
        uint64 maxExec = uint64(_bound(seed >> 2, 1, 3));
        uint256 price = _bound(seed >> 4, 0.01 ether, 2 ether);
        uint256 want = price * maxExec + _bound(seed >> 12, 0, 1 ether);
        uint256 funding = want > iss.balance ? iss.balance : want;
        uint64 dl = (seed >> 20) & 1 == 1 ? uint64(nowTs + _bound(seed, 1 days, 30 days)) : 0;
        vm.prank(iss);
        Order o = market.create{value: funding}(_spec(address(exchange), dl, _bidConfig(price, maxExec)), ownerArg);

        Entry storage e = entries.push();
        e.order = o;
        e.kind = K_BID;
        e.state = S_LIVE;
        e.deadline = dl;
        e.issuer = iss;
        e.modelOwner = modelOwner;
        e.nftAddr = address(nft);
        e.price = price;
        e.feeBps = fees.feeBps();
        e.maxExec = maxExec;
        e.expFree = funding;
        accepted[1]++;
        _hit(B_CREATE_BID);
    }

    /// A sale order that the model settles by the owner's free Claim (never bought). The schedule
    /// price is irrelevant to Claim; it holds a plain TestNFT so no royalty ever applies.
    function createCovered(uint256 seed) external {
        if (entries.length >= MAX_ENTRIES) {
            skipped[2]++;
            return;
        }
        address iss = _issuer(seed);
        uint256 id = nextId++;
        nft.mint(iss, id);
        uint256 price = _bound(seed >> 8, 0.01 ether, 5 ether);
        uint64 dl = (seed >> 2) % 3 == 0 ? 0 : uint64(nowTs + _bound(seed, 1 days, 30 days));
        vm.startPrank(iss);
        nft.approve(address(exchange), id);
        Order o = market.create(_spec(address(exchange), dl, _saleConfig(address(nft), id, price)), address(0));
        vm.stopPrank();

        Entry storage e = entries.push();
        e.order = o;
        e.kind = K_COVERED;
        e.state = S_LIVE;
        e.deadline = dl;
        e.issuer = iss;
        e.modelOwner = iss;
        e.nftAddr = address(nft);
        e.nftId = id;
        e.price = price;
        e.feeBps = fees.feeBps();
        e.escrowed = true;
        expOwner[address(nft)][id] = address(o);
        _trackNft(address(nft), id);
        accepted[2]++;
        _hit(B_CREATE_COVERED);
    }

    function createReserved(uint256 seed) external {
        if (entries.length >= MAX_ENTRIES) {
            skipped[3]++;
            return;
        }
        address iss = _issuer(seed);
        uint256 aid = nextArt++;
        vm.prank(artist);
        art.mint(iss, aid);
        uint8 kind = uint8((seed >> 1) & 1);
        bool ownerOnly = (seed >> 2) & 1 == 1;
        uint256 tv = _bound(seed >> 8, 0, 1 ether);
        uint256 price = tv + _bound(seed >> 16, 0, 2 ether);
        bytes memory op = art.operation(aid, kind, type(uint256).max);
        bytes memory config = abi.encode(ReservedAction.Config(art, op, price, tv, ownerOnly));
        vm.startPrank(iss);
        art.approve(address(reserved), aid); // authorize ReservedAction to reserve during activation
        Order o = market.create(_spec(address(reserved), 0, config), address(0));
        vm.stopPrank();

        Entry storage e = entries.push();
        e.order = o;
        e.kind = K_RESERVED;
        e.state = S_LIVE;
        e.issuer = iss;
        e.modelOwner = iss;
        e.nftAddr = address(art);
        e.nftId = aid;
        e.price = price;
        e.targetValue = tv;
        e.ownerOnly = ownerOnly;
        e.escrowed = true; // reservation outstanding (not a held asset)
        expOwner[address(art)][aid] = iss; // the art never leaves the issuer
        _trackNft(address(art), aid);
        accepted[3]++;
        _hit(B_CREATE_RESERVED);
    }

    function createListing(uint256 seed) external {
        if (entries.length + 2 > MAX_ENTRIES) {
            skipped[4]++;
            return;
        }
        address iss = _issuer(seed);
        uint256 id = nextId++;
        nft.mint(iss, id);
        uint256 price = _bound(seed >> 8, 0.01 ether, 5 ether);
        // 1) a sale order holding a plain NFT, owned (lazily) by the issuer, settled by Claim.
        vm.startPrank(iss);
        nft.approve(address(exchange), id);
        Order c = market.create(_spec(address(exchange), 0, _saleConfig(address(nft), id, price)), address(0));
        vm.stopPrank();
        uint256 cTokenId = _id(c);

        // 2) a sale that escrows that order's Actions token at activation.
        uint256 premium = _bound(seed >> 20, 0.01 ether, 3 ether);
        vm.startPrank(iss);
        actions.approve(address(exchange), cTokenId);
        Order l = market.create(_spec(address(exchange), 0, _saleConfig(address(actions), cTokenId, premium)), address(0));
        vm.stopPrank();

        // underlying entry (parked: its Actions token is owned by the listing order), settled by Claim
        Entry storage ce = entries.push();
        ce.order = c;
        ce.kind = K_COVERED;
        ce.state = S_LIVE;
        ce.issuer = iss;
        ce.modelOwner = address(l);
        ce.nftAddr = address(nft);
        ce.nftId = id;
        ce.price = price;
        ce.escrowed = true;
        ce.parked = true;
        expOwner[address(nft)][id] = address(c);
        _trackNft(address(nft), id);
        uint256 coveredIdx = entries.length - 1;

        // listing entry
        Entry storage le = entries.push();
        le.order = l;
        le.kind = K_LISTING;
        le.state = S_LIVE;
        le.issuer = iss;
        le.modelOwner = iss;
        le.nftAddr = address(actions);
        le.nftId = cTokenId;
        le.price = premium;
        le.feeBps = fees.feeBps();
        le.escrowed = true;
        le.linked = coveredIdx + 1;
        accepted[4]++;
        _hit(B_CREATE_LISTING);
    }

    // ================= execution / trading =================

    function buySale(uint256 seed) external {
        uint256 n = entries.length;
        uint256 st = _start(seed);
        for (uint256 k; k < n; ++k) {
            Entry storage e = entries[(st + k) % n];
            if ((e.kind != K_SALE && e.kind != K_LISTING) || !_live(e) || !e.escrowed) continue;
            // D516: owners cannot buy their own order, so pick a buyer other than the current owner.
            (address buyer, uint256 bal) = _richestNot(e.modelOwner);
            if (bal < e.price) {
                skipped[5]++;
                return;
            }
            // D516: an asking price is bound to the account that set it. The config schedule applies
            // only while the issuer owns the order; any later owner must set their own ask first.
            if (e.modelOwner != e.issuer) {
                vm.prank(e.modelOwner);
                exchange.setAsk(e.order, _schedule(e.price), 0, 10_000);
            }
            uint256 fee = e.price * e.feeBps / 10_000;
            uint256 royalty;
            if (e.royaltyBps != 0) {
                royalty = e.price * e.royaltyBps / 10_000;
                if (royalty > e.price - fee) royalty = e.price - fee;
            }
            uint256 proceeds = e.price - fee - royalty;
            uint256 extra = _bound(seed >> 8, 0, 0.5 ether);
            uint256 value = bal >= e.price + extra ? e.price + extra : e.price;
            address recipient = _user(seed >> 16);
            if (recipient == address(e.order)) recipient = users[0];

            address ownerAtExec = e.modelOwner; // proceeds must land here
            uint256 ownerBefore = ownerAtExec.balance;
            vm.prank(buyer);
            e.order.execute{value: value}(abi.encode(ExchangeAction.SaleMode.BuyAndClaim, recipient, e.price, uint64(0)));

            // Proceeds go to the owner read at execution, not the issuer.
            if (ownerAtExec != buyer && ownerAtExec != users[4]) {
                assertEq(ownerAtExec.balance - ownerBefore, proceeds, "sale proceeds -> owner");
            }

            if (e.kind == K_LISTING) {
                Entry storage ce = entries[e.linked - 1];
                ce.parked = false;
                ce.modelOwner = recipient; // the underlying order's new owner
                _hit(B_BUY_LISTING);
            } else {
                expOwner[e.nftAddr][e.nftId] = recipient;
                _hit(B_BUY_SALE);
            }
            e.escrowed = false;
            e.state = S_COMPLETED;
            // The buyer's recipient takes the executed record and becomes the residual (D517).
            e.modelOwner = recipient;
            e.endOwner = recipient;
            accepted[5]++;
            return;
        }
        skipped[5]++;
    }

    function sellIntoBid(uint256 seed) external {
        uint256 n = entries.length;
        uint256 st = _start(seed);
        for (uint256 k; k < n; ++k) {
            Entry storage e = entries[(st + k) % n];
            if (e.kind != K_BID || !_live(e) || e.execCount >= e.maxExec || e.expFree < e.price) continue;
            address s = _user(seed);
            uint256 tid = nextId++;
            nft.mint(s, tid);
            expOwner[address(nft)][tid] = s;
            _trackNft(address(nft), tid);
            address proceedsTo = _user(seed >> 8);
            address ownerAtExec = e.modelOwner; // the bought NFT must land here
            vm.startPrank(s);
            nft.approve(address(exchange), tid);
            e.order.execute(abi.encode(tid, uint256(0), proceedsTo));
            vm.stopPrank();

            e.expFree -= e.price; // fee + proceeds leave the free balance (TestNFT: no royalty)
            e.execCount += 1;
            expOwner[address(nft)][tid] = ownerAtExec;
            assertEq(nft.ownerOf(tid), ownerAtExec, "bid NFT -> owner");
            if (e.execCount >= e.maxExec) {
                e.state = S_COMPLETED;
                e.endOwner = ownerAtExec;
                _hit(B_BID_FINAL);
            } else {
                _hit(B_BID_PARTIAL);
            }
            accepted[6]++;
            return;
        }
        skipped[6]++;
    }

    function replenishBid(uint256 seed) external {
        uint256 n = entries.length;
        uint256 st = _start(seed);
        for (uint256 k; k < n; ++k) {
            Entry storage e = entries[(st + k) % n];
            if (e.kind != K_BID || e.state != S_LIVE) continue;
            (address funder, uint256 bal) = _richest();
            if (bal < 0.01 ether) {
                skipped[7]++;
                return;
            }
            uint256 amt = _bound(seed >> 8, 0.01 ether, bal < 2 ether ? bal : 2 ether);
            vm.prank(funder);
            (bool ok,) = address(e.order).call{value: amt}("");
            require(ok, "replenish");
            e.expFree += amt;
            accepted[7]++;
            _hit(B_REPLENISH);
            return;
        }
        skipped[7]++;
    }

    /// The owner of a K_COVERED sale order claims its NFT for free (SaleMode.Claim, owner-only).
    function executeCovered(uint256 seed) external {
        uint256 n = entries.length;
        uint256 st = _start(seed);
        for (uint256 k; k < n; ++k) {
            Entry storage e = entries[(st + k) % n];
            if (e.kind != K_COVERED || e.parked || !_live(e) || !e.escrowed) continue;
            address h = e.modelOwner; // owner-only Claim
            if (_userIndex(h) < 0) {
                skipped[8]++;
                return;
            }
            address recipient = _user(seed >> 8);
            if (recipient == address(e.order)) recipient = users[0];
            vm.prank(h);
            e.order.execute(abi.encode(ExchangeAction.SaleMode.Claim, recipient, uint256(0), uint64(0)));

            // Claim takes no ETH: the NFT moves to the recipient, no fee, no royalty, no credits.
            expOwner[e.nftAddr][e.nftId] = recipient;
            e.escrowed = false;
            e.state = S_COMPLETED;
            e.endOwner = h;
            accepted[8]++;
            _hit(B_EXEC_COVERED);
            return;
        }
        skipped[8]++;
    }

    function executeReserved(uint256 seed) external {
        uint256 n = entries.length;
        uint256 st = _start(seed);
        for (uint256 k; k < n; ++k) {
            Entry storage e = entries[(st + k) % n];
            if (e.kind != K_RESERVED || !_live(e) || !e.escrowed) continue;
            address actor;
            address payee;
            if (e.ownerOnly) {
                if (_userIndex(e.modelOwner) < 0 || e.modelOwner.balance < e.price) {
                    skipped[9]++;
                    return;
                }
                actor = e.modelOwner;
                payee = e.issuer;
            } else {
                (address rich, uint256 bal) = _richest();
                if (bal < e.price) {
                    skipped[9]++;
                    return;
                }
                actor = rich;
                payee = e.modelOwner; // whoever did not execute: the owner
            }
            uint8 choice = uint8(_bound(seed >> 8, 0, 255));
            vm.prank(actor);
            e.order.execute{value: e.price}(abi.encode(choice));

            if (e.price > e.targetValue) {
                e.creditProceeds += e.price - e.targetValue;
                e.proceedsBeneficiary = payee;
            }
            e.escrowed = false;
            e.state = S_COMPLETED;
            e.endOwner = e.modelOwner;
            accepted[9]++;
            _hit(e.ownerOnly ? B_EXEC_RESERVED_OWNER : B_EXEC_RESERVED_ANY);
            return;
        }
        skipped[9]++;
    }

    function transferToken(uint256 seed) external {
        uint256 n = entries.length;
        uint256 st = _start(seed);
        for (uint256 k; k < n; ++k) {
            Entry storage e = entries[(st + k) % n];
            if (e.parked || !_live(e) || _userIndex(e.modelOwner) < 0) continue;
            address from = e.modelOwner;
            address to = _user(seed >> 8);
            if (to == from) to = users[(seed >> 16) % 5];
            if (to == from) to = users[(from == users[0]) ? 1 : 0];
            vm.prank(from);
            actions.transferFrom(from, to, _id(e.order));
            e.modelOwner = to;
            accepted[10]++;
            _hit(B_TRANSFER);
            return;
        }
        skipped[10]++;
    }

    // ================= lifecycle endings =================

    function cancelOrder(uint256 seed) external {
        uint256 n = entries.length;
        uint256 st = _start(seed);
        for (uint256 k; k < n; ++k) {
            Entry storage e = entries[(st + k) % n];
            if (e.parked || !_live(e) || _userIndex(e.modelOwner) < 0) continue;
            vm.prank(e.modelOwner); // only the owner may cancel a live order
            e.order.cancel();
            e.state = S_CANCELED;
            e.endOwner = e.modelOwner;
            accepted[11]++;
            _hit(e.kind == K_COVERED ? B_CANCEL_COVERED : B_CANCEL_OTHER);
            return;
        }
        skipped[11]++;
    }

    function finalizeExpiryOrder(uint256 seed) external {
        uint256 n = entries.length;
        uint256 st = _start(seed);
        for (uint256 k; k < n; ++k) {
            Entry storage e = entries[(st + k) % n];
            if (e.state != S_LIVE || e.deadline == 0 || nowTs < e.deadline) continue;
            vm.prank(users[0]); // anyone may finalize an expired order
            e.order.finalizeExpiry();
            e.state = S_EXPIRED;
            e.endOwner = e.modelOwner;
            accepted[13]++;
            _hit(e.kind == K_COVERED ? B_EXPIRE_COVERED : B_EXPIRE_OTHER);
            return;
        }
        skipped[13]++;
    }

    function releaseOrder(uint256 seed) external {
        uint256 n = entries.length;
        uint256 st = _start(seed);
        for (uint256 k; k < n; ++k) {
            Entry storage e = entries[(st + k) % n];
            bool terminal = e.state == S_CANCELED || e.state == S_EXPIRED;
            if (!terminal || !e.escrowed) continue;
            address residual = e.endOwner; // owner when the order ended
            address recipient = _user(seed >> 8);
            if (recipient == address(e.order)) recipient = users[0];
            if (e.kind == K_RESERVED) {
                vm.prank(residual);
                e.order.release(recipient, ""); // frees the reservation; the art never moved
                e.escrowed = false;
                accepted[14]++;
                _hit(B_RELEASE_RESERVED);
                return;
            }
            if (e.kind == K_COVERED) {
                // A K_COVERED sale order releases like any sale: the escrowed NFT goes where the
                // ending owner (residual) chooses.
                vm.prank(residual);
                e.order.release(recipient, "");
                expOwner[e.nftAddr][e.nftId] = recipient;
                e.escrowed = false;
                accepted[14]++;
                _hit(B_RELEASE_COVERED);
                return;
            }
            if (e.kind == K_LISTING) {
                vm.prank(residual);
                e.order.release(recipient, ""); // the escrowed Actions token returns to recipient
                Entry storage ce = entries[e.linked - 1];
                ce.parked = false;
                ce.modelOwner = recipient;
                e.escrowed = false;
                accepted[14]++;
                _hit(B_RELEASE_LISTING);
                return;
            }
            // sale: the escrowed NFT returns where the ending owner chooses
            vm.prank(residual);
            e.order.release(recipient, "");
            expOwner[e.nftAddr][e.nftId] = recipient;
            e.escrowed = false;
            accepted[14]++;
            _hit(B_RELEASE_SALE);
            return;
        }
        skipped[14]++;
    }

    function withdrawSurplusOrder(uint256 seed) external {
        uint256 n = entries.length;
        uint256 st = _start(seed);
        for (uint256 k; k < n; ++k) {
            Entry storage e = entries[(st + k) % n];
            if (e.state == S_LIVE || e.expFree == 0) continue; // residual() reverts for live orders
            uint256 amt = _bound(seed >> 8, 0, e.expFree);
            address recipient = _user(seed >> 16);
            if (recipient == address(e.order)) recipient = users[0];
            vm.prank(e.endOwner); // only the residual (ending owner) may withdraw surplus
            e.order.withdrawSurplus(recipient, amt);
            e.expFree -= amt;
            accepted[15]++;
            _hit(B_WITHDRAW_SURPLUS);
            return;
        }
        skipped[15]++;
    }

    function releaseCreditOrder(uint256 seed) external {
        uint256 n = entries.length;
        uint256 st = _start(seed);
        for (uint256 k; k < n; ++k) {
            Entry storage e = entries[(st + k) % n];
            if (e.creditProceeds == 0 || e.proceedsBeneficiary == address(0)) continue;
            vm.prank(users[0]);
            e.order.releaseCredit(e.proceedsBeneficiary); // pays the beneficiary to itself
            e.creditProceeds = 0;
            accepted[16]++;
            _hit(B_RELEASE_CREDIT);
            return;
        }
        skipped[16]++;
    }

    function withdrawCreditOrder(uint256 seed) external {
        uint256 n = entries.length;
        uint256 st = _start(seed);
        for (uint256 k; k < n; ++k) {
            Entry storage e = entries[(st + k) % n];
            address recipient = _user(seed >> 8);
            if (recipient == address(e.order)) recipient = users[0];
            if (e.creditRoyalty != 0) {
                vm.prank(users[4]);
                e.order.withdrawCredit(recipient);
                e.creditRoyalty = 0;
                accepted[17]++;
                _hit(B_WITHDRAW_CREDIT);
                return;
            }
            if (e.creditProceeds != 0 && e.proceedsBeneficiary != address(0)) {
                vm.prank(e.proceedsBeneficiary);
                e.order.withdrawCredit(recipient);
                e.creditProceeds = 0;
                accepted[17]++;
                _hit(B_WITHDRAW_CREDIT);
                return;
            }
        }
        skipped[17]++;
    }

    function setFee(uint256 seed) external {
        uint16 bps = uint16(_bound(seed, 0, 100));
        vm.prank(feeAdmin);
        fees.setFee(bps);
        accepted[18]++;
        _hit(B_SET_FEE);
    }

    function warpTime(uint256 seed) external {
        nowTs += _bound(seed, 1 hours, 5 days);
        vm.warp(nowTs);
        accepted[19]++;
        _hit(B_WARP);
    }

    /// @notice Deterministic time jump used only by the trace test; not a target selector.
    function forceWarp(uint256 secs) external {
        nowTs += secs;
        vm.warp(nowTs);
    }

    /// @notice Intentional invalid calls, each asserted to revert with its exact selector.
    function probeReject(uint256 seed) external {
        uint256 n = entries.length;
        if (n == 0) {
            skipped[12]++;
            return;
        }
        uint256 st = _start(seed);
        uint256 variant = seed % 3;
        if (variant == 0) {
            for (uint256 k; k < n; ++k) {
                Entry storage e = entries[(st + k) % n];
                if (e.state == S_LIVE) continue; // need a terminal order
                vm.prank(users[0]);
                vm.expectRevert(Order.WrongState.selector);
                e.order.execute("");
                accepted[12]++;
                rejTerminalExec++;
                _hit(B_PROBE);
                return;
            }
        } else if (variant == 1) {
            for (uint256 k; k < n; ++k) {
                Entry storage e = entries[(st + k) % n];
                if (e.parked || !_live(e) || _userIndex(e.modelOwner) < 0) continue;
                address notOwner = e.modelOwner == users[0] ? users[1] : users[0];
                vm.prank(notOwner);
                vm.expectRevert(Order.Unauthorized.selector);
                e.order.cancel();
                accepted[12]++;
                rejCancelNotOwner++;
                _hit(B_PROBE);
                return;
            }
        } else {
            for (uint256 k; k < n; ++k) {
                Entry storage e = entries[(st + k) % n];
                if (!_live(e)) continue; // residual() reverts WrongState for a live order
                vm.prank(users[0]);
                vm.expectRevert(Order.WrongState.selector);
                e.order.withdrawSurplus(users[0], 0);
                accepted[12]++;
                rejSurplusLive++;
                _hit(B_PROBE);
                return;
            }
        }
        skipped[12]++;
    }

    // ================= invariant checks =================

    function check() external {
        uint256 ethSum;
        for (uint256 i; i < 5; ++i) ethSum += users[i].balance;
        ethSum += treasury.balance + artist.balance + address(art).balance;

        uint256[5] memory owned; // live orders plus kept executed records

        for (uint256 i; i < entries.length; ++i) {
            Entry storage e = entries[i];
            Order o = e.order;
            ethSum += address(o).balance;

            // state mirror
            assertEq(uint8(o.state()), e.state, "state");

            // accounting: balance == credits + free; totalCredits == model; per-beneficiary credits
            uint256 tc = e.creditProceeds + e.creditRoyalty;
            assertEq(o.totalCredits(), tc, "totalCredits");
            assertEq(address(o).balance, tc + e.expFree, "balance==credits+free");
            assertGe(address(o).balance, o.totalCredits(), "free>=0");
            if (e.proceedsBeneficiary != address(0)) {
                if (e.proceedsBeneficiary == users[4]) {
                    assertEq(o.creditOf(users[4]), e.creditProceeds + e.creditRoyalty, "credit(users4)");
                } else {
                    assertEq(o.creditOf(e.proceedsBeneficiary), e.creditProceeds, "creditProceeds");
                    assertEq(o.creditOf(users[4]), e.creditRoyalty, "creditRoyalty");
                }
            } else {
                assertEq(o.creditOf(users[4]), e.creditRoyalty, "creditRoyalty0");
            }

            // ownership / token existence
            (bool exists, address owner) = _tokenExists(_id(o));
            if (e.state == S_LIVE) {
                assertTrue(exists, "live token exists");
                assertEq(owner, e.modelOwner, "owner == model"); // exactly one owner, matching the model
                assertTrue(owner != address(o), "token not self-owned");
                int256 ui = _userIndex(owner);
                if (ui >= 0) owned[uint256(ui)]++;
            } else {
                if (e.state == S_COMPLETED) {
                    // An executed order keeps its token with the owner at execution.
                    assertTrue(exists, "executed token kept");
                    assertEq(owner, e.endOwner, "kept by end owner");
                    int256 ui = _userIndex(owner);
                    if (ui >= 0) owned[uint256(ui)]++;
                } else {
                    assertTrue(!exists, "canceled or expired token burned");
                }
                assertEq(o.residual(), e.endOwner, "residual == end owner");
            }

            // bid execution bound
            if (e.kind == K_BID) {
                assertLe(e.execCount, e.maxExec, "execCount<=maxExec");
                if (e.state == S_COMPLETED) assertEq(e.execCount, e.maxExec, "complete==max");
            }
        }

        assertEq(ethSum, totalDealt, "eth conservation");

        // Actions.balanceOf(user) equals the number of live orders the model says the user owns.
        for (uint256 u; u < 5; ++u) {
            assertEq(actions.balanceOf(users[u]), owned[u], "balanceOf == live owned + executed kept");
        }

        // NFT custody for every real nft/rnft/art id
        for (uint256 j; j < trackNftId.length; ++j) {
            address col = trackNftAddr[j];
            uint256 id = trackNftId[j];
            assertEq(IERC721(col).ownerOf(id), expOwner[col][id], "nft owner");
        }
    }

    function summary() external view {
        string[NACT] memory names = [
            "createSale",
            "createBid",
            "createCovered",
            "createReserved",
            "createListing",
            "buySale",
            "sellIntoBid",
            "replenishBid",
            "executeCovered",
            "executeReserved",
            "transferToken",
            "cancelOrder",
            "probeReject",
            "finalizeExpiry",
            "releaseOrder",
            "withdrawSurplus",
            "releaseCredit",
            "withdrawCredit",
            "setFee",
            "warpTime"
        ];
        console.log("=== Market owned-orders invariant handler summary ===");
        console.log("entries created:", entries.length);
        console.log("action                 accepted   skipped");
        for (uint256 i; i < NACT; ++i) {
            console.log(string.concat(_pad(names[i]), _padNum(accepted[i]), "   ", vm.toString(skipped[i])));
        }
        console.log("expected rejections (terminalExec / cancelNotOwner / surplusLive):");
        console.log(rejTerminalExec, rejCancelNotOwner, rejSurplusLive);
        console.log("reached transition bitmap:", reached);
    }

    function _pad(string memory s) internal pure returns (string memory) {
        bytes memory b = bytes(s);
        if (b.length >= 22) return s;
        bytes memory out = new bytes(22);
        for (uint256 i; i < 22; ++i) out[i] = i < b.length ? b[i] : bytes1(" ");
        return string(out);
    }

    function _padNum(uint256 v) internal pure returns (string memory) {
        return string.concat(vm.toString(v), "         ");
    }
}

/// @notice Wires the handler as the only invariant target and asserts the full ghost model after
/// every call. Run the heavy campaign with `FOUNDRY_PROFILE=invariant`.
contract InvariantTest is StdInvariant, Test {
    Handler handler;

    function setUp() public {
        handler = new Handler();
        bytes4[] memory sel = new bytes4[](20);
        sel[0] = handler.createSale.selector;
        sel[1] = handler.createBid.selector;
        sel[2] = handler.createCovered.selector;
        sel[3] = handler.createReserved.selector;
        sel[4] = handler.createListing.selector;
        sel[5] = handler.buySale.selector;
        sel[6] = handler.sellIntoBid.selector;
        sel[7] = handler.replenishBid.selector;
        sel[8] = handler.executeCovered.selector;
        sel[9] = handler.executeReserved.selector;
        sel[10] = handler.transferToken.selector;
        sel[11] = handler.cancelOrder.selector;
        sel[12] = handler.finalizeExpiryOrder.selector;
        sel[13] = handler.releaseOrder.selector;
        sel[14] = handler.withdrawSurplusOrder.selector;
        sel[15] = handler.releaseCreditOrder.selector;
        sel[16] = handler.withdrawCreditOrder.selector;
        sel[17] = handler.setFee.selector;
        sel[18] = handler.warpTime.selector;
        sel[19] = handler.probeReject.selector;
        targetSelector(FuzzSelector({addr: address(handler), selectors: sel}));
        targetContract(address(handler));
    }

    /// @notice The whole ghost model holds after every handler call.
    function invariant_model() public {
        handler.check();
    }

    function afterInvariant() public {
        handler.summary();
    }
}

/// @notice A fixed sequence proving the handler is active and reaches every transition type. It
/// forces the starvation-prone transitions (expiries, covered cancel) deterministically, then
/// loops all actions with varied seeds until the reached-bitmap is full, asserting the model.
contract InvariantTraceTest is Test {
    Handler handler;
    uint256 constant ALL = (uint256(1) << 28) - 1;

    function setUp() public {
        handler = new Handler();
    }

    function test_trace_reachesEveryTransition() public {
        // Deterministic preamble. Seed 100 gives createSale and createCovered a deadline; a
        // fully-random loop starves expiries because every deadlined order is consumed first.
        handler.createSale(100); // entry 0: live sale with a deadline
        handler.createCovered(100); // entry 1: live claim-settled sale with a deadline, owned by issuer
        handler.createCovered(2); // entry 2: live claim-settled sale, no deadline, owned by issuer
        handler.createReserved(7); // entry 3: live reserved
        handler.createListing(5); // entries 4 (parked underlying) + 5 (listing sale)

        handler.cancelOrder(2); // cancels entry 2 (the first cancelable K_COVERED) -> covered cancel
        handler.cancelOrder(5); // cancels the listing (entry 5) -> other cancel
        handler.releaseOrder(5); // releases the listing's Actions token -> listing release
        handler.cancelOrder(3); // cancels the reserved order (entry 3)
        handler.releaseOrder(3); // frees the reservation -> reserved release
        handler.releaseOrder(2); // releases the canceled covered's collateral -> covered release

        handler.forceWarp(31 days); // past both deadlines (<= 30 days)
        handler.finalizeExpiryOrder(0); // entry 0 (sale) expires -> other expiry
        handler.finalizeExpiryOrder(1); // entry 1 (covered) expires -> covered expiry
        handler.releaseOrder(0); // releases the expired sale's NFT -> sale release
        handler.check();

        uint256 i;
        for (; i < 400 && handler.reached() != ALL; ++i) {
            uint256 s = uint256(keccak256(abi.encode(i)));
            handler.createSale(s);
            handler.createBid(s >> 2);
            handler.createCovered(s >> 4);
            handler.createReserved(s >> 6);
            handler.createListing(s >> 8);
            handler.buySale(s >> 10);
            handler.sellIntoBid(s >> 12);
            handler.replenishBid(s >> 14);
            handler.transferToken(s >> 16);
            handler.executeCovered(s >> 18);
            handler.executeReserved(s >> 20);
            handler.warpTime(s >> 22);
            handler.finalizeExpiryOrder(s >> 24);
            handler.cancelOrder(s >> 26);
            handler.releaseOrder(s >> 30);
            handler.withdrawSurplusOrder(s >> 32);
            // Reserved orders are the only credit source since D516; alternate which path drains it.
            if (i % 2 == 0) {
                handler.releaseCreditOrder(s >> 34);
                handler.withdrawCreditOrder(s >> 36);
            } else {
                handler.withdrawCreditOrder(s >> 36);
                handler.releaseCreditOrder(s >> 34);
            }
            handler.setFee(s >> 38);
            handler.probeReject(s >> 40);
            if (i % 50 == 0) handler.check(); // model holds through the sequence
        }
        handler.check();
        handler.summary();
        console.log("trace iterations:", i);
        uint256 r = handler.reached();
        for (uint8 b; b < 28; ++b) {
            if (r & (uint256(1) << b) == 0) console.log("MISSING bit", b);
        }
        assertEq(r, ALL, "not every transition reached");
    }
}
