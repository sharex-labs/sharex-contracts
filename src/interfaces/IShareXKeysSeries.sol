// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {IERC1155} from "@openzeppelin/contracts/token/ERC1155/IERC1155.sol";

/**
 * @title ShareX Keys Series Interface
 * @author ShareX Team
 * @dev ERC1155 interface for ShareX ecosystem NFT collection with whitelist-based minting
 *
 * The ShareX Keys Series consists of three token types representing different access levels:
 * - ESSENTIA (ID: 0): Essential access keys for basic functionality
 * - MAGNA (ID: 1): Enhanced access keys with additional privileges
 * - NOVA (ID: 2): Premium access keys with full ecosystem access
 *
 * Key Features:
 * - Whitelist-based minting with allocation limits per user
 * - Batch operations for efficient gas usage across multiple accounts
 * - Comprehensive mint status tracking for transparency
 * - Role-based access control for administrative functions
 * - Gas-optimized operations using RareSkills patterns
 *
 * Security Considerations:
 * - All administrative functions require DEFAULT_ADMIN_ROLE
 * - Whitelist allocations are immutable once set (must be reset to change)
 * - Mint amounts are validated against remaining allocations
 * - Zero address checks prevent accidental burns
 *
 * Usage Example:
 * ```solidity
 * // Set whitelist allocation for a user
 * keysSeries.setWhitelists(user, 5, 3, 1); // 5 ESSENTIA, 3 MAGNA, 1 NOVA
 *
 * // User mints their allocation
 * keysSeries.mint(0, 2); // Mint 2 ESSENTIA tokens
 * keysSeries.mintAll();   // Mint all remaining tokens
 *
 * // Check status
 * (MintStatus memory essentia,,) = keysSeries.getMintStatus(user);
 * // essentia.remaining == 3
 * ```
 */
interface IShareXKeysSeries is IERC1155 {
    /**
     * @notice Mint status information for a specific token type
     * @dev Contains allocation and minting statistics for transparency
     * @param whitelisted Total tokens allocated to the account
     * @param minted Total tokens already minted by the account
     * @param remaining Tokens remaining to be minted (whitelisted - minted)
     */
    struct MintStatus {
        uint256 whitelisted;
        uint256 minted;
        uint256 remaining;
    }

    /**
     * @notice Set whitelist allocation for a single account across all token types
     * @dev Only callable by DEFAULT_ADMIN_ROLE. Overwrites existing allocations.
     * @param account The address to set allocations for
     * @param essentiaAmount Number of ESSENTIA tokens to allocate
     * @param magnaAmount Number of MAGNA tokens to allocate
     * @param novaAmount Number of NOVA tokens to allocate
     *
     * Requirements:
     * - Caller must have DEFAULT_ADMIN_ROLE
     * - Account cannot be zero address
     *
     * Emits: ShareXKeysWhitelistsSet event
     */
    function setWhitelists(
        address account,
        uint256 essentiaAmount,
        uint256 magnaAmount,
        uint256 novaAmount
    ) external;

    /**
     * @notice Set whitelist allocations for multiple accounts in a single transaction
     * @dev Batch operation for gas efficiency. Only callable by DEFAULT_ADMIN_ROLE.
     * @param accounts Array of addresses to set allocations for
     * @param essentiaAmounts Array of ESSENTIA allocations corresponding to accounts
     * @param magnaAmounts Array of MAGNA allocations corresponding to accounts
     * @param novaAmounts Array of NOVA allocations corresponding to accounts
     *
     * Requirements:
     * - Caller must have DEFAULT_ADMIN_ROLE
     * - All arrays must have equal length
     * - No account can be zero address
     * - Gas-optimized with unchecked arithmetic for large batches
     *
     * Emits: ShareXKeysBatchWhitelistsSet event
     */
    function batchSetWhitelists(
        address[] calldata accounts,
        uint256[] calldata essentiaAmounts,
        uint256[] calldata magnaAmounts,
        uint256[] calldata novaAmounts
    ) external;

    /**
     * @notice Mint a specific amount of a specific token type
     * @dev Gas-optimized minting with allocation validation
     * @param tokenId The token type to mint (0=ESSENTIA, 1=MAGNA, 2=NOVA)
     * @param amount Number of tokens to mint
     *
     * Requirements:
     * - tokenId must be valid (0, 1, or 2)
     * - amount must be greater than 0
     * - Caller must have sufficient whitelist allocation
     * - amount must not exceed remaining allocation
     *
     * Emits: ShareXKeysMinted event
     */
    function mint(uint256 tokenId, uint256 amount) external;

    /**
     * @notice Mint all remaining tokens across all types for the caller
     * @dev Batch mint operation that mints the complete remaining allocation
     *
     * Gas-optimized batch minting that:
     * - Automatically detects which tokens have remaining allocation
     * - Mints only tokens with remaining > 0
     * - Uses efficient batch operations for multiple token types
     *
     * Requirements:
     * - Caller must have at least one token with remaining allocation > 0
     *
     * Emits: ShareXKeysBatchMinted event
     */
    function mintAll() external;

    /**
     * @notice Get detailed minting status for an account across all token types
     * @dev View function that returns comprehensive allocation and minting statistics
     * @param account The address to query status for
     * @return essentia Mint status for ESSENTIA tokens (ID: 0)
     * @return magna Mint status for MAGNA tokens (ID: 1)
     * @return nova Mint status for NOVA tokens (ID: 2)
     *
     * Each MintStatus contains:
     * - whitelisted: Total allocation for this token type
     * - minted: Already minted amount for this token type
     * - remaining: Available to mint (whitelisted - minted)
     */
    function getMintStatus(address account)
        external
        view
        returns (MintStatus memory essentia, MintStatus memory magna, MintStatus memory nova);

    /**
     * @notice Get whitelist allocations for an account across all token types
     * @dev View function for checking total allocations without minting statistics
     * @param account The address to query allocations for
     * @return essentiaAmount Total ESSENTIA tokens allocated
     * @return magnaAmount Total MAGNA tokens allocated
     * @return novaAmount Total NOVA tokens allocated
     *
     * Note: This returns total allocations, not remaining amounts.
     * Use getMintStatus() for remaining allocation information.
     */
    function getWhitelisted(address account)
        external
        view
        returns (uint256 essentiaAmount, uint256 magnaAmount, uint256 novaAmount);

    /**
     * @notice Set the URI for a specific token type
     * @dev Only callable by DEFAULT_ADMIN_ROLE. Updates token metadata URI.
     * @param tokenId The token type to set URI for (0=ESSENTIA, 1=MAGNA, 2=NOVA)
     * @param tokenURI The new URI string for the token
     *
     * Requirements:
     * - Caller must have DEFAULT_ADMIN_ROLE
     * - tokenId must be valid (0, 1, or 2)
     *
     * Emits: URI event from ERC1155 standard
     */
    function setTokenURI(uint256 tokenId, string calldata tokenURI) external;
}
