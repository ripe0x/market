// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Test} from "forge-std/Test.sol";
import {IERC721Receiver} from "@openzeppelin/contracts/token/ERC721/IERC721Receiver.sol";
import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {ERC1155} from "@openzeppelin/contracts/token/ERC1155/ERC1155.sol";
import {MarketV2} from "../../../src/v2/MarketV2.sol";
import {ActionAccountV2} from "../../../src/v2/ActionAccountV2.sol";
import {IMarketV2} from "../../../src/v2/IMarketV2.sol";
import {IActionModule} from "../../../src/v2/IActionModule.sol";
import {ActionBaseV2} from "../../../actions/v2/ActionBaseV2.sol";
import {
    CreateSpec,
    AskParams,
    BuyLimits,
    Payout,
    AccountState,
    AccountPhase,
    ExecutionAccess,
    EthRecoveryMode
} from "../../../src/v2/MarketTypes.sol";

/// @dev Test-only scripted operations. There are no shared token approvals or live targets.
/// The fixture exercises kernel limits through the production module authentication base.
contract CoreProbeV2 is ActionBaseV2 {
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

    constructor(IMarketV2 market_) ActionBaseV2(market_) {}

    function onActivate(address account, bytes calldata config) external override callback returns (bytes memory) {
        ActionAccountV2 a = _activating(account, config);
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
        ActionAccountV2 a = _executing(actor, value, config, terms, input);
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
            a.call(c.target, 0, abi.encodeCall(ActionAccountV2.execute, (i.nestedInput)));
        } else if (i.operation == Operation.Refund) {
            a.call(c.target, i.amount, abi.encodeCall(RefundObserverV2.refundHalf, ()));
        } else if (i.operation == Operation.CoreMove) {
            a.call(address(market), 0, abi.encodeCall(IMarketV2.coreTransfer, (i.beneficiary)));
        } else if (i.operation == Operation.CoreClose) {
            a.call(address(market), 0, abi.encodeCall(IMarketV2.finalizeAccount, ()));
        } else if (i.operation == Operation.RepeatCallback) {
            a.call(address(this), 0, abi.encodeCall(IActionModule.onExecute, (actor, value, config, terms, input)));
        } else if (i.operation == Operation.ReceiveAssets) {
            a.call(c.target, 0, abi.encodeCall(AssetReceiptTargetV2.deliver, ()));
        }
        return (i.complete, abi.encode(actor, value));
    }

    function onRelease(address actor, bytes calldata config, bytes calldata terms, bytes calldata input)
        external
        override
        callback
        returns (bytes memory)
    {
        ActionAccountV2 a = _releasing(actor, config, terms, input);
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
        ActionAccountV2 a = _read(account);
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
contract ConditionalCollateralV2 is ActionBaseV2 {
    struct Config {
        uint256 claimAmount;
        bytes32 conditionHash;
    }

    error BadCondition();
    error UnexpectedValue();
    error InsufficientBacking();

    constructor(IMarketV2 market_) ActionBaseV2(market_) {}

    function onActivate(address account, bytes calldata config) external override callback returns (bytes memory) {
        ActionAccountV2 a = _activating(account, config);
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
        ActionAccountV2 a = _executing(actor, value, config, terms, input);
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

contract PaymentObserverV2 {
    address public lastCaller;
    uint256 public lastValue;
    uint256 public calls;

    receive() external payable {
        lastCaller = msg.sender;
        lastValue = msg.value;
        ++calls;
    }
}

contract RefusingPayeeV2 {
    receive() external payable {
        revert("refusing payment");
    }

    function withdraw(ActionAccountV2 account, address recipient) external {
        account.withdrawCredit(recipient);
    }
}

contract RefundObserverV2 {
    AccountPhase public observedPhase;
    address public observedCaller;

    function refundHalf() external payable {
        observedCaller = msg.sender;
        observedPhase = ActionAccountV2(payable(msg.sender)).phase();
        (bool ok,) = msg.sender.call{value: msg.value / 2}("");
        require(ok, "passive refund failed");
    }
}

contract TransferObserverV2 is IERC721Receiver {
    bool public sawNewOwner;
    bool public sawClearedOffer;

    function onERC721Received(address, address, uint256 tokenId, bytes calldata) external returns (bytes4) {
        ActionAccountV2 a = ActionAccountV2(payable(address(uint160(tokenId))));
        sawNewOwner = a.tokenOwner() == address(this);
        (, bool available, bytes32 offerHash) = a.offer();
        sawClearedOffer = !available && offerHash == bytes32(0);
        return this.onERC721Received.selector;
    }
}

contract PassiveERC721V2 is ERC721 {
    constructor() ERC721("Passive receiver fixture", "PRF") {}

    function mint(address to, uint256 id) external {
        _safeMint(to, id);
    }
}

contract PassiveERC1155V2 is ERC1155 {
    constructor() ERC1155("") {}

    function mint(address to, uint256 id, uint256 amount) external {
        _mint(to, id, amount, "");
    }

    function mintBatch(address to, uint256[] calldata ids, uint256[] calldata amounts) external {
        _mintBatch(to, ids, amounts, "");
    }
}

contract AssetReceiptTargetV2 {
    PassiveERC721V2 public immutable nft = new PassiveERC721V2();
    PassiveERC1155V2 public immutable multi = new PassiveERC1155V2();
    AccountPhase public observedPhase;

    function deliver() external {
        observedPhase = ActionAccountV2(payable(msg.sender)).phase();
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

abstract contract CoreV2Base is Test {
    MarketV2 internal market;
    CoreProbeV2 internal probe;
    address internal issuer;
    address internal buyer;
    address internal other;
    address internal beneficiary;

    function setUp() public virtual {
        vm.warp(1_000_000);
        issuer = makeAddr("v2 issuer");
        buyer = makeAddr("v2 buyer");
        other = makeAddr("v2 other");
        beneficiary = makeAddr("v2 beneficiary");
        vm.deal(address(this), 1_000 ether);
        vm.deal(issuer, 1_000 ether);
        vm.deal(buyer, 1_000 ether);
        vm.deal(other, 1_000 ether);
        market = new MarketV2(address(0));
        probe = new CoreProbeV2(IMarketV2(address(market)));
    }

    function _config() internal pure returns (CoreProbeV2.Config memory c) {
        c.expectedQuoteCapital = type(uint256).max;
    }

    function _spec(CoreProbeV2.Config memory c) internal view returns (CreateSpec memory s) {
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

    function _create(uint256 funding) internal returns (ActionAccountV2) {
        return _create(_spec(_config()), funding);
    }

    function _create(CreateSpec memory s, uint256 funding) internal returns (ActionAccountV2 a) {
        vm.prank(issuer);
        a = market.create{value: funding}(s, address(0));
    }

    function _list(ActionAccountV2 a, uint256 price) internal returns (BuyLimits memory limits) {
        address holder = a.controller();
        vm.prank(holder);
        a.setAsk(AskParams(price, 0, 0, ""));
        (,, bytes32 hash) = a.offer();
        limits = BuyLimits(hash, price, 0);
    }

    function _input(CoreProbeV2.Operation operation, address to, uint256 amount, bool complete)
        internal
        pure
        returns (bytes memory)
    {
        return abi.encode(CoreProbeV2.Input(operation, to, amount, complete, ""));
    }

    function _observe(bool complete) internal pure returns (bytes memory) {
        return _input(CoreProbeV2.Operation.Observe, address(0), 0, complete);
    }

    function _credit(ActionAccountV2 a, address to, uint256 amount) internal {
        address holder = a.controller();
        vm.prank(holder);
        a.execute(_input(CoreProbeV2.Operation.Credit, to, amount, false));
    }

    receive() external payable {}
}
