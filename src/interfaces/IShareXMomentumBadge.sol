// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";

interface IShareXMomentumBadge is IERC721 {
    function mint(address to) external;

    function batchMint(address[] calldata recipients) external;

    function burn(uint256 tokenId) external;

    function batchBurn(uint256[] calldata tokenIds) external;

    function totalSupply() external view returns (uint256);

    function tokenURI(uint256 tokenId) external view returns (string memory);
}
