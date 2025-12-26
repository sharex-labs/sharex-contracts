// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Version} from "./DataTypes.sol";

/// @dev Emitted when a partner is registered
event PartnerRegistered(
    uint256 indexed id,
    bytes32 indexed partnerCode,
    bytes32 partnerName,
    bytes2 iso2,
    uint256 timestamp
);

/// @dev Emitted when a merchant is registered
event MerchantRegistered(
    uint256 indexed id,
    bytes32 indexed merchantName,
    bytes32 indexed merchantId,
    bytes2 iso2,
    uint256 timestamp
);

/// @dev Emitted when a device is registered
event DeviceRegistered(
    uint256 indexed id,
    bytes32 indexed deviceId,
    bytes32 deviceType,
    bytes32 partnerCode,
    bytes32 merchantId,
    uint256 timestamp
);

/// @dev Emitted when a transaction batch is uploaded
event TransactionBatchUploaded(
    uint256 indexed batchId,
    bytes32 indexed deviceId,
    uint32 orderCount,
    string totalAmount,
    string dateComparable,
    uint256 timestamp
);

/// @dev Emitted when transaction data is uploaded
event TransactionDataUploaded(uint256 indexed batchId, uint256 transactionCount, uint256 timestamp);

/// @dev Emitted when contract is initialized
event ContractInitialized(address indexed admin, Version version, uint256 timestamp);

/// @dev Emitted when a country is registered
event CountryRegistered(bytes2 indexed iso2, uint256 timestamp);

/// @dev Emitted when a PowerPass NFT is minted
event PowerPassMinted(address indexed to, uint256 indexed tokenId, string tokenURI);

/// @dev Emitted when a PowerPass NFT is burned
event PowerPassBurned(uint256 indexed tokenId);

/// @dev Emitted when PowerPass sales configuration is updated
/// @notice Deprecated: Use PowerPassNewRoundStarted for multi-round support
event PowerPassSalesConfigUpdated(
    uint128 priorityStartTime,
    uint128 priorityEndTime,
    uint128 generalStartTime,
    uint128 generalEndTime,
    uint128 standardPrice,
    uint128 discountCodeDiscount,
    uint256 timestamp
);

/// @dev Emitted when a new PowerPass sales round is started
event PowerPassNewRoundStarted(
    uint64 indexed roundId,
    uint128 priorityStartTime,
    uint128 priorityEndTime,
    uint128 generalStartTime,
    uint128 generalEndTime,
    uint128 standardPrice,
    uint128 discountCodeDiscount,
    uint128 roundSupplyLimit,
    uint256 timestamp
);

/// @dev Emitted when PowerPass NFTs are minted in batch
event PowerPassBatchMinted(
    address indexed to,
    uint256 amount,
    uint256 totalPrice,
    bool indexed isPriorityRound,
    uint256 timestamp
);

/// @dev Emitted when PowerPass whitelist is set for multiple users in a round
event PowerPassBatchWhitelistSet(
    uint64 indexed roundId,
    address[] accounts,
    uint256[] priorityAmounts,
    uint256[] generalAmounts,
    uint256 timestamp
);

/// @dev Emitted when Nova discount allocations are configured for a round
event PowerPassNovaDiscountsSet(
    uint64 indexed roundId, address[] accounts, uint256[] discountAllocations, uint256 timestamp
);

/// @dev Emitted when PowerPass base URI is updated
event PowerPassBaseURIUpdated(string newBaseURI, uint256 timestamp);

/// @dev Emitted when PowerPass funds are withdrawn
event PowerPassFundsWithdrawn(address indexed admin, uint256 amount, uint256 timestamp);

/// @dev Emitted when global discount code amount is updated
event PowerPassDiscountCodeDiscountUpdated(uint256 newDiscount, uint256 timestamp);

/// @dev Emitted when discount code hashes are added
event PowerPassDiscountCodesAdded(bytes32[] codeHashes, uint256 timestamp);

/// @dev Emitted when discount code hashes are removed
event PowerPassDiscountCodesRemoved(bytes32[] codeHashes, uint256 timestamp);

/// @dev Emitted when custodial whitelist allocations are configured
event PowerPassCustodialWhitelistsSet(address[] accounts, uint256[] allocations, uint256 timestamp);

/// @dev Emitted when PowerPass contract is initialized
event PowerPassInitialized(
    address indexed admin, address indexed stakingContract, string baseURI, uint256 timestamp
);

/// @dev Emitted when PowerPass approval is set through ShareX wallet
event PowerPassApprovalSet(
    address indexed tokenContract, address indexed owner, address indexed approved, uint256 tokenId
);

/// @dev Emitted when PowerPass approval for all is set through ShareX wallet
event PowerPassApprovalForAllSet(
    address indexed tokenContract, address indexed owner, address indexed operator, bool approved
);

/// @dev Emitted when PowerPass batch approval is completed through ShareX wallet manager
event PowerPassBatchApproved(
    address indexed tokenContract, address[] owners, uint256[] tokenIds, address indexed operator
);

/// @dev Emitted when PowerPass batch transfer is completed through ShareX wallet manager
event PowerPassBatchTransferred(
    address indexed tokenContract, address[] from, address[] to, uint256[] tokenIds
);

/// @dev Emitted when PowerPass is staked through ShareX wallet
event PowerPassStakedViaWallet(
    address indexed stakingContract,
    address indexed walletAddr,
    uint256 indexed tokenId,
    uint256 timestamp
);

/// @dev Emitted when PowerPass batch is staked through ShareX wallet
event PowerPassBatchStakedViaWallet(
    address indexed stakingContract,
    address indexed walletAddr,
    uint256[] tokenIds,
    uint256 timestamp
);

/// @dev Emitted when PowerPass is unstaked through ShareX wallet
event PowerPassUnstakedViaWallet(
    address indexed stakingContract,
    address indexed walletAddr,
    uint256 indexed tokenId,
    uint256 timestamp
);

/// @dev Emitted when PowerPass batch is unstaked through ShareX wallet
event PowerPassBatchUnstakedViaWallet(
    address indexed stakingContract,
    address indexed walletAddr,
    uint256[] tokenIds,
    uint256 timestamp
);

/// @dev Emitted when staking rewards are claimed through ShareX wallet
event PowerPassRewardsClaimedViaWallet(
    address indexed stakingContract,
    address indexed walletAddr,
    uint256 indexed tokenId,
    uint64 periodId,
    uint256 timestamp
);

/// @dev Emitted when all staking rewards are claimed for user through ShareX wallet
event PowerPassAllRewardsClaimedViaWallet(
    address indexed stakingContract, address indexed walletAddr, uint256 timestamp
);

/// @dev Emitted when a claim request is submitted through ShareX wallet
event PowerPassClaimRequestedViaWallet(
    address indexed stakingContract,
    address indexed walletAddr,
    uint256 indexed requestId,
    uint256 amount,
    uint256 timestamp
);

/// @dev Emitted when a single claim request is fulfilled through ShareX wallet
event PowerPassRewardClaimedViaWallet(
    address indexed stakingContract,
    address indexed walletAddr,
    uint256 indexed requestId,
    uint256 timestamp
);

/// @dev Emitted when whitelist amounts are set for one address in ShareX Keys Series
event ShareXKeysWhitelistsSet(
    address indexed account, uint256 essentiaAmount, uint256 magnaAmount, uint256 novaAmount
);

/// @dev Emitted when batch whitelist amounts are set for all NFT types in ShareX Keys Series
event ShareXKeysBatchWhitelistsSet(
    address[] accounts, uint256[] essentiaAmounts, uint256[] magnaAmounts, uint256[] novaAmounts
);

/// @dev Emitted when ShareX Keys Series NFT is minted
event ShareXKeysMinted(address indexed to, uint256 indexed tokenId, uint256 amount);

/// @dev Emitted when multiple ShareX Keys Series NFTs are minted in batch
event ShareXKeysBatchMinted(address indexed to, uint256[] tokenIds, uint256[] amounts);

/// @dev Emitted when ShareX Keys Series contract is initialized
event ShareXKeysInitialized(address indexed admin, uint256 timestamp);

/// @dev Emitted when ShareX Keys Staking contract is initialized
event ShareXStakingInitialized(
    address indexed admin, address indexed shareXKeysContract, uint256 timestamp
);

/// @dev Emitted when a user stakes tokens
event ShareXStakingStaked(
    address indexed user, uint256 indexed tokenId, uint256 amount, uint256 timestamp
);

/// @dev Emitted when a user unstakes tokens
event ShareXStakingUnstaked(
    address indexed user, uint256 indexed tokenId, uint256 amount, uint256 timestamp
);

/// @dev Emitted when a user stakes all available tokens in batch
event ShareXStakingBatchStaked(
    address indexed user, uint256[] tokenIds, uint256[] amounts, uint256 timestamp
);

/// @dev Emitted when a user unstakes all tokens in batch
event ShareXStakingBatchUnstaked(
    address indexed user, uint256[] tokenIds, uint256[] amounts, uint256 timestamp
);

/// @dev Emitted when a user claims rewards
event ShareXStakingRewardsClaimed(address indexed user, uint256 rewardAmount, uint256 timestamp);

/// @dev Emitted when pool rewards configuration is updated
event ShareXStakingPoolUpdated(uint256 indexed tokenId, uint256 rewardPerBlock, uint256 timestamp);

/// @dev Emitted when emergency withdrawal is performed
event ShareXStakingEmergencyWithdrawal(
    address indexed user, uint256 indexed tokenId, uint256 amount, uint256 timestamp
);

/// @dev Emitted when all tokens for a user are burned by admin
event ShareXStakingTokensBurned(
    address indexed admin,
    address indexed user,
    uint256[] tokenIds,
    uint256[] amounts,
    uint256 timestamp
);

// ShareXMomentumBadge Events
event ShareXMomentumBadgeInitialized(address indexed admin, uint256 timestamp);

event ShareXMomentumBadgeMinted(address indexed to, uint256 indexed tokenId);

event ShareXMomentumBadgeBatchMinted(address[] recipients);

event ShareXMomentumBadgeBurned(uint256 indexed tokenId);

event ShareXMomentumBadgeBatchBurned(uint256[] tokenIds);

// PowerPassStaking Events - Core
event PowerPassStakingInitialized(
    address indexed admin, address indexed powerPassContract, address indexed paymentToken
);

event PowerPassStakingStaked(address indexed user, uint256 indexed tokenId, uint256 timestamp);

event PowerPassStakingBatchStaked(address indexed user, uint256[] tokenIds, uint256 timestamp);

event PowerPassStakingUnstaked(address indexed user, uint256 indexed tokenId, uint256 timestamp);

event PowerPassStakingBatchUnstaked(address indexed user, uint256[] tokenIds, uint256 timestamp);

event PowerPassStakingOrdersUploaded(
    uint256[] tokenIds, uint256 totalOrders, uint256 totalRewardAmount, uint256 timestamp
);

event PowerPassStakingRewardPercentageUpdated(uint256 oldBps, uint256 newBps, uint256 timestamp);

event PowerPassStakingPaymentTokenUpdated(
    address indexed oldToken, address indexed newToken, uint256 timestamp
);

event PowerPassStakingRewardsWithdrawn(address indexed admin, uint256 amount, uint256 timestamp);

event PowerPassStakingEmergencyNFTWithdrawn(
    address indexed admin, uint256 indexed tokenId, address indexed to, uint256 timestamp
);

/// @dev Emitted for each order reward recorded during uploadOrders
/// @notice This event is emitted per order to enable detailed reward tracking
/// @notice orderAmount and rewardAmount can be negative for corrections
event PowerPassStakingOrderRewardRecorded(
    uint256 indexed tokenId,
    bytes32 indexed orderId,
    bytes32 powernowDeviceId,
    uint64 orderStartTime,
    uint64 orderEndTime,
    int128 orderAmount, // Signed to support corrections
    int128 rewardAmount, // Signed to support corrections
    uint64 batchId,
    uint256 timestamp
);

// PowerPassStaking Events - Claim Request/Approval Flow
event PowerPassStakingClaimRequested(
    uint256 indexed requestId, address indexed user, uint128 amount, uint256 timestamp
);

event PowerPassStakingClaimApproved(
    uint256 indexed requestId,
    address indexed user,
    uint128 amount,
    address indexed approver,
    uint256 timestamp
);

event PowerPassStakingClaimRejected(
    uint256 indexed requestId,
    address indexed user,
    uint128 amount,
    address indexed rejector,
    uint256 timestamp
);

event PowerPassStakingRewardsClaimed(
    uint256 indexed requestId, address indexed user, uint128 amount, uint256 timestamp
);

event PowerPassStakingAllApprovedRewardsClaimed(
    address indexed user, uint256[] requestIds, uint128 totalAmount, uint256 timestamp
);

event PowerPassStakingBatchClaimsApproved(
    uint256[] requestIds, address indexed approver, uint128 totalAmount, uint256 timestamp
);

event PowerPassStakingBatchClaimsRejected(
    uint256[] requestIds, address indexed rejector, uint128 totalAmount, uint256 timestamp
);

/// @dev Emitted when a discount code is used during PowerPass minting
event PowerPassDiscountCodeUsed(
    bytes32 indexed codeHash, address indexed user, uint256 quantity, uint256 totalUsageCount
);
