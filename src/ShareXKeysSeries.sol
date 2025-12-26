// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {AccessControl} from "@openzeppelin/contracts/access/AccessControl.sol";
import {ERC1155} from "@openzeppelin/contracts/token/ERC1155/ERC1155.sol";
import {ERC1155Supply} from "@openzeppelin/contracts/token/ERC1155/extensions/ERC1155Supply.sol";
import {IERC165} from "@openzeppelin/contracts/utils/introspection/IERC165.sol";

import {IShareXKeysSeries} from "./interfaces/IShareXKeysSeries.sol";
import {
    ShareXKeysExceedsAllocation,
    ShareXKeysInvalidAmount,
    ShareXKeysInvalidArrayLength,
    ShareXKeysInvalidTokenId,
    ShareXKeysNoTokensToMint,
    ShareXKeysNoWhitelistAllocation,
    ShareXKeysZeroAddress
} from "./libraries/Errors.sol";
import {
    ShareXKeysBatchMinted,
    ShareXKeysBatchWhitelistsSet,
    ShareXKeysInitialized,
    ShareXKeysMinted,
    ShareXKeysWhitelistsSet
} from "./libraries/Events.sol";

contract ShareXKeysSeries is ERC1155Supply, AccessControl, IShareXKeysSeries {
    uint256 public constant ESSENTIA = 0;
    uint256 public constant MAGNA = 1;
    uint256 public constant NOVA = 2;

    mapping(address account => mapping(uint256 tokenId => uint256 amount)) private _whitelists;
    mapping(address account => mapping(uint256 tokenId => uint256 amount)) private _minted;
    mapping(uint256 tokenId => string tokenURI) private _tokenURIs;

    constructor(string memory baseURI) ERC1155(baseURI) {
        _grantRole(DEFAULT_ADMIN_ROLE, msg.sender);

        emit ShareXKeysInitialized(msg.sender, block.timestamp);
    }

    function uri(uint256 tokenId) public view virtual override returns (string memory) {
        if (bytes(_tokenURIs[tokenId]).length > 0) {
            return _tokenURIs[tokenId];
        }
        return super.uri(tokenId);
    }

    function setTokenURI(uint256 tokenId, string calldata tokenURI)
        external
        onlyRole(DEFAULT_ADMIN_ROLE)
    {
        if (tokenId > NOVA) revert ShareXKeysInvalidTokenId(tokenId);
        _tokenURIs[tokenId] = tokenURI;
        emit URI(tokenURI, tokenId);
    }

    function setWhitelists(
        address account,
        uint256 essentiaAmount,
        uint256 magnaAmount,
        uint256 novaAmount
    ) external override onlyRole(DEFAULT_ADMIN_ROLE) {
        if (account == address(0)) {
            revert ShareXKeysZeroAddress();
        }

        _whitelists[account][ESSENTIA] = essentiaAmount;
        _whitelists[account][MAGNA] = magnaAmount;
        _whitelists[account][NOVA] = novaAmount;

        emit ShareXKeysWhitelistsSet(account, essentiaAmount, magnaAmount, novaAmount);
    }

    function batchSetWhitelists(
        address[] calldata accounts,
        uint256[] calldata essentiaAmounts,
        uint256[] calldata magnaAmounts,
        uint256[] calldata novaAmounts
    ) external override onlyRole(DEFAULT_ADMIN_ROLE) {
        uint256 length = accounts.length;
        if (
            length != essentiaAmounts.length || length != magnaAmounts.length
                || length != novaAmounts.length
        ) {
            revert ShareXKeysInvalidArrayLength();
        }

        for (uint256 i; i < length;) {
            address account = accounts[i];
            if (account == address(0)) {
                revert ShareXKeysZeroAddress();
            }

            _whitelists[account][ESSENTIA] = essentiaAmounts[i];
            _whitelists[account][MAGNA] = magnaAmounts[i];
            _whitelists[account][NOVA] = novaAmounts[i];

            unchecked {
                ++i;
            }
        }

        emit ShareXKeysBatchWhitelistsSet(accounts, essentiaAmounts, magnaAmounts, novaAmounts);
    }

    function mint(uint256 tokenId, uint256 amount) external override {
        _validateMintParameters(msg.sender, tokenId, amount);

        uint256 whitelisted = _whitelists[msg.sender][tokenId];
        if (whitelisted == 0) {
            revert ShareXKeysNoWhitelistAllocation(msg.sender, tokenId);
        }

        uint256 alreadyMinted = _minted[msg.sender][tokenId];

        // Use unchecked arithmetic where overflow is impossible
        unchecked {
            uint256 remaining = whitelisted - alreadyMinted; // Safe: whitelisted >= alreadyMinted
            // (validated by whitelist system)
            if (amount > remaining) {
                revert ShareXKeysExceedsAllocation(msg.sender, tokenId, amount, remaining);
            }

            _minted[msg.sender][tokenId] = alreadyMinted + amount; // Safe: amount <= remaining <=
            // whitelisted
        }

        _mint(msg.sender, tokenId, amount, "");
        emit ShareXKeysMinted(msg.sender, tokenId, amount);
    }

    function mintAll() external override {
        uint256[] memory tokenIds = new uint256[](3);
        uint256[] memory amounts = new uint256[](3);
        uint256 batchSize = 0;

        // Collect tokens with remaining allocation using optimized loop
        unchecked {
            for (uint256 i = 0; i < 3; ++i) {
                uint256 whitelisted = _whitelists[msg.sender][i];
                uint256 minted = _minted[msg.sender][i];
                uint256 remaining = whitelisted > minted ? whitelisted - minted : 0;

                if (remaining > 0) {
                    tokenIds[batchSize] = i;
                    amounts[batchSize] = remaining;
                    ++batchSize;
                }
            }
        }

        if (batchSize == 0) {
            revert ShareXKeysNoTokensToMint(msg.sender);
        }

        // Resize arrays and update minted amounts with optimized loop
        uint256[] memory finalTokenIds = new uint256[](batchSize);
        uint256[] memory finalAmounts = new uint256[](batchSize);

        unchecked {
            for (uint256 i = 0; i < batchSize; ++i) {
                finalTokenIds[i] = tokenIds[i];
                finalAmounts[i] = amounts[i];
                _minted[msg.sender][tokenIds[i]] += amounts[i]; // Safe: amounts[i] is remaining
                // allocation
            }
        }

        _mintBatch(msg.sender, finalTokenIds, finalAmounts, "");
        emit ShareXKeysBatchMinted(msg.sender, finalTokenIds, finalAmounts);
    }

    function getMintStatus(address account)
        external
        view
        override
        returns (MintStatus memory essentia, MintStatus memory magna, MintStatus memory nova)
    {
        essentia = _getMintStatusForToken(account, ESSENTIA);
        magna = _getMintStatusForToken(account, MAGNA);
        nova = _getMintStatusForToken(account, NOVA);
    }

    function getWhitelisted(address account)
        external
        view
        override
        returns (uint256 essentiaAmount, uint256 magnaAmount, uint256 novaAmount)
    {
        return (
            _whitelists[account][ESSENTIA], _whitelists[account][MAGNA], _whitelists[account][NOVA]
        );
    }

    function supportsInterface(bytes4 interfaceId)
        public
        view
        override(ERC1155, AccessControl, IERC165)
        returns (bool)
    {
        return super.supportsInterface(interfaceId);
    }

    function _validateMintParameters(address to, uint256 tokenId, uint256 amount) internal pure {
        if (to == address(0)) {
            revert ShareXKeysZeroAddress();
        }
        if (tokenId > NOVA) {
            revert ShareXKeysInvalidTokenId(tokenId);
        }
        if (amount == 0) {
            revert ShareXKeysInvalidAmount();
        }
    }

    function _getMintStatusForToken(address account, uint256 tokenId)
        private
        view
        returns (MintStatus memory status)
    {
        uint256 whitelisted = _whitelists[account][tokenId];
        uint256 minted = _minted[account][tokenId];
        uint256 remaining = whitelisted > minted ? whitelisted - minted : 0;

        return MintStatus({whitelisted: whitelisted, minted: minted, remaining: remaining});
    }
}
