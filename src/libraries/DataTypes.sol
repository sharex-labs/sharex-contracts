// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// @dev Version information structure
struct Version {
    uint8 major;
    uint8 minor;
    uint8 patch;
}

/// @dev Country information structure
struct CountryInfo {
    bytes2 iso2; // ISO2 country code
    uint32 timestamp; // Registration timestamp
}

/// @dev Partner information structure
struct PartnerInfo {
    uint64 id; // Internal ID
    uint32 timestamp; // Registration timestamp
    bytes2 iso2; // ISO2 country code
    string partnerCode; // Partner code
    string verification; // Verification number issued by ShareX
    string partnerName; // Partner name
    string description; // Service description
    string businessType; // Business type
}

/// @dev Merchant information structure
struct MerchantInfo {
    uint64 id; // Internal ID
    uint32 timestamp; // Registration timestamp
    bytes2 iso2; // Country code
    string merchantName; // Merchant name
    string merchantId; // Merchant ID
    string locationId; // City code
    string location; // Location
    string merchantType; // Scene type
    string verification; // Verification number
    string description; // Description
}

/// @dev Device information structure
struct DeviceInfo {
    uint64 id; // Internal ID
    uint32 timestamp; // Registration timestamp
    string deviceId; // Device ID
    string deviceType; // Device type
    string partnerCode; // Partner code
    string merchantId; // Merchant ID
}

/// @dev Transaction batch structure
struct TransactionBatch {
    uint64 id; // Internal ID
    uint32 orderCount; // Order count
    uint32 batchTimestamp; // Batch timestamp
    string deviceId; // Device ID
    string totalAmount; // Total transaction amount
    string dateComparable; // Date in YYYYMMDD format
}

/// @dev Statistics information structure
struct StatsInfo {
    uint64 partnersCount; // Total number of partners
    uint64 merchantsCount; // Total number of merchants
    uint64 devicesCount; // Total number of devices
    uint64 transactionBatchesCount; // Total number of transaction batches
    uint64 countriesCount; // Total number of countries
}

/// @dev Enhanced statistics information structure with descriptive labels
struct DetailedStatsInfo {
    StatsInfo basicStats; // Original numeric statistics
    string[] metricNames; // Descriptive names for each metric
    string[] metricDescriptions; // Detailed descriptions of each metric
    uint256 lastUpdated; // Timestamp when stats were retrieved
    Version contractVersion; // Contract version information
}

/// @dev Parameters structure for registering a partner
struct PartnerParams {
    string partnerCode;
    string partnerName;
    bytes2 iso2;
    string verification;
    string description;
    string businessType;
}

/// @dev Parameters structure for registering a merchant
struct MerchantParams {
    string merchantName;
    string merchantId;
    string description;
    bytes2 iso2;
    string locationId;
    string location;
    string merchantType;
    string verification;
}

/// @dev Parameters structure for registering a device
struct DeviceParams {
    string deviceId;
    string deviceType;
    string partnerCode;
    string merchantId;
}

/// @dev Parameters structure for uploading a transaction batch
struct UploadBatchParams {
    string deviceId;
    string dateComparable;
    uint32 orderCount;
    string totalAmount;
    bytes transactionData;
}

/// @dev Packed counters for efficiency
struct PackedCounters {
    uint64 partnerCounter;
    uint64 merchantCounter;
    uint64 deviceCounter;
    uint64 batchCounter;
    uint64 countriesCounter;
}

/// @dev PowerPass sales configuration structure (gas-optimized packing)
/// @notice Deprecated: Use PowerPassRoundConfig for multi-round support
struct PowerPassSalesConfig {
    uint128 priorityStartTime; // Priority round start timestamp (UTC+8)
    uint128 priorityEndTime; // Priority round end timestamp (UTC+8)
    uint128 generalStartTime; // General round start timestamp (UTC+8)
    uint128 generalEndTime; // General round end timestamp (UTC+8)
    uint128 standardPrice; // Price per NFT in payment token smallest unit
    uint128 discountCodeDiscount; // Global discount applied when redeeming a code
}

/// @dev PowerPass round configuration structure with supply limit (gas-optimized packing)
/// @notice Each round contains priority + general windows with independent whitelist and supply
/// limit
struct PowerPassRoundConfig {
    uint128 priorityStartTime; // Priority window start timestamp
    uint128 priorityEndTime; // Priority window end timestamp
    uint128 generalStartTime; // General window start timestamp
    uint128 generalEndTime; // General window end timestamp
    uint128 standardPrice; // Price per NFT in payment token smallest unit
    uint128 discountCodeDiscount; // Discount applied when redeeming a code
    uint128 roundSupplyLimit; // Max NFTs mintable in this round (0 = unlimited, still capped by
    // MAX_SUPPLY)
    uint128 roundMintedCount; // NFTs minted in this round via Web3 mint
}

/// @dev PowerPass whitelist allocation structure (gas-optimized packing)
struct PowerPassWhitelistInfo {
    uint64 priorityAllocation; // Priority round allocation
    uint64 generalAllocation; // General round allocation (total cap)
    uint64 priorityMinted; // Already minted in priority round
    uint64 generalMinted; // Already minted in general round
    uint64 novaDiscountAllocation; // Allocation eligible for Nova 80% pricing
    uint64 novaDiscountMinted; // NFTs already purchased with Nova discount
}

/// @dev PowerPass mint status for view functions
struct PowerPassMintStatus {
    uint256 priorityRemaining; // Remaining priority allocation
    uint256 generalRemaining; // Remaining general allocation (total cap)
    uint256 novaDiscountRemaining; // Remaining Nova discount allocation
    uint256 standardPrice; // Standard price per NFT
    uint256 novaDiscountPrice; // Discounted price per NFT for Nova holders
    uint256 discountCodeDiscount; // Discount amount when using a valid code
    bool isPriorityActive; // Whether priority round is active
    bool isGeneralActive; // Whether general round is active
    bool hasNovaDiscount; // Whether account is Nova discount eligible
}

/// @dev Custodial whitelist allocation structure for ShareX wallet minting
struct PowerPassCustodialWhitelistInfo {
    uint64 allocation; // Total custodial allocation for an address
    uint64 minted; // Number of custodial mints already consumed
}
