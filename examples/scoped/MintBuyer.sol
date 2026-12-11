// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;
import {ERC1155Holder} from "@openzeppelin/contracts/token/ERC1155/utils/ERC1155Holder.sol";
import {ScopedMarket} from "../../contracts/scoped/ScopedMarket.sol";
import {Action} from "../../contracts/scoped/Action.sol";
import {Order} from "../../contracts/scoped/OrderBook.sol";
import {Spec,Source} from "../../contracts/scoped/Types.sol";
import {ReservedMint} from "./ReservedMint.sol";

/// @notice Independent contract-first consumer. Begins with the mint resource, not a seller or action ID.
/// This example chooses the lowest gross ask only when it covers the requested quantity.
contract MintBuyer is ERC1155Holder {
    error Unavailable();
    mapping(address market => mapping(uint256 receiptId => address)) public receiptOwner;
    function claimReceipt(ScopedMarket m,uint256 receiptId,address recipient) external {
        if(receiptOwner[address(m)][receiptId]!=msg.sender) revert Unavailable();
        delete receiptOwner[address(m)][receiptId];
        m.claimReceipt(receiptId,recipient);
    }
    function acquire(ReservedMint target,uint256 q,uint256 maxGross,address beneficiary)
        external payable returns(uint256 receiptId)
    {
        ScopedMarket m=target.market();
        uint256 id=target.primaryAction();
        if(!m.live(id)) revert Unavailable();
        Action a=m.actionOf(id);
        Spec memory s=a.spec();
        if(s.target!=address(target) || s.policy!=address(target) || s.selector!=target.mintReserved.selector
            || !s.consumable || s.words.length!=2 || s.words[0].source!=Source.Units
            || s.words[1].source!=Source.Beneficiary || s.valuePerUnit!=s.backingSpentPerUnit) revert Unavailable();
        (address seller,Order memory ask)=m.bestAsk(id);
        if(seller==address(0) || q==0 || q>ask.quantity) revert Unavailable();
        (uint256 gross,,uint256 rev)=m.quoteBuy(id,seller,address(this),q);
        if(gross>maxGross || msg.value!=gross) revert Unavailable();
        uint256 first=target.totalMinted()+1;
        receiptId=m.buyAndExecute{value:gross}(id,seller,q,rev,maxGross,0,q,beneficiary,0);
        if(target.totalMinted()!=first+q-1) revert Unavailable();
        for(uint256 i;i<q;++i) if(target.ownerOf(first+i)!=beneficiary) revert Unavailable();
        if(receiptId==0 || receiptOwner[address(m)][receiptId]!=address(0)) revert Unavailable();
        receiptOwner[address(m)][receiptId]=msg.sender;
    }
}
