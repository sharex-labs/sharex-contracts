// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {
    AccessControlUpgradeable
} from "@openzeppelin/contracts-upgradeable/access/AccessControlUpgradeable.sol";
import {Initializable} from "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import {
    PausableUpgradeable
} from "@openzeppelin/contracts-upgradeable/utils/PausableUpgradeable.sol";
import {
    ReentrancyGuardUpgradeable
} from "@openzeppelin/contracts-upgradeable/utils/ReentrancyGuardUpgradeable.sol";

import {IERC1155Receiver} from "@openzeppelin/contracts/token/ERC1155/IERC1155Receiver.sol";
import {IERC165} from "@openzeppelin/contracts/utils/introspection/IERC165.sol";

import {IShareXKeysSeries} from "./interfaces/IShareXKeysSeries.sol";
import {IShareXKeysStaking} from "./interfaces/IShareXKeysStaking.sol";
import {
    ShareXStakingInsufficientBalance,
    ShareXStakingInsufficientStake,
    ShareXStakingInvalidAmount,
    ShareXStakingInvalidShareXKeysContract,
    ShareXStakingInvalidTokenId,
    ShareXStakingNoTokensToBurn,
    ShareXStakingNoTokensToStake,
    ShareXStakingNoTokensToUnstake,
    ShareXStakingZeroAddress
} from "./libraries/Errors.sol";
import {
    ShareXStakingBatchStaked,
    ShareXStakingBatchUnstaked,
    ShareXStakingEmergencyWithdrawal,
    ShareXStakingInitialized,
    ShareXStakingPoolUpdated,
    ShareXStakingRewardsClaimed,
    ShareXStakingStaked,
    ShareXStakingTokensBurned,
    ShareXStakingUnstaked
} from "./libraries/Events.sol";

contract ShareXKeysStaking is
    Initializable,
    AccessControlUpgradeable,
    PausableUpgradeable,
    ReentrancyGuardUpgradeable,
    IERC1155Receiver,
    IShareXKeysStaking
{
    /**
     * @notice Internal struct for user staking data
     * @dev Optimized storage layout for gas efficiency
     */
    struct StakeInfo {
        uint128 stakedAmount; // Current staked amount (fits in 128 bits)
        uint128 rewardDebt; // Reward debt for calculations (fits in 128 bits)
        uint64 lastStakedTime; // Last staking timestamp (fits in 64 bits)
    }

    /**
     * @notice Internal struct for pool configuration
     * @dev Optimized storage layout for gas efficiency
     */
    struct InternalPoolInfo {
        uint128 rewardPerBlock; // Rewards per block (fits in 128 bits)
        uint128 accRewardPerShare; // Accumulated reward per share (fits in 128 bits)
        uint64 lastRewardBlock; // Last reward block (fits in 64 bits)
        uint128 totalStaked; // Total staked in pool (fits in 128 bits)
    }

    /// @dev Token type constants
    uint256 public constant ESSENTIA = 0;
    uint256 public constant MAGNA = 1;
    uint256 public constant NOVA = 2;

    /// @dev Precision factor for reward calculations
    uint256 public constant PRECISION_FACTOR = 1e18;

    /// @dev ShareX Keys Series contract for token operations
    IShareXKeysSeries public shareXKeysContract;

    /// @dev User staking information: user => tokenId => StakeInfo
    mapping(address user => mapping(uint256 tokenId => StakeInfo)) private _stakes;

    /// @dev Pool information for each token type: tokenId => InternalPoolInfo
    mapping(uint256 tokenId => InternalPoolInfo poolInfo) private _pools;

    /// @dev Storage gap for upgrade safety
    uint256[45] private __gap;

    /// @notice Modifier to validate token IDs (0, 1, 2)
    modifier validTokenId(uint256 tokenId) {
        if (tokenId > NOVA) revert ShareXStakingInvalidTokenId(tokenId);
        _;
    }

    /// @notice Modifier to validate non-zero amounts
    modifier validAmount(uint256 amount) {
        if (amount == 0) revert ShareXStakingInvalidAmount();
        _;
    }

    /**
     * @notice Initialize the staking contract
     * @dev Replaces constructor for upgradeable pattern
     * @param _shareXKeysContract Address of the ShareX Keys Series ERC1155 contract
     * @param _admin Address to grant admin role to
     */
    function initialize(address _shareXKeysContract, address _admin) external initializer {
        if (_shareXKeysContract == address(0) || _admin == address(0)) {
            revert ShareXStakingZeroAddress();
        }

        // Verify the ShareX Keys contract supports ERC1155 interface
        if (!IERC165(_shareXKeysContract).supportsInterface(0xd9b67a26)) {
            revert ShareXStakingInvalidShareXKeysContract();
        }

        __AccessControl_init();
        __Pausable_init();
        __ReentrancyGuard_init();

        shareXKeysContract = IShareXKeysSeries(_shareXKeysContract);
        _grantRole(DEFAULT_ADMIN_ROLE, _admin);

        // Initialize default pool parameters (can be updated by admin)
        unchecked {
            uint64 currentBlock = uint64(block.number);
            _pools[ESSENTIA] = InternalPoolInfo({
                rewardPerBlock: 1e15, // 0.001 tokens per block
                accRewardPerShare: 0,
                lastRewardBlock: currentBlock,
                totalStaked: 0
            });
            _pools[MAGNA] = InternalPoolInfo({
                rewardPerBlock: 2e15, // 0.002 tokens per block
                accRewardPerShare: 0,
                lastRewardBlock: currentBlock,
                totalStaked: 0
            });
            _pools[NOVA] = InternalPoolInfo({
                rewardPerBlock: 5e15, // 0.005 tokens per block
                accRewardPerShare: 0,
                lastRewardBlock: currentBlock,
                totalStaked: 0
            });
        }

        emit ShareXStakingInitialized(_admin, _shareXKeysContract, block.timestamp);
    }

    /**
     * @notice Stake tokens for rewards
     * @param tokenId Token type to stake (0=ESSENTIA, 1=MAGNA, 2=NOVA)
     * @param amount Number of tokens to stake
     */
    function stake(uint256 tokenId, uint256 amount)
        external
        override
        nonReentrant
        whenNotPaused
        validTokenId(tokenId)
        validAmount(amount)
    {
        _validateStakeParameters(msg.sender, tokenId, amount);

        // Update pool rewards before changing stake
        _updatePool(tokenId);

        // Update user rewards before changing stake
        _updateUserRewards(msg.sender, tokenId);

        // Cache storage reads for gas optimization
        StakeInfo storage userStake = _stakes[msg.sender][tokenId];
        InternalPoolInfo storage pool = _pools[tokenId];

        // Update user stake with gas-optimized arithmetic
        unchecked {
            userStake.stakedAmount += uint128(amount);
            userStake.lastStakedTime = uint64(block.timestamp);
            userStake.rewardDebt = uint128(
                (uint256(userStake.stakedAmount) * pool.accRewardPerShare) / PRECISION_FACTOR
            );

            // Update pool total with gas-optimized arithmetic
            pool.totalStaked += uint128(amount);
        }

        // Transfer tokens from user to contract
        shareXKeysContract.safeTransferFrom(msg.sender, address(this), tokenId, amount, "");

        emit ShareXStakingStaked(msg.sender, tokenId, amount, block.timestamp);
    }

    /**
     * @notice Unstake tokens and claim rewards
     * @param tokenId Token type to unstake (0=ESSENTIA, 1=MAGNA, 2=NOVA)
     * @param amount Number of tokens to unstake
     */
    function unstake(uint256 tokenId, uint256 amount)
        external
        override
        nonReentrant
        whenNotPaused
        validTokenId(tokenId)
        validAmount(amount)
    {
        StakeInfo storage userStake = _stakes[msg.sender][tokenId];

        if (uint256(userStake.stakedAmount) < amount) {
            revert ShareXStakingInsufficientStake(
                msg.sender, tokenId, amount, userStake.stakedAmount
            );
        }

        // Update pool rewards before changing stake
        _updatePool(tokenId);

        // Calculate and transfer pending rewards
        uint256 pendingReward = _calculatePendingReward(msg.sender, tokenId);
        if (pendingReward > 0) {
            // Transfer rewards (implement reward token transfer)
            emit ShareXStakingRewardsClaimed(msg.sender, pendingReward, block.timestamp);
        }

        // Cache storage for gas optimization
        InternalPoolInfo storage pool = _pools[tokenId];

        // Update user stake with gas-optimized arithmetic
        unchecked {
            userStake.stakedAmount -= uint128(amount);
            userStake.rewardDebt = uint128(
                (uint256(userStake.stakedAmount) * pool.accRewardPerShare) / PRECISION_FACTOR
            );

            // Update pool total
            pool.totalStaked -= uint128(amount);
        }

        // Transfer staked tokens back to user
        shareXKeysContract.safeTransferFrom(address(this), msg.sender, tokenId, amount, "");

        emit ShareXStakingUnstaked(msg.sender, tokenId, amount, block.timestamp);
    }

    /**
     * @notice Stake all available tokens across all types
     * @dev Gas-optimized batch operation
     */
    function stakeAll() external override nonReentrant whenNotPaused {
        uint256[] memory tokenIds = new uint256[](3);
        uint256[] memory amounts = new uint256[](3);
        uint256 batchSize = 0;

        // Collect tokens with available balance using optimized loop
        unchecked {
            for (uint256 i = 0; i < 3; ++i) {
                uint256 balance = shareXKeysContract.balanceOf(msg.sender, i);
                if (balance > 0) {
                    tokenIds[batchSize] = i;
                    amounts[batchSize] = balance;
                    ++batchSize;
                }
            }
        }

        if (batchSize == 0) {
            revert ShareXStakingNoTokensToStake(msg.sender);
        }

        // Process batch operations with gas optimization
        unchecked {
            for (uint256 i = 0; i < batchSize; ++i) {
                uint256 tokenId = tokenIds[i];
                uint256 amount = amounts[i];

                // Update pool and user rewards
                _updatePool(tokenId);
                _updateUserRewards(msg.sender, tokenId);

                // Update stakes
                StakeInfo storage userStake = _stakes[msg.sender][tokenId];
                InternalPoolInfo storage pool = _pools[tokenId];

                userStake.stakedAmount += uint128(amount);
                userStake.lastStakedTime = uint64(block.timestamp);
                userStake.rewardDebt = uint128(
                    (uint256(userStake.stakedAmount) * pool.accRewardPerShare) / PRECISION_FACTOR
                );

                pool.totalStaked += uint128(amount);
            }
        }

        // Batch transfer tokens
        shareXKeysContract.safeBatchTransferFrom(msg.sender, address(this), tokenIds, amounts, "");

        emit ShareXStakingBatchStaked(msg.sender, tokenIds, amounts, block.timestamp);
    }

    /**
     * @notice Unstake all staked tokens across all types
     * @dev Gas-optimized batch operation with reward claiming
     */
    function unstakeAll() external override nonReentrant whenNotPaused {
        uint256[] memory tokenIds = new uint256[](3);
        uint256[] memory amounts = new uint256[](3);
        uint256 batchSize = 0;
        uint256 totalRewards = 0;

        // Collect staked tokens using optimized loop
        unchecked {
            for (uint256 i = 0; i < 3; ++i) {
                StakeInfo storage userStake = _stakes[msg.sender][i];
                uint256 stakedAmount = userStake.stakedAmount;

                if (stakedAmount > 0) {
                    tokenIds[batchSize] = i;
                    amounts[batchSize] = stakedAmount;
                    ++batchSize;

                    // Update pool and calculate rewards
                    _updatePool(i);
                    uint256 pendingReward = _calculatePendingReward(msg.sender, i);
                    totalRewards += pendingReward;

                    // Update user stake
                    InternalPoolInfo storage pool = _pools[i];
                    userStake.stakedAmount = 0;
                    userStake.rewardDebt = 0;
                    pool.totalStaked -= uint128(stakedAmount);
                }
            }
        }

        if (batchSize == 0) {
            revert ShareXStakingNoTokensToUnstake(msg.sender);
        }

        // Transfer accumulated rewards
        if (totalRewards > 0) {
            emit ShareXStakingRewardsClaimed(msg.sender, totalRewards, block.timestamp);
        }

        // Batch transfer staked tokens back to user
        shareXKeysContract.safeBatchTransferFrom(address(this), msg.sender, tokenIds, amounts, "");

        emit ShareXStakingBatchUnstaked(msg.sender, tokenIds, amounts, block.timestamp);
    }

    /**
     * @notice Claim accumulated rewards from all staked positions
     */
    function claimRewards() external override nonReentrant whenNotPaused {
        uint256 totalRewards = 0;

        // Calculate total rewards across all token types with gas optimization
        unchecked {
            for (uint256 i = 0; i < 3; ++i) {
                StakeInfo storage userStake = _stakes[msg.sender][i];
                if (userStake.stakedAmount > 0) {
                    _updatePool(i);
                    uint256 pendingReward = _calculatePendingReward(msg.sender, i);
                    totalRewards += pendingReward;

                    // Update reward debt
                    InternalPoolInfo storage pool = _pools[i];
                    userStake.rewardDebt = uint128(
                        (uint256(userStake.stakedAmount) * pool.accRewardPerShare)
                            / PRECISION_FACTOR
                    );
                }
            }
        }

        if (totalRewards > 0) {
            // Transfer rewards (implement reward token distribution)
            emit ShareXStakingRewardsClaimed(msg.sender, totalRewards, block.timestamp);
        }
    }

    /**
     * @notice Emergency withdrawal without rewards
     * @param tokenId Token type to withdraw
     */
    function emergencyWithdraw(uint256 tokenId)
        external
        override
        nonReentrant
        validTokenId(tokenId)
    {
        StakeInfo storage userStake = _stakes[msg.sender][tokenId];
        uint256 amount = userStake.stakedAmount;

        if (amount == 0) {
            revert ShareXStakingInsufficientStake(msg.sender, tokenId, 1, 0);
        }

        // Update pool total
        InternalPoolInfo storage pool = _pools[tokenId];
        unchecked {
            pool.totalStaked -= uint128(amount);
        }

        // Clear user stake
        userStake.stakedAmount = 0;
        userStake.rewardDebt = 0;
        userStake.lastStakedTime = 0;

        // Transfer tokens back to user
        shareXKeysContract.safeTransferFrom(address(this), msg.sender, tokenId, amount, "");

        emit ShareXStakingEmergencyWithdrawal(msg.sender, tokenId, amount, block.timestamp);
    }

    /**
     * @notice Burn all tokens (staked and owned) for a specific address
     * @dev Admin function to burn all tokens belonging to a user
     * @param account The address whose tokens should be burned
     */
    function burnAllTokens(address account)
        external
        override
        onlyRole(DEFAULT_ADMIN_ROLE)
        nonReentrant
    {
        if (account == address(0)) {
            revert ShareXStakingZeroAddress();
        }

        uint256[] memory tokenIds = new uint256[](3);
        uint256[] memory burnedAmounts = new uint256[](3);
        uint256 totalBurned = 0;

        // Process all token types (ESSENTIA, MAGNA, NOVA)
        unchecked {
            for (uint256 i = 0; i < 3; ++i) {
                uint256 stakedAmount = _stakes[account][i].stakedAmount;
                uint256 ownedAmount = shareXKeysContract.balanceOf(account, i);
                uint256 totalAmount = stakedAmount + ownedAmount;

                if (totalAmount > 0) {
                    tokenIds[totalBurned] = i;
                    burnedAmounts[totalBurned] = totalAmount;
                    ++totalBurned;

                    // Clear staked tokens and update pool
                    if (stakedAmount > 0) {
                        InternalPoolInfo storage pool = _pools[i];
                        pool.totalStaked -= uint128(stakedAmount);

                        // Clear user stake
                        _stakes[account][i].stakedAmount = 0;
                        _stakes[account][i].rewardDebt = 0;
                        _stakes[account][i].lastStakedTime = 0;
                    }

                    // Burn all tokens (staked + owned) from the ShareX Keys contract
                    if (stakedAmount > 0) {
                        // Burn staked tokens held by this contract
                        shareXKeysContract.safeTransferFrom(
                            address(this),
                            address(0x000000000000000000000000000000000000dEaD),
                            i,
                            stakedAmount,
                            ""
                        );
                    }

                    if (ownedAmount > 0) {
                        // Burn owned tokens held by the user
                        shareXKeysContract.safeTransferFrom(
                            account,
                            address(0x000000000000000000000000000000000000dEaD),
                            i,
                            ownedAmount,
                            ""
                        );
                    }
                }
            }
        }

        if (totalBurned == 0) {
            revert ShareXStakingNoTokensToBurn(account);
        }

        // Resize arrays to actual burned tokens count
        uint256[] memory finalTokenIds = new uint256[](totalBurned);
        uint256[] memory finalAmounts = new uint256[](totalBurned);

        unchecked {
            for (uint256 i = 0; i < totalBurned; ++i) {
                finalTokenIds[i] = tokenIds[i];
                finalAmounts[i] = burnedAmounts[i];
            }
        }

        emit ShareXStakingTokensBurned(
            msg.sender, account, finalTokenIds, finalAmounts, block.timestamp
        );
    }

    /**
     * @notice Update pool reward parameters (admin only)
     * @param tokenId Token type to update
     * @param rewardPerBlock New reward rate per block
     */
    function updatePoolRewards(uint256 tokenId, uint256 rewardPerBlock)
        external
        override
        onlyRole(DEFAULT_ADMIN_ROLE)
        validTokenId(tokenId)
    {
        _updatePool(tokenId);

        InternalPoolInfo storage pool = _pools[tokenId];
        pool.rewardPerBlock = uint128(rewardPerBlock);

        emit ShareXStakingPoolUpdated(tokenId, rewardPerBlock, block.timestamp);
    }

    /// @notice Pause the contract (admin only)
    function pause() external onlyRole(DEFAULT_ADMIN_ROLE) {
        _pause();
    }

    /// @notice Unpause the contract (admin only)
    function unpause() external onlyRole(DEFAULT_ADMIN_ROLE) {
        _unpause();
    }

    /**
     * @notice Get staking information for a user and token type
     * @param account User address
     * @param tokenId Token type
     * @return info Complete staking information
     */
    function getStakingInfo(address account, uint256 tokenId)
        external
        view
        override
        validTokenId(tokenId)
        returns (StakingInfo memory info)
    {
        StakeInfo storage userStake = _stakes[account][tokenId];
        uint256 pendingReward = _calculatePendingRewardView(account, tokenId);

        return StakingInfo({
            stakedAmount: userStake.stakedAmount,
            rewardDebt: userStake.rewardDebt,
            lastStakedTime: userStake.lastStakedTime,
            pendingRewards: pendingReward
        });
    }

    /**
     * @notice Get pool information for a token type
     * @param tokenId Token type
     * @return info Pool configuration and statistics
     */
    function getPoolInfo(uint256 tokenId)
        external
        view
        override
        validTokenId(tokenId)
        returns (PoolInfo memory info)
    {
        InternalPoolInfo storage pool = _pools[tokenId];
        return PoolInfo({
            rewardPerBlock: pool.rewardPerBlock,
            accRewardPerShare: pool.accRewardPerShare,
            lastRewardBlock: pool.lastRewardBlock,
            totalStaked: pool.totalStaked
        });
    }

    /**
     * @notice Get total pending rewards for a user
     * @param account User address
     * @return totalRewards Sum of pending rewards across all token types
     */
    function getTotalPendingRewards(address account)
        external
        view
        override
        returns (uint256 totalRewards)
    {
        unchecked {
            for (uint256 i = 0; i < 3; ++i) {
                totalRewards += _calculatePendingRewardView(account, i);
            }
        }
    }

    /// @notice Get ShareX Keys Series contract address
    function shareXKeys() external view override returns (address) {
        return address(shareXKeysContract);
    }

    /**
     * @notice ERC1155 token receiver implementation
     */
    function onERC1155Received(address, address, uint256, uint256, bytes calldata)
        external
        pure
        override
        returns (bytes4)
    {
        return IERC1155Receiver.onERC1155Received.selector;
    }

    /**
     * @notice ERC1155 batch token receiver implementation
     */
    function onERC1155BatchReceived(
        address,
        address,
        uint256[] calldata,
        uint256[] calldata,
        bytes calldata
    ) external pure override returns (bytes4) {
        return IERC1155Receiver.onERC1155BatchReceived.selector;
    }

    /// @notice ERC165 interface support
    function supportsInterface(bytes4 interfaceId)
        public
        view
        virtual
        override(AccessControlUpgradeable, IERC165)
        returns (bool)
    {
        return interfaceId == type(IERC1155Receiver).interfaceId
            || super.supportsInterface(interfaceId);
    }

    /**
     * @notice Update pool accumulated rewards
     * @param tokenId Token type to update
     */
    function _updatePool(uint256 tokenId) internal {
        InternalPoolInfo storage pool = _pools[tokenId];

        unchecked {
            uint64 currentBlock = uint64(block.number);
            if (currentBlock <= pool.lastRewardBlock) {
                return;
            }

            uint128 totalStaked = pool.totalStaked;
            if (totalStaked == 0) {
                pool.lastRewardBlock = currentBlock;
                return;
            }

            uint256 blockDiff = currentBlock - pool.lastRewardBlock;
            uint256 reward = blockDiff * pool.rewardPerBlock;

            pool.accRewardPerShare += uint128((reward * PRECISION_FACTOR) / totalStaked);
            pool.lastRewardBlock = currentBlock;
        }
    }

    /**
     * @notice Update user reward debt
     * @param account User address
     * @param tokenId Token type
     */
    function _updateUserRewards(address account, uint256 tokenId) internal {
        StakeInfo storage userStake = _stakes[account][tokenId];
        if (userStake.stakedAmount == 0) {
            return;
        }

        uint256 pendingReward = _calculatePendingReward(account, tokenId);
        if (pendingReward > 0) {
            // TODO: Implement reward token transfer mechanism
            // Currently accumulating rewards in state only
            // Future enhancement: transfer reward tokens to user
        }
    }

    /**
     * @notice Internal function to validate staking parameters
     */
    function _validateStakeParameters(address to, uint256 tokenId, uint256 amount) internal view {
        if (to == address(0)) {
            revert ShareXStakingZeroAddress();
        }

        uint256 userBalance = shareXKeysContract.balanceOf(to, tokenId);
        if (amount > userBalance) {
            revert ShareXStakingInsufficientBalance(to, tokenId, amount, userBalance);
        }
    }

    /**
     * @notice Calculate pending rewards for a user (internal state-changing)
     * @param account User address
     * @param tokenId Token type
     * @return Pending reward amount
     */
    function _calculatePendingReward(address account, uint256 tokenId)
        internal
        view
        returns (uint256)
    {
        StakeInfo storage userStake = _stakes[account][tokenId];
        InternalPoolInfo storage pool = _pools[tokenId];

        if (userStake.stakedAmount == 0) {
            return 0;
        }

        uint256 accRewardPerShare = pool.accRewardPerShare;

        // Calculate updated accRewardPerShare if needed
        unchecked {
            uint64 currentBlock = uint64(block.number);
            if (currentBlock > pool.lastRewardBlock && pool.totalStaked > 0) {
                uint256 blockDiff = currentBlock - pool.lastRewardBlock;
                uint256 reward = blockDiff * pool.rewardPerBlock;
                accRewardPerShare += (reward * PRECISION_FACTOR) / pool.totalStaked;
            }

            return (uint256(userStake.stakedAmount) * accRewardPerShare) / PRECISION_FACTOR
                - userStake.rewardDebt;
        }
    }

    /**
     * @notice Calculate pending rewards for view function
     * @param account User address
     * @param tokenId Token type
     * @return Pending reward amount
     */
    function _calculatePendingRewardView(address account, uint256 tokenId)
        internal
        view
        returns (uint256)
    {
        return _calculatePendingReward(account, tokenId);
    }
}
