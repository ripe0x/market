// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Test} from "forge-std/Test.sol";
import {IERC1155} from "@openzeppelin/contracts/token/ERC1155/IERC1155.sol";
import {IERC165} from "@openzeppelin/contracts/utils/introspection/IERC165.sol";
import {IERC2981} from "@openzeppelin/contracts/interfaces/IERC2981.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";

import {ActionAccount} from "../../contracts/ActionAccount.sol";
import {IMarket} from "../../contracts/IMarket.sol";
import {IOfferMarket} from "../../contracts/IOfferMarket.sol";
import {Market} from "../../contracts/Market.sol";
import {OfferAccount} from "../../contracts/OfferAccount.sol";
import {
    AccountState,
    AskParams,
    BuyLimits,
    CreateSpec,
    EthRecoveryMode,
    ExecutionAccess,
    OfferSpec,
    OwnershipQuote
} from "../../contracts/MarketTypes.sol";
import {NFTDeliveryAction} from "../../contracts/actions/NFTDeliveryAction.sol";
import {NFTFeeRights} from "../../contracts/actions/NFTFeeRights.sol";
import {INFTBidOffer} from "../../contracts/interfaces/INFTBidOffer.sol";
import {INFTFeePolicy} from "../../contracts/interfaces/INFTFeePolicy.sol";
import {NFTBidOffer} from "../../contracts/offers/NFTBidOffer.sol";
import {MarketDeploy} from "../market/helpers/MarketDeploy.sol";

/// @dev Observe the EVM fields inside an external call, where Foundry applies prank and gas fields.
contract CanonicalForkEnvironment {
    function observe()
        external
        returns (uint256 chainId, uint256 height, uint256 timestamp, uint256 basefee, uint256 gasPrice)
    {
        return (block.chainid, block.number, block.timestamp, block.basefee, tx.gasprice);
    }
}

/// @notice Canonical ERC1155 Market on a mainnet fork with live ERC721 and ERC2981 code.
/// The 1 ETH offer prices are test terms. Settlement amounts exclude gas and are fixed at the pin.
contract CanonicalMarketForkTest is Test {
    string private constant RPC = "https://mainnet.gateway.tenderly.co";
    // Reuses the collection and block observations in AuditCollections.t.sol.
    uint256 private constant FORK_BLOCK = 26_559_660;
    uint256 private constant FORK_TIME = 1_796_421_827;
    uint256 private constant BASEFEE = 1_275_402_941;
    uint256 private constant GAS_PRICE = 2 gwei;

    IERC721 private constant OPEPEN = IERC721(0x6339e5E072086621540D0362C4e3Cea0d643E114);
    address private constant OPEPEN_OWNER = 0x16a2EBd556Af2a39eBa349be7D6eba7A57c47711;
    uint256 private constant OPEPEN_ID = 2;
    IERC721 private constant AZUKI = IERC721(0xED5AF388653567Af2F388E6224dC7C4b3241C544);
    address private constant AZUKI_OWNER = 0xC8967D1537F7B995607A1DEa2B0C06E18A9756a2;
    uint256 private constant AZUKI_ID = 1;

    Market private market;
    ActionAccount private income;
    NFTDeliveryAction private delivery;
    NFTBidOffer private bids;
    address private buyer;
    address private maker;
    address private recipient;
    address private collector;
    address private incomeOwner;

    function setUp() public {
        vm.createSelectFork(RPC, FORK_BLOCK);
        vm.fee(BASEFEE);
        vm.txGasPrice(GAS_PRICE);
        (uint256 chainId, uint256 height, uint256 timestamp, uint256 basefee, uint256 gasPrice) =
            (new CanonicalForkEnvironment()).observe();
        assertEq(chainId, 1);
        assertEq(height, FORK_BLOCK);
        assertEq(timestamp, FORK_TIME);
        assertEq(basefee, BASEFEE);
        assertEq(gasPrice, GAS_PRICE);

        buyer = makeAddr("canonical fork buyer");
        maker = makeAddr("canonical fork funded bid maker");
        recipient = makeAddr("canonical fork fixed recipient");
        collector = makeAddr("canonical fork receipt collector");
        incomeOwner = makeAddr("canonical fork income owner");
        address rateOwner = makeAddr("canonical fork rate owner");
        vm.deal(buyer, 2 ether);
        vm.deal(maker, 2 ether);

        market = MarketDeploy.deploy(address(0));
        NFTFeeRights policy = new NFTFeeRights(IMarket(address(market)), 100, incomeOwner, rateOwner);
        (address incomeAccount, address rateAccount) = policy.initialize();
        income = ActionAccount(payable(incomeAccount));
        assertTrue(market.supportsInterface(type(IERC1155).interfaceId));
        assertEq(market.balanceOf(incomeOwner, uint256(uint160(incomeAccount))), 1);
        assertEq(market.balanceOf(rateOwner, uint256(uint160(rateAccount))), 1);
        delivery = new NFTDeliveryAction(IMarket(address(market)), INFTFeePolicy(address(policy)));
        bids = new NFTBidOffer(IOfferMarket(address(market)), INFTFeePolicy(address(policy)));
    }

    function testRealRoyaltyDeliveryTradesTheRightBeforeMovingTheNFT() public {
        assertEq(OPEPEN.ownerOf(OPEPEN_ID), OPEPEN_OWNER);
        assertTrue(IERC165(address(OPEPEN)).supportsInterface(type(IERC2981).interfaceId));
        (address royaltyTo, uint256 royalty) = IERC2981(address(OPEPEN)).royaltyInfo(OPEPEN_ID, 1 ether);
        assertTrue(royaltyTo != address(0) && royaltyTo != OPEPEN_OWNER);
        assertEq(royalty, 0.025 ether);

        CreateSpec memory spec = CreateSpec({
            module: address(delivery),
            deadline: 0,
            executionAccess: ExecutionAccess.OwnerOnly,
            holderMayCancel: true,
            ethRecoveryMode: EthRecoveryMode.HolderAtClose,
            fixedEthRecoveryBeneficiary: address(0),
            config: abi.encode(NFTDeliveryAction.Config(OPEPEN, OPEPEN_ID, 100))
        });
        vm.startPrank(OPEPEN_OWNER);
        OPEPEN.approve(address(delivery), OPEPEN_ID);
        ActionAccount sale = market.createAndList(spec, OPEPEN_OWNER, AskParams(1 ether, 0, 0.965 ether, ""));
        vm.stopPrank();

        uint256 id = sale.tokenId();
        assertEq(delivery.accountForToken(OPEPEN, OPEPEN_ID), address(sale));
        assertEq(OPEPEN.ownerOf(OPEPEN_ID), address(sale));
        assertFalse(market.isApprovedForAll(OPEPEN_OWNER, buyer));
        assertFalse(market.isApprovedForAll(OPEPEN_OWNER, address(sale)));
        OwnershipQuote memory quote = sale.quoteOwnershipSale(buyer);
        assertTrue(quote.available);
        assertEq(quote.price, 1 ether);
        assertEq(quote.sellerProceeds, 0.965 ether);

        vm.prank(buyer);
        sale.buy{value: 1.05 ether}(BuyLimits(quote.offerHash, 1 ether, 0));
        assertEq(market.balanceOf(buyer, id), 1);
        assertEq(market.balanceOf(OPEPEN_OWNER, id), 0);
        assertEq(OPEPEN.ownerOf(OPEPEN_ID), address(sale));
        assertEq(sale.creditOf(OPEPEN_OWNER), 0.965 ether);
        assertEq(sale.creditOf(royaltyTo), 0.025 ether);
        assertEq(sale.creditOf(address(income)), 0.01 ether);
        assertEq(sale.creditOf(buyer), 0.05 ether);
        assertEq(address(sale).balance, 1.05 ether);
        assertEq(sale.availableCapital(), 0);

        vm.prank(buyer);
        sale.execute(abi.encode(recipient));
        assertEq(OPEPEN.ownerOf(OPEPEN_ID), recipient);
        assertEq(uint256(sale.state()), uint256(AccountState.Completed));
        assertEq(delivery.accountForToken(OPEPEN, OPEPEN_ID), address(0));

        vm.prank(buyer);
        market.safeTransferFrom(buyer, collector, id, 1, "");
        assertEq(market.balanceOf(collector, id), 1);
        assertEq(sale.creditOf(buyer), 0.05 ether);
        assertEq(sale.creditOf(collector), 0);

        uint256 beforeSeller = OPEPEN_OWNER.balance;
        uint256 beforeRoyalty = royaltyTo.balance;
        uint256 beforeBuyer = buyer.balance;
        sale.releaseCredit(OPEPEN_OWNER);
        sale.releaseCredit(royaltyTo);
        sale.releaseCredit(buyer);
        assertEq(OPEPEN_OWNER.balance - beforeSeller, 0.965 ether);
        assertEq(royaltyTo.balance - beforeRoyalty, 0.025 ether);
        assertEq(buyer.balance - beforeBuyer, 0.05 ether);
        _collectFee(address(sale));
        assertEq(sale.totalCredits(), 0);
        assertEq(address(sale).balance, 0);
    }

    function testRealNoRoyaltyBidAllowsOneMakerReceiptAndReturnsUnusedFunds() public {
        assertEq(AZUKI.ownerOf(AZUKI_ID), AZUKI_OWNER);
        assertFalse(IERC165(address(AZUKI)).supportsInterface(type(IERC2981).interfaceId));

        INFTBidOffer.Config memory config = INFTBidOffer.Config({
            nft: AZUKI,
            anyToken: false,
            tokenId: AZUKI_ID,
            schedule: INFTBidOffer.Schedule(1 ether, 1 ether, uint64(FORK_TIME), uint64(FORK_TIME)),
            maxFills: 1,
            expectedFeeBps: 100
        });
        vm.prank(maker);
        OfferAccount bid = market.createOffer{value: 1.1 ether}(OfferSpec(address(bids), 0, recipient, abi.encode(config)));

        uint256 id = uint256(uint160(address(bid)));
        assertTrue(market.isOffer(address(bid)));
        assertEq(market.balanceOf(maker, id), 0);
        assertEq(bid.maker(), maker);
        assertEq(bid.recipient(), recipient);
        bytes32 scope = bids.scopeFor(AZUKI, false, AZUKI_ID);
        (address[] memory candidates,,,) = bids.candidates(scope, 0, 0, 1);
        assertEq(candidates.length, 1);
        assertEq(candidates[0], address(bid));
        INFTBidOffer.OfferFillQuote memory quote = bids.quoteFill(address(bid), AZUKI_ID);
        assertEq(quote.deductions.price, 1 ether);
        assertEq(quote.deductions.proceeds, 0.99 ether);
        assertEq(quote.deductions.royalty, 0);

        vm.startPrank(AZUKI_OWNER);
        AZUKI.approve(address(bids), AZUKI_ID);
        bid.fill(abi.encode(AZUKI_ID, 0.99 ether, AZUKI_OWNER));
        vm.stopPrank();
        assertEq(AZUKI.ownerOf(AZUKI_ID), recipient);
        assertEq(uint256(bid.state()), uint256(AccountState.Completed));
        assertEq(market.totalSupply(id), 0);
        assertEq(market.balanceOf(maker, id), 0);
        assertEq(market.balanceOf(AZUKI_OWNER, id), 0);
        assertEq(bid.creditOf(AZUKI_OWNER), 0.99 ether);
        assertEq(bid.creditOf(address(income)), 0.01 ether);
        assertEq(bid.availableCapital(), 0.1 ether);
        assertEq(bids.candidateCount(scope), 0);

        vm.prank(maker);
        bid.claimReceipt(maker);
        assertEq(market.totalSupply(id), 1);
        assertEq(market.balanceOf(maker, id), 1);
        vm.prank(maker);
        market.safeTransferFrom(maker, collector, id, 1, "");
        assertEq(market.balanceOf(collector, id), 1);
        uint256 beforeMaker = maker.balance;
        uint256 beforeSeller = AZUKI_OWNER.balance;
        bid.releaseUnallocatedEth();
        bid.releaseCredit(AZUKI_OWNER);
        assertEq(maker.balance - beforeMaker, 0.1 ether);
        assertEq(AZUKI_OWNER.balance - beforeSeller, 0.99 ether);
        _collectFee(address(bid));
        assertEq(bid.totalCredits(), 0);
        assertEq(address(bid).balance, 0);
    }

    function _collectFee(address account) private {
        address[] memory sources = new address[](1);
        sources[0] = account;
        vm.prank(incomeOwner);
        income.execute(abi.encode(incomeOwner, 0.01 ether, sources));
        assertEq(income.creditOf(incomeOwner), 0.01 ether);

        uint256 beforeIncomeOwner = incomeOwner.balance;
        income.releaseCredit(incomeOwner);
        assertEq(incomeOwner.balance - beforeIncomeOwner, 0.01 ether);
        assertEq(income.totalCredits(), 0);
        assertEq(address(income).balance, 0);
    }
}
