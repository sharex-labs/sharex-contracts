// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {AccessControl} from "@openzeppelin/contracts/access/AccessControl.sol";
import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {
    ERC721Enumerable
} from "@openzeppelin/contracts/token/ERC721/extensions/ERC721Enumerable.sol";
import {IERC165} from "@openzeppelin/contracts/utils/introspection/IERC165.sol";

import {IShareXMomentumBadge} from "./interfaces/IShareXMomentumBadge.sol";
import {
    ShareXMomentumBadgeInvalidArrayLength,
    ShareXMomentumBadgeTokenNotExists,
    ShareXMomentumBadgeUnauthorizedBurn,
    ShareXMomentumBadgeZeroAddress
} from "./libraries/Errors.sol";
import {
    ShareXMomentumBadgeBatchBurned,
    ShareXMomentumBadgeBatchMinted,
    ShareXMomentumBadgeBurned,
    ShareXMomentumBadgeInitialized,
    ShareXMomentumBadgeMinted
} from "./libraries/Events.sol";

/// @title ShareX Momentum Badge
/// @notice ERC721 badge contract to celebrate the 5th Anniversary of BNB Chain
/// @dev This Badge is awarded to participants who joined ShareX activities during official #BNBDay
/// celebrations
contract ShareXMomentumBadge is ERC721Enumerable, AccessControl, IShareXMomentumBadge {
    /// @notice Role for minting badges
    bytes32 public constant MINTER_ROLE = keccak256("MINTER_ROLE");

    /// @notice Role for burning badges
    bytes32 public constant BURNER_ROLE = keccak256("BURNER_ROLE");

    /// @notice Fixed metadata URI for all badges
    string private constant _TOKEN_URI = "https://rwa.sharex.network/metadata/momentum-badge.json";

    /// @notice Current token ID counter
    uint256 private _currentTokenId;

    /// @notice Initialize the ShareX Momentum Badge contract
    /// @param admin Address to be granted admin role
    constructor(address admin) ERC721("ShareX Momentum Badge", "SMB") {
        if (admin == address(0)) {
            revert ShareXMomentumBadgeZeroAddress();
        }

        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(MINTER_ROLE, admin);
        _grantRole(BURNER_ROLE, admin);

        emit ShareXMomentumBadgeInitialized(admin, block.timestamp);
    }

    /// @notice Mint a badge to a recipient
    /// @param to Recipient address
    function mint(address to) external override onlyRole(MINTER_ROLE) {
        if (to == address(0)) {
            revert ShareXMomentumBadgeZeroAddress();
        }

        uint256 tokenId = ++_currentTokenId;
        _mint(to, tokenId);

        emit ShareXMomentumBadgeMinted(to, tokenId);
    }

    /// @notice Mint badges to multiple recipients
    /// @param recipients Array of recipient addresses
    function batchMint(address[] calldata recipients) external override onlyRole(MINTER_ROLE) {
        uint256 length = recipients.length;
        if (length == 0) {
            revert ShareXMomentumBadgeInvalidArrayLength();
        }

        for (uint256 i; i < length;) {
            address recipient = recipients[i];
            if (recipient == address(0)) {
                revert ShareXMomentumBadgeZeroAddress();
            }

            uint256 tokenId = ++_currentTokenId;
            _mint(recipient, tokenId);

            unchecked {
                ++i;
            }
        }

        emit ShareXMomentumBadgeBatchMinted(recipients);
    }

    /// @notice Burn a badge
    /// @param tokenId Token ID to burn
    function burn(uint256 tokenId) external override {
        if (!_exists(tokenId)) {
            revert ShareXMomentumBadgeTokenNotExists(tokenId);
        }

        address owner = ownerOf(tokenId);
        if (
            msg.sender != owner && !hasRole(BURNER_ROLE, msg.sender)
                && !isApprovedForAll(owner, msg.sender) && getApproved(tokenId) != msg.sender
        ) {
            revert ShareXMomentumBadgeUnauthorizedBurn(msg.sender, tokenId);
        }

        _burn(tokenId);
        emit ShareXMomentumBadgeBurned(tokenId);
    }

    /// @notice Burn multiple badges
    /// @param tokenIds Array of token IDs to burn
    function batchBurn(uint256[] calldata tokenIds) external override {
        uint256 length = tokenIds.length;
        if (length == 0) {
            revert ShareXMomentumBadgeInvalidArrayLength();
        }

        for (uint256 i; i < length;) {
            uint256 tokenId = tokenIds[i];

            if (!_exists(tokenId)) {
                revert ShareXMomentumBadgeTokenNotExists(tokenId);
            }

            address owner = ownerOf(tokenId);
            if (
                msg.sender != owner && !hasRole(BURNER_ROLE, msg.sender)
                    && !isApprovedForAll(owner, msg.sender) && getApproved(tokenId) != msg.sender
            ) {
                revert ShareXMomentumBadgeUnauthorizedBurn(msg.sender, tokenId);
            }

            _burn(tokenId);

            unchecked {
                ++i;
            }
        }

        emit ShareXMomentumBadgeBatchBurned(tokenIds);
    }

    /// @notice Get the metadata URI for a token
    /// @param tokenId Token ID
    /// @return The metadata URI
    function tokenURI(uint256 tokenId)
        public
        view
        virtual
        override(ERC721, IShareXMomentumBadge)
        returns (string memory)
    {
        if (!_exists(tokenId)) {
            revert ShareXMomentumBadgeTokenNotExists(tokenId);
        }
        return _TOKEN_URI;
    }

    /// @notice Get the total supply of badges
    /// @return The total number of badges minted
    function totalSupply()
        public
        view
        override(ERC721Enumerable, IShareXMomentumBadge)
        returns (uint256)
    {
        return super.totalSupply();
    }

    /// @notice Check if the contract supports an interface
    /// @param interfaceId Interface identifier
    /// @return True if the interface is supported
    function supportsInterface(bytes4 interfaceId)
        public
        view
        override(ERC721Enumerable, AccessControl, IERC165)
        returns (bool)
    {
        return super.supportsInterface(interfaceId);
    }

    /// @notice Internal function to check if a token exists
    /// @param tokenId Token ID to check
    /// @return True if the token exists
    function _exists(uint256 tokenId) internal view returns (bool) {
        return tokenId > 0 && tokenId <= _currentTokenId && _ownerOf(tokenId) != address(0);
    }
}
