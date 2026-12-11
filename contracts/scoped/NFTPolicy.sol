// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {IERC165} from "@openzeppelin/contracts/utils/introspection/IERC165.sol";
import {IERC2981} from "@openzeppelin/contracts/interfaces/IERC2981.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {ScopedMarket} from "./ScopedMarket.sol";
import {Action} from "./Action.sol";
import {FeePolicy} from "./FeePolicy.sol";
import {Bounded} from "./Bounded.sol";
import {Spec, Source, Context, Payout, IPolicy} from "./Types.sol";

/// @notice Read-only canonical NFT delivery policy. It never moves an NFT or grants approvals.
/// The operation itself is exactly the same native Action executor as Income, Rate and mints.
contract NFTPolicy is IPolicy {
    ScopedMarket public immutable market;
    FeePolicy public immutable feePolicy;
    error InvalidCommitment();
    error InvalidRoyalty();
    constructor(ScopedMarket m, FeePolicy f) {
        if (address(f.market()) != address(m)) revert InvalidCommitment();
        market = m;
        feePolicy = f;
    }
    function _spec(address account) private view returns (Spec memory s) {
        if (!market.isAction(uint256(uint160(account)))) revert InvalidCommitment();
        Action a = Action(payable(account));
        if (a.market() != address(market)) revert InvalidCommitment();
        s = a.spec();
        if (s.policy != address(this) || s.policyHash != address(this).codehash) revert InvalidCommitment();
    }
    function _supports(address target, bytes4 id) private view returns (bool) {
        uint256 word = abi.decode(Bounded.query(
            target, abi.encodeCall(IERC165.supportsInterface, (id)), 30_000, 32
        ), (uint256));
        if (word > 1) revert InvalidRoyalty();
        return word == 1;
    }
    function _owner(address target, uint256 tokenId) private view returns (address) {
        return abi.decode(Bounded.query(target, abi.encodeCall(IERC721.ownerOf, (tokenId)), 50_000, 32), (address));
    }
    function validate(address account) external view returns (bool) {
        Spec memory s = _spec(account);
        if (s.selector != IERC721.transferFrom.selector || s.words.length != 3
            || s.words[0].source != Source.Self || s.words[1].source != Source.Beneficiary
            || s.words[2].source != Source.Fixed || s.supply != 1 || s.maxUnits != 1
            || !s.consumable || s.cancelable || s.deadline != 0
            || s.backingPerUnit != 0 || s.valuePerUnit != 0 || s.policyConfig.length != 64
            || !_supports(s.target, type(IERC165).interfaceId) || _supports(s.target, 0xffffffff)
            || !_supports(s.target, type(IERC721).interfaceId)) return false;
        (uint16 rate, address recipient) = abi.decode(s.policyConfig, (uint16, address));
        (uint16 current, address income) = feePolicy.currentFee();
        return rate == current && recipient == income;
    }
    function backed(address account) external view returns (bool) {
        Spec memory s = _spec(account);
        return Bounded.codeMatches(s.target, s.targetHash) && _owner(s.target, uint256(s.words[2].value)) == account;
    }
    function verify(address account, Context calldata c, bytes32) external view returns (bool) {
        Spec memory s = _spec(account);
        return c.units == 1 && Bounded.codeMatches(s.target, s.targetHash)
            && _owner(s.target, uint256(s.words[2].value)) == c.beneficiary;
    }
    function payouts(address account, address, address, uint256 units, uint256 gross)
        external view returns (Payout[2] memory p)
    {
        Spec memory s = _spec(account);
        if (units != 1) revert InvalidCommitment();
        (uint16 rate, address recipient) = abi.decode(s.policyConfig, (uint16, address));
        if (rate > 100 || recipient != address(uint160(feePolicy.incomeId()))) revert InvalidCommitment();
        uint256 fee = Math.mulDiv(gross, rate, 10_000);
        p[0] = Payout(recipient, fee);
        (address royaltyTo, uint256 royalty) = _royalty(s, gross);
        if (royalty > gross - fee) royalty = gross - fee;
        p[1] = Payout(royaltyTo, royalty);
    }
    function royaltyInfo(address account, uint256 gross) external view returns (address, uint256) {
        Spec memory s = _spec(account);
        return _royalty(s, gross);
    }
    function _royalty(Spec memory s, uint256 gross) private view returns (address to, uint256 amount) {
        if (!Bounded.codeMatches(s.target, s.targetHash)
            || !_supports(s.target, type(IERC165).interfaceId)
            || _supports(s.target, 0xffffffff)) revert InvalidRoyalty();
        if (!_supports(s.target, type(IERC2981).interfaceId)) return (address(0), 0);
        (to, amount) = abi.decode(Bounded.query(
            s.target, abi.encodeCall(IERC2981.royaltyInfo, (uint256(s.words[2].value), gross)), 200_000, 64
        ), (address, uint256));
        if (amount != 0 && to == address(0)) revert InvalidRoyalty();
        if (amount > gross) amount = gross;
    }
    /// @notice Custody-based lookup; never asserts arbitrary collection honesty or future authority.
    function actionForToken(address collection, uint256 tokenId) external view returns (uint256 id) {
        address account = _owner(collection, tokenId);
        id = uint256(uint160(account));
        if (!market.isAction(id) || !market.live(id)) return 0;
        Spec memory s = Action(payable(account)).spec();
        if (s.policy != address(this) || s.target != collection || s.words.length != 3
            || uint256(s.words[2].value) != tokenId || !Bounded.codeMatches(collection, s.targetHash)) return 0;
    }
}
