// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;
import {ScopedMarket} from "../../contracts/scoped/ScopedMarket.sol";
import {Action} from "../../contracts/scoped/Action.sol";
import {Spec, Source, Context, IPolicy, Payout} from "../../contracts/scoped/Types.sol";

/// @notice A reusable permission implemented by the external resource, without a Market module.
contract ArtworkPermission is IPolicy {
    ScopedMarket public immutable market;
    address public immutable artist;
    mapping(bytes32 => uint256) public actionForArtwork;
    mapping(bytes32 => uint256) public valueOf;
    mapping(bytes32 => address) public lastHolder;
    error Unauthorized();

    constructor(ScopedMarket m,address a) { market=m; artist=a; }
    function validate(address account) external view returns(bool) {
        uint256 id=uint256(uint160(account));
        if(!market.isAction(id)) return false;
        Action a=market.actionOf(id);
        Spec memory s=a.spec();
        return a.issuer()==artist && s.target==address(this) && s.policy==address(this)
            && s.selector==this.update.selector && !s.consumable && s.maxUnits==1
            && s.words.length==3 && s.words[0].source==Source.Fixed
            && s.words[1].source==Source.Number && s.words[2].source==Source.Holder
            && s.valuePerUnit==0 && s.backingPerUnit==0;
    }
    function grant(uint256 id) external {
        if(msg.sender!=artist || market.busy(id) || !market.live(id)) revert Unauthorized();
        Action a=market.actionOf(id);
        if(!this.validate(address(a))) revert Unauthorized();
        Spec memory s=a.spec();
        bytes32 key=s.words[0].value;
        uint256 previous=actionForArtwork[key];
        if(previous!=0 && (market.live(previous)||market.busy(previous))) revert Unauthorized();
        actionForArtwork[key]=id;
    }
    function update(bytes32 key,uint256 value,address holder) external {
        uint256 id=uint256(uint160(msg.sender));
        if(actionForArtwork[key]!=id || !market.busy(id) || !market.live(id)) revert Unauthorized();
        valueOf[key]=value;
        lastHolder[key]=holder;
    }
    function backed(address account) external view returns(bool) {
        uint256 id=uint256(uint160(account));
        Spec memory s=market.actionOf(id).spec();
        return market.live(id) && actionForArtwork[s.words[0].value]==id;
    }
    function verify(address account,Context calldata c,bytes32) external view returns(bool) {
        Spec memory s=market.actionOf(uint256(uint160(account))).spec();
        return c.units==1 && valueOf[s.words[0].value]==c.number && lastHolder[s.words[0].value]==c.holder;
    }
    function royaltyInfo(address,uint256) external pure returns(address,uint256) { return (address(0),0); }
    function payouts(address,address,address,uint256,uint256) external pure returns(Payout[2] memory p) { return p; }
}
