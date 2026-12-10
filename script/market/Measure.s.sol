// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {StaticFeePolicy} from "../../test/market/helpers/StaticFeePolicy.sol";

import {Script, console} from "forge-std/Script.sol";
import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {ERC721Royalty} from "@openzeppelin/contracts/token/ERC721/extensions/ERC721Royalty.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {Market} from "../../contracts/Market.sol";
import {StructuralMetadata} from "../../contracts/metadata/StructuralMetadata.sol";
import {ActionKernelDeployer} from "../../contracts/deployment/ActionKernelDeployer.sol";
import {OfferKernelDeployer} from "../../contracts/deployment/OfferKernelDeployer.sol";
import {SeriesKernelDeployer} from "../../contracts/deployment/SeriesKernelDeployer.sol";
import {IMarket} from "../../contracts/IMarket.sol";
import {ActionAccount} from "../../contracts/ActionAccount.sol";
import {OfferAccount} from "../../contracts/OfferAccount.sol";
import {IOfferMarket} from "../../contracts/IOfferMarket.sol";
import {ActionBase} from "../../contracts/actions/ActionBase.sol";
import {NFTDeliveryAction} from "../../contracts/actions/NFTDeliveryAction.sol";
import {NFTBidOffer} from "../../contracts/offers/NFTBidOffer.sol";
import {INFTBidOffer} from "../../contracts/interfaces/INFTBidOffer.sol";
import {
    CreateSpec,
    OfferSpec,
    AskParams,
    BuyLimits,
    OwnershipQuote,
    Payout,
    ExecutionAccess,
    EthRecoveryMode,
    AccountState
} from "../../contracts/MarketTypes.sol";

contract MeasurementNFT is ERC721Royalty {
    constructor(address royaltyRecipient) ERC721("Local measurement fixture", "GAS") {
        _setDefaultRoyalty(royaltyRecipient, 500);
    }

    function mint(address to, uint256 id) external {
        _mint(to, id);
    }
}

/// @dev Script-local controlled policy used only to measure core configuration and payout bounds.
contract MeasurementBoundaryModule is ActionBase {
    uint256 public constant PAYOUT_COUNT = 8;

    constructor(IMarket market_) ActionBase(market_) {}

    function onActivate(address account, bytes calldata config) external callback returns (bytes memory) {
        _activating(account, config);
        return "";
    }

    function onExecute(address actor, uint256 value, bytes calldata config, bytes calldata terms, bytes calldata input)
        external
        callback
        returns (bool, bytes memory)
    {
        _executing(actor, value, config, terms, input);
        return (true, "");
    }

    function onRelease(address actor, bytes calldata config, bytes calldata terms, bytes calldata input)
        external
        callback
        returns (bytes memory)
    {
        _releasing(actor, config, terms, input);
        return "";
    }

    function ownershipSalePayouts(address account, address seller, address, uint256 price, bytes calldata)
        external
        view
        override
        returns (Payout[] memory payouts)
    {
        _requireSeller(_read(account), seller);
        payouts = new Payout[](PAYOUT_COUNT);
        for (uint256 i; i < PAYOUT_COUNT; ++i) {
            payouts[i] = Payout(beneficiary(i), price / 100);
        }
    }

    function beneficiary(uint256 index) public pure returns (address) {
        return address(uint160(0xF000 + index));
    }
}

/// @notice Local EVM measurements with cold account/storage access, first party modules,
/// and one controlled boundary fixture.
/// Values are execution gas around each call, including harness dispatch overhead, before gas
/// refunds and excluding transaction intrinsic/calldata gas. These are reproducible observations,
/// not chain-fee estimates or evidence of savings against the previous generation. No broadcast.
contract Measure is Script {
    address private constant ISSUER = address(0xA11CE);
    address private constant BUYER = address(0xB0B);
    address private constant FEE = address(0xFEE);
    address private constant ROYALTY = address(0xBEEF);

    Market private market;
    NFTDeliveryAction private delivery;
    NFTBidOffer private bids;
    MeasurementNFT private nft;

    function run() external {
        vm.deal(ISSUER, 100 ether);
        vm.deal(BUYER, 100 ether);
        StructuralMetadata metadata = new StructuralMetadata();
        ActionKernelDeployer actionDeployer = new ActionKernelDeployer();
        OfferKernelDeployer offerDeployer = new OfferKernelDeployer();
        SeriesKernelDeployer seriesDeployer = new SeriesKernelDeployer();
        market = new Market(
            address(0), address(metadata), address(actionDeployer), address(offerDeployer), address(seriesDeployer)
        );
        delivery = new NFTDeliveryAction(IMarket(address(market)), new StaticFeePolicy(100, FEE));
        bids = new NFTBidOffer(IOfferMarket(address(market)), new StaticFeePolicy(100, FEE));
        nft = new MeasurementNFT(ROYALTY);
        for (uint256 i = 1; i <= 3; ++i) {
            nft.mint(ISSUER, i);
        }
        nft.mint(BUYER, 10);
        vm.prank(ISSUER);
        nft.setApprovalForAll(address(delivery), true);
        vm.prank(BUYER);
        nft.setApprovalForAll(address(bids), true);

        console.log("Cold execution gas; excludes intrinsic/calldata gas and refunds.");
        console.log("NFT fee: 100 bps. Collection royalty: 500 bps.");
        _measureDelivery();
        _measureBid();
        _measureBoundaries();
    }

    function _measureDelivery() private {
        CreateSpec memory spec = _deliverySpec(1);
        console.log("delivery config bytes", spec.config.length);
        _cold(address(0), address(delivery));
        vm.prank(ISSUER);
        uint256 start = gasleft();
        ActionAccount account = market.create(spec, address(0));
        _report("create delivery", start);

        AskParams memory ask = AskParams(1 ether, 0, 0.94 ether, abi.encode(uint16(500)));
        _cold(address(account), address(delivery));
        vm.prank(ISSUER);
        start = gasleft();
        account.setAsk(ask);
        _report("set ask", start);

        _cold(address(account), address(delivery));
        start = gasleft();
        address found = delivery.accountForToken(IERC721(address(nft)), 1);
        _report("custody discovery", start);
        require(found == address(account), "discovery result");

        _cold(address(account), address(delivery));
        start = gasleft();
        OwnershipQuote memory quote = account.quoteOwnershipSale(BUYER);
        _report("ownership quote with royalty", start);
        require(quote.available && quote.sellerProceeds == 0.94 ether, "quote result");
        BuyLimits memory limits = BuyLimits(quote.offerHash, 1 ether, 0);

        _cold(address(account), address(delivery));
        vm.prank(BUYER);
        start = gasleft();
        account.buy{value: 1 ether}(limits);
        _report("native buy with royalty", start);
        require(account.controller() == BUYER && nft.ownerOf(1) == address(account), "plain buy result");

        _cold(address(account), address(delivery));
        vm.prank(BUYER);
        start = gasleft();
        account.execute(abi.encode(BUYER));
        _report("execute delivery and complete", start);
        require(account.state() == AccountState.Completed && nft.ownerOf(1) == BUYER, "delivery result");

        _cold(address(account), address(delivery));
        start = gasleft();
        account.releaseCredit(ISSUER);
        _report("credit withdrawal through relay", start);
        require(account.creditOf(ISSUER) == 0, "credit result");

        spec = _deliverySpec(2);
        _cold(address(0), address(delivery));
        vm.prank(ISSUER);
        start = gasleft();
        ActionAccount combined = market.createAndList(spec, address(0), ask);
        _report("create and list delivery", start);
        (,, bytes32 hash) = combined.offer();
        limits = BuyLimits(hash, 1 ether, 0);
        _cold(address(combined), address(delivery));
        vm.prank(BUYER);
        start = gasleft();
        combined.buyAndExecute{value: 1 ether}(limits, 0, abi.encode(BUYER));
        _report("native buy and execute with royalty", start);
        require(combined.state() == AccountState.Completed && nft.ownerOf(2) == BUYER, "combined result");

        spec = _deliverySpec(3);
        vm.prank(ISSUER);
        ActionAccount canceled = market.create(spec, address(0));
        _cold(address(canceled), address(delivery));
        vm.prank(ISSUER);
        start = gasleft();
        canceled.cancel();
        _report("cancel and burn", start);
        _cold(address(canceled), address(delivery));
        start = gasleft();
        canceled.release("");
        _report("terminal NFT cleanup", start);
        require(nft.ownerOf(3) == ISSUER, "cleanup result");
    }

    function _measureBid() private {
        OfferSpec memory spec = OfferSpec({
            module: address(bids),
            deadline: 0,
            recipient: ISSUER,
            config: abi.encode(
                INFTBidOffer.Config({
                    nft: IERC721(address(nft)),
                    anyToken: true,
                    tokenId: 0,
                    schedule: INFTBidOffer.Schedule(1 ether, 1 ether, 0, 0),
                    maxFills: 2,
                    expectedFeeBps: 100
                })
            )
        });
        console.log("bid config bytes", spec.config.length);
        _cold(address(0), address(bids));
        vm.prank(ISSUER);
        uint256 start = gasleft();
        OfferAccount account = market.createOffer{value: 2 ether}(spec);
        _report("create funded bid", start);

        _cold(address(account), address(bids));
        start = gasleft();
        INFTBidOffer.OfferFillQuote memory quote = bids.quoteFill(address(account), 10);
        _report("bid fill quote with royalty", start);
        require(quote.active && quote.tokenEligible && quote.deductions.proceeds == 0.94 ether, "bid quote result");

        _cold(address(account), address(bids));
        vm.prank(BUYER);
        start = gasleft();
        account.fill(abi.encode(uint256(10), uint256(0.94 ether), BUYER));
        _report("partial bid fill with royalty", start);
        require(account.isActive() && account.availableCapital() == 1 ether, "partial fill result");
        require(nft.ownerOf(10) == ISSUER && bids.remaining(address(account)) == 1, "partial fill outcome");

        // Measure the actual maximum page length, including cold reads for all 64 entries.
        vm.startPrank(ISSUER);
        for (uint256 i = 1; i < 64; ++i) {
            market.createOffer(spec);
        }
        vm.stopPrank();
        bytes32 scope = bids.scopeFor(IERC721(address(nft)), true, 0);
        _cold(address(account), address(bids));
        start = gasleft();
        (address[] memory page, uint256 cursor,, bool stale) = bids.candidates(scope, 0, 0, 64);
        _report("bid candidate page of 64", start);
        require(page.length == 64 && cursor == 0 && !stale, "candidate page result");

        vm.prank(ISSUER);
        account.cancel();
        _cold(address(account), address(bids));
        start = gasleft();
        account.releaseUnallocatedEth();
        _report("terminal unallocated ETH recovery", start);
        require(account.availableCapital() == 0 && account.totalCredits() == 1 ether, "recovery preserves credits");
    }

    function _measureBoundaries() private {
        MeasurementBoundaryModule boundary = new MeasurementBoundaryModule(IMarket(address(market)));
        CreateSpec memory spec = CreateSpec({
            module: address(boundary),
            deadline: 0,
            executionAccess: ExecutionAccess.OwnerOnly,
            holderMayCancel: true,
            ethRecoveryMode: EthRecoveryMode.HolderAtClose,
            fixedEthRecoveryBeneficiary: address(0),
            config: ""
        });
        AskParams memory ask = AskParams(1 ether, 0, 0.92 ether, "");
        vm.prank(ISSUER);
        ActionAccount account = market.createAndList(spec, address(0), ask);
        require(boundary.PAYOUT_COUNT() == account.MAX_PAYOUTS(), "maximum payout fixture");

        _cold(address(account), address(boundary));
        uint256 start = gasleft();
        OwnershipQuote memory quote = account.quoteOwnershipSale(BUYER);
        _report("ownership quote with eight payouts", start);
        require(quote.available && quote.sellerProceeds == 0.92 ether, "eight payout quote");
        require(quote.payouts.length == 8, "eight payout count");
        for (uint256 i; i < quote.payouts.length; ++i) {
            require(
                quote.payouts[i].beneficiary == boundary.beneficiary(i) && quote.payouts[i].amount == 0.01 ether,
                "nonzero distinct payout"
            );
        }
        BuyLimits memory limits = BuyLimits(quote.offerHash, 1 ether, 0);

        _cold(address(account), address(boundary));
        vm.prank(BUYER);
        start = gasleft();
        account.buy{value: 1 ether}(limits);
        _report("native buy with eight payouts", start);
        require(account.controller() == BUYER && account.creditOf(ISSUER) == 0.92 ether, "eight payout buy");
        require(account.totalCredits() == 1 ether && account.availableCapital() == 0, "fully allocated sale");
        for (uint256 i; i < 8; ++i) {
            require(account.creditOf(boundary.beneficiary(i)) == 0.01 ether, "payout credit");
        }

        spec.config = new bytes(4_096);
        // Fill the complete config so the measurement also checks exact immutable content.
        for (uint256 i; i < spec.config.length; ++i) {
            spec.config[i] = bytes1(uint8(i));
        }
        console.log("controlled boundary config bytes", spec.config.length);
        _cold(address(0), address(boundary));
        vm.prank(ISSUER);
        start = gasleft();
        ActionAccount large = market.create(spec, address(0));
        _report("create with 4 KiB config", start);
        require(keccak256(large.config()) == keccak256(spec.config), "complete config commitment");
        require(large.controller() == ISSUER && large.isActive(), "large config activation");
    }

    function _deliverySpec(uint256 id) private view returns (CreateSpec memory) {
        return CreateSpec({
            module: address(delivery),
            deadline: 0,
            executionAccess: ExecutionAccess.OwnerOnly,
            holderMayCancel: true,
            ethRecoveryMode: EthRecoveryMode.HolderAtClose,
            fixedEthRecoveryBeneficiary: address(0),
            config: abi.encode(NFTDeliveryAction.Config(IERC721(address(nft)), id, 100))
        });
    }

    function _cold(address account, address module) private {
        address implementation = market.implementation();
        address offerImplementation = market.offerImplementation();
        address relay = address(market.payoutRelay());
        vm.cool(address(market));
        vm.cool(implementation);
        vm.cool(offerImplementation);
        vm.cool(relay);
        vm.cool(module);
        vm.cool(address(nft));
        if (account != address(0)) vm.cool(account);
        vm.cool(ISSUER);
        vm.cool(BUYER);
        vm.cool(FEE);
        vm.cool(ROYALTY);
    }

    function _report(string memory label, uint256 start) private view {
        uint256 used = start - gasleft();
        console.log(label, used);
    }
}
