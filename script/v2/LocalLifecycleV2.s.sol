// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Script, console} from "forge-std/Script.sol";
import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {MarketV2} from "../../src/v2/MarketV2.sol";
import {IMarketV2} from "../../src/v2/IMarketV2.sol";
import {ActionAccountV2} from "../../src/v2/ActionAccountV2.sol";
import {NFTDeliveryAction} from "../../actions/v2/NFTDeliveryAction.sol";
import {
    CreateSpec,
    AskParams,
    BuyLimits,
    ExecutionAccess,
    EthRecoveryMode,
    AccountState
} from "../../src/v2/MarketTypes.sol";

contract LifecycleNFTV2 is ERC721 {
    constructor() ERC721("Local lifecycle fixture", "LOCAL") {}

    function mint(address to, uint256 id) external {
        _mint(to, id);
    }
}

/// @notice Entirely local simulation. This script contains no broadcast call and uses no live assets.
/// Demonstrates issuer-preserving creation, custody-derived discovery, native purchase plus
/// execution, protected seller/fee credits, and the completed token's separate receipt ownership.
contract LocalLifecycleV2 is Script {
    function run() external {
        address issuer = address(0xA11CE);
        address buyer = address(0xB0B);
        address feeRecipient = address(0xFEE);
        address collector = address(0xCAFE);
        vm.deal(issuer, 5 ether);
        vm.deal(buyer, 5 ether);
        MarketV2 market = new MarketV2(address(0));
        NFTDeliveryAction delivery = new NFTDeliveryAction(IMarketV2(address(market)), 100, feeRecipient);
        LifecycleNFTV2 nft = new LifecycleNFTV2();
        nft.mint(issuer, 7);

        CreateSpec memory spec = CreateSpec({
            module: address(delivery),
            deadline: uint64(block.timestamp + 1 days),
            executionAccess: ExecutionAccess.OwnerOnly,
            holderMayCancel: true,
            ethRecoveryMode: EthRecoveryMode.HolderAtClose,
            fixedEthRecoveryBeneficiary: address(0),
            config: abi.encode(NFTDeliveryAction.Config(IERC721(address(nft)), 7))
        });
        vm.startPrank(issuer);
        nft.approve(address(delivery), 7);
        ActionAccountV2 account =
            market.createAndList(spec, address(0), AskParams(1 ether, 0, 0.99 ether, abi.encode(uint16(10_000))));
        vm.stopPrank();
        require(nft.ownerOf(7) == address(account), "backing custody");
        // Starting with the NFT alone gives the account address; authenticate all committed terms.
        address discovered = nft.ownerOf(7);
        require(market.isAccount(discovered), "provenance");
        require(ActionAccountV2(payable(discovered)).module() == address(delivery), "module");
        (, bool available, bytes32 offerHash) = account.offer();
        require(available, "listed");
        vm.prank(buyer);
        account.buyAndExecute{value: 1 ether}(
            BuyLimits(offerHash, 1 ether, uint64(block.timestamp + 1 hours)), 0, abi.encode(buyer)
        );
        require(nft.ownerOf(7) == buyer, "delivery");
        require(account.state() == AccountState.Completed && account.controller() == address(0), "completion");
        require(account.creditOf(issuer) == 0.99 ether, "seller credit");
        require(account.creditOf(feeRecipient) == 0.01 ether, "module fee credit");
        require(account.availableCapital() == 0, "capital isolation");
        uint256 receiptId = account.tokenId();
        vm.prank(buyer);
        market.transferFrom(buyer, collector, receiptId);
        require(account.closingHolder() == buyer, "frozen closing holder");
        require(account.resolvedEthRecoveryBeneficiary() == buyer, "frozen recovery");
        account.releaseCredit(issuer);
        account.releaseCredit(feeRecipient);
        require(account.totalCredits() == 0 && address(account).balance == 0, "withdrawals");
        console.log("MarketV2", address(market));
        console.log("Action", address(account));
        console.log("Buyer received NFT; seller and module fee paid through credits.");
        console.log("Receipt owner", market.ownerOf(account.tokenId()));
        console.log("Closing holder", account.closingHolder());
    }
}
