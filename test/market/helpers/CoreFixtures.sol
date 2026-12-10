// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {MarketDeploy} from "./MarketDeploy.sol";

import {Test} from "forge-std/Test.sol";
import {ERC1155Holder} from "@openzeppelin/contracts/token/ERC1155/utils/ERC1155Holder.sol";
import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {ERC1155} from "@openzeppelin/contracts/token/ERC1155/ERC1155.sol";
import {Market} from "../../../contracts/Market.sol";
import {ActionAccount} from "../../../contracts/ActionAccount.sol";
import {IMarket} from "../../../contracts/IMarket.sol";
import {IActionModule} from "../../../contracts/IActionModule.sol";
import {ActionBase} from "../../../contracts/actions/ActionBase.sol";
import {
    CreateSpec,
    AskParams,
    BuyLimits,
    Payout,
    AccountState,
    AccountPhase,
    ExecutionAccess,
    EthRecoveryMode
} from "../../../contracts/MarketTypes.sol";

/// @dev Test-only scripted operations. There are no shared token approvals or live targets.
/// The fixture exercises kernel limits through the production module authentication base.
contract CoreProbe is ActionBase {
    enum Operation {
        Observe,
        Credit,
        Pay,
        Reject,
        Compose,
        Refund,
        CoreMove,
        CoreClose,
        RepeatCallback,
        ReceiveAssets
    }

    struct Config {
        address target;
        uint256 expectedQuoteCapital;
        address payoutBeneficiary;
        uint256 payoutAmount;
        uint8 payoutCount;
        uint8 policyMode; // 0 ordinary, 1 unavailable, 2 self beneficiary, 3 malformed
        uint256 setupValue;
        bool rejectActivation;
    }

    struct Input {
        Operation operation;
        address beneficiary;
        uint256 amount;
        bool complete;
        bytes nestedInput;
    }

    mapping(address => address) public lastActor;
    mapping(address => uint256) public lastValue;
    mapping(address => uint256) public lastCapital;
    mapping(address => uint256) public executions;
    mapping(address => bool) public activeDuringExecution;
    mapping(address => AccountPhase) public observedPhase;

    error ProbeRejected();
    error WrongQuoteCapital(uint256 expected, uint256 actual);

    constructor(IMarket market_) ActionBase(market_) {}

    function onActivate(address account, bytes calldata config) external override callback returns (bytes memory) {
        ActionAccount a = _activating(account, config);
        Config memory c = abi.decode(config, (Config));
        if (c.setupValue != 0) a.call(c.target, c.setupValue, "");
        if (c.rejectActivation) revert ProbeRejected();
        return abi.encode(keccak256("CORE_PROBE_TERMS"));
    }

    function onExecute(address actor, uint256 value, bytes calldata config, bytes calldata terms, bytes calldata input)
        external
        override
        callback
        returns (bool complete, bytes memory result)
    {
        ActionAccount a = _executing(actor, value, config, terms, input);
        Config memory c = abi.decode(config, (Config));
        Input memory i = abi.decode(input, (Input));
        lastActor[address(a)] = actor;
        lastValue[address(a)] = value;
        lastCapital[address(a)] = a.availableCapital();
        activeDuringExecution[address(a)] = a.isActive();
        observedPhase[address(a)] = a.phase();
        ++executions[address(a)];

        if (i.operation == Operation.Credit) {
            a.credit(i.beneficiary, i.amount);
        } else if (i.operation == Operation.Pay) {
            a.call(c.target, i.amount, "");
        } else if (i.operation == Operation.Reject) {
            revert ProbeRejected();
        } else if (i.operation == Operation.Compose) {
            a.call(c.target, 0, abi.encodeCall(ActionAccount.execute, (i.nestedInput)));
        } else if (i.operation == Operation.Refund) {
            a.call(c.target, i.amount, abi.encodeCall(RefundObserver.refundHalf, ()));
        } else if (i.operation == Operation.CoreMove) {
            a.call(address(market), 0, abi.encodeCall(IMarket.coreTransfer, (i.beneficiary)));
        } else if (i.operation == Operation.CoreClose) {
            a.call(address(market), 0, abi.encodeCall(IMarket.finalizeAccount, ()));
        } else if (i.operation == Operation.RepeatCallback) {
            a.call(address(this), 0, abi.encodeCall(IActionModule.onExecute, (actor, value, config, terms, input)));
        } else if (i.operation == Operation.ReceiveAssets) {
            a.call(c.target, 0, abi.encodeCall(AssetReceiptTarget.deliver, ()));
        }
        return (i.complete, abi.encode(actor, value));
    }

    function onRelease(address actor, bytes calldata config, bytes calldata terms, bytes calldata input)
        external
        override
        callback
        returns (bytes memory)
    {
        ActionAccount a = _releasing(actor, config, terms, input);
        Input memory i = abi.decode(input, (Input));
        Config memory c = abi.decode(config, (Config));
        if (i.operation == Operation.Credit) a.credit(i.beneficiary, i.amount);
        else if (i.operation == Operation.Pay) a.call(c.target, i.amount, "");
        else if (i.operation == Operation.Reject) revert ProbeRejected();
        return "";
    }

    function ownershipSalePayouts(address account, address, address, uint256, bytes calldata)
        external
        view
        override
        returns (Payout[] memory payouts)
    {
        ActionAccount a = _read(account);
        Config memory c = abi.decode(a.config(), (Config));
        if (c.expectedQuoteCapital != type(uint256).max && a.availableCapital() != c.expectedQuoteCapital) {
            revert WrongQuoteCapital(c.expectedQuoteCapital, a.availableCapital());
        }
        if (c.policyMode == 1) revert ProbeRejected();
        if (c.policyMode == 3) {
            assembly ("memory-safe") {
                mstore(0, 0)
                return(0, 1)
            }
        }
        payouts = new Payout[](c.payoutCount);
        for (uint256 n; n < payouts.length; ++n) {
            payouts[n] = Payout(c.policyMode == 2 ? account : c.payoutBeneficiary, c.payoutAmount);
        }
    }
}

/// @dev Test-only finite claim on prefunded collateral. The controller may exercise a
/// committed condition once. Surrender and expiry return unallocated ETH to the issuer,
/// while a successful exercise creates a protected credit for the exercising holder.
contract ConditionalCollateral is ActionBase {
    struct Config {
        uint256 claimAmount;
        bytes32 conditionHash;
    }

    error BadCondition();
    error UnexpectedValue();
    error InsufficientBacking();

    constructor(IMarket market_) ActionBase(market_) {}

    function onActivate(address account, bytes calldata config) external override callback returns (bytes memory) {
        ActionAccount a = _activating(account, config);
        Config memory c = abi.decode(config, (Config));
        if (
            a.executionAccess() != ExecutionAccess.OwnerOnly || !a.holderMayCancel() || a.deadline() == 0
                || a.ethRecoveryMode() != EthRecoveryMode.FixedBeneficiary
                || a.fixedEthRecoveryBeneficiary() != a.issuer()
        ) revert InvalidPolicy();
        if (c.claimAmount == 0 || c.claimAmount > a.availableCapital()) revert InsufficientBacking();
        return abi.encode(c.claimAmount);
    }

    function onExecute(address actor, uint256 value, bytes calldata config, bytes calldata terms, bytes calldata input)
        external
        override
        callback
        returns (bool, bytes memory)
    {
        ActionAccount a = _executing(actor, value, config, terms, input);
        _requireOwner(a, actor);
        Config memory c = abi.decode(config, (Config));
        if (value != 0) revert UnexpectedValue();
        if (input.length != 32 || keccak256(input) != c.conditionHash) revert BadCondition();
        a.credit(actor, c.claimAmount);
        return (true, abi.encode(c.claimAmount));
    }

    function onRelease(address actor, bytes calldata config, bytes calldata terms, bytes calldata input)
        external
        override
        callback
        returns (bytes memory)
    {
        _releasing(actor, config, terms, input);
        return "";
    }
}

contract PaymentObserver {
    address public lastCaller;
    uint256 public lastValue;
    uint256 public calls;

    receive() external payable {
        lastCaller = msg.sender;
        lastValue = msg.value;
        ++calls;
    }
}

contract RefusingPayee {
    receive() external payable {
        revert("refusing payment");
    }

    function withdraw(ActionAccount account, address recipient) external {
        account.withdrawCredit(recipient);
    }
}

contract RefundObserver {
    AccountPhase public observedPhase;
    address public observedCaller;

    function refundHalf() external payable {
        observedCaller = msg.sender;
        observedPhase = ActionAccount(payable(msg.sender)).phase();
        (bool ok,) = msg.sender.call{value: msg.value / 2}("");
        require(ok, "passive refund failed");
    }
}

contract TransferObserver is ERC1155Holder {
    bool public sawNewOwner;
    bool public sawClearedOffer;
    bool public sawUnitBalance;
    address public lastOperator;
    address public lastFrom;

    function onERC1155Received(address operator, address from, uint256 tokenId, uint256 value, bytes memory)
        public
        override
        returns (bytes4)
    {
        ActionAccount a = ActionAccount(payable(address(uint160(tokenId))));
        sawNewOwner = a.tokenOwner() == address(this);
        (, bool available, bytes32 offerHash) = a.offer();
        sawClearedOffer = !available && offerHash == bytes32(0);
        sawUnitBalance = value == 1 && Market(msg.sender).balanceOf(address(this), tokenId) == 1;
        lastOperator = operator;
        lastFrom = from;
        return this.onERC1155Received.selector;
    }
}

contract PassiveERC721 is ERC721 {
    constructor() ERC721("Passive receiver fixture", "PRF") {}

    function mint(address to, uint256 id) external {
        _safeMint(to, id);
    }
}

contract PassiveERC1155 is ERC1155 {
    constructor() ERC1155("") {}

    function mint(address to, uint256 id, uint256 amount) external {
        _mint(to, id, amount, "");
    }

    function mintBatch(address to, uint256[] calldata ids, uint256[] calldata amounts) external {
        _mintBatch(to, ids, amounts, "");
    }
}

contract AssetReceiptTarget {
    PassiveERC721 public immutable nft = new PassiveERC721();
    PassiveERC1155 public immutable multi = new PassiveERC1155();
    AccountPhase public observedPhase;

    function deliver() external {
        observedPhase = ActionAccount(payable(msg.sender)).phase();
        nft.mint(msg.sender, 1);
        multi.mint(msg.sender, 7, 3);
        uint256[] memory ids = new uint256[](2);
        uint256[] memory amounts = new uint256[](2);
        ids[0] = 7;
        ids[1] = 8;
        amounts[0] = 4;
        amounts[1] = 5;
        multi.mintBatch(msg.sender, ids, amounts);
    }
}

abstract contract CoreBase is Test, ERC1155Holder {
    Market internal market;
    CoreProbe internal probe;
    address internal issuer;
    address internal buyer;
    address internal other;
    address internal beneficiary;

    function setUp() public virtual {
        vm.warp(1_000_000);
        issuer = makeAddr("market issuer");
        buyer = makeAddr("market buyer");
        other = makeAddr("market other");
        beneficiary = makeAddr("market beneficiary");
        vm.deal(address(this), 1_000 ether);
        vm.deal(issuer, 1_000 ether);
        vm.deal(buyer, 1_000 ether);
        vm.deal(other, 1_000 ether);
        market = MarketDeploy.deploy(address(0));
        probe = new CoreProbe(IMarket(address(market)));
    }

    function _config() internal pure returns (CoreProbe.Config memory c) {
        c.expectedQuoteCapital = type(uint256).max;
    }

    function _spec(CoreProbe.Config memory c) internal view returns (CreateSpec memory s) {
        s = CreateSpec({
            module: address(probe),
            deadline: 0,
            executionAccess: ExecutionAccess.OwnerOnly,
            holderMayCancel: true,
            ethRecoveryMode: EthRecoveryMode.HolderAtClose,
            fixedEthRecoveryBeneficiary: address(0),
            config: abi.encode(c)
        });
    }

    function _create(uint256 funding) internal returns (ActionAccount) {
        return _create(_spec(_config()), funding);
    }

    function _create(CreateSpec memory s, uint256 funding) internal returns (ActionAccount a) {
        vm.prank(issuer);
        a = market.create{value: funding}(s, address(0));
    }

    function _list(ActionAccount a, uint256 price) internal returns (BuyLimits memory limits) {
        address holder = a.controller();
        vm.prank(holder);
        a.setAsk(AskParams(price, 0, 0, ""));
        (,, bytes32 hash) = a.offer();
        limits = BuyLimits(hash, price, 0);
    }

    function _input(CoreProbe.Operation operation, address to, uint256 amount, bool complete)
        internal
        pure
        returns (bytes memory)
    {
        return abi.encode(CoreProbe.Input(operation, to, amount, complete, ""));
    }

    function _observe(bool complete) internal pure returns (bytes memory) {
        return _input(CoreProbe.Operation.Observe, address(0), 0, complete);
    }

    function _credit(ActionAccount a, address to, uint256 amount) internal {
        address holder = a.controller();
        vm.prank(holder);
        a.execute(_input(CoreProbe.Operation.Credit, to, amount, false));
    }

    receive() external payable {}
}
