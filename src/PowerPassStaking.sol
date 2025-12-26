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

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {IERC721Receiver} from "@openzeppelin/contracts/token/ERC721/IERC721Receiver.sol";

import {IPowerPassStaking} from "./interfaces/IPowerPassStaking.sol";
import {
    PowerPassStakingAlreadyStaked,
    PowerPassStakingClaimAmountExceedsClaimable,
    PowerPassStakingInsufficientBalance,
    PowerPassStakingInvalidArrayLength,
    PowerPassStakingInvalidRewardPercentage,
    PowerPassStakingNoApprovedRequests,
    PowerPassStakingNotOwner,
    PowerPassStakingNotRequestOwner,
    PowerPassStakingPaymentTokenNotSet,
    PowerPassStakingRequestNotApproved,
    PowerPassStakingRequestNotFound,
    PowerPassStakingRequestNotPending,
    PowerPassStakingUnauthorized,
    PowerPassStakingZeroAddress,
    PowerPassStakingZeroClaimAmount
} from "./libraries/Errors.sol";
import {
    PowerPassStakingAllApprovedRewardsClaimed,
    PowerPassStakingBatchClaimsApproved,
    PowerPassStakingBatchClaimsRejected,
    PowerPassStakingBatchStaked,
    PowerPassStakingBatchUnstaked,
    PowerPassStakingClaimApproved,
    PowerPassStakingClaimRejected,
    PowerPassStakingClaimRequested,
    PowerPassStakingEmergencyNFTWithdrawn,
    PowerPassStakingInitialized,
    PowerPassStakingOrderRewardRecorded,
    PowerPassStakingOrdersUploaded,
    PowerPassStakingPaymentTokenUpdated,
    PowerPassStakingRewardPercentageUpdated,
    PowerPassStakingRewardsClaimed,
    PowerPassStakingRewardsWithdrawn,
    PowerPassStakingStaked,
    PowerPassStakingUnstaked
} from "./libraries/Events.sol";

/**
 * @title PowerPassStaking - NFT Staking with Claim Request/Approval Workflow
 * @author ShareX Team
 * @dev Upgradeable staking contract for PowerPass NFTs with admin-approved claim flow
 *
 * Key Features:
 * - Users stake NFTs to accumulate rewards from powerbank device orders
 * - Users request to claim rewards, which requires admin approval
 * - Minimal on-chain storage: only Pending/Approved requests stored
 * - Rejected/Claimed requests are deleted, tracked via events for off-chain indexing
 */
contract PowerPassStaking is
    Initializable,
    AccessControlUpgradeable,
    PausableUpgradeable,
    ReentrancyGuardUpgradeable,
    IERC721Receiver,
    IPowerPassStaking
{
    using SafeERC20 for IERC20;

    // ============ Constants ============

    uint256 public constant BPS_DENOMINATOR = 10_000;
    uint256 public constant DEFAULT_REWARD_BPS = 2500;
    bytes32 public constant OPERATOR_ROLE = keccak256("OPERATOR_ROLE");

    // ============ State Variables - Core ============

    IERC721 private _powerPassContract;
    IERC20 private _paymentToken;
    uint96 private _rewardBps;
    uint256 private _totalStaked;
    uint256 private _totalPendingRewards;

    // ============ State Variables - Staking ============

    /// @dev tokenId => StakingInfo
    mapping(uint256 tokenId => StakingInfoInternal info) private _stakingInfo;

    /// @dev user => staked tokenIds
    mapping(address user => uint256[] tokenIds) private _userStakedTokens;

    /// @dev tokenId => index in user's array
    mapping(uint256 tokenId => uint256 index) private _tokenIndex;

    /// @dev Counter for reward upload batches (used in events for off-chain indexing)
    uint64 private _rewardBatchCounter;

    // ============ State Variables - Claim Requests ============

    /// @dev Request counter (never resets, ensures unique requestId)
    uint256 private _requestCounter;

    /// @dev requestId => ClaimRequest (only stores Pending/Approved)
    mapping(uint256 requestId => ClaimRequestInternal request) private _claimRequests;

    /// @dev user => active requestIds (Pending + Approved)
    mapping(address user => uint256[] requestIds) private _userActiveRequests;

    /// @dev requestId => index in user's active requests array
    mapping(uint256 requestId => uint256 index) private _requestIndexInUser;

    /// @dev user => UserClaimInfo
    mapping(address user => UserClaimInfoInternal info) private _userClaimInfo;

    /// @dev All pending request IDs (for admin query)
    uint256[] private _pendingRequestIds;

    /// @dev requestId => index + 1 in pending array (0 means not in array)
    mapping(uint256 requestId => uint256 indexPlusOne) private _pendingRequestIndex;

    uint256[30] private __gap;

    // ============ Internal Structs ============

    /// @dev Packed staking info (3 storage slots)
    struct StakingInfoInternal {
        address owner; // 20 bytes
        uint64 stakedAt; // 8 bytes
        bool isStaked; // 1 byte
        // 3 bytes padding
        uint128 totalRewards; // 16 bytes - slot 2 (cumulative, never resets)
        uint128 rewardsAtStake; // 16 bytes - slot 3 (snapshot when user staked)
    }

    /// @dev Packed claim request (2 storage slots)
    struct ClaimRequestInternal {
        address user; // 20 bytes
        uint64 requestTime; // 8 bytes
        ClaimRequestStatus status; // 1 byte
        uint128 amount; // 16 bytes - new slot
    }

    /// @dev Packed user claim info (2 storage slots)
    struct UserClaimInfoInternal {
        uint128 totalEarned; // 16 bytes - total rewards earned (includes settled from unstaked
        // NFTs)
        uint128 claimed; // 16 bytes - total claimed amount
        uint64 pendingApproval; // 8 bytes - amount waiting for approval
        uint64 approved; // 8 bytes - amount approved but not yet claimed
    }

    // ============ Modifiers ============

    modifier validAddress(address addr) {
        if (addr == address(0)) revert PowerPassStakingZeroAddress();
        _;
    }

    // ============ Initializer ============

    function initialize(address powerPass_, address paymentToken_, address admin_)
        external
        initializer
        validAddress(powerPass_)
        validAddress(paymentToken_)
        validAddress(admin_)
    {
        __AccessControl_init();
        __Pausable_init();
        __ReentrancyGuard_init();

        _powerPassContract = IERC721(powerPass_);
        _paymentToken = IERC20(paymentToken_);
        _rewardBps = uint96(DEFAULT_REWARD_BPS);

        _grantRole(DEFAULT_ADMIN_ROLE, admin_);
        _grantRole(OPERATOR_ROLE, admin_);

        emit PowerPassStakingInitialized(admin_, powerPass_, paymentToken_);
    }

    // ============ User Functions - Staking ============

    function stake(uint256 tokenId) external override nonReentrant whenNotPaused {
        _stake(msg.sender, tokenId);
    }

    function stakeBatch(uint256[] calldata tokenIds) external override nonReentrant whenNotPaused {
        uint256 length = tokenIds.length;
        if (length == 0) revert PowerPassStakingInvalidArrayLength();

        address user = msg.sender;
        // Use do-while since length > 0 is already checked
        uint256 i;
        do {
            _stake(user, tokenIds[i]);
            unchecked {
                ++i;
            }
        } while (i < length);

        emit PowerPassStakingBatchStaked(user, tokenIds, block.timestamp);
    }

    function unstake(uint256 tokenId) external override nonReentrant whenNotPaused {
        _unstake(msg.sender, tokenId);
    }

    function unstakeBatch(uint256[] calldata tokenIds)
        external
        override
        nonReentrant
        whenNotPaused
    {
        uint256 length = tokenIds.length;
        if (length == 0) revert PowerPassStakingInvalidArrayLength();

        address user = msg.sender;
        // Use do-while since length > 0 is already checked
        uint256 i;
        do {
            _unstake(user, tokenIds[i]);
            unchecked {
                ++i;
            }
        } while (i < length);

        emit PowerPassStakingBatchUnstaked(user, tokenIds, block.timestamp);
    }

    // ============ User Functions - Claim Requests ============

    function requestClaim(uint256 amount)
        external
        override
        nonReentrant
        whenNotPaused
        returns (uint256 requestId)
    {
        if (amount == 0) revert PowerPassStakingZeroClaimAmount();

        address user = msg.sender;
        uint256 claimable = _getClaimableAmount(user);

        if (amount > claimable) {
            revert PowerPassStakingClaimAmountExceedsClaimable(amount, claimable);
        }

        // Generate new request ID
        unchecked {
            requestId = ++_requestCounter;
        }

        // Cache timestamp once
        uint64 timestamp = uint64(block.timestamp);
        uint128 amount128 = uint128(amount);

        // Create request
        _claimRequests[requestId] = ClaimRequestInternal({
            user: user,
            requestTime: timestamp,
            status: ClaimRequestStatus.Pending,
            amount: amount128
        });

        // Add to user's active requests - cache storage pointer
        uint256[] storage userRequests = _userActiveRequests[user];
        _requestIndexInUser[requestId] = userRequests.length;
        userRequests.push(requestId);

        // Add to pending requests
        _pendingRequestIndex[requestId] = _pendingRequestIds.length + 1;
        _pendingRequestIds.push(requestId);

        // Update user's pending amount
        unchecked {
            _userClaimInfo[user].pendingApproval += uint64(amount);
        }

        emit PowerPassStakingClaimRequested(requestId, user, amount128, timestamp);
    }

    function claimRewards(uint256 requestId) external override nonReentrant whenNotPaused {
        ClaimRequestInternal storage request = _claimRequests[requestId];

        // Cache storage reads early
        address requestUser = request.user;
        uint128 amount = request.amount;

        // Verify request exists
        if (requestUser == address(0)) {
            revert PowerPassStakingRequestNotFound(requestId);
        }

        address user = msg.sender;

        // Verify ownership
        if (requestUser != user) {
            revert PowerPassStakingNotRequestOwner(requestId, requestUser, user);
        }

        // Verify status is Approved
        if (request.status != ClaimRequestStatus.Approved) {
            revert PowerPassStakingRequestNotApproved(requestId);
        }

        // Update user claim info
        UserClaimInfoInternal storage claimInfo = _userClaimInfo[user];
        unchecked {
            claimInfo.approved -= uint64(amount);
            claimInfo.claimed += amount;
        }

        // Update total pending rewards - branchless subtraction with floor at 0
        uint256 pending = _totalPendingRewards;
        unchecked {
            _totalPendingRewards = pending >= amount ? pending - amount : 0;
        }

        // Remove request from storage
        _removeRequest(requestId, user);

        // Transfer tokens - cache and check
        IERC20 token = _paymentToken;
        if (address(token) == address(0)) {
            revert PowerPassStakingPaymentTokenNotSet();
        }
        token.safeTransfer(user, amount);

        emit PowerPassStakingRewardsClaimed(requestId, user, amount, block.timestamp);
    }

    function claimAllApprovedRewards() external override nonReentrant whenNotPaused {
        address user = msg.sender;
        uint256[] storage activeRequests = _userActiveRequests[user];
        uint256 length = activeRequests.length;

        if (length == 0) {
            revert PowerPassStakingNoApprovedRequests(user);
        }

        // Collect approved requests and calculate total
        uint256[] memory approvedIds = new uint256[](length);
        uint256 approvedCount;
        uint128 totalAmount;

        // Use do-while since length > 0 is already checked
        uint256 i;
        do {
            uint256 reqId = activeRequests[i];
            ClaimRequestInternal storage req = _claimRequests[reqId];

            if (req.status == ClaimRequestStatus.Approved) {
                approvedIds[approvedCount] = reqId;
                unchecked {
                    totalAmount += req.amount;
                    ++approvedCount;
                }
            }

            unchecked {
                ++i;
            }
        } while (i < length);

        if (approvedCount == 0) {
            revert PowerPassStakingNoApprovedRequests(user);
        }

        // Update user claim info
        UserClaimInfoInternal storage claimInfo = _userClaimInfo[user];
        claimInfo.approved = 0;
        unchecked {
            claimInfo.claimed += totalAmount;
        }

        // Update total pending rewards - branchless subtraction with floor at 0
        uint256 pending = _totalPendingRewards;
        unchecked {
            _totalPendingRewards = pending >= totalAmount ? pending - totalAmount : 0;
        }

        // Remove all approved requests (iterate backwards to avoid index issues)
        // Use do-while since approvedCount > 0 is already checked
        i = approvedCount;
        do {
            unchecked {
                --i;
            }
            _removeRequest(approvedIds[i], user);
        } while (i != 0);

        // Transfer tokens
        IERC20 token = _paymentToken;
        if (address(token) == address(0)) {
            revert PowerPassStakingPaymentTokenNotSet();
        }
        token.safeTransfer(user, totalAmount);

        // Resize array for event using assembly for efficiency
        assembly {
            mstore(approvedIds, approvedCount)
        }

        emit PowerPassStakingAllApprovedRewardsClaimed(
            user, approvedIds, totalAmount, block.timestamp
        );
    }

    // ============ Admin Functions - Claim Approval ============

    function approveClaim(uint256 requestId)
        external
        override
        onlyRole(DEFAULT_ADMIN_ROLE)
        nonReentrant
    {
        _approveClaim(requestId);
    }

    function rejectClaim(uint256 requestId)
        external
        override
        onlyRole(DEFAULT_ADMIN_ROLE)
        nonReentrant
    {
        _rejectClaim(requestId);
    }

    function batchApproveClaims(uint256[] calldata requestIds)
        external
        override
        onlyRole(DEFAULT_ADMIN_ROLE)
        nonReentrant
    {
        uint256 length = requestIds.length;
        if (length == 0) revert PowerPassStakingInvalidArrayLength();

        uint128 totalAmount;
        // Use do-while since length > 0 is already checked
        uint256 i;
        do {
            unchecked {
                totalAmount += _approveClaimInternal(requestIds[i]);
                ++i;
            }
        } while (i < length);

        emit PowerPassStakingBatchClaimsApproved(
            requestIds, msg.sender, totalAmount, block.timestamp
        );
    }

    function batchRejectClaims(uint256[] calldata requestIds)
        external
        override
        onlyRole(DEFAULT_ADMIN_ROLE)
        nonReentrant
    {
        uint256 length = requestIds.length;
        if (length == 0) revert PowerPassStakingInvalidArrayLength();

        uint128 totalAmount;
        // Use do-while since length > 0 is already checked
        uint256 i;
        do {
            uint256 requestId = requestIds[i];
            ClaimRequestInternal storage req = _claimRequests[requestId];
            address user = req.user;

            unchecked {
                totalAmount += _rejectClaimInternal(requestId);
            }

            // Delete the request from storage
            _removeRequest(requestId, user);

            unchecked {
                ++i;
            }
        } while (i < length);

        emit PowerPassStakingBatchClaimsRejected(
            requestIds, msg.sender, totalAmount, block.timestamp
        );
    }

    // ============ Admin Functions - Orders & Configuration ============

    function uploadOrders(uint256[] calldata tokenIds, OrderInfo[][] calldata orders)
        external
        override
        onlyRole(OPERATOR_ROLE)
        nonReentrant
    {
        uint256 length = tokenIds.length;
        if (length != orders.length || length == 0) {
            revert PowerPassStakingInvalidArrayLength();
        }

        uint64 batchId;
        unchecked {
            batchId = ++_rewardBatchCounter;
        }

        (int256 netRewardChange, uint256 totalOrders) =
            _processOrdersBatch(tokenIds, orders, batchId);

        // Update total pending rewards (handle both additions and deductions)
        uint256 pending = _totalPendingRewards;
        if (netRewardChange >= 0) {
            unchecked {
                _totalPendingRewards = pending + uint256(netRewardChange);
            }
        } else {
            uint256 deduction = uint256(-netRewardChange);
            unchecked {
                _totalPendingRewards = pending >= deduction ? pending - deduction : 0;
            }
        }

        // Emit with absolute value for total - branchless abs using assembly
        uint256 absRewardAmount;
        assembly {
            // abs(x) = x if x >= 0, else -x
            // mask = x >> 255 (all 1s if negative, all 0s if positive)
            let mask := sar(255, netRewardChange)
            // abs = (x + mask) ^ mask = (x ^ mask) - mask
            absRewardAmount := sub(xor(netRewardChange, mask), mask)
        }
        emit PowerPassStakingOrdersUploaded(tokenIds, totalOrders, absRewardAmount, block.timestamp);
    }

    function setRewardPercentage(uint256 rewardBps) external override onlyRole(DEFAULT_ADMIN_ROLE) {
        if (rewardBps == 0 || rewardBps > BPS_DENOMINATOR) {
            revert PowerPassStakingInvalidRewardPercentage(rewardBps);
        }

        uint256 oldBps = _rewardBps;
        _rewardBps = uint96(rewardBps);

        emit PowerPassStakingRewardPercentageUpdated(oldBps, rewardBps, block.timestamp);
    }

    function setPaymentToken(address token)
        external
        override
        onlyRole(DEFAULT_ADMIN_ROLE)
        validAddress(token)
    {
        address oldToken = address(_paymentToken);
        _paymentToken = IERC20(token);

        emit PowerPassStakingPaymentTokenUpdated(oldToken, token, block.timestamp);
    }

    function withdrawExcessRewards(uint256 amount)
        external
        override
        onlyRole(DEFAULT_ADMIN_ROLE)
        nonReentrant
    {
        IERC20 token = _paymentToken;
        if (address(token) == address(0)) {
            revert PowerPassStakingPaymentTokenNotSet();
        }

        uint256 balance = token.balanceOf(address(this));
        uint256 pending = _totalPendingRewards;
        uint256 available = balance > pending ? balance - pending : 0;

        if (amount > available) {
            revert PowerPassStakingInsufficientBalance(amount, available);
        }

        token.safeTransfer(msg.sender, amount);

        emit PowerPassStakingRewardsWithdrawn(msg.sender, amount, block.timestamp);
    }

    function emergencyWithdrawNFT(uint256 tokenId, address to)
        external
        override
        onlyRole(DEFAULT_ADMIN_ROLE)
        validAddress(to)
        nonReentrant
    {
        StakingInfoInternal storage info = _stakingInfo[tokenId];

        address owner = info.owner;
        bool wasStaked = info.isStaked;

        if (wasStaked) {
            info.isStaked = false;
            info.owner = address(0);

            unchecked {
                --_totalStaked;
            }

            if (owner != address(0)) {
                _removeTokenFromUser(owner, tokenId);
            }
        }

        _powerPassContract.safeTransferFrom(address(this), to, tokenId);

        emit PowerPassStakingEmergencyNFTWithdrawn(msg.sender, tokenId, to, block.timestamp);
    }

    function pause() external onlyRole(DEFAULT_ADMIN_ROLE) {
        _pause();
    }

    function unpause() external onlyRole(DEFAULT_ADMIN_ROLE) {
        _unpause();
    }

    // ============ View Functions - Staking ============

    function getStakingInfo(uint256 tokenId)
        external
        view
        override
        returns (StakingInfo memory info)
    {
        StakingInfoInternal storage internal_ = _stakingInfo[tokenId];
        info = StakingInfo({
            owner: internal_.owner,
            stakedAt: internal_.stakedAt,
            totalRewards: internal_.totalRewards,
            rewardsAtStake: internal_.rewardsAtStake,
            isStaked: internal_.isStaked
        });
    }

    function isStaked(uint256 tokenId) external view override returns (bool) {
        return _stakingInfo[tokenId].isStaked;
    }

    function getStaker(uint256 tokenId) external view override returns (address staker) {
        StakingInfoInternal storage info = _stakingInfo[tokenId];
        staker = info.isStaked ? info.owner : address(0);
    }

    function getStakedTokenIds(address user) external view override returns (uint256[] memory) {
        return _userStakedTokens[user];
    }

    function powerPassContract() external view override returns (address) {
        return address(_powerPassContract);
    }

    function paymentToken() external view override returns (address) {
        return address(_paymentToken);
    }

    function rewardPercentage() external view override returns (uint256) {
        return _rewardBps;
    }

    function totalStaked() external view override returns (uint256) {
        return _totalStaked;
    }

    // ============ View Functions - Rewards ============

    function getUserTotalRewards(address user) external view override returns (uint256) {
        return _getUserTotalRewards(user);
    }

    function getClaimableAmount(address user) external view override returns (uint256) {
        return _getClaimableAmount(user);
    }

    function getUserRewardsSummary(address user)
        external
        view
        override
        returns (UserRewardsSummary memory summary)
    {
        uint256 totalRewards = _getUserTotalRewards(user);
        UserClaimInfoInternal storage claimInfo = _userClaimInfo[user];

        // Cache storage reads
        uint128 claimed = claimInfo.claimed;
        uint64 pendingApproval = claimInfo.pendingApproval;
        uint64 approved = claimInfo.approved;

        // Calculate claimable inline to avoid calling _getUserTotalRewards twice
        uint256 locked = uint256(claimed) + uint256(pendingApproval) + uint256(approved);
        uint256 claimable = totalRewards > locked ? totalRewards - locked : 0;

        summary = UserRewardsSummary({
            totalRewards: totalRewards,
            claimable: claimable,
            pendingApproval: pendingApproval,
            approved: approved,
            claimed: claimed
        });
    }

    function getUserClaimInfo(address user)
        external
        view
        override
        returns (UserClaimInfo memory info)
    {
        UserClaimInfoInternal storage internal_ = _userClaimInfo[user];
        info = UserClaimInfo({
            totalEarned: internal_.totalEarned,
            claimed: internal_.claimed,
            pendingApproval: uint128(internal_.pendingApproval),
            approved: uint128(internal_.approved)
        });
    }

    function getUserActiveRequests(address user)
        external
        view
        override
        returns (ClaimRequest[] memory requests)
    {
        uint256[] storage requestIds = _userActiveRequests[user];
        uint256 length = requestIds.length;
        requests = new ClaimRequest[](length);

        for (uint256 i; i < length;) {
            uint256 reqId = requestIds[i];
            ClaimRequestInternal storage req = _claimRequests[reqId];
            requests[i] = ClaimRequest({
                requestId: reqId,
                user: req.user,
                amount: req.amount,
                requestTime: req.requestTime,
                status: req.status
            });
            unchecked {
                ++i;
            }
        }
    }

    function getClaimRequest(uint256 requestId)
        external
        view
        override
        returns (ClaimRequest memory request)
    {
        ClaimRequestInternal storage req = _claimRequests[requestId];
        if (req.user == address(0)) {
            revert PowerPassStakingRequestNotFound(requestId);
        }
        request = ClaimRequest({
            requestId: requestId,
            user: req.user,
            amount: req.amount,
            requestTime: req.requestTime,
            status: req.status
        });
    }

    function getPendingClaimRequests()
        external
        view
        override
        returns (ClaimRequest[] memory requests)
    {
        uint256 length = _pendingRequestIds.length;
        requests = new ClaimRequest[](length);

        for (uint256 i; i < length;) {
            uint256 reqId = _pendingRequestIds[i];
            ClaimRequestInternal storage req = _claimRequests[reqId];
            requests[i] = ClaimRequest({
                requestId: reqId,
                user: req.user,
                amount: req.amount,
                requestTime: req.requestTime,
                status: req.status
            });
            unchecked {
                ++i;
            }
        }
    }

    function getPendingClaimRequestCount() external view override returns (uint256) {
        return _pendingRequestIds.length;
    }

    // ============ ERC721 Receiver ============

    function onERC721Received(address, address, uint256, bytes calldata)
        external
        pure
        override
        returns (bytes4)
    {
        return IERC721Receiver.onERC721Received.selector;
    }

    // ============ Internal Functions - Staking ============

    function _stake(address user, uint256 tokenId) internal {
        IERC721 nft = _powerPassContract;
        if (nft.ownerOf(tokenId) != user) {
            revert PowerPassStakingNotOwner(user, tokenId);
        }

        StakingInfoInternal storage info = _stakingInfo[tokenId];

        if (info.isStaked) {
            revert PowerPassStakingAlreadyStaked(tokenId);
        }

        // Cache timestamp once
        uint64 timestamp = uint64(block.timestamp);

        info.owner = user;
        info.stakedAt = timestamp;
        info.isStaked = true;
        // Snapshot current cumulative rewards as user's starting point
        // User only earns rewards accumulated AFTER this point
        info.rewardsAtStake = info.totalRewards;

        // Cache storage pointer
        uint256[] storage userTokens = _userStakedTokens[user];
        _tokenIndex[tokenId] = userTokens.length;
        userTokens.push(tokenId);

        unchecked {
            ++_totalStaked;
        }

        nft.safeTransferFrom(user, address(this), tokenId);

        emit PowerPassStakingStaked(user, tokenId, timestamp);
    }

    function _unstake(address user, uint256 tokenId) internal {
        StakingInfoInternal storage info = _stakingInfo[tokenId];

        if (!info.isStaked || info.owner != user) {
            revert PowerPassStakingUnauthorized(user, tokenId);
        }

        // Calculate user's earned rewards during their staking period
        // earned = totalRewards - rewardsAtStake (only rewards accumulated while staked)
        uint128 earned = info.totalRewards - info.rewardsAtStake;
        if (earned > 0) {
            _userClaimInfo[user].totalEarned += earned;
        }

        // Reset staking info (but keep totalRewards - it's cumulative history)
        info.isStaked = false;
        info.owner = address(0);
        info.stakedAt = 0;
        // Note: totalRewards is NOT reset - it's the cumulative history of this NFT
        // Note: rewardsAtStake will be set again when next user stakes

        _removeTokenFromUser(user, tokenId);

        unchecked {
            --_totalStaked;
        }

        _powerPassContract.safeTransferFrom(address(this), user, tokenId);

        emit PowerPassStakingUnstaked(user, tokenId, block.timestamp);
    }

    function _removeTokenFromUser(address user, uint256 tokenId) internal {
        uint256[] storage userTokens = _userStakedTokens[user];
        uint256 index = _tokenIndex[tokenId];
        uint256 lastIndex;

        unchecked {
            lastIndex = userTokens.length - 1;
        }

        if (index != lastIndex) {
            uint256 lastTokenId = userTokens[lastIndex];
            userTokens[index] = lastTokenId;
            _tokenIndex[lastTokenId] = index;
        }

        userTokens.pop();
        delete _tokenIndex[tokenId];
    }

    // ============ Internal Functions - Claim Approval ============

    function _approveClaim(uint256 requestId) internal {
        uint128 amount = _approveClaimInternal(requestId);
        ClaimRequestInternal storage req = _claimRequests[requestId];

        emit PowerPassStakingClaimApproved(requestId, req.user, amount, msg.sender, block.timestamp);
    }

    function _approveClaimInternal(uint256 requestId) internal returns (uint128 amount) {
        ClaimRequestInternal storage request = _claimRequests[requestId];

        if (request.user == address(0)) {
            revert PowerPassStakingRequestNotFound(requestId);
        }

        if (request.status != ClaimRequestStatus.Pending) {
            revert PowerPassStakingRequestNotPending(requestId);
        }

        amount = request.amount;
        address user = request.user;

        // Update status
        request.status = ClaimRequestStatus.Approved;

        // Update user claim info
        UserClaimInfoInternal storage claimInfo = _userClaimInfo[user];
        unchecked {
            claimInfo.pendingApproval -= uint64(amount);
            claimInfo.approved += uint64(amount);
        }

        // Remove from pending list
        _removeFromPendingList(requestId);
    }

    function _rejectClaim(uint256 requestId) internal {
        uint128 amount = _rejectClaimInternal(requestId);
        ClaimRequestInternal storage req = _claimRequests[requestId];
        address user = req.user;

        // Delete the request after getting data for event
        _removeRequest(requestId, user);

        emit PowerPassStakingClaimRejected(requestId, user, amount, msg.sender, block.timestamp);
    }

    function _rejectClaimInternal(uint256 requestId) internal returns (uint128 amount) {
        ClaimRequestInternal storage request = _claimRequests[requestId];

        if (request.user == address(0)) {
            revert PowerPassStakingRequestNotFound(requestId);
        }

        if (request.status != ClaimRequestStatus.Pending) {
            revert PowerPassStakingRequestNotPending(requestId);
        }

        amount = request.amount;
        address user = request.user;

        // Update user claim info (release pending amount back to claimable)
        unchecked {
            _userClaimInfo[user].pendingApproval -= uint64(amount);
        }

        // Remove from pending list
        _removeFromPendingList(requestId);

        return amount;
    }

    function _removeRequest(uint256 requestId, address user) internal {
        // Remove from user's active requests
        uint256[] storage userRequests = _userActiveRequests[user];
        uint256 index = _requestIndexInUser[requestId];
        uint256 lastIndex;

        unchecked {
            lastIndex = userRequests.length - 1;
        }

        if (index != lastIndex) {
            uint256 lastRequestId = userRequests[lastIndex];
            userRequests[index] = lastRequestId;
            _requestIndexInUser[lastRequestId] = index;
        }

        userRequests.pop();
        delete _requestIndexInUser[requestId];

        // Delete the request itself
        delete _claimRequests[requestId];
    }

    function _removeFromPendingList(uint256 requestId) internal {
        uint256 indexPlusOne = _pendingRequestIndex[requestId];
        if (indexPlusOne == 0) return; // Not in pending list

        uint256 index = indexPlusOne - 1;
        uint256 lastIndex;

        unchecked {
            lastIndex = _pendingRequestIds.length - 1;
        }

        if (index != lastIndex) {
            uint256 lastRequestId = _pendingRequestIds[lastIndex];
            _pendingRequestIds[index] = lastRequestId;
            _pendingRequestIndex[lastRequestId] = indexPlusOne;
        }

        _pendingRequestIds.pop();
        delete _pendingRequestIndex[requestId];
    }

    // ============ Internal Functions - Orders ============

    function _processOrdersBatch(
        uint256[] calldata tokenIds,
        OrderInfo[][] calldata orders,
        uint64 batchId
    ) internal returns (int256 netRewardChange, uint256 totalOrders) {
        uint256 length = tokenIds.length;
        uint256 rewardBps = _rewardBps;

        for (uint256 i; i < length;) {
            (int256 tokenReward, uint256 orderCount) =
                _processTokenOrders(tokenIds[i], orders[i], rewardBps, batchId);

            netRewardChange += tokenReward;
            totalOrders += orderCount;

            unchecked {
                ++i;
            }
        }
    }

    function _processTokenOrders(
        uint256 tokenId,
        OrderInfo[] calldata tokenOrders,
        uint256 rewardBps,
        uint64 batchId
    ) internal returns (int256 tokenRewardChange, uint256 orderCount) {
        orderCount = tokenOrders.length;
        StakingInfoInternal storage info = _stakingInfo[tokenId];
        uint64 stakedAt = info.stakedAt;

        for (uint256 j; j < orderCount;) {
            OrderInfo calldata order = tokenOrders[j];

            // Note: Order deduplication is handled off-chain
            // Only count if staked during order period
            if (stakedAt != 0 && stakedAt <= order.endTimestamp) {
                // Calculate reward (can be negative for corrections)
                int256 reward = (int256(order.amount) * int256(rewardBps)) / int256(BPS_DENOMINATOR);

                if (reward >= 0) {
                    // Positive reward - add to totalRewards
                    unchecked {
                        info.totalRewards += uint128(uint256(reward));
                    }
                } else {
                    // Negative reward (correction) - subtract with underflow protection
                    uint128 deduction = uint128(uint256(-reward));
                    if (info.totalRewards >= deduction) {
                        unchecked {
                            info.totalRewards -= deduction;
                        }
                    } else {
                        // Cap deduction at available rewards to prevent underflow
                        // Adjust the actual reward to reflect what was actually deducted
                        reward = -int256(uint256(info.totalRewards));
                        info.totalRewards = 0;
                    }
                }

                tokenRewardChange += reward;

                emit PowerPassStakingOrderRewardRecorded(
                    tokenId,
                    order.orderId,
                    order.powernowDeviceId,
                    order.startTimestamp,
                    order.endTimestamp,
                    order.amount,
                    int128(reward),
                    batchId,
                    block.timestamp
                );
            }

            unchecked {
                ++j;
            }
        }
    }

    // ============ Internal Functions - Rewards Calculation ============

    function _getUserTotalRewards(address user) internal view returns (uint256 totalRewards) {
        // 1. Include settled rewards from previously unstaked NFTs
        totalRewards = _userClaimInfo[user].totalEarned;

        // 2. Add rewards from currently staked tokens
        // For each staked NFT, user only earns (totalRewards - rewardsAtStake)
        // i.e., only rewards accumulated during their staking period
        uint256[] storage userTokens = _userStakedTokens[user];
        uint256 length = userTokens.length;

        for (uint256 i; i < length;) {
            StakingInfoInternal storage info = _stakingInfo[userTokens[i]];
            // User's earned = current cumulative - snapshot at stake time
            totalRewards += info.totalRewards - info.rewardsAtStake;
            unchecked {
                ++i;
            }
        }
    }

    function _getClaimableAmount(address user) internal view returns (uint256) {
        uint256 totalRewards = _getUserTotalRewards(user);
        UserClaimInfoInternal storage claimInfo = _userClaimInfo[user];

        uint256 locked = uint256(claimInfo.claimed) + uint256(claimInfo.pendingApproval)
            + uint256(claimInfo.approved);

        return totalRewards > locked ? totalRewards - locked : 0;
    }
}
