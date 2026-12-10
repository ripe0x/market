// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {CoreBase} from "./helpers/CoreFixtures.sol";
import {OfferAccount} from "../../contracts/OfferAccount.sol";
import {IOfferMarket} from "../../contracts/IOfferMarket.sol";
import {IOfferAccount} from "../../contracts/interfaces/IOfferAccount.sol";
import {OfferBase} from "../../contracts/offers/OfferBase.sol";
import {OfferSpec, AccountState, AccountPhase} from "../../contracts/MarketTypes.sol";

/// @dev Local non-NFT service. Observations record the real account caller and its
/// callback context while activation, operation and cleanup calls are in progress.
contract OfferServiceTarget {
    mapping(address offer => bool) public opened;
    mapping(address offer => bool) public cleaned;
    mapping(address offer => uint256) public operations;
    uint256 public opens;
    address public lastCaller;
    address public lastRecipient;
    address public lastActor;
    uint256 public lastValue;
    uint256 public lastSuppliedValue;
    uint256 public lastCapital;
    uint256 public lastCredits;
    AccountPhase public lastPhase;

    function open() external payable {
        require(!opened[msg.sender]);
        opened[msg.sender] = true;
        ++opens;
        _observe();
    }

    function perform(address recipient) external payable returns (uint256 count) {
        require(opened[msg.sender] && !cleaned[msg.sender]);
        count = ++operations[msg.sender];
        lastRecipient = recipient;
        _observe();
    }

    function cleanup() external payable returns (bool changed) {
        require(opened[msg.sender]);
        changed = !cleaned[msg.sender];
        cleaned[msg.sender] = true;
        _observe();
    }

    function _observe() private {
        IOfferAccount offer = IOfferAccount(msg.sender);
        lastCaller = msg.sender;
        lastActor = offer.actor();
        lastValue = msg.value;
        lastSuppliedValue = offer.suppliedValue();
        lastCapital = offer.availableCapital();
        lastCredits = offer.totalCredits();
        lastPhase = offer.phase();
    }
}

/// @dev A fixed local service operation with a setup payment, operation payment
/// and filler reward. The module always calls the same committed target methods.
contract ServiceOfferModule is OfferBase {
    struct Config {
        OfferServiceTarget target;
        uint256 activationPayment;
        uint256 operationPayment;
        uint256 fillerReward;
        uint256 requiredFillValue;
        uint64 maxFills;
    }

    mapping(address offer => uint64) public fills;

    error InvalidConfig();
    error InvalidInput();
    error WrongPayment();

    constructor(IOfferMarket market_) OfferBase(market_) {}

    function onActivate(address offer, bytes calldata config) external override callback returns (bytes memory) {
        IOfferAccount a = _activating(offer, config);
        Config memory c = abi.decode(config, (Config));
        if (address(c.target).code.length == 0 || c.maxFills == 0) revert InvalidConfig();
        a.call(address(c.target), c.activationPayment, abi.encodeCall(OfferServiceTarget.open, ()));
        return abi.encode(c.maxFills);
    }

    function onFill(
        address actor,
        uint256 suppliedValue,
        bytes calldata config,
        bytes calldata terms,
        bytes calldata input
    ) external override callback returns (bool complete, bytes memory result) {
        IOfferAccount a = _filling(actor, suppliedValue, config, terms, input);
        Config memory c = abi.decode(config, (Config));
        if (input.length != 0 || fills[address(a)] >= c.maxFills) revert InvalidInput();
        if (suppliedValue != c.requiredFillValue) revert WrongPayment();
        _credit(a, actor, c.fillerReward);
        uint64 count = ++fills[address(a)];
        result =
            a.call(address(c.target), c.operationPayment, abi.encodeCall(OfferServiceTarget.perform, (a.recipient())));
        complete = count == c.maxFills;
    }

    function onRelease(address actor, bytes calldata config, bytes calldata terms, bytes calldata input)
        external
        override
        callback
        returns (bytes memory)
    {
        IOfferAccount a = _releasing(actor, config, terms, input);
        Config memory c = abi.decode(config, (Config));
        if (input.length != 0 && input.length != 32) revert InvalidInput();
        // The target and selector stay fixed. An optional amount reaches the kernel's
        // cleanup value rule; the supported cleanup uses the default zero amount.
        uint256 value = input.length == 0 ? 0 : abi.decode(input, (uint256));
        return a.call(address(c.target), value, abi.encodeCall(OfferServiceTarget.cleanup, ()));
    }
}

contract OfferCallsTest is CoreBase {
    OfferServiceTarget internal target;
    ServiceOfferModule internal service;

    function setUp() public override {
        super.setUp();
        target = new OfferServiceTarget();
        service = new ServiceOfferModule(IOfferMarket(address(market)));
    }

    function testActivationAndFillCallsUseOfferIdentityAndCommittedValue() public {
        ServiceOfferModule.Config memory config = _serviceConfig();
        config.requiredFillValue = 0.1 ether;
        OfferAccount offer = _serviceOffer(config, 1 ether);
        assertTrue(target.opened(address(offer)));
        assertEq(target.lastCaller(), address(offer));
        assertEq(target.lastActor(), issuer);
        assertEq(uint8(target.lastPhase()), uint8(AccountPhase.Activating));
        assertEq(target.lastValue(), 0.2 ether);
        assertEq(target.lastSuppliedValue(), 1 ether);
        assertEq(target.lastCapital(), 0.8 ether);
        assertEq(target.lastCredits(), 0);
        assertEq(market.tokenOwner(address(offer)), address(0));

        vm.prank(buyer);
        bytes memory result = offer.fill{value: 0.1 ether}("");
        assertEq(abi.decode(result, (uint256)), 1);
        assertEq(target.lastCaller(), address(offer));
        assertEq(target.lastRecipient(), beneficiary);
        assertEq(target.lastActor(), buyer);
        assertEq(uint8(target.lastPhase()), uint8(AccountPhase.Executing));
        assertEq(target.lastValue(), 0.3 ether);
        assertEq(target.lastSuppliedValue(), 0.1 ether);
        assertEq(target.lastCapital(), 0.2 ether);
        assertEq(target.lastCredits(), 0.4 ether);
        assertEq(address(target).balance, 0.5 ether);
        assertEq(address(offer).balance, 0.6 ether);
        assertEq(offer.availableCapital(), 0.2 ether);
        assertEq(offer.creditOf(buyer), 0.4 ether);
        assertEq(uint8(offer.state()), uint8(AccountState.Completed));
        assertEq(market.totalSupply(uint256(uint160(address(offer)))), 0);
        _assertIdle(offer);
    }

    function testProtectedCreditsAreExcludedFromLaterCallCapital() public {
        ServiceOfferModule.Config memory config = _serviceConfig();
        config.operationPayment = 0.2 ether;
        config.maxFills = 2;
        OfferAccount offer = _serviceOffer(config, 1.2 ether);
        vm.prank(buyer);
        offer.fill("");
        assertEq(offer.creditOf(buyer), 0.4 ether);
        assertEq(offer.availableCapital(), 0.4 ether);
        assertEq(address(offer).balance, 0.8 ether);

        vm.expectRevert(OfferAccount.InsufficientCapital.selector);
        vm.prank(other);
        offer.fill("");
        assertEq(service.fills(address(offer)), 1);
        assertEq(target.operations(address(offer)), 1);
        assertEq(offer.creditOf(buyer), 0.4 ether);
        assertEq(offer.creditOf(other), 0);
        assertEq(offer.totalCredits(), 0.4 ether);
        assertEq(offer.availableCapital(), 0.4 ether);
        assertEq(address(offer).balance, 0.8 ether);
        assertEq(uint8(offer.state()), uint8(AccountState.Active));
        _assertIdle(offer);

        (bool funded,) = address(offer).call{value: 0.2 ether}("");
        assertTrue(funded);
        vm.prank(other);
        offer.fill("");
        assertEq(target.operations(address(offer)), 2);
        assertEq(target.lastValue(), 0.2 ether);
        assertEq(target.lastCredits(), 0.8 ether);
        assertEq(target.lastCapital(), 0);
        assertEq(offer.creditOf(buyer), 0.4 ether);
        assertEq(offer.creditOf(other), 0.4 ether);
        assertEq(offer.totalCredits(), 0.8 ether);
        assertEq(offer.availableCapital(), 0);
        assertEq(address(offer).balance, 0.8 ether);
        assertEq(uint8(offer.state()), uint8(AccountState.Completed));
        assertEq(market.totalSupply(uint256(uint160(address(offer)))), 0);
    }

    function testZeroValueCleanupPreservesCreditsAndMakerRecovery() public {
        OfferAccount offer = _serviceOffer(_serviceConfig(), 1 ether);
        vm.prank(buyer);
        offer.fill("");
        vm.prank(other);
        bytes memory result = offer.release("");
        assertTrue(abi.decode(result, (bool)));
        assertTrue(target.cleaned(address(offer)));
        assertEq(target.lastCaller(), address(offer));
        assertEq(target.lastActor(), other);
        assertEq(uint8(target.lastPhase()), uint8(AccountPhase.Releasing));
        assertEq(target.lastValue(), 0);
        assertEq(target.lastSuppliedValue(), 0);
        assertEq(target.lastCapital(), 0.1 ether);
        assertEq(target.lastCredits(), 0.4 ether);
        assertEq(address(target).balance, 0.5 ether);
        assertEq(offer.availableCapital(), 0.1 ether);
        assertEq(offer.creditOf(buyer), 0.4 ether);
        _assertIdle(offer);

        uint256 makerBalance = issuer.balance;
        offer.releaseUnallocatedEth();
        assertEq(issuer.balance, makerBalance + 0.1 ether);
        assertEq(offer.totalCredits(), 0.4 ether);
        offer.releaseCredit(buyer);
        assertEq(address(offer).balance, 0);
        uint256 id = uint256(uint160(address(offer)));
        assertEq(market.totalSupply(id), 0);
        vm.prank(issuer);
        offer.claimReceipt(issuer);
        assertEq(market.ownerOf(id), issuer);
        assertEq(address(offer).balance, 0);
    }

    function testCleanupRejectsNonzeroCallValueWithoutChangingState() public {
        OfferAccount offer = _serviceOffer(_serviceConfig(), 1 ether);
        vm.prank(buyer);
        offer.fill("");
        vm.expectRevert(OfferAccount.Unauthorized.selector);
        vm.prank(other);
        offer.release(abi.encode(uint256(1)));
        assertFalse(target.cleaned(address(offer)));
        assertEq(address(target).balance, 0.5 ether);
        assertEq(offer.availableCapital(), 0.1 ether);
        assertEq(offer.totalCredits(), 0.4 ether);
        assertEq(offer.creditOf(buyer), 0.4 ether);
        assertEq(uint8(offer.state()), uint8(AccountState.Completed));
        _assertIdle(offer);
        assertTrue(abi.decode(offer.release(""), (bool)));
    }

    function testCallAndCreditRequireBoundModuleDuringAllowedCallback() public {
        OfferAccount offer = _serviceOffer(_serviceConfig(), 1 ether);
        bytes memory input = abi.encodeCall(OfferServiceTarget.perform, (beneficiary));
        vm.expectRevert(OfferAccount.Unauthorized.selector);
        vm.prank(buyer);
        offer.call(address(target), 0, input);
        vm.expectRevert(OfferAccount.Unauthorized.selector);
        vm.prank(issuer);
        offer.call(address(target), 0, input);
        vm.expectRevert(OfferAccount.Unauthorized.selector);
        vm.prank(buyer);
        offer.credit(beneficiary, 0.1 ether);

        vm.expectRevert(OfferAccount.Unauthorized.selector);
        vm.prank(address(service));
        offer.call(address(target), 0, input);
        vm.expectRevert(OfferAccount.Unauthorized.selector);
        vm.prank(address(service));
        offer.credit(beneficiary, 0.1 ether);
        assertEq(target.operations(address(offer)), 0);
        assertEq(offer.totalCredits(), 0);
        assertEq(offer.availableCapital(), 0.8 ether);
        _assertIdle(offer);
    }

    function testActivationCallCannotExceedAvailableCapital() public {
        uint256 predictedId = uint256(uint160(vm.computeCreateAddress(address(market), vm.getNonce(address(market)))));
        OfferSpec memory spec = _serviceSpec(_serviceConfig());
        vm.expectRevert(OfferAccount.InsufficientCapital.selector);
        vm.prank(issuer);
        market.createOffer{value: 0.1 ether}(spec);
        assertEq(target.opens(), 0);
        assertEq(address(target).balance, 0);
        assertEq(market.balanceOf(issuer, predictedId), 0);
    }

    function _serviceConfig() private view returns (ServiceOfferModule.Config memory) {
        return ServiceOfferModule.Config({
            target: target,
            activationPayment: 0.2 ether,
            operationPayment: 0.3 ether,
            fillerReward: 0.4 ether,
            requiredFillValue: 0,
            maxFills: 1
        });
    }

    function _serviceSpec(ServiceOfferModule.Config memory config) private view returns (OfferSpec memory) {
        return OfferSpec({module: address(service), deadline: 0, recipient: beneficiary, config: abi.encode(config)});
    }

    function _serviceOffer(ServiceOfferModule.Config memory config, uint256 funding) private returns (OfferAccount) {
        OfferSpec memory spec = _serviceSpec(config);
        vm.prank(issuer);
        return market.createOffer{value: funding}(spec);
    }

    function _assertIdle(OfferAccount offer) private view {
        assertEq(uint8(offer.phase()), uint8(AccountPhase.Idle));
        assertEq(offer.actor(), address(0));
        assertEq(offer.suppliedValue(), 0);
        assertEq(offer.inputHash(), bytes32(0));
    }
}
