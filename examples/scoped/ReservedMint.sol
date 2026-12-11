// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {ScopedMarket} from "../../contracts/scoped/ScopedMarket.sol";
import {Action} from "../../contracts/scoped/Action.sol";
import {Spec, Source, Context, IPolicy, Payout} from "../../contracts/scoped/Types.sol";

/// @notice Example external application. The Market kernel knows nothing about minting.
/// One discoverable primary grant at a time, and permissionless reconciliation of unused capacity.
contract ReservedMint is ERC721, IPolicy {
    ScopedMarket public immutable market;
    address public immutable issuer;
    uint256 public immutable cap;
    uint256 public immutable price;
    uint256 public totalMinted;
    uint256 public totalReserved;
    uint256 public primaryAction;
    struct Grant { uint256 remaining; bool issued; uint256 lastFirst; uint256 lastQuantity; }
    mapping(uint256 => Grant) public grants;
    error InvalidGrant();
    error Unauthorized();
    error InvalidUse();

    constructor(ScopedMarket m,address issuer_,uint256 cap_,uint256 price_) ERC721("Reserved Mint Example","RME") {
        market=m; issuer=issuer_; cap=cap_; price=price_;
    }
    function validate(address account) external view returns(bool) {
        uint256 id=uint256(uint160(account));
        if (!market.isAction(id)) return false;
        Action a=market.actionOf(id);
        Spec memory s=a.spec();
        return a.issuer()==issuer && s.target==address(this) && s.policy==address(this)
            && s.selector==this.mintReserved.selector && s.words.length==2
            && s.words[0].source==Source.Units && s.words[1].source==Source.Beneficiary
            && s.consumable && s.deadline!=0 && s.maxUnits<=16
            && s.backingPerUnit==price && s.backingSpentPerUnit==price && s.valuePerUnit==price
            && s.refundTo==address(0);
    }
    function grant(uint256 id) external {
        if(msg.sender!=issuer) revert Unauthorized();
        Action a=market.actionOf(id);
        Spec memory s=a.spec();
        if(!this.validate(address(a)) || grants[id].issued || market.busy(id) || !market.live(id)
            || market.totalSupply(id)!=s.supply) revert InvalidGrant();
        if(primaryAction!=0) {
            if(market.live(primaryAction) || market.busy(primaryAction)) revert InvalidGrant();
            reconcile(primaryAction);
        }
        if(s.supply>cap-totalMinted-totalReserved) revert InvalidGrant();
        grants[id].issued=true;
        grants[id].remaining=s.supply;
        totalReserved+=s.supply;
        primaryAction=id;
    }
    function reconcile(uint256 id) public {
        Action a=market.actionOf(id);
        Grant storage g=grants[id];
        if(!g.issued || market.busy(id)) revert InvalidGrant();
        uint256 wanted=a.expired()?0:market.totalSupply(id);
        if(wanted>g.remaining) revert InvalidGrant();
        totalReserved-=g.remaining-wanted;
        g.remaining=wanted;
    }
    function backed(address account) external view returns(bool) {
        uint256 id=uint256(uint160(account));
        return primaryAction==id && grants[id].issued && market.live(id)
            && grants[id].remaining>=market.totalSupply(id);
    }
    function mintReserved(uint256 q,address beneficiary) external payable returns(uint256 first) {
        uint256 id=uint256(uint160(msg.sender));
        if(!market.isAction(id) || !market.busy(id) || primaryAction!=id || !grants[id].issued
            || market.actionOf(id).expired() || q==0 || q>16 || msg.value!=q*price) revert InvalidUse();
        Grant storage g=grants[id];
        // Kernel burned exactly q before invocation. Release any prior surrendered capacity as well.
        uint256 left=market.totalSupply(id);
        if(g.remaining<left+q) revert InvalidUse();
        totalReserved-=g.remaining-left;
        g.remaining=left;
        first=totalMinted+1;
        totalMinted+=q;
        g.lastFirst=first; g.lastQuantity=q;
        for(uint256 i;i<q;++i) _safeMint(beneficiary,first+i);
    }
    function verify(address account,Context calldata c,bytes32 resultHash) external view returns(bool) {
        Grant storage g=grants[uint256(uint160(account))];
        if(g.lastQuantity!=c.units || resultHash!=keccak256(abi.encode(g.lastFirst))) return false;
        for(uint256 i;i<c.units;++i) if(ownerOf(g.lastFirst+i)!=c.beneficiary) return false;
        return true;
    }
    function royaltyInfo(address,uint256) external pure returns(address,uint256) { return (address(0),0); }
    function payouts(address,address,address,uint256,uint256) external pure returns(Payout[2] memory p) { return p; }
    function withdrawRevenue(address payable to,uint256 amount) external {
        if(msg.sender!=issuer || to==address(0)) revert Unauthorized();
        (bool ok,)=to.call{value:amount}("");
        require(ok);
    }
}
