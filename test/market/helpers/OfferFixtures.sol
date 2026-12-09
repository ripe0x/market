// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {IERC2981} from "@openzeppelin/contracts/interfaces/IERC2981.sol";
import {IERC165} from "@openzeppelin/contracts/utils/introspection/IERC165.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";

/// @dev Ordinary local ERC721 fixture with an explicit royalty schedule.
contract OfferNFT is ERC721, IERC2981 {
    address public immutable royaltyRecipient;
    uint16 public royaltyBps = 500;

    constructor(address royaltyRecipient_) ERC721("Offer fixture", "OF") {
        royaltyRecipient = royaltyRecipient_;
    }

    function mint(address owner, uint256 tokenId) external {
        _mint(owner, tokenId);
    }

    function setRoyaltyBps(uint16 bps) external {
        royaltyBps = bps;
    }

    function royaltyInfo(uint256, uint256 salePrice) external view returns (address, uint256) {
        return (royaltyRecipient, Math.mulDiv(salePrice, royaltyBps, 10_000));
    }

    function supportsInterface(bytes4 id) public view override(ERC721, IERC165) returns (bool) {
        return id == type(IERC2981).interfaceId || super.supportsInterface(id);
    }
}
