// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/**
 * @title IPowerPassStaking
 * @author ShareX Team
 * @notice Interface for PowerPassStaking contract with claim request/approval workflow
 * @dev Supports staking PowerPass NFTs and claiming rewards through admin approval process
 */
interface IPowerPassStaking {
    // ============ Enums ============

    /**
     * @notice Claim request status
     * @dev Only Pending and Approved are stored on-chain; Rejected and Claimed are deleted
     */
    enum ClaimRequestStatus {
        Pending, // Awaiting admin approval
        Approved // Approved, waiting for user to claim
    }

    // ============ Structs ============

    /**
     * @notice Order information from powerbank device
     * @dev amount can be negative for corrections (e.g., -50 to correct a 100 → 50 error)
     */
    struct OrderInfo {
        bytes32 orderId;
        bytes32 powernowDeviceId;
        uint64 startTimestamp;
        uint64 endTimestamp;
        int128 amount; // Signed to support corrections (negative values)
    }

    /**
     * @notice NFT staking information
     */
    struct StakingInfo {
        address owner;
        uint64 stakedAt;
        uint128 totalRewards; // Cumulative rewards (never resets, historical record)
        uint128 rewardsAtStake; // Snapshot when current owner staked (for calculating earned)
        bool isStaked;
    }

    /**
     * @notice Claim request details
     */
    struct ClaimRequest {
        uint256 requestId;
        address user;
        uint128 amount;
        uint64 requestTime;
        ClaimRequestStatus status;
    }

    /**
     * @notice User's claim tracking info
     */
    struct UserClaimInfo {
        uint128 totalEarned; // Total rewards earned (includes settled from unstaked NFTs)
        uint128 claimed; // Total claimed amount (historical)
        uint128 pendingApproval; // Current pending approval amount
        uint128 approved; // Current approved but not yet claimed amount
    }

    /**
     * @notice User's comprehensive rewards summary for UI display
     */
    struct UserRewardsSummary {
        uint256 totalRewards; // Sum of all NFT rewards
        uint256 claimable; // Available to request (totalRewards - claimed - pending - approved)
        uint256 pendingApproval; // Waiting for admin approval
        uint256 approved; // Approved, ready to claim
        uint256 claimed; // Already claimed
    }

    // ============ User Functions ============

    /**
     * @notice Stake a single PowerPass NFT
     * @param tokenId NFT token ID to stake
     */
    function stake(uint256 tokenId) external;

    /**
     * @notice Stake multiple PowerPass NFTs
     * @param tokenIds Array of NFT token IDs to stake
     */
    function stakeBatch(uint256[] calldata tokenIds) external;

    /**
     * @notice Unstake a single PowerPass NFT
     * @param tokenId NFT token ID to unstake
     */
    function unstake(uint256 tokenId) external;

    /**
     * @notice Unstake multiple PowerPass NFTs
     * @param tokenIds Array of NFT token IDs to unstake
     */
    function unstakeBatch(uint256[] calldata tokenIds) external;

    /**
     * @notice Request to claim rewards
     * @param amount Amount to claim (must be <= claimable amount)
     * @return requestId The ID of the created claim request
     */
    function requestClaim(uint256 amount) external returns (uint256 requestId);

    /**
     * @notice Claim rewards for an approved request
     * @param requestId The request ID to claim
     */
    function claimRewards(uint256 requestId) external;

    /**
     * @notice Claim all approved rewards
     */
    function claimAllApprovedRewards() external;

    // ============ Admin Functions ============

    /**
     * @notice Approve a claim request
     * @param requestId The request ID to approve
     */
    function approveClaim(uint256 requestId) external;

    /**
     * @notice Reject a claim request
     * @param requestId The request ID to reject
     */
    function rejectClaim(uint256 requestId) external;

    /**
     * @notice Batch approve claim requests
     * @param requestIds Array of request IDs to approve
     */
    function batchApproveClaims(uint256[] calldata requestIds) external;

    /**
     * @notice Batch reject claim requests
     * @param requestIds Array of request IDs to reject
     */
    function batchRejectClaims(uint256[] calldata requestIds) external;

    /**
     * @notice Upload order information by NFT token ID
     * @param tokenIds Array of NFT token IDs
     * @param orders Array of order arrays per token
     */
    function uploadOrders(uint256[] calldata tokenIds, OrderInfo[][] calldata orders) external;

    /**
     * @notice Set reward percentage in basis points
     * @param rewardBps New reward percentage (e.g. 2500 = 25%)
     */
    function setRewardPercentage(uint256 rewardBps) external;

    /**
     * @notice Set payment token for rewards
     * @param token New payment token address
     */
    function setPaymentToken(address token) external;

    /**
     * @notice Withdraw excess reward tokens
     * @param amount Amount to withdraw
     */
    function withdrawExcessRewards(uint256 amount) external;

    /**
     * @notice Emergency withdraw NFT to specified address
     * @param tokenId NFT token ID to withdraw
     * @param to Recipient address
     */
    function emergencyWithdrawNFT(uint256 tokenId, address to) external;

    // ============ View Functions ============

    /**
     * @notice Get staking information for an NFT
     * @param tokenId NFT token ID
     */
    function getStakingInfo(uint256 tokenId) external view returns (StakingInfo memory);

    /**
     * @notice Get user's total rewards across all their NFTs
     * @param user User address
     */
    function getUserTotalRewards(address user) external view returns (uint256);

    /**
     * @notice Get user's claimable amount (available to request)
     * @param user User address
     */
    function getClaimableAmount(address user) external view returns (uint256);

    /**
     * @notice Get comprehensive rewards summary for a user
     * @param user User address
     */
    function getUserRewardsSummary(address user) external view returns (UserRewardsSummary memory);

    /**
     * @notice Get user's claim tracking info
     * @param user User address
     */
    function getUserClaimInfo(address user) external view returns (UserClaimInfo memory);

    /**
     * @notice Get user's active claim requests (Pending + Approved)
     * @param user User address
     */
    function getUserActiveRequests(address user) external view returns (ClaimRequest[] memory);

    /**
     * @notice Get a specific claim request
     * @param requestId Request ID
     */
    function getClaimRequest(uint256 requestId) external view returns (ClaimRequest memory);

    /**
     * @notice Get all pending claim requests (for admin)
     */
    function getPendingClaimRequests() external view returns (ClaimRequest[] memory);

    /**
     * @notice Get pending claim request count
     */
    function getPendingClaimRequestCount() external view returns (uint256);

    /**
     * @notice Check if NFT is currently staked
     * @param tokenId NFT token ID
     */
    function isStaked(uint256 tokenId) external view returns (bool);

    /**
     * @notice Get current staker or claimant of an NFT
     * @param tokenId NFT token ID
     */
    function getStaker(uint256 tokenId) external view returns (address);

    /**
     * @notice Get PowerPass contract address
     */
    function powerPassContract() external view returns (address);

    /**
     * @notice Get payment token address
     */
    function paymentToken() external view returns (address);

    /**
     * @notice Get current reward percentage
     */
    function rewardPercentage() external view returns (uint256);

    /**
     * @notice Get total staked NFT count
     */
    function totalStaked() external view returns (uint256);

    /**
     * @notice Get user's staked token IDs
     * @param user User address
     */
    function getStakedTokenIds(address user) external view returns (uint256[] memory);
}
