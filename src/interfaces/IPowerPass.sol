// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";

/**
 * @title PowerPass Interface
 * @author ShareX Team
 * @dev ERC721 interface for ShareX ecosystem access NFTs with whitelist-based sales rounds
 *
 * PowerPass serves as the premium access token for the ShareX ecosystem, providing
 * holders with exclusive privileges and early access to ecosystem features.
 * The contract implements sophisticated time-based sales rounds with whitelist eligibility
 * determined by ShareX Keys Series staking activity.
 *
 * Key Features:
 * - Time-based sales rounds (Priority and General) with UTC+8 scheduling
 * - Snapshot-based whitelist eligibility tied to ShareX Keys Series staking
 * - Gas-optimized operations using RareSkills patterns
 * - Upgradeable proxy pattern for future enhancements
 * - Batch operations for efficient multi-user management
 * - Off-chain whitelist ingestion; no on-chain staking dependency
 *
 * Sales Round Structure:
 * - Priority Round: MAGNA/NOVA stakers get exclusive access (+5 per token, max 10 NFTs)
 * - General Round: All stakers get access (+2 per ESSENTIA, +5 per MAGNA/NOVA, max 10 NFTs)
 * - Admin-configurable timestamps and pricing
 * - Snapshot-based allocation should be computed off-chain and ingested via whitelist
 *
 * Security Considerations:
 * - All administrative functions require DEFAULT_ADMIN_ROLE
 * - Whitelist allocations are snapshot-based and immutable once set
 * - Time-based validations prevent early/late minting
 * - Payment validation ensures correct pricing
 * - Reentrancy protection on all state-changing functions
 *
 * Usage Example:
 * ```solidity
 * // User checks their status during sales rounds
 * MintStatus memory status = powerPass.getMintStatus(user);
 * // status.priorityRemaining, status.generalRemaining, status.standardPrice
 *
 * // User mints during active sales round
 * powerPass.mint(amount, discountCode);
 * ```
 */
interface IPowerPass is IERC721 {
    /**
     * @notice Sales configuration for time-based rounds
     * @dev Contains UTC+8 timestamps and pricing for both sales rounds
     * @param priorityStartTime Priority round start timestamp (UTC+8)
     * @param priorityEndTime Priority round end timestamp (UTC+8)
     * @param generalStartTime General round start timestamp (UTC+8)
     * @param generalEndTime General round end timestamp (UTC+8)
     * @param standardPrice Price per NFT in payment token smallest units
     * @param discountCodeDiscount Discount amount per NFT when applying a valid code
     */
    struct SalesConfig {
        uint128 priorityStartTime;
        uint128 priorityEndTime;
        uint128 generalStartTime;
        uint128 generalEndTime;
        uint128 standardPrice;
        uint128 discountCodeDiscount;
    }

    /**
     * @notice Whitelist allocation and minting information for a user
     * @dev Gas-optimized struct packing for efficient storage
     * @param priorityAllocation Total NFTs allocated for priority round
     * @param generalAllocation Total NFTs allocated for general round
     * @param priorityMinted Already minted in priority round
     * @param generalMinted Already minted in general round
     * @param novaDiscountAllocation Allocation eligible for Nova 80% pricing
     * @param novaDiscountMinted NFTs already purchased with Nova discount
     */
    struct WhitelistInfo {
        uint64 priorityAllocation;
        uint64 generalAllocation;
        uint64 priorityMinted;
        uint64 generalMinted;
        uint64 novaDiscountAllocation;
        uint64 novaDiscountMinted;
    }

    struct CustodialWhitelistInfo {
        uint64 allocation;
        uint64 minted;
    }

    /**
     * @notice Current mint status for user queries
     * @dev View-optimized struct for frontend integration
     * @param priorityRemaining Remaining priority round allocation
     * @param generalRemaining Remaining general round allocation (total cap)
     * @param novaDiscountRemaining Remaining Nova discount allocation
     * @param standardPrice Standard price based on active round
     * @param novaDiscountPrice Discounted price for Nova addresses when discount allocation remains
     * @param discountCodeDiscount Discount amount applied per NFT when redeeming a code
     * @param isPriorityActive Whether priority round is currently active
     * @param isGeneralActive Whether general round is currently active
     * @param hasNovaDiscount Whether user has remaining Nova discount allocation
     */
    struct MintStatus {
        uint256 priorityRemaining;
        uint256 generalRemaining;
        uint256 novaDiscountRemaining;
        uint256 standardPrice;
        uint256 novaDiscountPrice;
        uint256 discountCodeDiscount;
        bool isPriorityActive;
        bool isGeneralActive;
        bool hasNovaDiscount;
    }

    /**
     * @notice Round information for queries
     * @param roundId Current round ID
     * @param supplyLimit Max NFTs for this round (0 = unlimited)
     * @param mintedCount NFTs minted in this round
     * @param remaining NFTs remaining in this round
     */
    struct RoundInfo {
        uint64 roundId;
        uint256 supplyLimit;
        uint256 mintedCount;
        uint256 remaining;
    }

    /**
     * @notice Start a new sales round with configuration and supply limit
     * @dev Admin function to create a new round; increments roundId automatically
     * @param config Sales configuration including timestamps and pricing
     * @param supplyLimit Maximum NFTs for this round (0 = no limit, still capped by MAX_SUPPLY)
     *
     * Requirements:
     * - Caller must have DEFAULT_ADMIN_ROLE
     * - Priority round must end before or when general round starts
     * - All timestamps must be future timestamps (> block.timestamp)
     * - Standard price must be greater than 0
     *
     * Emits: PowerPassNewRoundStarted event
     */
    function startNewRound(SalesConfig calldata config, uint256 supplyLimit) external;

    /**
     * @notice Mint PowerPass NFTs during active sales rounds
     * @dev Gas-optimized minting with comprehensive validation
     * @param amount Number of NFTs to mint
     * @param discountCode Optional discount code string; ignored when empty or Nova discount
     * applies
     *
     * Validation includes:
     * - Active sales round verification (priority or general)
     * - Whitelist allocation and remaining balance checks
     * - Payment in ERC20 payment token (e.g., USDT) equals applicable discounted price * amount
     * - Maximum supply limit enforcement
     *
     * Requirements:
     * - Active sales round (priority or general) must be ongoing
     * - Amount must not exceed remaining allocation for current round
     * - Payment must be provided via ERC20 approve + transferFrom
     * - User must have whitelist allocation for current round
     *
     * Emits: PowerPassBatchMinted event
     */
    function mint(uint256 amount, string calldata discountCode) external payable;

    /**
     * @notice Batch set whitelist allocations for multiple users
     * @dev Admin function for efficient whitelist management. Preserves already minted counts
     *      and clamps new allocations to be >= minted so far for each round.
     * @param accounts Array of addresses to set allocations for
     * @param priorityAmounts Array of priority allocations corresponding to accounts
     * @param generalAmounts Array of total (priority + general) allocations corresponding to
     * accounts
     *
     * Requirements:
     * - Caller must have DEFAULT_ADMIN_ROLE
     * - All arrays must have equal length
     * - No account can be zero address
     * - Never reduces effective allocation below already minted amounts
     * - Gas-optimized with unchecked arithmetic for large batches
     *
     * Emits: PowerPassBatchWhitelistSet event
     */
    function batchSetWhitelists(
        address[] calldata accounts,
        uint256[] calldata priorityAmounts,
        uint256[] calldata generalAmounts
    ) external;

    /**
     * @notice Batch set Nova discount allocations for multiple users
     * @dev Admin function to configure 80% pricing eligibility per address
     * @param accounts Array of addresses to configure
     * @param discountAllocations Array of discount allocations corresponding to accounts
     */
    function batchSetNovaDiscounts(
        address[] calldata accounts,
        uint256[] calldata discountAllocations
    ) external;

    /**
     * @notice Batch set custodial mint allocations for ShareX wallet users
     * @dev Separate whitelist for web2 custodial flow; amounts represent direct mint allowance
     * @param accounts Custodial wallet addresses (ShareX wallet addresses or end-user custodial
     * addrs)
     * @param allocations Total NFTs each address may receive via custodial mint
     */
    function batchSetCustodialWhitelists(
        address[] calldata accounts,
        uint256[] calldata allocations
    ) external;

    /**
     * @notice Set the base URI for token metadata
     * @dev Admin function to configure NFT metadata URIs
     * @param baseURI The new base URI for all tokens
     *
     * Requirements:
     * - Caller must have DEFAULT_ADMIN_ROLE
     * - BaseURI should point to valid metadata endpoint
     *
     * Emits: PowerPassBaseURIUpdated event
     */
    function setBaseURI(string calldata baseURI) external;

    /**
     * @notice Withdraw payment tokens to admin
     * @dev Admin function to withdraw accumulated ERC20 (USDT) from sales
     *
     * Requirements:
     * - Caller must have DEFAULT_ADMIN_ROLE
     * - Contract must have token balance > 0
     *
     * Emits: PowerPassFundsWithdrawn event
     */
    function withdrawFunds() external;

    /**
     * @notice Set ERC20 payment token address (e.g., USDT on BSC)
     * @dev Admin function; price is interpreted in this token's decimals
     * @param token ERC20 token address used for payments
     */
    function setPaymentToken(address token) external;

    /**
     * @notice Set global discount amount applied when using a valid code
     * @param discountAmount Amount deducted per NFT when discount code is used
     */
    function setDiscountCodeDiscount(uint256 discountAmount) external;

    /**
     * @notice Register discount code hashes that can be redeemed on-chain
     * @param codeHashes Array of keccak256 hashes of discount codes
     */
    function addDiscountCodes(bytes32[] calldata codeHashes) external;

    /**
     * @notice Remove discount code hashes
     * @param codeHashes Array of keccak256 hashes of discount codes to remove
     */
    function removeDiscountCodes(bytes32[] calldata codeHashes) external;

    /**
     * @notice Burn a PowerPass NFT token
     * @dev Allows token owner or approved operator to burn tokens
     * @param tokenId The ID of the token to burn
     *
     * Requirements:
     * - Token must exist
     * - Caller must be token owner or approved operator
     * - Updates total supply counter
     *
     * Emits: PowerPassBurned event
     */
    function burn(uint256 tokenId) external;

    /**
     * @notice Set token URI for a specific PowerPass NFT
     * @dev Admin function to update metadata URI for individual tokens
     * @param tokenId The ID of the token to update
     * @param newTokenURI The new URI for the token metadata
     *
     * Requirements:
     * - Caller must have DEFAULT_ADMIN_ROLE
     * - Token must exist
     * - URI should point to valid metadata
     *
     * Emits: URI update through OpenZeppelin's ERC721URIStorage
     */
    function setTokenURI(uint256 tokenId, string calldata newTokenURI) external;

    /**
     * @notice Get current mint status for a user
     * @dev View function providing complete minting information and round status
     * @param account The address to query mint status for
     * @return status Complete mint status including allocations, current price, and round status
     *
     * The MintStatus contains:
     * - priorityRemaining: NFTs remaining in priority allocation
     * - generalRemaining: NFTs remaining in general allocation
     * - standardPrice: Current standard price per NFT based on active round
     * - isPriorityActive: Whether priority round is currently active
     * - isGeneralActive: Whether general round is currently active
     */
    function getMintStatus(address account) external view returns (MintStatus memory status);

    /**
     * @notice Get whitelist allocations for an account
     * @dev View function for checking total allocations across both rounds
     * @param account The address to query allocations for
     * @return info Complete whitelist information including allocations and minted amounts
     *
     * The WhitelistInfo contains:
     * - priorityAllocation: Total NFTs allocated for priority round
     * - generalAllocation: Total NFTs allocated for general round
     * - priorityMinted: Already minted in priority round
     * - generalMinted: Already minted in general round
     */
    function getWhitelistInfo(address account) external view returns (WhitelistInfo memory info);

    /**
     * @notice Get custodial whitelist allocation info for a ShareX wallet address
     */
    function getCustodialWhitelistInfo(address account)
        external
        view
        returns (CustodialWhitelistInfo memory info);

    /**
     * @notice Get current sales configuration (from current round)
     * @dev View function for checking sales round parameters and pricing
     * @return config Complete sales configuration including timestamps and pricing
     *
     * The SalesConfig contains:
     * - priorityStartTime: Priority round start timestamp (UTC+8)
     * - priorityEndTime: Priority round end timestamp (UTC+8)
     * - generalStartTime: General round start timestamp (UTC+8)
     * - generalEndTime: General round end timestamp (UTC+8)
     * - standardPrice: Price per NFT in wei
     */
    function getSalesConfig() external view returns (SalesConfig memory config);

    /**
     * @notice Get current round ID
     * @return roundId Current active round ID (0 = no round started)
     */
    function getCurrentRoundId() external view returns (uint64 roundId);

    /**
     * @notice Get current round information including supply limit and minted count
     * @return info RoundInfo struct with roundId, supplyLimit, mintedCount, remaining
     */
    function getCurrentRoundInfo() external view returns (RoundInfo memory info);

    /**
     * @notice Get configuration for a specific round
     * @param roundId Round ID to query
     * @return config Sales configuration for the round
     * @return supplyLimit Maximum NFTs for the round
     * @return mintedCount NFTs already minted in the round
     */
    function getRoundConfig(uint64 roundId)
        external
        view
        returns (SalesConfig memory config, uint256 supplyLimit, uint256 mintedCount);

    /**
     * @notice Get whitelist info for a user in a specific round
     * @param roundId Round ID to query
     * @param account User address to query
     * @return info WhitelistInfo for the user in the specified round
     */
    function getWhitelistInfoForRound(uint64 roundId, address account)
        external
        view
        returns (WhitelistInfo memory info);

    /**
     * @notice Get total supply of minted PowerPass NFTs
     * @dev View function for supply tracking and analytics
     * @return totalSupply Current total supply of minted NFTs
     */
    function totalSupply() external view returns (uint256 totalSupply);

    /**
     * @notice Get maximum supply limit for PowerPass NFTs
     * @dev View function for supply cap information
     * @return maxSupply Maximum number of NFTs that can ever be minted
     */
    function maxSupply() external view returns (uint256 maxSupply);

    /**
     */

    /**
     * @notice Get ERC20 payment token address
     */
    function paymentToken() external view returns (address token);

    /**
     * @notice Check if discount code hash is currently active
     * @param codeHash keccak256 hash of the off-chain discount code
     */
    function isDiscountCodeValid(bytes32 codeHash) external view returns (bool isValid);

    /**
     * @notice Get the usage count for a specific discount code
     * @dev Only counts usage when discount code is actually applied (excludes Nova discount cases)
     * @param codeHash keccak256 hash of the discount code
     * @return usageCount Number of NFTs minted using this discount code
     */
    function getDiscountCodeUsageCount(bytes32 codeHash) external view returns (uint256 usageCount);

    /**
     * @notice Set the next token ID counter
     * @dev Admin function to adjust token ID, typically to start from 1 instead of 0
     * @param newTokenId The next token ID to be minted (must be >= current)
     *
     * Requirements:
     * - Caller must have DEFAULT_ADMIN_ROLE
     * - newTokenId must be >= current token ID counter
     */
    function setCurrentTokenId(uint256 newTokenId) external;

    /**
     * @notice Get the current token ID counter
     * @return The next token ID that will be minted
     */
    function currentTokenId() external view returns (uint256);
}
