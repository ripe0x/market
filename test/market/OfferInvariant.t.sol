// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {ERC1155Holder} from "@openzeppelin/contracts/token/ERC1155/utils/ERC1155Holder.sol";

import {StaticFeePolicy} from "./helpers/StaticFeePolicy.sol";

import {StdInvariant} from "forge-std/StdInvariant.sol";
import {Test} from "forge-std/Test.sol";
import {CoreBase} from "./helpers/CoreFixtures.sol";
import {OfferNFT} from "./helpers/OfferFixtures.sol";
import {Market} from "../../contracts/Market.sol";
import {OfferAccount} from "../../contracts/OfferAccount.sol";
import {IOfferMarket} from "../../contracts/IOfferMarket.sol";
import {INFTBidOffer} from "../../contracts/interfaces/INFTBidOffer.sol";
import {NFTBidOffer} from "../../contracts/offers/NFTBidOffer.sol";
import {OfferSpec, AccountState, AccountPhase} from "../../contracts/MarketTypes.sol";

/// @dev Bounded ordinary operations with an independent ledger and lifecycle model.
/// The two sellers, maker and recipients are honest local fixtures. Each selected
/// operation is valid by construction; unexpected reverts fail this campaign.
contract OfferAccountingSequence is Test, ERC1155Holder {
    Market public immutable market;
    NFTBidOffer public immutable bids;
    OfferNFT public immutable nft;
    address public immutable fixedRecipient;
    OfferAccount public account;
    address[4] public beneficiaries;
    mapping(address beneficiary => uint256) public modeledCredit;
    uint256 public modeledCapital;
    uint256 public modeledTotalCredits;
    uint64 public modeledFills;
    AccountState public modeledState;
    address public modeledReceiptOwner;
    uint256 public receiptMints;
    bytes32 public originalCommitment;
    uint256 public successfulOperations;

    constructor(Market market_, NFTBidOffer bids_, OfferNFT nft_, address recipient_) {
        market = market_;
        bids = bids_;
        nft = nft_;
        fixedRecipient = recipient_;
        beneficiaries[0] = address(0xA11CE);
        beneficiaries[1] = address(0xB0B);
        beneficiaries[2] = bids_.feeRecipient();
        beneficiaries[3] = nft_.royaltyRecipient();
    }

    function initialize() external payable {
        require(address(account) == address(0));
        INFTBidOffer.Config memory config = INFTBidOffer.Config({
            nft: nft,
            anyToken: true,
            tokenId: 0,
            schedule: INFTBidOffer.Schedule(1 ether, 1 ether, 1_000_000, 1_000_000),
            maxFills: 4,
            expectedFeeBps: 100
        });
        OfferSpec memory spec = OfferSpec({
            module: address(bids), deadline: 1_086_400, recipient: fixedRecipient, config: abi.encode(config)
        });
        account = market.createOffer{value: msg.value}(spec);
        modeledCapital = msg.value;
        modeledState = AccountState.Active;
        originalCommitment = account.commitmentHash();
    }

    function fund(uint96 seed) external {
        uint256 amount = bound(uint256(seed), 0, 1 ether);
        vm.deal(address(this), address(this).balance + amount);
        (bool ok,) = address(account).call{value: amount}("");
        require(ok);
        modeledCapital += amount;
        ++successfulOperations;
    }

    function fill(uint8 sellerSeed) external {
        if (modeledState != AccountState.Active || modeledCapital < 1 ether) return;
        address seller = beneficiaries[sellerSeed % 2];
        uint256 tokenId = uint256(modeledFills) + 1;
        nft.mint(seller, tokenId);
        vm.prank(seller);
        nft.approve(address(bids), tokenId);
        vm.prank(seller);
        account.fill(abi.encode(tokenId, 0.94 ether, seller));
        assertEq(nft.ownerOf(tokenId), fixedRecipient);

        modeledCapital -= 1 ether;
        modeledCredit[seller] += 0.94 ether;
        modeledCredit[beneficiaries[2]] += 0.01 ether;
        modeledCredit[beneficiaries[3]] += 0.05 ether;
        modeledTotalCredits += 1 ether;
        ++modeledFills;
        if (modeledFills == 4) modeledState = AccountState.Completed;
        ++successfulOperations;
    }

    function withdrawCredit(uint8 beneficiarySeed, bool permissionless) external {
        address beneficiary = beneficiaries[beneficiarySeed % 4];
        uint256 amount = modeledCredit[beneficiary];
        if (permissionless) {
            account.releaseCredit(beneficiary);
        } else {
            vm.prank(beneficiary);
            account.withdrawCredit(beneficiary);
        }
        modeledCredit[beneficiary] = 0;
        modeledTotalCredits -= amount;
        ++successfulOperations;
    }

    function close(uint8 seed, bool expire) external {
        if (modeledState != AccountState.Active || seed % 8 != 0) return;
        if (expire) {
            vm.warp(1_086_400);
            vm.prank(beneficiaries[0]);
            account.finalizeExpiry();
            modeledState = AccountState.Expired;
        } else {
            account.cancel();
            modeledState = AccountState.Canceled;
        }
        ++successfulOperations;
    }

    function recover(uint96 seed, bool permissionless) external {
        if (modeledState == AccountState.Active) return;
        uint256 amount;
        if (permissionless) {
            amount = modeledCapital;
            vm.prank(beneficiaries[0]);
            account.releaseUnallocatedEth();
        } else {
            amount = bound(uint256(seed), 0, modeledCapital);
            account.withdrawUnallocatedEth(address(this), amount);
        }
        modeledCapital -= amount;
        ++successfulOperations;
    }

    function claimReceipt(uint8 seed) external {
        if (modeledState != AccountState.Completed || receiptMints != 0) return;
        address recipient = seed % 2 == 0 ? address(this) : beneficiaries[0];
        account.claimReceipt(recipient);
        modeledReceiptOwner = recipient;
        ++receiptMints;
        ++successfulOperations;
    }

    function transferReceipt(uint8 seed) external {
        if (receiptMints == 0) return;
        uint256 choice = seed % 3;
        address next = choice == 0 ? address(this) : beneficiaries[choice - 1];
        vm.prank(modeledReceiptOwner);
        market.safeTransferFrom(modeledReceiptOwner, next, uint256(uint160(address(account))), 1, "");
        modeledReceiptOwner = next;
        ++successfulOperations;
    }

    receive() external payable {}
}

contract OfferInvariantTest is StdInvariant, CoreBase {
    OfferAccountingSequence internal sequence;
    NFTBidOffer internal bids;
    address internal recipient;

    function setUp() public override {
        super.setUp();
        address feeTo = makeAddr("offer invariant fee");
        address royaltyTo = makeAddr("offer invariant royalty");
        recipient = makeAddr("offer invariant fixed recipient");
        bids = new NFTBidOffer(IOfferMarket(address(market)), new StaticFeePolicy(100, feeTo));
        OfferNFT nft = new OfferNFT(royaltyTo);
        sequence = new OfferAccountingSequence(market, bids, nft, recipient);
        sequence.initialize{value: 4.5 ether}();
        bytes4[] memory selectors = new bytes4[](7);
        selectors[0] = sequence.fund.selector;
        selectors[1] = sequence.fill.selector;
        selectors[2] = sequence.withdrawCredit.selector;
        selectors[3] = sequence.close.selector;
        selectors[4] = sequence.recover.selector;
        selectors[5] = sequence.claimReceipt.selector;
        selectors[6] = sequence.transferReceipt.selector;
        targetContract(address(sequence));
        targetSelector(FuzzSelector({addr: address(sequence), selectors: selectors}));
    }

    /// forge-config: default.invariant.fail-on-revert = true
    function invariantOfferAccountingAndLifecycleMatchIndependentModel() public view {
        OfferAccount account = sequence.account();
        uint256 credits = sequence.modeledTotalCredits();
        uint256 capital = sequence.modeledCapital();
        assertGe(address(account).balance, account.totalCredits());
        assertEq(account.totalCredits(), credits);
        assertEq(account.availableCapital(), capital);
        assertEq(address(account).balance, credits + capital);
        uint256 sum;
        for (uint256 i; i < 4; ++i) {
            address beneficiary = sequence.beneficiaries(i);
            uint256 expected = sequence.modeledCredit(beneficiary);
            assertEq(account.creditOf(beneficiary), expected);
            sum += expected;
        }
        assertEq(sum, credits);
        assertEq(account.creditOf(address(account)), 0);
        assertEq(account.creditOf(address(0)), 0);
        assertEq(account.maker(), address(sequence));
        assertEq(account.recipient(), recipient);
        assertEq(account.commitmentHash(), sequence.originalCommitment());
        assertTrue(market.isOffer(address(account)));
        assertFalse(market.isAccount(address(account)));
        assertEq(uint256(account.state()), uint256(sequence.modeledState()));
        assertEq(bids.fills(address(account)), sequence.modeledFills());
        assertEq(bids.remaining(address(account)), 4 - sequence.modeledFills());

        uint256 id = uint256(uint160(address(account)));
        uint256 receiptMints = sequence.receiptMints();
        assertLe(receiptMints, 1);
        assertEq(market.totalSupply(id), receiptMints);
        assertEq(market.tokenOwner(address(account)), sequence.modeledReceiptOwner());
        uint256 receiptBalances = market.balanceOf(address(sequence), id)
            + market.balanceOf(sequence.beneficiaries(0), id)
            + market.balanceOf(sequence.beneficiaries(1), id);
        assertEq(receiptBalances, receiptMints);
        if (receiptMints == 1) {
            assertEq(uint256(sequence.modeledState()), uint256(AccountState.Completed));
            assertEq(market.ownerOf(id), sequence.modeledReceiptOwner());
        } else {
            assertEq(market.tokenOwner(address(account)), address(0));
        }
        assertEq(uint256(account.phase()), uint256(AccountPhase.Idle));
        assertEq(account.actor(), address(0));
        assertEq(account.suppliedValue(), 0);
        assertEq(account.inputHash(), bytes32(0));
    }
}
