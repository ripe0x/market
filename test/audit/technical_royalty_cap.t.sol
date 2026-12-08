// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {Vm} from "forge-std/Vm.sol";
import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {IERC2981} from "@openzeppelin/contracts/interfaces/IERC2981.sol";
import {IERC165} from "@openzeppelin/contracts/utils/introspection/IERC165.sol";
import {Market} from "../../src/Market.sol";
import {Order, OrderSpec, OrderState} from "../../src/Order.sol";
import {Actions, IActionsMetadata} from "../../src/Actions.sol";
import {ExchangeAction} from "../../actions/ExchangeAction.sol";
import {FeeConfig} from "../../actions/FeeConfig.sol";

/// @dev An untrusted collection with a valid ERC-2981 answer above the sale price.
contract ExcessRoyaltyNFT is ERC721, IERC2981 {
    address private immutable royaltyReceiver;

    constructor(address receiver) ERC721("Excess Royalty", "EXCESS") {
        royaltyReceiver = receiver;
    }

    function mint(address to, uint256 id) external {
        _mint(to, id);
    }

    function supportsInterface(bytes4 id) public view override(ERC721, IERC165) returns (bool) {
        return id == type(IERC2981).interfaceId || super.supportsInterface(id);
    }

    function royaltyInfo(uint256, uint256 price) external view returns (address, uint256) {
        return (royaltyReceiver, price * 15 / 10);
    }
}

/// @dev A collection that advertises ERC-2981 but refuses the royalty lookup.
contract RevertingRoyaltyNFT is ERC721, IERC2981 {
    constructor() ERC721("Reverting Royalty", "REVERT") {}

    function mint(address to, uint256 id) external {
        _mint(to, id);
    }

    function supportsInterface(bytes4 id) public view override(ERC721, IERC165) returns (bool) {
        return id == type(IERC2981).interfaceId || super.supportsInterface(id);
    }

    function royaltyInfo(uint256, uint256) external pure returns (address, uint256) {
        revert("royalty lookup unavailable");
    }
}

contract TechnicalRoyaltyCapTest is Test {
    address private seller = makeAddr("seller");
    address private buyer = makeAddr("buyer");
    address private royaltyReceiver = makeAddr("royalty receiver");
    address private feeReceiver = makeAddr("fee receiver");

    Market private market;
    Actions private actions;
    ExchangeAction private exchange;
    ExcessRoyaltyNFT private nft;

    function setUp() public {
        vm.fee(1_300_647_311);
        vm.txGasPrice(2 gwei);
        market = new Market(IActionsMetadata(address(0)));
        actions = market.actions();
        exchange = new ExchangeAction(market, new FeeConfig(address(this), feeReceiver));
        nft = new ExcessRoyaltyNFT(royaltyReceiver);
        nft.mint(seller, 1);
        vm.deal(buyer, 2 ether);
    }

    function test_nestedActionsSalePaysCappedUnderlyingRoyalty() public {
        ExchangeAction.Schedule memory ask = ExchangeAction.Schedule(1 ether, 1 ether, 0, 0);
        vm.startPrank(seller);
        nft.approve(address(exchange), 1);
        Order inner = market.create(
            OrderSpec(
                address(exchange),
                0,
                abi.encode(
                    ExchangeAction.SaleConfig(ExchangeAction.Side.Sale, IERC721(address(nft)), 1, ask, 100, 10_000)
                )
            ),
            address(0)
        );
        uint256 innerId = uint256(uint160(address(inner)));
        actions.approve(address(exchange), innerId);
        Order outer = market.create(
            OrderSpec(
                address(exchange),
                0,
                abi.encode(
                    ExchangeAction.SaleConfig(
                        ExchangeAction.Side.Sale, IERC721(address(actions)), innerId, ask, 100, 10_000
                    )
                )
            ),
            address(0)
        );
        vm.stopPrank();

        assertEq(nft.ownerOf(1), address(inner));
        assertEq(actions.ownerOf(innerId), address(outer));
        (address askedTo, uint256 asked) = nft.royaltyInfo(1, 1 ether);
        assertEq(askedTo, royaltyReceiver);
        assertEq(asked, 1.5 ether);

        uint256 sellerBefore = seller.balance;
        vm.prank(buyer);
        outer.execute{value: 1 ether}(abi.encode(ExchangeAction.SaleMode.BuyAndClaim, buyer, 1 ether, uint64(0)));
        assertEq(uint256(outer.state()), uint256(OrderState.Completed));
        assertEq(actions.ownerOf(innerId), buyer);
        assertEq(nft.ownerOf(1), address(inner));

        vm.prank(buyer);
        inner.execute(abi.encode(ExchangeAction.SaleMode.Claim, buyer, uint256(0), uint64(0)));
        assertEq(nft.ownerOf(1), buyer);
        assertEq(royaltyReceiver.balance, 0.99 ether, "the high royalty is capped, not discarded");
        assertEq(feeReceiver.balance, 0.01 ether);
        assertEq(seller.balance - sellerBefore, 0);
    }

    function test_claimEmitsMetadataUpdateWhenStatusChangesWithoutTransfer() public {
        ExchangeAction.Schedule memory ask = ExchangeAction.Schedule(1 ether, 1 ether, 0, 0);
        vm.startPrank(seller);
        nft.approve(address(exchange), 1);
        Order order = market.create(
            OrderSpec(
                address(exchange),
                0,
                abi.encode(
                    ExchangeAction.SaleConfig(ExchangeAction.Side.Sale, IERC721(address(nft)), 1, ask, 100, 10_000)
                )
            ),
            address(0)
        );
        vm.stopPrank();

        uint256 id = uint256(uint160(address(order)));
        bytes32 beforeURI = keccak256(bytes(actions.defaultURI(id)));
        assertEq(actions.ownerOf(id), seller);
        vm.recordLogs();
        vm.prank(seller);
        order.execute(abi.encode(ExchangeAction.SaleMode.Claim, seller, uint256(0), uint64(0)));
        Vm.Log[] memory logs = vm.getRecordedLogs();
        assertEq(uint256(order.state()), uint256(OrderState.Completed));
        assertEq(actions.ownerOf(id), seller);
        assertEq(nft.ownerOf(1), seller);
        assertTrue(keccak256(bytes(actions.defaultURI(id))) != beforeURI, "JSON status changed");

        bytes32 metadataUpdate = keccak256("MetadataUpdate(uint256)");
        bytes32 batchUpdate = keccak256("BatchMetadataUpdate(uint256,uint256)");
        bytes32 transfer = keccak256("Transfer(address,address,uint256)");
        bool updated;
        for (uint256 i; i < logs.length; ++i) {
            if (logs[i].emitter != address(actions) || logs[i].topics.length == 0) continue;
            if (logs[i].topics[0] == transfer) fail("Claim unexpectedly transferred the Actions token");
            if (logs[i].topics[0] == metadataUpdate && abi.decode(logs[i].data, (uint256)) == id) {
                updated = true;
            }
            if (logs[i].topics[0] == batchUpdate) {
                (uint256 first, uint256 last) = abi.decode(logs[i].data, (uint256, uint256));
                if (first <= id && id <= last) updated = true;
            }
        }
        assertTrue(updated, "ERC-4906 update required when token JSON changes");
    }

    function test_nestedActionsSaleCannotSkipRevertingUnderlyingRoyalty() public {
        RevertingRoyaltyNFT refusing = new RevertingRoyaltyNFT();
        refusing.mint(seller, 2);
        ExchangeAction.Schedule memory ask = ExchangeAction.Schedule(1 ether, 1 ether, 0, 0);
        vm.startPrank(seller);
        refusing.approve(address(exchange), 2);
        Order inner = market.create(
            OrderSpec(
                address(exchange),
                0,
                abi.encode(
                    ExchangeAction.SaleConfig(ExchangeAction.Side.Sale, IERC721(address(refusing)), 2, ask, 100, 10_000)
                )
            ),
            address(0)
        );
        vm.stopPrank();

        vm.prank(buyer);
        vm.expectRevert();
        inner.execute{value: 1 ether}(abi.encode(ExchangeAction.SaleMode.BuyAndClaim, buyer, 1 ether, uint64(0)));
        assertEq(refusing.ownerOf(2), address(inner));

        uint256 innerId = uint256(uint160(address(inner)));
        vm.startPrank(seller);
        actions.approve(address(exchange), innerId);
        Order outer = market.create(
            OrderSpec(
                address(exchange),
                0,
                abi.encode(
                    ExchangeAction.SaleConfig(
                        ExchangeAction.Side.Sale, IERC721(address(actions)), innerId, ask, 100, 10_000
                    )
                )
            ),
            address(0)
        );
        vm.stopPrank();
        assertEq(actions.ownerOf(innerId), address(outer));

        vm.prank(buyer);
        vm.expectRevert();
        outer.execute{value: 1 ether}(abi.encode(ExchangeAction.SaleMode.BuyAndClaim, buyer, 1 ether, uint64(0)));
        assertEq(uint256(outer.state()), uint256(OrderState.Live));
        assertEq(actions.ownerOf(innerId), address(outer));
        assertEq(refusing.ownerOf(2), address(inner));
    }
}
