// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Base} from "../utils/Base.sol";
import {TestNFT} from "../utils/Mocks.sol";
import {ActionBase} from "../../actions/ActionBase.sol";
import {Actions} from "../../src/Actions.sol";
import {Market} from "../../src/Market.sol";
import {Order, OrderSpec, Phase} from "../../src/Order.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";

/// A genuinely approved operator, separate from the order's bound action.
contract D523OtherOperator {
    Actions immutable token;
    bool public transferRefused;
    bool public safeTransferRefused;

    constructor(Actions token_) { token = token_; }

    function tryDeposits(address from, address holder, uint256 id) external {
        require(block.basefee == 1 gwei && tx.gasprice == 2 gwei, "gas context");
        try token.transferFrom(from, holder, id) { revert("operator deposited"); }
        catch (bytes memory reason) { transferRefused = bytes4(reason) == Actions.InvalidTransfer.selector; }
        try token.safeTransferFrom(from, holder, id) { revert("safe operator deposited"); }
        catch (bytes memory reason) { safeTransferRefused = bytes4(reason) == Actions.InvalidTransfer.selector; }
    }
}

/// Untrusted NFT collection whose transfer callback runs inside ExchangeAction activation.
contract D523CallbackCollection is TestNFT {
    Actions immutable token;
    uint256 public targetId;
    bool public refused;

    constructor(Actions token_) { token = token_; }
    function target(uint256 id) external { targetId = id; }

    function transferFrom(address from, address to, uint256 id) public override {
        require(block.basefee == 1 gwei && tx.gasprice == 2 gwei, "gas context");
        try token.transferFrom(from, to, targetId) { revert("collection deposited"); }
        catch (bytes memory reason) { refused = bytes4(reason) == Actions.InvalidTransfer.selector; }
        super.transferFrom(from, to, id);
    }
}

/// A real caller-selected action. A malicious version has the same authority its owner approves.
contract D523EscrowProbeAction is ActionBase {
    Actions immutable token;
    Order public nestedChild;
    bool public childCouldNotTakeParent;
    bool public returnToLiveHolderRefused;

    constructor(Market market_) ActionBase(market_) { token = market_.actions(); }

    // 0 one token; 1 two tokens; 2 other operator attempts before bound action;
    // 3 create nested child and escrow it; 4 child tries to escrow unminted parent;
    // 5 one token, then send it out and attempt return on execution.
    function onActivate(address order, bytes calldata config) external returns (bytes memory) {
        _activating(order);
        require(block.basefee == 1 gwei && tx.gasprice == 2 gwei, "gas context");
        (uint8 mode, address source, uint256 first, uint256 second, address other) =
            abi.decode(config, (uint8, address, uint256, uint256, address));
        if (mode == 4) {
            try token.transferFrom(source, order, first) { revert("unminted parent deposited"); }
            catch { childCouldNotTakeParent = true; }
            return "";
        }
        if (mode == 3) {
            nestedChild = market.create(
                OrderSpec(address(this), 0, abi.encode(uint8(4), source, uint256(uint160(order)), uint256(0), address(0))),
                address(this)
            );
            token.transferFrom(address(this), order, uint256(uint160(address(nestedChild))));
            return "";
        }
        if (mode == 2) D523OtherOperator(other).tryDeposits(source, order, first);
        token.transferFrom(source, order, first);
        if (mode == 1) token.transferFrom(source, order, second);
        return "";
    }

    function onExecute(address actor, uint256 value, bytes calldata config, bytes calldata terms, bytes calldata)
        external returns (bool, bytes memory)
    {
        Order o = _executing(actor, value, config, terms);
        (uint8 mode,, uint256 first,,) = abi.decode(config, (uint8, address, uint256, uint256, address));
        if (mode == 5) {
            _requireOwner(o, actor);
            o.call(address(token), 0, abi.encodeWithSelector(IERC721.transferFrom.selector, address(o), actor, first));
            try token.transferFrom(actor, address(o), first) { revert("return to live holder succeeded"); }
            catch (bytes memory reason) { returnToLiveHolderRefused = bytes4(reason) == Actions.InvalidTransfer.selector; }
        }
        return (false, "");
    }

    function onRelease(address actor, address recipient, bytes calldata config, bytes calldata terms, bytes calldata)
        external returns (bytes memory)
    {
        _releasing(actor, recipient, config, terms);
        return "";
    }
}

contract D523EscrowAuditTest is Base {
    D523EscrowProbeAction probe;

    function setUp() public override {
        super.setUp();
        vm.fee(1 gwei);
        vm.txGasPrice(2 gwei);
        assertEq(block.basefee, 1 gwei);
        assertEq(tx.gasprice, 2 gwei);
        probe = new D523EscrowProbeAction(market);
    }

    function _probeOrder(address creator_, address owner_, uint8 mode, address source, uint256 first, uint256 second, address other)
        internal returns (Order)
    {
        vm.prank(creator_);
        return market.create(OrderSpec(address(probe), 0, abi.encode(mode, source, first, second, other)), owner_);
    }

    function test_otherApprovedOperatorCannotDepositDuringActivationButBoundActionCan() public {
        Order inner = _listSale(seller, 101, 1 ether);
        uint256 id = _id(inner);
        D523OtherOperator other = new D523OtherOperator(actions);
        vm.startPrank(seller);
        actions.setApprovalForAll(address(other), true);
        actions.setApprovalForAll(address(probe), true);
        vm.stopPrank();
        Order outer = _probeOrder(issuer, issuer, 2, seller, id, 0, address(other));
        assertTrue(other.transferRefused());
        assertTrue(other.safeTransferRefused());
        assertEq(actions.ownerOf(id), address(outer));
        assertEq(actions.ownerOf(_id(outer)), issuer);
        assertEq(nft.ownerOf(101), address(inner));
        assertEq(address(inner).balance, 0);
        assertEq(address(outer).balance, 0);
        assertEq(outer.totalCredits(), 0);
    }

    function test_collectionCallbackCannotDepositApprovedToken() public {
        Order inner = _listSale(seller, 102, 1 ether);
        uint256 id = _id(inner);
        D523CallbackCollection hostile = new D523CallbackCollection(actions);
        hostile.mint(seller, 202);
        hostile.target(id);
        vm.prank(seller);
        actions.setApprovalForAll(address(hostile), true);
        Order outer = _listToken(seller, address(hostile), 202, _fixed(1 ether), 0);
        assertTrue(hostile.refused());
        assertEq(actions.ownerOf(id), seller);
        assertEq(hostile.ownerOf(202), address(outer));
        assertEq(nft.ownerOf(102), address(inner));
        assertEq(address(inner).balance, 0);
        assertEq(address(outer).balance, 0);
    }

    function test_boundHostileActionCanTakeTwoApprovedTokensFromNonIssuer() public {
        Order a = _listSale(seller, 103, 1 ether);
        Order b = _listSale(seller, 104, 1 ether);
        vm.prank(seller);
        actions.setApprovalForAll(address(probe), true);
        Order outer = _probeOrder(issuer, issuer, 1, seller, _id(a), _id(b), address(0));
        assertEq(outer.issuer(), issuer);
        assertEq(actions.ownerOf(_id(a)), address(outer));
        assertEq(actions.ownerOf(_id(b)), address(outer));
        assertEq(nft.ownerOf(103), address(a));
        assertEq(nft.ownerOf(104), address(b));
        assertEq(address(outer).balance, 0);
        assertEq(outer.totalCredits(), 0);
    }

    function test_recursiveActivationCannotTakeUnmintedParentButCanEscrowChild() public {
        Order parent = _probeOrder(seller, seller, 3, seller, 0, 0, address(0));
        Order child = probe.nestedChild();
        assertTrue(probe.childCouldNotTakeParent());
        assertEq(actions.ownerOf(_id(parent)), seller);
        assertEq(actions.ownerOf(_id(child)), address(parent));
        assertEq(uint256(parent.phase()), uint256(Phase.Idle));
        assertEq(uint256(child.phase()), uint256(Phase.Idle));
        assertEq(address(parent).balance, 0);
        assertEq(address(child).balance, 0);
    }

    function test_escrowSentOutDuringExecutionCannotBeReturnedToLiveHolder() public {
        Order inner = _listSale(seller, 105, 1 ether);
        vm.prank(seller);
        actions.approve(address(probe), _id(inner));
        // The issuer can approve the hostile action both before activation and after receiving the token.
        vm.prank(seller);
        actions.setApprovalForAll(address(probe), true);
        Order outer = _probeOrder(seller, seller, 5, seller, _id(inner), 0, address(0));
        assertEq(actions.ownerOf(_id(inner)), address(outer));
        vm.prank(seller);
        outer.execute("");
        assertTrue(probe.returnToLiveHolderRefused());
        assertEq(actions.ownerOf(_id(inner)), seller);
        assertEq(actions.ownerOf(_id(outer)), seller);
        assertEq(nft.ownerOf(105), address(inner));
        assertEq(address(outer).balance, 0);
    }
}
