// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {ScopedMarket} from "./ScopedMarket.sol";
import {NFTPolicy} from "./NFTPolicy.sol";
import {Spec, Word, Source} from "./Types.sol";
import {Bounded} from "./Bounded.sol";

/// @notice Optional issuer helper. No account-level execution privilege, custody, admin,
/// generic calls or blanket approval requirement. Only the actual NFT owner can list.
/// Issuer is this helper; holder, proceeds recipient and fixed surplus recipient are caller.
contract NFTListings {
    ScopedMarket public immutable market;
    NFTPolicy public immutable policy;
    bool private entered;
    error Unavailable();
    constructor(NFTPolicy p) { policy=p; market=p.market(); }

    function list(IERC721 nft, uint256 tokenId, uint16 expectedFeeBps, uint256 price, uint256 minimumNet)
        external returns(uint256 id)
    {
        if (entered) revert Unavailable();
        entered=true;
        address collection=address(nft);
        address owner=msg.sender;
        if (abi.decode(Bounded.query(collection,abi.encodeCall(IERC721.ownerOf,(tokenId)),50_000,32),(address))!=owner)
            revert Unavailable();
        (uint16 current,address income)=policy.feePolicy().currentFee();
        if (current!=expectedFeeBps) revert Unavailable();
        Spec memory s;
        s.target=collection; s.targetHash=collection.codehash; s.selector=IERC721.transferFrom.selector;
        s.words=new Word[](3);
        s.words[0]=Word(Source.Self,0);
        s.words[1]=Word(Source.Beneficiary,0);
        s.words[2]=Word(Source.Fixed,bytes32(tokenId));
        s.supply=1; s.maxUnits=1; s.consumable=true; s.surplusTo=owner; s.gasLimit=300_000;
        s.policy=address(policy); s.policyHash=address(policy).codehash;
        s.policyConfig=abi.encode(expectedFeeBps,income);
        address predicted=market.predictListedAction(address(this),owner,s,market.creationNonce(address(this)),price,minimumNet);
        // Exact owner, collection, token ID and destination, no caller-supplied call payload.
        // If creation, receiver acceptance, backing checks or listing fail, deposit rolls back.
        Bounded.invoke(collection,0,abi.encodeCall(IERC721.transferFrom,(owner,predicted,tokenId)),300_000);
        id=market.createAndAsk(s,owner,price,minimumNet);
        if (address(uint160(id))!=predicted || policy.actionForToken(collection,tokenId)!=id)
            revert Unavailable();
        entered=false;
    }
}
