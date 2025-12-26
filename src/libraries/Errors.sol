// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// @dev Entity already exists
error EntityAlreadyExists(string entityType, bytes32 entityId);

/// @dev Entity not found
error EntityNotFound(string entityType, bytes32 entityId);

/// @dev Invalid admin address
error InvalidAdminAddress();

/// @dev Empty transaction data
error EmptyTransactionData();

/// @dev Too many transactions
error TooManyTransactions();

/// @dev Order count mismatch
error OrderCountMismatch();

/// @dev Invalid string length
error InvalidStringLength(string field, uint256 maxLength);

/// @dev PowerPass maximum supply exceeded
error PowerPassMaxSupplyExceeded();

/// @dev PowerPass token not found
error PowerPassTokenNotFound();

/// @dev Not owner or approved for PowerPass token
error PowerPassNotOwnerOrApproved();

/// @dev PowerPass whitelist and sales round errors
error PowerPassNoActiveSalesRound();
error PowerPassInvalidSalesConfig();
error PowerPassInsufficientPayment(uint256 required, uint256 provided);
error PowerPassExceedsAllocation(address account, uint256 requested, uint256 remaining);
error PowerPassNoWhitelistAllocation(address account);
error PowerPassInvalidTimestamp(uint256 timestamp);
error PowerPassSnapshotNotTaken();
error PowerPassZeroAddress();
error PowerPassInvalidArrayLength();
error PowerPassInvalidAmount();
error PowerPassStakingContractNotSet();
error PowerPassWithdrawFailed();
error PowerPassPaymentTokenNotSet();
error PowerPassNativePaymentNotSupported();
error PowerPassInvalidDiscountAmount();
error PowerPassDiscountCodeInvalid();
error PowerPassDiscountCodeAlreadyExists(bytes32 codeHash);
error PowerPassCustodialNotWhitelisted(address account);
error PowerPassCustodialExceedsAllocation(address account, uint256 requested, uint256 remaining);
error PowerPassNoActiveRound();
error PowerPassRoundLimitExceeded(uint256 requested, uint256 available);

/// @dev ShareX Wallet errors
error ShareXWalletInvalidUserId(uint256 userId);
error ShareXWalletInvalidWalletId(uint256 walletId);
error ShareXWalletInvalidArrayLength();
error ShareXWalletCallFailed();
error ShareXWalletWithdrawFailed();
error ShareXWalletTransferFailed();
error ShareXWalletMintFailed();
error ShareXWalletBurnFailed();
error ShareXWalletNoRoleToCreateWallet(address account);
error ShareXWalletWalletNotFound();
error ShareXWalletInvalidAdminAddress();
error ShareXWalletPowerPassApprovalFailed(address tokenContract, uint256 tokenId);
error ShareXWalletPowerPassNotOwned(address owner, uint256 tokenId);
error ShareXWalletPowerPassBatchOperationFailed(uint256 index, string reason);
error ShareXWalletStakeFailed();
error ShareXWalletUnstakeFailed();
error ShareXWalletClaimRewardsFailed();

/// @dev ShareX Keys Series errors
error ShareXKeysInvalidTokenId(uint256 tokenId);
error ShareXKeysNoWhitelistAllocation(address account, uint256 tokenId);
error ShareXKeysInvalidArrayLength();
error ShareXKeysZeroAddress();
error ShareXKeysInvalidAmount();
error ShareXKeysExceedsAllocation(
    address account, uint256 tokenId, uint256 requested, uint256 remaining
);
error ShareXKeysNoTokensToMint(address account);

/// @dev ShareX Keys Staking errors
error ShareXStakingZeroAddress();
error ShareXStakingInvalidTokenId(uint256 tokenId);
error ShareXStakingInvalidAmount();
error ShareXStakingInsufficientBalance(
    address account, uint256 tokenId, uint256 requested, uint256 available
);
error ShareXStakingInsufficientStake(
    address account, uint256 tokenId, uint256 requested, uint256 staked
);
error ShareXStakingNoTokensToStake(address account);
error ShareXStakingNoTokensToUnstake(address account);
error ShareXStakingInvalidShareXKeysContract();
error ShareXStakingInvalidArrayLength();
error ShareXStakingRewardCalculationFailed();
error ShareXStakingNoTokensToBurn(address account);

// ShareXKeysStaking Errors
error ShareXKeysStakingZeroAddress();
error ShareXKeysStakingInvalidTokenContract();
error ShareXKeysStakingInvalidAmount();
error ShareXKeysStakingNoNFTToStake(address owner, uint256 tokenId);
error ShareXKeysStakingNFTNotStaked(uint256 tokenId);
error ShareXKeysStakingUnauthorizedCaller(address caller, uint256 tokenId);
error ShareXKeysStakingInvalidBalance(uint256 tokenId, uint256 balance);
error ShareXKeysStakingNoRewardsToHarvest(uint256 tokenId);

// ShareXMomentumBadge Errors
error ShareXMomentumBadgeZeroAddress();
error ShareXMomentumBadgeInvalidArrayLength();
error ShareXMomentumBadgeTokenNotExists(uint256 tokenId);
error ShareXMomentumBadgeUnauthorizedBurn(address caller, uint256 tokenId);

// PowerPassStaking Errors - Core
error PowerPassStakingZeroAddress();
error PowerPassStakingInvalidArrayLength();
error PowerPassStakingNotOwner(address caller, uint256 tokenId);
error PowerPassStakingAlreadyStaked(uint256 tokenId);
error PowerPassStakingNotStaked(uint256 tokenId);
error PowerPassStakingUnauthorized(address caller, uint256 tokenId);
error PowerPassStakingOrderAlreadyProcessed(bytes32 orderId);
error PowerPassStakingInvalidRewardPercentage(uint256 bps);
error PowerPassStakingInsufficientBalance(uint256 required, uint256 available);
error PowerPassStakingPaymentTokenNotSet();
error PowerPassStakingWithdrawFailed();
error PowerPassStakingTransferFailed();

// PowerPassStaking Errors - Claim Request/Approval Flow
error PowerPassStakingClaimAmountExceedsClaimable(uint256 requested, uint256 available);
error PowerPassStakingRequestNotFound(uint256 requestId);
error PowerPassStakingRequestNotPending(uint256 requestId);
error PowerPassStakingRequestNotApproved(uint256 requestId);
error PowerPassStakingNotRequestOwner(uint256 requestId, address expected, address actual);
error PowerPassStakingZeroClaimAmount();
error PowerPassStakingNoApprovedRequests(address user);
