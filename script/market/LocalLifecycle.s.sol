// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Script, console} from "forge-std/Script.sol";
import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {Market} from "../../contracts/Market.sol";
import {StructuralMetadata} from "../../contracts/metadata/StructuralMetadata.sol";
import {ActionKernelDeployer} from "../../contracts/deployment/ActionKernelDeployer.sol";
import {OfferKernelDeployer} from "../../contracts/deployment/OfferKernelDeployer.sol";
import {SeriesKernelDeployer} from "../../contracts/deployment/SeriesKernelDeployer.sol";
import {IMarket} from "../../contracts/IMarket.sol";
import {ActionAccount} from "../../contracts/ActionAccount.sol";
import {NFTFeeRights} from "../../contracts/actions/NFTFeeRights.sol";
import {NFTDeliveryAction} from "../../contracts/actions/NFTDeliveryAction.sol";
import {
    CreateSpec,
    AskParams,
    BuyLimits,
    ExecutionAccess,
    EthRecoveryMode,
    AccountState
} from "../../contracts/MarketTypes.sol";

contract LifecycleNFT is ERC721 {
    constructor() ERC721("Local lifecycle fixture", "LOCAL") {}

    function mint(address to, uint256 id) external {
        _mint(to, id);
    }
}

/// @notice Entirely local simulation with no broadcast or live assets. Trades the actual
/// fee rights, preserves existing trading terms, and separates protected claims from new income.
contract LocalLifecycle is Script {
    address private constant ISSUER = address(0xA11CE);
    address private constant BUYER = address(0xB0B);
    address private constant INCOME_OWNER = address(0xFEE);
    address private constant RATE_OWNER = address(0xFACE);
    address private constant COLLECTOR = address(0xCAFE);

    Market private market;
    NFTFeeRights private policy;
    NFTDeliveryAction private delivery;
    LifecycleNFT private nft;
    ActionAccount private income;
    ActionAccount private rate;

    function run() external {
        vm.deal(ISSUER, 5 ether);
        vm.deal(BUYER, 10 ether);
        StructuralMetadata metadata = new StructuralMetadata();
        ActionKernelDeployer actionDeployer = new ActionKernelDeployer();
        OfferKernelDeployer offerDeployer = new OfferKernelDeployer();
        SeriesKernelDeployer seriesDeployer = new SeriesKernelDeployer();
        market = new Market(
            address(0), address(metadata), address(actionDeployer), address(offerDeployer), address(seriesDeployer)
        );
        policy = new NFTFeeRights(IMarket(address(market)), 100, INCOME_OWNER, RATE_OWNER);
        (address incomeAddress, address rateAddress) = policy.initialize();
        income = ActionAccount(payable(incomeAddress));
        rate = ActionAccount(payable(rateAddress));
        require(income.controller() == INCOME_OWNER && rate.controller() == RATE_OWNER, "fixed initial owners");
        delivery = new NFTDeliveryAction(IMarket(address(market)), policy);
        nft = new LifecycleNFT();

        ActionAccount original = _createDelivery(7, 100, 0.99 ether);
        BuyLimits memory rateLimits = _listRight(rate, 0.1 ether);
        vm.prank(BUYER);
        rate.buyAndExecute{value: 0.1 ether}(rateLimits, 0, abi.encode(uint16(50)));
        require(rate.controller() == BUYER && rate.isActive(), "rate right transfer");
        require(policy.feeBps() == 50 && delivery.feeBps() == 50, "new fee default");
        require(rate.creditOf(RATE_OWNER) == 0.1 ether, "rate seller proceeds");
        require(rate.availableCapital() == 0, "rate sale is protected credit");

        ActionAccount subsequent = _createDelivery(8, 50, 0.995 ether);
        require(delivery.viewOf(address(original)).feeBps == 100, "original accepted fee");
        require(delivery.viewOf(address(subsequent)).feeBps == 50, "new accepted fee");
        require(original.quoteOwnershipSale(BUYER).payouts[0].amount == 0.01 ether, "original fee quote");
        require(subsequent.quoteOwnershipSale(BUYER).payouts[0].amount == 0.005 ether, "new fee quote");

        _purchaseDelivery(original, 7, 0.99 ether, 0.01 ether);
        // Allocate the original fee to its existing owner, leaving that claim outstanding.
        vm.prank(INCOME_OWNER);
        income.execute(_claimInput(INCOME_OWNER, 0.01 ether, address(original)));
        require(income.creditOf(INCOME_OWNER) == 0.01 ether, "previous owner's claim");
        require(original.creditOf(address(income)) == 0, "original fee collected");
        _purchaseDelivery(subsequent, 8, 0.995 ether, 0.005 ether);

        BuyLimits memory incomeLimits = _listRight(income, 0.2 ether);
        vm.prank(BUYER);
        income.buyAndExecute{value: 0.2 ether}(incomeLimits, 0, _claimInput(BUYER, 0.005 ether, address(subsequent)));
        require(income.controller() == BUYER && income.isActive(), "income right transfer");
        require(income.creditOf(INCOME_OWNER) == 0.21 ether, "previous claim and seller proceeds protected");
        require(income.creditOf(BUYER) == 0.005 ether, "new owner's collected income");
        require(income.totalCredits() == 0.215 ether && income.availableCapital() == 0, "income liabilities");
        require(subsequent.creditOf(address(income)) == 0, "new fee collected");
        require(original.creditOf(ISSUER) == 0.99 ether, "original NFT seller protected");
        require(subsequent.creditOf(ISSUER) == 0.995 ether, "new NFT seller protected");

        uint256 receiptId = original.tokenId();
        vm.prank(BUYER);
        market.safeTransferFrom(BUYER, COLLECTOR, receiptId, 1, "");
        require(original.closingHolder() == BUYER, "frozen closing holder");
        require(original.resolvedEthRecoveryBeneficiary() == BUYER, "frozen recovery");
        _withdrawAndVerify(original, subsequent);

        console.log("Market", address(market));
        console.log("NFT fee rights", address(policy));
        console.log("Rate right", address(rate));
        console.log("Income right", address(income));
        console.log("Rate right purchased and exercised: new default is 50 bps; original delivery retained 100 bps.");
        console.log("Income right purchased and exercised: old claims and sale proceeds stayed protected.");
        console.log("Both NFT deliveries, income collection, and all credit withdrawals completed.");
        console.log("Original delivery receipt owner", market.ownerOf(original.tokenId()));
        console.log("Original delivery closing holder", original.closingHolder());
    }

    function _createDelivery(uint256 tokenId, uint16 expectedFeeBps, uint256 minProceeds)
        private
        returns (ActionAccount account)
    {
        nft.mint(ISSUER, tokenId);
        CreateSpec memory spec = CreateSpec({
            module: address(delivery),
            deadline: uint64(block.timestamp + 1 days),
            executionAccess: ExecutionAccess.OwnerOnly,
            holderMayCancel: true,
            ethRecoveryMode: EthRecoveryMode.HolderAtClose,
            fixedEthRecoveryBeneficiary: address(0),
            config: abi.encode(NFTDeliveryAction.Config(IERC721(address(nft)), tokenId, expectedFeeBps))
        });
        vm.startPrank(ISSUER);
        nft.approve(address(delivery), tokenId);
        account = market.createAndList(spec, address(0), AskParams(1 ether, 0, minProceeds, abi.encode(uint16(0))));
        vm.stopPrank();
        require(account.issuer() == ISSUER && nft.ownerOf(tokenId) == address(account), "issuer and backing custody");
        require(delivery.accountForToken(IERC721(address(nft)), tokenId) == address(account), "custody discovery");
    }

    function _purchaseDelivery(ActionAccount account, uint256 tokenId, uint256 sellerCredit, uint256 feeCredit)
        private
    {
        BuyLimits memory limits = _buyLimits(account, 1 ether);
        vm.prank(BUYER);
        account.buyAndExecute{value: 1 ether}(limits, 0, abi.encode(BUYER));
        require(nft.ownerOf(tokenId) == BUYER, "NFT delivered");
        require(account.state() == AccountState.Completed && account.controller() == address(0), "delivery completion");
        require(account.creditOf(ISSUER) == sellerCredit, "NFT seller credit");
        require(account.creditOf(address(income)) == feeCredit, "assigned module fee");
        require(account.availableCapital() == 0, "delivery capital isolation");
    }

    function _listRight(ActionAccount account, uint256 price) private returns (BuyLimits memory) {
        address owner = account.controller();
        vm.prank(owner);
        account.setAsk(AskParams(price, 0, price, ""));
        return _buyLimits(account, price);
    }

    function _buyLimits(ActionAccount account, uint256 price) private view returns (BuyLimits memory) {
        (, bool available, bytes32 offerHash) = account.offer();
        require(available, "listed account");
        return BuyLimits(offerHash, price, uint64(block.timestamp + 1 hours));
    }

    function _claimInput(address recipient, uint256 minimumAmount, address source) private pure returns (bytes memory) {
        address[] memory sources = new address[](1);
        sources[0] = source;
        return abi.encode(recipient, minimumAmount, sources);
    }

    function _withdrawAndVerify(ActionAccount original, ActionAccount subsequent) private {
        uint256 issuerBalance = ISSUER.balance;
        uint256 priorIncomeOwnerBalance = INCOME_OWNER.balance;
        uint256 buyerBalance = BUYER.balance;
        uint256 priorRateOwnerBalance = RATE_OWNER.balance;
        original.releaseCredit(ISSUER);
        subsequent.releaseCredit(ISSUER);
        income.releaseCredit(INCOME_OWNER);
        income.releaseCredit(BUYER);
        rate.releaseCredit(RATE_OWNER);
        require(ISSUER.balance == issuerBalance + 1.985 ether, "NFT seller withdrawal");
        require(INCOME_OWNER.balance == priorIncomeOwnerBalance + 0.21 ether, "old income claim and sale withdrawal");
        require(BUYER.balance == buyerBalance + 0.005 ether, "new income withdrawal");
        require(RATE_OWNER.balance == priorRateOwnerBalance + 0.1 ether, "rate sale withdrawal");
        require(original.totalCredits() == 0 && address(original).balance == 0, "original account drained");
        require(subsequent.totalCredits() == 0 && address(subsequent).balance == 0, "new account drained");
        require(income.totalCredits() == 0 && address(income).balance == 0, "income claims paid");
        require(rate.totalCredits() == 0 && address(rate).balance == 0, "rate claim paid");
    }
}
