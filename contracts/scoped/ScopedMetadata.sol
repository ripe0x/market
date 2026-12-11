// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Base64} from "@openzeppelin/contracts/utils/Base64.sol";
import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";
import {ScopedMarket} from "./ScopedMarket.sol";
import {Action} from "./Action.sol";
import {Bounded} from "./Bounded.sol";
import {IAddressArtwork} from "../metadata/IAddressArtwork.sol";

/// @notice Immutable, read-only adapter to the unchanged address-derived Reprise artwork.
/// All economic functions are independent of this adapter.
contract ScopedMetadata {
    address public immutable artwork;
    bytes32 public immutable artworkHash;
    error InvalidArtwork();
    error InvalidToken();
    constructor(address artwork_) {
        if (!Bounded.codeMatches(artwork_,artwork_.codehash)) revert InvalidArtwork();
        artwork=artwork_; artworkHash=artwork_.codehash;
    }
    function sourceAction(ScopedMarket m,uint256 id) public view returns(uint256 source) {
        if(m.isAction(id)) return id;
        bool claimed;
        (source,,,,,claimed)=m.receipts(id);
        if(!claimed) revert InvalidToken();
    }
    function artAddress(ScopedMarket m,uint256 id) public view returns(address) {
        uint256 source=sourceAction(m,id);
        if(source==id || m.actionOf(source).spec().supply==1) return address(uint160(source));
        return address(uint160(uint256(keccak256(abi.encode("MARKET_USE_ART",source,id)))));
    }
    function uri(address market_,uint256 id) external view returns(string memory) {
        ScopedMarket m=ScopedMarket(market_);
        uint256 source=sourceAction(m,id);
        Action a=m.actionOf(source);
        if(!Bounded.codeMatches(artwork,artworkHash)) revert InvalidArtwork();
        (bool ok,string memory svg)=Bounded.stringQuery(
            artwork,abi.encodeCall(IAddressArtwork.svg,(artAddress(m,id))),8_000_000,32_768,400_000
        );
        if(!ok) revert InvalidArtwork();
        string memory status=source!=id?"receipt":(m.live(id)?"live":(m.totalSupply(id)==0?"exhausted":"expired"));
        return string.concat("data:application/json;base64,",Base64.encode(abi.encodePacked(
            '{"name":"Market ',source==id?"Action ":"Receipt ",Strings.toString(id),
            '","description":"A committed Market operation or historical use receipt. Verify authority and backing independently.",',
            '"image":"data:image/svg+xml;base64,',Base64.encode(bytes(svg)),
            '","attributes":[{"trait_type":"action","value":"',Strings.toHexString(address(uint160(source))),
            '"},{"trait_type":"issuer","value":"',Strings.toHexString(a.issuer()),
            '"},{"trait_type":"commitment","value":"',Strings.toHexString(uint256(a.commitment()),32),
            '"},{"trait_type":"status","value":"',status,'"}]}'
        )));
    }
}
