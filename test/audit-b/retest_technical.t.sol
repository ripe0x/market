// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {Vm} from "forge-std/Vm.sol";
import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {IERC2981} from "@openzeppelin/contracts/interfaces/IERC2981.sol";
import {IERC165} from "@openzeppelin/contracts/utils/introspection/IERC165.sol";
import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";
import {Market} from "../../src/Market.sol";
import {Order, OrderSpec, OrderState, IAction} from "../../src/Order.sol";
import {Actions, IActionsMetadata, IActionRoyalty} from "../../src/Actions.sol";
import {ExchangeAction} from "../../actions/ExchangeAction.sol";
import {FeeConfig} from "../../actions/FeeConfig.sol";
import {ActionsMetadata} from "../../periphery/ActionsMetadata.sol";

// A collection accepted by ExchangeAction. Its royalty behavior is the adversarial input.
contract RetestRoyaltyCollection is ERC721, IERC2981 {
    address public immutable receiver;
    uint8 public mode; // 0: 5%; 1: 150%; 2: revert

    constructor(address receiver_) ERC721("Retest Collection", "RTC") {
        receiver = receiver_;
    }

    function mint(address to, uint256 id) external {
        _mint(to, id);
    }

    function setMode(uint8 mode_) external {
        mode = mode_;
    }

    function supportsInterface(bytes4 id) public view override(ERC721, IERC165) returns (bool) {
        return id == type(IERC2981).interfaceId || super.supportsInterface(id);
    }

    function royaltyInfo(uint256, uint256 price) external view returns (address, uint256) {
        if (mode == 2) revert("royalty unavailable");
        return (receiver, mode == 1 ? price * 15 / 10 : price / 20);
    }
}

// A user-selected action, not a substitute for a core dependency.
contract RetestChildAction is IAction, IActionRoyalty {
    address public immutable receiver;
    bool public immutable refuse;

    constructor(address receiver_, bool refuse_) {
        receiver = receiver_;
        refuse = refuse_;
    }

    function onActivate(address, bytes calldata) external pure returns (bytes memory) {
        return "";
    }

    function onExecute(address, uint256, bytes calldata, bytes calldata, bytes calldata)
        external
        pure
        returns (bool, bytes memory)
    {
        return (false, "");
    }

    function onRelease(address, address, bytes calldata, bytes calldata, bytes calldata)
        external
        pure
        returns (bytes memory)
    {
        return "";
    }

    function royaltyOf(address, uint256 price) external view returns (address, uint256) {
        if (refuse) revert("action royalty unavailable");
        return (receiver, price * 15 / 10);
    }
}

contract RetestPayoutReceiver {
    uint256 public received;

    receive() external payable {
        require(tx.gasprice == 1 gwei, "gas price");
        require(block.basefee == 174_065_617, "base fee");
        received += msg.value;
    }
}

contract RetestBurnRenderer is IActionsMetadata {
    function tokenURI(uint256) external pure returns (string memory) {
        assembly { for {} 1 {} {} }
    }
}

contract RetestReturnBombRenderer is IActionsMetadata {
    uint256 public immutable size;

    constructor(uint256 size_) {
        size = size_;
    }

    function tokenURI(uint256) external view returns (string memory) {
        return string(new bytes(size));
    }
}

contract RetestProbeRenderer is IActionsMetadata {
    function tokenURI(uint256) external view returns (string memory) {
        return Strings.toString(gasleft());
    }
}

contract RetestLargeTermsAction is IAction {
    function onActivate(address, bytes calldata) external pure returns (bytes memory) {
        return new bytes(16_000);
    }

    function onExecute(address, uint256, bytes calldata, bytes calldata, bytes calldata)
        external
        pure
        returns (bool, bytes memory)
    {
        return (false, "");
    }

    function onRelease(address, address, bytes calldata, bytes calldata, bytes calldata)
        external
        pure
        returns (bytes memory)
    {
        return "";
    }
}

contract RetestTechnicalTest is Test {
    uint256 private constant PRICE = 1 ether;
    address private seller;
    address private buyer;
    Market private market;
    Actions private actions;
    ExchangeAction private exchange;
    RetestRoyaltyCollection private nft;
    RetestPayoutReceiver private royalty;
    RetestPayoutReceiver private fee;

    function setUp() public {
        vm.warp(1_800_000_000);
        vm.fee(174_065_617);
        vm.txGasPrice(1 gwei);
        seller = makeAddr("retest seller");
        buyer = makeAddr("retest buyer");
        vm.deal(buyer, 200 ether);
        royalty = new RetestPayoutReceiver();
        fee = new RetestPayoutReceiver();
        market = new Market(IActionsMetadata(address(0)));
        actions = market.actions();
        exchange = new ExchangeAction(market, new FeeConfig(address(this), address(fee)));
        nft = new RetestRoyaltyCollection(address(royalty));
        nft.mint(seller, 1);
    }

    function _list(IERC721 collection, uint256 id, uint256 price) private returns (Order order) {
        vm.prank(seller);
        collection.approve(address(exchange), id);
        ExchangeAction.Schedule memory ask = ExchangeAction.Schedule(price, price, 0, 0);
        ExchangeAction.SaleConfig memory c =
            ExchangeAction.SaleConfig(ExchangeAction.Side.Sale, collection, id, ask, 100, 10_000);
        vm.prank(seller);
        order = market.create(OrderSpec(address(exchange), 0, abi.encode(c)), seller);
    }

    function _buy(Order order, uint256 price) private {
        vm.prank(buyer);
        order.execute{value: price}(abi.encode(ExchangeAction.SaleMode.BuyAndClaim, buyer, price, uint64(0)));
    }

    function test_E2_overlargeCollectionRoyaltySurvivesExchangeNesting() public {
        nft.setMode(1);
        Order inner = _list(nft, 1, 100 ether);
        Order outer = _list(actions, uint256(uint160(address(inner))), 100 ether);
        (address receiver, uint256 raw) = nft.royaltyInfo(1, 100 ether);
        assertEq(receiver, address(royalty));
        assertEq(raw, 150 ether);
        _buy(outer, 100 ether);
        assertEq(royalty.received(), 99 ether);
        assertEq(fee.received(), 1 ether);
        assertEq(seller.balance, 0);
        assertEq(buyer.balance, 100 ether);
        vm.prank(buyer);
        inner.execute(abi.encode(ExchangeAction.SaleMode.Claim, buyer, uint256(0), uint64(0)));
        assertEq(nft.ownerOf(1), buyer);
    }

    function test_E2_revertingCollectionRoyaltyBlocksExchangeNesting() public {
        nft.setMode(2);
        Order inner = _list(nft, 1, PRICE);
        vm.prank(buyer);
        vm.expectRevert(bytes("royalty unavailable"));
        inner.execute{value: PRICE}(abi.encode(ExchangeAction.SaleMode.BuyAndClaim, buyer, PRICE, uint64(0)));
        Order outer = _list(actions, uint256(uint160(address(inner))), PRICE);
        vm.prank(buyer);
        vm.expectRevert(bytes("royalty unavailable"));
        outer.execute{value: PRICE}(abi.encode(ExchangeAction.SaleMode.BuyAndClaim, buyer, PRICE, uint64(0)));
        assertEq(uint8(outer.state()), uint8(OrderState.Live));
        assertEq(actions.ownerOf(uint256(uint160(address(inner)))), address(outer));
        assertEq(nft.ownerOf(1), address(inner));
        assertEq(royalty.received(), 0);
        assertEq(fee.received(), 0);
        assertEq(buyer.balance, 200 ether);
    }

    function test_E5_deepExchangeNestingPaysArtistDespiteERC2981AdapterLimit() public {
        Order[] memory orders = new Order[](8);
        IERC721 collection = nft;
        uint256 id = 1;
        for (uint256 i; i < orders.length; ++i) {
            orders[i] = _list(collection, id, PRICE);
            collection = actions;
            id = uint256(uint160(address(orders[i])));
        }
        (address outsideReceiver, uint256 outsideAmount) = actions.royaltyInfo(id, PRICE);
        assertEq(outsideReceiver, address(0));
        assertEq(outsideAmount, 0);
        (address directReceiver, uint256 directAmount) = exchange.royaltyOf(address(orders[7]), PRICE);
        assertEq(directReceiver, address(royalty));
        assertEq(directAmount, 0.05 ether);
        _buy(orders[7], PRICE);
        for (uint256 i = 7; i > 0; --i) {
            vm.prank(buyer);
            orders[i - 1].execute(abi.encode(ExchangeAction.SaleMode.Claim, buyer, uint256(0), uint64(0)));
        }
        assertEq(nft.ownerOf(1), buyer);
        assertEq(royalty.received(), 0.05 ether);
        assertEq(fee.received(), 0.01 ether);
        assertEq(seller.balance, 0.94 ether);
        assertEq(buyer.balance, 199 ether);
    }

    function test_E2_nonExchangeChildRetainsBoundedERC2981Policy() public {
        RetestChildAction high = new RetestChildAction(address(royalty), false);
        vm.prank(seller);
        Order childHigh = market.create(OrderSpec(address(high), 0, ""), seller);
        Order outerHigh = _list(actions, uint256(uint160(address(childHigh))), PRICE);
        (address r, uint256 a) = actions.royaltyInfo(uint256(uint160(address(childHigh))), PRICE);
        assertEq(r, address(royalty));
        assertEq(a, PRICE); // Actions caps an arbitrary action answer at sale price.
        _buy(outerHigh, PRICE);
        assertEq(royalty.received(), 0.99 ether);
        assertEq(fee.received(), 0.01 ether);

        RetestChildAction refusing = new RetestChildAction(address(royalty), true);
        vm.prank(seller);
        Order childRefusing = market.create(OrderSpec(address(refusing), 0, ""), seller);
        Order outerRefusing = _list(actions, uint256(uint160(address(childRefusing))), PRICE);
        (r, a) = actions.royaltyInfo(uint256(uint160(address(childRefusing))), PRICE);
        assertEq(r, address(0));
        assertEq(a, 0);
        _buy(outerRefusing, PRICE);
        assertEq(royalty.received(), 0.99 ether);
        assertEq(fee.received(), 0.02 ether);
        assertEq(seller.balance, 0.99 ether);
        assertEq(buyer.balance, 198 ether);
        assertEq(actions.ownerOf(uint256(uint160(address(childRefusing)))), buyer);
    }

    function test_T2_claimEmitsERC4906MetadataUpdateWithoutTransfer() public {
        Order order = _list(nft, 1, PRICE);
        uint256 id = uint256(uint160(address(order)));
        bytes32 oldURI = keccak256(bytes(actions.defaultURI(id)));
        vm.recordLogs();
        vm.prank(seller);
        order.execute(abi.encode(ExchangeAction.SaleMode.Claim, seller, uint256(0), uint64(0)));
        Vm.Log[] memory logs = vm.getRecordedLogs();
        assertTrue(oldURI != keccak256(bytes(actions.defaultURI(id))));
        assertEq(nft.ownerOf(1), seller);
        assertEq(actions.ownerOf(id), seller);
        uint256 updates;
        for (uint256 i; i < logs.length; ++i) {
            if (logs[i].emitter != address(actions)) continue;
            if (logs[i].topics[0] == keccak256("Transfer(address,address,uint256)")) {
                fail("unexpected Actions transfer");
            }
            if (logs[i].topics[0] == keccak256("MetadataUpdate(uint256)")) {
                assertEq(abi.decode(logs[i].data, (uint256)), id);
                ++updates;
            }
        }
        assertEq(updates, 1);
    }

    function test_T3_rendererGasReserveAndReturndataBomb() public {
        ActionsMetadata metadata = new ActionsMetadata(address(this));
        Market localMarket = new Market(metadata);
        Actions localActions = localMarket.actions();
        Order ordinary =
            localMarket.create(OrderSpec(address(new RetestChildAction(address(royalty), false)), 0, ""), seller);
        uint256 ordinaryId = uint256(uint160(address(ordinary)));
        bytes memory fallbackCall = abi.encodeCall(Actions.defaultURI, (ordinaryId));
        (bool directOk, bytes memory directData) = address(localActions).staticcall{gas: 1_000_000}(fallbackCall);
        assertTrue(directOk);
        metadata.setRenderer(new RetestBurnRenderer());
        (bool fallbackOk, bytes memory fallbackData) =
            address(localActions).staticcall{gas: 1_000_000}(abi.encodeCall(Actions.tokenURI, (ordinaryId)));
        assertTrue(fallbackOk);
        assertEq(abi.decode(fallbackData, (string)), abi.decode(directData, (string)));

        uint256[5] memory sizes = [uint256(275_000), 325_000, 375_000, 425_000, 475_000];
        bool foundBomb;
        for (uint256 i; i < sizes.length; ++i) {
            metadata.setRenderer(new RetestReturnBombRenderer(sizes[i]));
            (bool proxyOk,) =
                address(metadata).staticcall{gas: 4_450_000}(abi.encodeCall(ActionsMetadata.tokenURI, (ordinaryId)));
            (bool bombOk,) =
                address(localActions).staticcall{gas: 5_000_000}(abi.encodeCall(Actions.tokenURI, (ordinaryId)));
            emit log_named_uint("bomb-bytes", sizes[i]);
            emit log_named_uint("proxy-ok", proxyOk ? 1 : 0);
            emit log_named_uint("actions-ok", bombOk ? 1 : 0);
            if (proxyOk && !bombOk) foundBomb = true;
        }

        RetestLargeTermsAction large = new RetestLargeTermsAction();
        Order largeOrder = localMarket.create(OrderSpec(address(large), 0, ""), seller);
        uint256 largeId = uint256(uint160(address(largeOrder)));
        (bool largeDirect,) =
            address(localActions).staticcall{gas: 5_000_000}(abi.encodeCall(Actions.defaultURI, (largeId)));
        assertTrue(largeDirect);
        metadata.setRenderer(new RetestBurnRenderer());
        (bool largeFallback,) =
            address(localActions).staticcall{gas: 5_000_000}(abi.encodeCall(Actions.tokenURI, (largeId)));
        assertFalse(largeFallback, "500k reserve is below valid large-terms fallback cost");
        assertTrue(foundBomb, "successful proxy returndata should exhaust Actions decoding reserve");
    }

    function test_T3_EIP150ForwardingObservedThroughMetadataProxy() public {
        ActionsMetadata metadata = new ActionsMetadata(address(this));
        Market localMarket = new Market(metadata);
        Actions localActions = localMarket.actions();
        Order order =
            localMarket.create(OrderSpec(address(new RetestChildAction(address(royalty), false)), 0, ""), seller);
        uint256 id = uint256(uint160(address(order)));
        metadata.setRenderer(new RetestProbeRenderer());
        (bool oneOk, bytes memory oneData) =
            address(localActions).staticcall{gas: 1_000_000}(abi.encodeCall(Actions.tokenURI, (id)));
        (bool twoOk, bytes memory twoData) =
            address(localActions).staticcall{gas: 2_000_000}(abi.encodeCall(Actions.tokenURI, (id)));
        assertTrue(oneOk && twoOk);
        uint256 one = vm.parseUint(abi.decode(oneData, (string)));
        uint256 two = vm.parseUint(abi.decode(twoData, (string)));
        assertGt(one, 400_000);
        assertLt(one, uint256(500_000) * 63 / 64);
        assertGt(two, 1_300_000);
        assertLt(two, uint256(1_500_000) * 63 / 64);
        emit log_named_uint("renderer-gas-at-1m", one);
        emit log_named_uint("renderer-gas-at-2m", two);
    }
}
