// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {
    CountryInfo,
    DetailedStatsInfo,
    DeviceInfo,
    DeviceParams,
    MerchantInfo,
    MerchantParams,
    PartnerInfo,
    PartnerParams,
    StatsInfo,
    TransactionBatch,
    UploadBatchParams,
    Version
} from "../libraries/DataTypes.sol";

/**
 * @title IDeshare
 * @dev Interface for the Deshare contract
 */
interface IDeshare {
    /**
     * @dev Register a new partner
     * @param params Partner registration parameters
     */
    function registerPartner(PartnerParams calldata params) external;

    /**
     * @dev Register a new merchant
     * @param params Merchant registration parameters
     */
    function registerMerchant(MerchantParams calldata params) external;

    /**
     * @dev Register a new device
     * @param params Device registration parameters
     */
    function registerDevice(DeviceParams calldata params) external;

    /**
     * @dev Upload a transaction batch
     * @param params Upload batch parameters
     */
    function uploadTransactionBatch(UploadBatchParams calldata params) external;

    /**
     * @dev Register a country
     * @param iso2 The ISO2 country code
     */
    function registerCountry(bytes2 iso2) external;

    /**
     * @dev Get the contract version
     * @return version The current version
     */
    function getVersion() external view returns (Version memory);

    /**
     * @dev Get statistics information
     * @return stats The current statistics
     */
    function getStats() external view returns (StatsInfo memory);

    /**
     * @dev Get detailed statistics information with descriptive labels
     * @return detailedStats The detailed statistics with labels and metadata
     */
    function getDetailedStats() external view returns (DetailedStatsInfo memory);

    /**
     * @dev Get partner information by ID
     * @param partnerId The partner ID
     * @return partner The partner information
     */
    function getPartner(uint256 partnerId) external view returns (PartnerInfo memory);

    /**
     * @dev Get partner information by partner code
     * @param partnerCode The partner code
     * @return partner The partner information
     */
    function getPartnerByCode(string calldata partnerCode)
        external
        view
        returns (PartnerInfo memory);

    /**
     * @dev Check if a partner exists by code
     * @param partnerCode The partner code
     * @return exists Whether the partner exists
     */
    function partnerExists(string calldata partnerCode) external view returns (bool);

    /**
     * @dev Get merchant information by ID
     * @param merchantId The merchant ID
     * @return merchant The merchant information
     */
    function getMerchant(uint256 merchantId) external view returns (MerchantInfo memory);

    /**
     * @dev Get merchant information by merchant ID
     * @param merchantId The merchant ID (string)
     * @return merchant The merchant information
     */
    function getMerchantById(string calldata merchantId) external view returns (MerchantInfo memory);

    /**
     * @dev Check if a merchant exists by ID
     * @param merchantId The merchant ID
     * @return exists Whether the merchant exists
     */
    function merchantExists(string calldata merchantId) external view returns (bool);

    /**
     * @dev Get device information by ID
     * @param deviceId The device ID
     * @return device The device information
     */
    function getDevice(uint256 deviceId) external view returns (DeviceInfo memory);

    /**
     * @dev Get device information by device ID
     * @param deviceId The device ID (string)
     * @return device The device information
     */
    function getDeviceById(string calldata deviceId) external view returns (DeviceInfo memory);

    /**
     * @dev Check if a device exists by ID
     * @param deviceId The device ID
     * @return exists Whether the device exists
     */
    function deviceExists(string calldata deviceId) external view returns (bool);

    /**
     * @dev Get transaction batch by ID
     * @param batchId The batch ID
     * @return batch The transaction batch
     */
    function getTransactionBatch(uint256 batchId) external view returns (TransactionBatch memory);

    /**
     * @dev Get country information
     * @param iso2 The ISO2 country code
     * @return country The country information
     */
    function getCountry(bytes2 iso2) external view returns (CountryInfo memory);

    /**
     * @dev Check if a country is registered
     * @param iso2 The ISO2 country code
     * @return exists Whether the country is registered
     */
    function countryExists(bytes2 iso2) external view returns (bool);

    /**
     * @dev Get the number of partners for a given business type
     * @param businessType The business type to query
     * @return The count of partners
     */
    function getPartnerCountByBusinessType(string calldata businessType)
        external
        view
        returns (uint256);

    /**
     * @dev Get the number of merchants for a given region
     * @param iso2 The ISO2 country code
     * @param locationId The location ID (e.g., city identifier)
     * @return The count of merchants
     */
    function getMerchantCountByRegion(bytes2 iso2, string calldata locationId)
        external
        view
        returns (uint256);

    /**
     * @dev Retrieves transaction data for a batch
     * @param batchId The batch ID to retrieve data for
     * @return jsonData The transaction data as JSON string
     */
    function getTransactionData(uint256 batchId) external view returns (string memory jsonData);
}
