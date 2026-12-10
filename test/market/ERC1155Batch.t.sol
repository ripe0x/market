// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Test} from "forge-std/Test.sol";
import {ERC1155Holder} from "@openzeppelin/contracts/token/ERC1155/utils/ERC1155Holder.sol";
import {IERC1155Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";
import {Market} from "../../contracts/Market.sol";
import {ActionAccount} from "../../contracts/ActionAccount.sol";
import {SeriesAccount} from "../../contracts/SeriesAccount.sol";
import {IMarket} from "../../contracts/IMarket.sol";
import {ISeriesMarket} from "../../contracts/ISeriesMarket.sol";
import {CreateSpec, AskParams, ExecutionAccess, EthRecoveryMode} from "../../contracts/MarketTypes.sol";
import {SeriesSpec, SeriesAskParams, UsageMode} from "../../contracts/SeriesTypes.sol";
import {CoreProbe} from "./helpers/CoreFixtures.sol";
import {SeriesProbe, SeriesCounter} from "./helpers/SeriesFixtures.sol";
import {MarketDeploy} from "./helpers/MarketDeploy.sol";

/// @dev A local receiver observes the complete public ledger at the callback boundary.
contract MixedLedgerReceiver is ERC1155Holder {
    Market private immutable _market;
    ActionAccount private immutable _unique;
    SeriesAccount private immutable _series;
    address private immutable _sender;
    uint256 private immutable _uniqueEpoch;
    uint256 private immutable _uniqueRevision;
    uint256 private immutable _seriesRevision;
    bool private immutable _checkMixed;
    bool private immutable _reject;
    uint256 public singleCalls;
    uint256 public batchCalls;
    address public lastOperator;
    address public lastFrom;
    bytes32 public lastDataHash;
    bytes32 public lastItemsHash;

    error Rejected();

    constructor(
        Market market_,
        ActionAccount unique_,
        SeriesAccount series_,
        address sender_,
        bool checkMixed,
        bool reject_
    ) {
        _market = market_;
        _unique = unique_;
        _series = series_;
        _sender = sender_;
        _uniqueEpoch = unique_.ownershipEpoch();
        _uniqueRevision = unique_.offerRevision();
        _seriesRevision = series_.offerRevision(sender_);
        _checkMixed = checkMixed;
        _reject = reject_;
    }

    function onERC1155Received(address operator, address from, uint256 id, uint256 value, bytes memory data)
        public
        override
        returns (bytes4)
    {
        require(msg.sender == address(_market), "wrong ledger");
        require(!_checkMixed, "mixed transfer must use batch hook");
        ++singleCalls;
        _observe(operator, from, data);
        lastItemsHash = keccak256(abi.encode(id, value));
        if (_reject) revert Rejected();
        return this.onERC1155Received.selector;
    }

    function onERC1155BatchReceived(
        address operator,
        address from,
        uint256[] memory ids,
        uint256[] memory values,
        bytes memory data
    ) public override returns (bytes4) {
        require(msg.sender == address(_market), "wrong ledger");
        if (_checkMixed) {
            require(ids.length == 4 && values.length == 4, "mixed shape");
            require(_market.balanceOf(_sender, _unique.tokenId()) == 0, "sender unique balance");
            require(_market.balanceOf(address(this), _unique.tokenId()) == 1, "recipient unique balance");
            require(_market.ownerOf(_unique.tokenId()) == address(this), "unique owner cache");
            require(_unique.controller() == address(this), "unique controller");
            require(_market.totalSupply(_unique.tokenId()) == 1, "unique supply");
            require(_series.balanceOf(_sender) == 95 && _series.balanceOf(address(this)) == 5, "series balances");
            require(_market.totalSupply(_series.tokenId()) == 100, "series ledger supply");
            require(_series.outstandingSupply() == 100, "series kernel supply");
            require(_unique.ownershipEpoch() == _uniqueEpoch + 1, "unique epoch");
            require(_unique.offerRevision() == _uniqueRevision + 1, "unique revision");
            require(_series.offerRevision(_sender) == _seriesRevision + 2, "series duplicate revisions");
            (, bool uniqueAvailable, bytes32 uniqueHash) = _unique.offer();
            (, bool seriesAvailable, bytes32 seriesHash) = _series.offer(_sender);
            require(!uniqueAvailable && uniqueHash == bytes32(0), "unique ask still present");
            require(!seriesAvailable && seriesHash == bytes32(0), "series ask still present");
        }
        ++batchCalls;
        _observe(operator, from, data);
        lastItemsHash = keccak256(abi.encode(ids, values));
        if (_reject) revert Rejected();
        return this.onERC1155BatchReceived.selector;
    }

    function _observe(address operator, address from, bytes memory data) private {
        lastOperator = operator;
        lastFrom = from;
        lastDataHash = keccak256(data);
    }
}

contract ERC1155BatchTest is Test {
    event TransferSingle(address indexed operator, address indexed from, address indexed to, uint256 id, uint256 value);
    event TransferBatch(
        address indexed operator, address indexed from, address indexed to, uint256[] ids, uint256[] values
    );

    Market private market;
    ActionAccount private unique;
    SeriesAccount private series;
    address private issuer;
    address private operator;
    bytes32 private uniqueOffer;
    bytes32 private seriesOffer;
    uint256 private uniqueEpoch;
    uint256 private uniqueRevision;
    uint256 private seriesRevision;

    function setUp() public {
        vm.warp(1_000_000);
        issuer = makeAddr("batch issuer");
        operator = makeAddr("batch operator");
        market = MarketDeploy.deploy(address(0));
        CoreProbe uniqueModule = new CoreProbe(IMarket(address(market)));
        CoreProbe.Config memory uniqueConfig;
        CreateSpec memory uniqueSpec = CreateSpec({
            module: address(uniqueModule),
            deadline: 2_000_000,
            executionAccess: ExecutionAccess.OwnerOnly,
            holderMayCancel: true,
            ethRecoveryMode: EthRecoveryMode.HolderAtClose,
            fixedEthRecoveryBeneficiary: address(0),
            config: abi.encode(uniqueConfig)
        });
        SeriesProbe seriesModule = new SeriesProbe(ISeriesMarket(address(market)));
        SeriesCounter target = new SeriesCounter();
        SeriesProbe.Config memory seriesConfig;
        seriesConfig.target = address(target);
        SeriesSpec memory seriesSpec = SeriesSpec({
            module: address(seriesModule),
            deadline: 2_000_000,
            executionAccess: ExecutionAccess.OwnerOnly,
            usageMode: UsageMode.Consumable,
            holderMayCancel: true,
            supply: 100,
            refundPerUnit: 0,
            residualBeneficiary: issuer,
            config: abi.encode(seriesConfig)
        });
        vm.startPrank(issuer);
        unique = market.create(uniqueSpec, issuer);
        series = market.createSeries(seriesSpec, issuer);
        unique.setAsk(AskParams(1 ether, 0, 1 ether, ""));
        series.setAsk(SeriesAskParams(50, 0.1 ether, 0.1 ether, 1, 0, ""));
        market.setApprovalForAll(operator, true);
        vm.stopPrank();
        (,, uniqueOffer) = unique.offer();
        (,, seriesOffer) = series.offer(issuer);
        uniqueEpoch = unique.ownershipEpoch();
        uniqueRevision = unique.offerRevision();
        seriesRevision = series.offerRevision(issuer);
    }

    function testMixedBatchReceiverSeesEveryBalanceOwnerSupplyAndInvalidatedAsk() public {
        MixedLedgerReceiver receiver = new MixedLedgerReceiver(market, unique, series, issuer, true, false);
        (uint256[] memory ids, uint256[] memory values) = _mixedItems();
        bytes memory data = hex"00112200ff";
        vm.prank(operator);
        vm.expectEmit(true, true, true, true, address(market));
        emit TransferBatch(operator, issuer, address(receiver), ids, values);
        market.safeBatchTransferFrom(issuer, address(receiver), ids, values, data);
        assertEq(receiver.batchCalls(), 1);
        assertEq(receiver.singleCalls(), 0);
        assertEq(receiver.lastOperator(), operator);
        assertEq(receiver.lastFrom(), issuer);
        assertEq(receiver.lastDataHash(), keccak256(data));
        assertEq(receiver.lastItemsHash(), keccak256(abi.encode(ids, values)));
        assertEq(market.ownerOf(unique.tokenId()), address(receiver));
        assertEq(series.balanceOf(address(receiver)), 5);
    }

    function testRejectedMixedBatchRestoresBothBalancesOwnerAsksAndRevisions() public {
        MixedLedgerReceiver receiver = new MixedLedgerReceiver(market, unique, series, issuer, true, true);
        (uint256[] memory ids, uint256[] memory values) = _mixedItems();
        vm.prank(operator);
        vm.expectRevert(MixedLedgerReceiver.Rejected.selector);
        market.safeBatchTransferFrom(issuer, address(receiver), ids, values, hex"abcdef");
        _assertUnchanged();
        assertEq(market.balanceOf(address(receiver), unique.tokenId()), 0);
        assertEq(series.balanceOf(address(receiver)), 0);
        assertEq(receiver.batchCalls(), 0);
    }

    function testEmptyBatchUsesBatchHookAndPreservesExistingPositions() public {
        MixedLedgerReceiver receiver = new MixedLedgerReceiver(market, unique, series, issuer, false, false);
        uint256[] memory ids = new uint256[](0);
        uint256[] memory values = new uint256[](0);
        bytes memory data = hex"000123ff";
        vm.prank(operator);
        vm.expectEmit(true, true, true, true, address(market));
        emit TransferBatch(operator, issuer, address(receiver), ids, values);
        market.safeBatchTransferFrom(issuer, address(receiver), ids, values, data);
        _assertUnchanged();
        assertEq(receiver.batchCalls(), 1);
        assertEq(receiver.singleCalls(), 0);
        assertEq(receiver.lastDataHash(), keccak256(data));
        assertEq(receiver.lastItemsHash(), keccak256(abi.encode(ids, values)));
    }

    function testSingleElementBatchUsesBatchReceiverHook() public {
        MixedLedgerReceiver receiver = new MixedLedgerReceiver(market, unique, series, issuer, false, false);
        uint256[] memory ids = new uint256[](1);
        uint256[] memory values = new uint256[](1);
        ids[0] = series.tokenId();
        values[0] = 5;
        vm.prank(operator);
        market.safeBatchTransferFrom(issuer, address(receiver), ids, values, hex"ff00");
        assertEq(receiver.batchCalls(), 1);
        assertEq(receiver.singleCalls(), 0);
        assertEq(receiver.lastItemsHash(), keccak256(abi.encode(ids, values)));
        assertEq(series.balanceOf(issuer), 95);
        assertEq(series.balanceOf(address(receiver)), 5);
        assertEq(market.ownerOf(unique.tokenId()), issuer);
    }

    function testZeroUniqueTransferEmitsEventAndCallsReceiverWithoutInvalidatingAsk() public {
        MixedLedgerReceiver receiver = new MixedLedgerReceiver(market, unique, series, issuer, false, false);
        uint256 id = unique.tokenId();
        bytes memory data = hex"010000ff";
        vm.prank(operator);
        vm.expectEmit(true, true, true, true, address(market));
        emit TransferSingle(operator, issuer, address(receiver), id, 0);
        market.safeTransferFrom(issuer, address(receiver), id, 0, data);
        _assertUnchanged();
        assertEq(receiver.singleCalls(), 1);
        assertEq(receiver.batchCalls(), 0);
        assertEq(receiver.lastDataHash(), keccak256(data));
        assertEq(receiver.lastItemsHash(), keccak256(abi.encode(id, uint256(0))));
        assertEq(market.balanceOf(address(receiver), id), 0);
    }

    function testDuplicateUniqueOverdrawRevertsBeforeReceiverAndRestoresAsks() public {
        MixedLedgerReceiver receiver = new MixedLedgerReceiver(market, unique, series, issuer, false, false);
        uint256 id = unique.tokenId();
        uint256[] memory ids = new uint256[](2);
        uint256[] memory values = new uint256[](2);
        ids[0] = id;
        ids[1] = id;
        values[0] = 1;
        values[1] = 1;
        vm.prank(operator);
        vm.expectRevert(abi.encodeWithSelector(IERC1155Errors.ERC1155InsufficientBalance.selector, issuer, 0, 1, id));
        market.safeBatchTransferFrom(issuer, address(receiver), ids, values, "");
        _assertUnchanged();
        assertEq(market.balanceOf(address(receiver), id), 0);
        assertEq(receiver.batchCalls(), 0);
    }

    function _mixedItems() private view returns (uint256[] memory ids, uint256[] memory values) {
        ids = new uint256[](4);
        values = new uint256[](4);
        ids[0] = unique.tokenId();
        ids[1] = series.tokenId();
        ids[2] = series.tokenId();
        ids[3] = unique.tokenId();
        values[0] = 1;
        values[1] = 2;
        values[2] = 3;
        values[3] = 0;
    }

    function _assertUnchanged() private view {
        assertEq(market.ownerOf(unique.tokenId()), issuer);
        assertEq(unique.controller(), issuer);
        assertEq(market.balanceOf(issuer, unique.tokenId()), 1);
        assertEq(market.totalSupply(unique.tokenId()), 1);
        assertEq(series.balanceOf(issuer), 100);
        assertEq(market.totalSupply(series.tokenId()), 100);
        assertEq(series.outstandingSupply(), 100);
        assertEq(unique.ownershipEpoch(), uniqueEpoch);
        assertEq(unique.offerRevision(), uniqueRevision);
        assertEq(series.offerRevision(issuer), seriesRevision);
        (, bool uniqueAvailable, bytes32 uniqueHash) = unique.offer();
        (, bool seriesAvailable, bytes32 seriesHash) = series.offer(issuer);
        assertTrue(uniqueAvailable);
        assertTrue(seriesAvailable);
        assertEq(uniqueHash, uniqueOffer);
        assertEq(seriesHash, seriesOffer);
    }
}
