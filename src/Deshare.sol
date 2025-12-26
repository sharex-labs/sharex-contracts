// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {IDeshare} from "./interfaces/IDeshare.sol";
import {AccessControl} from "@openzeppelin/contracts/access/AccessControl.sol";
import {Initializable} from "@openzeppelin/contracts/proxy/utils/Initializable.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {LibZip} from "@solady/utils/LibZip.sol";

import {
    CountryInfo,
    DetailedStatsInfo,
    DeviceInfo,
    DeviceParams,
    MerchantInfo,
    MerchantParams,
    PackedCounters,
    PartnerInfo,
    PartnerParams,
    StatsInfo,
    TransactionBatch,
    UploadBatchParams,
    Version
} from "./libraries/DataTypes.sol";

import {
    MAX_BATCH_SIZE,
    MAX_PARTNER_DESCRIPTION_LENGTH,
    MAX_PARTNER_NAME_LENGTH,
    OPERATOR_ROLE
} from "./libraries/Constants.sol";
import {
    EmptyTransactionData,
    EntityAlreadyExists,
    EntityNotFound,
    InvalidAdminAddress,
    InvalidStringLength,
    OrderCountMismatch,
    TooManyTransactions
} from "./libraries/Errors.sol";
import {
    ContractInitialized,
    CountryRegistered,
    DeviceRegistered,
    MerchantRegistered,
    PartnerRegistered,
    TransactionBatchUploaded,
    TransactionDataUploaded
} from "./libraries/Events.sol";

/**
 * @title Deshare Contract
 * @dev Core business logic contract for Deshare ecosystem data management
 * @notice Handles partner, merchant, device registration and transaction processing
 */
contract Deshare is Initializable, AccessControl, ReentrancyGuard, IDeshare {
    // State Variables
    /// @dev Core system state including version
    Version private _version;

    /// @dev Packed counters instance
    PackedCounters private _counters;

    /// @dev Mapping from partner ID to partner information
    mapping(uint256 partnerId => PartnerInfo partner) private _partners;

    /// @dev Mapping from partner code hash to partner ID
    mapping(bytes32 partnerCode => uint256 partnerId) private _partnerCodeToId;

    /// @dev Mapping from merchant ID to merchant information
    mapping(uint256 merchantId => MerchantInfo merchant) private _merchants;

    /// @dev Mapping from merchant ID hash to internal ID
    mapping(bytes32 merchantId => uint256 id) private _merchantIdToId;

    /// @dev Mapping from device ID to device information
    mapping(uint256 deviceId => DeviceInfo device) private _devices;

    /// @dev Mapping from device ID hash to internal ID
    mapping(bytes32 deviceId => uint256 id) private _deviceIdToId;

    /// @dev Mapping from batch ID to transaction batch information
    mapping(uint256 batchId => TransactionBatch batch) private _transactionBatches;

    /// @dev Mapping from batch ID to transaction data
    mapping(uint256 batchId => bytes transactionData) private _transactionData;

    /// @dev Mapping from ISO2 country code to country information
    mapping(bytes2 iso2 => CountryInfo country) private _countries;

    /// @dev Mapping from business type hash to partner count
    mapping(bytes32 businessTypeHash => uint256 count) private _partnerStatsByBusinessType;

    /// @dev Mapping from country code and location ID hash to merchant count
    mapping(bytes2 iso2 => mapping(bytes32 locationIdHash => uint256 count)) private
        _merchantStatsByRegion;

    /**
     * @dev Constructor that disables initializers to prevent implementation initialization
     * @param admin Address for validation (required but not used in implementation)
     */
    constructor(address admin) payable {
        if (admin == address(0)) {
            revert InvalidAdminAddress();
        }

        // Disable initializers for the implementation contract
        _disableInitializers();
    }

    /**
     * @dev Initialize the Deshare proxy
     * @param admin Address that will be granted admin and operator roles
     */
    // solhint-disable-next-line ordering
    function initialize(address admin) external payable initializer {
        if (admin == address(0)) {
            revert InvalidAdminAddress();
        }

        // Setup roles for proxy
        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(OPERATOR_ROLE, admin);

        // Initialize system state for proxy
        _version = Version({major: 1, minor: 0, patch: 0});

        // Pre-increment counters to avoid zero-to-one writes
        _counters.partnerCounter = 0;
        _counters.merchantCounter = 0;
        _counters.deviceCounter = 0;
        _counters.batchCounter = 0;
        _counters.countriesCounter = 0;

        emit ContractInitialized(admin, _version, block.timestamp);
    }

    /**
     * @inheritdoc IDeshare
     */
    function registerPartner(PartnerParams calldata params)
        external
        override
        onlyRole(OPERATOR_ROLE)
    {
        if (bytes(params.partnerName).length > MAX_PARTNER_NAME_LENGTH) {
            revert InvalidStringLength("partnerName", MAX_PARTNER_NAME_LENGTH);
        }

        if (bytes(params.description).length > MAX_PARTNER_DESCRIPTION_LENGTH) {
            revert InvalidStringLength("description", MAX_PARTNER_DESCRIPTION_LENGTH);
        }

        bytes32 partnerCodeHash = keccak256(abi.encodePacked(params.partnerCode));

        if (_partnerCodeToId[partnerCodeHash] != 0) {
            revert EntityAlreadyExists("partner", partnerCodeHash);
        }

        uint64 partnerId;
        {
            unchecked {
                _counters.partnerCounter++;
                partnerId = _counters.partnerCounter;
            }

            PartnerInfo storage partner = _partners[partnerId];
            partner.id = partnerId;
            partner.partnerCode = params.partnerCode;
            partner.verification = params.verification;
            partner.timestamp = uint32(block.timestamp);
            partner.iso2 = params.iso2;
            partner.partnerName = params.partnerName;
            partner.description = params.description;
            partner.businessType = params.businessType;

            _partnerCodeToId[partnerCodeHash] = partnerId;

            unchecked {
                ++_partnerStatsByBusinessType[keccak256(abi.encodePacked(params.businessType))];
            }
        }

        emit PartnerRegistered(
            partnerId,
            partnerCodeHash,
            keccak256(abi.encodePacked(params.partnerName)),
            params.iso2,
            block.timestamp
        );
    }

    /**
     * @inheritdoc IDeshare
     */
    function registerMerchant(MerchantParams calldata params)
        external
        override
        onlyRole(OPERATOR_ROLE)
    {
        bytes32 merchantIdHash = keccak256(abi.encodePacked(params.merchantId));

        if (_merchantIdToId[merchantIdHash] != 0) {
            revert EntityAlreadyExists("merchant", merchantIdHash);
        }

        uint64 id;
        {
            unchecked {
                _counters.merchantCounter++;
                id = _counters.merchantCounter;
            }

            bytes2 iso2 = params.iso2;
            bytes32 locationIdHash = keccak256(abi.encodePacked(params.locationId));

            MerchantInfo storage merchant = _merchants[id];
            merchant.id = id;
            merchant.merchantName = params.merchantName;
            merchant.merchantId = params.merchantId;
            merchant.locationId = params.locationId;
            merchant.location = params.location;
            merchant.merchantType = params.merchantType;
            merchant.verification = params.verification;
            merchant.timestamp = uint32(block.timestamp);
            merchant.iso2 = iso2;
            merchant.description = params.description;

            _merchantIdToId[merchantIdHash] = id;

            unchecked {
                ++_merchantStatsByRegion[iso2][locationIdHash];
            }
        }

        emit MerchantRegistered(
            id,
            keccak256(abi.encodePacked(params.merchantName)),
            merchantIdHash,
            params.iso2,
            block.timestamp
        );
    }

    /**
     * @inheritdoc IDeshare
     */
    function registerDevice(DeviceParams calldata params)
        external
        override
        onlyRole(OPERATOR_ROLE)
    {
        // Validate device and dependencies
        {
            bytes32 deviceIdHash = keccak256(abi.encodePacked(params.deviceId));
            bytes32 partnerCodeHash = keccak256(abi.encodePacked(params.partnerCode));
            bytes32 merchantIdHash = keccak256(abi.encodePacked(params.merchantId));

            if (_deviceIdToId[deviceIdHash] != 0) {
                revert EntityAlreadyExists("device", deviceIdHash);
            }

            // Verify dependencies exist
            if (_partnerCodeToId[partnerCodeHash] == 0) {
                revert EntityNotFound("partner", partnerCodeHash);
            }
            if (_merchantIdToId[merchantIdHash] == 0) {
                revert EntityNotFound("merchant", merchantIdHash);
            }

            uint64 id;
            unchecked {
                _counters.deviceCounter++;
                id = _counters.deviceCounter;
            }

            DeviceInfo storage device = _devices[id];
            device.id = id;
            device.deviceId = params.deviceId;
            device.deviceType = params.deviceType;
            device.partnerCode = params.partnerCode;
            device.merchantId = params.merchantId;
            device.timestamp = uint32(block.timestamp);

            _deviceIdToId[deviceIdHash] = id;

            emit DeviceRegistered(
                id,
                deviceIdHash,
                keccak256(abi.encodePacked(params.deviceType)),
                partnerCodeHash,
                merchantIdHash,
                block.timestamp
            );
        }
    }

    /**
     * @inheritdoc IDeshare
     */
    function uploadTransactionBatch(UploadBatchParams calldata params)
        external
        override
        onlyRole(OPERATOR_ROLE)
        nonReentrant
    {
        // Validate inputs
        bytes32 deviceIdHash = _validateUploadBatchParams(params);

        // Create batch and store details
        uint64 batchId = _createTransactionBatch(params);

        // Store transaction data
        _storeTransactionData(batchId, params.transactionData);

        // Emit events
        _emitBatchEvents(batchId, deviceIdHash, params);
    }

    /**
     * @inheritdoc IDeshare
     */
    function registerCountry(bytes2 iso2) external override onlyRole(OPERATOR_ROLE) {
        if (_countries[iso2].timestamp != 0) {
            revert EntityAlreadyExists("country", bytes32(iso2));
        }

        uint32 timestamp = uint32(block.timestamp);
        unchecked {
            _counters.countriesCounter++;
        }

        CountryInfo storage country = _countries[iso2];
        country.iso2 = iso2;
        country.timestamp = timestamp;

        emit CountryRegistered(iso2, timestamp);
    }

    /**
     * @inheritdoc IDeshare
     */
    function getVersion() external view override returns (Version memory) {
        return _version;
    }

    /**
     * @inheritdoc IDeshare
     */
    function getStats() external view override returns (StatsInfo memory stats) {
        PackedCounters storage counters = _counters;
        stats = StatsInfo({
            partnersCount: counters.partnerCounter,
            merchantsCount: counters.merchantCounter,
            devicesCount: counters.deviceCounter,
            transactionBatchesCount: counters.batchCounter,
            countriesCount: counters.countriesCounter
        });
    }

    /**
     * @inheritdoc IDeshare
     */
    function getDetailedStats()
        external
        view
        override
        returns (DetailedStatsInfo memory detailedStats)
    {
        PackedCounters storage counters = _counters;

        // Create basic stats
        StatsInfo memory basicStats = StatsInfo({
            partnersCount: counters.partnerCounter,
            merchantsCount: counters.merchantCounter,
            devicesCount: counters.deviceCounter,
            transactionBatchesCount: counters.batchCounter,
            countriesCount: counters.countriesCounter
        });

        // Create metric names array
        string[] memory metricNames = new string[](5);
        metricNames[0] = "Partners";
        metricNames[1] = "Merchants";
        metricNames[2] = "Devices";
        metricNames[3] = "Transaction Batches";
        metricNames[4] = "Countries";

        // Create detailed descriptions array
        string[] memory metricDescriptions = new string[](5);
        metricDescriptions[0] = "Total number of registered business partners in the ecosystem";
        metricDescriptions[1] = "Total number of registered merchants across all regions";
        metricDescriptions[2] = "Total number of registered devices connected to the network";
        metricDescriptions[3] = "Total number of processed transaction batches";
        metricDescriptions[4] = "Total number of countries with registered entities";

        // Construct detailed stats
        detailedStats = DetailedStatsInfo({
            basicStats: basicStats,
            metricNames: metricNames,
            metricDescriptions: metricDescriptions,
            lastUpdated: block.timestamp,
            contractVersion: _version
        });
    }

    /**
     * @inheritdoc IDeshare
     */
    function getPartner(uint256 partnerId) external view override returns (PartnerInfo memory) {
        if (partnerId == 0 || partnerId > _counters.partnerCounter) {
            revert EntityNotFound("partner", bytes32(partnerId));
        }
        return _partners[partnerId];
    }

    /**
     * @inheritdoc IDeshare
     */
    function getPartnerByCode(string calldata partnerCode)
        external
        view
        override
        returns (PartnerInfo memory)
    {
        bytes32 partnerCodeHash = keccak256(abi.encodePacked(partnerCode));
        uint256 partnerId = _partnerCodeToId[partnerCodeHash];
        if (partnerId == 0) {
            revert EntityNotFound("partner", partnerCodeHash);
        }
        return _partners[partnerId];
    }

    /**
     * @inheritdoc IDeshare
     */
    function partnerExists(string calldata partnerCode)
        external
        view
        override
        returns (bool exists)
    {
        bytes32 partnerCodeHash = keccak256(abi.encodePacked(partnerCode));
        exists = _partnerCodeToId[partnerCodeHash] != 0;
    }

    /**
     * @inheritdoc IDeshare
     */
    function getMerchant(uint256 merchantId) external view override returns (MerchantInfo memory) {
        if (merchantId == 0 || merchantId > _counters.merchantCounter) {
            revert EntityNotFound("merchant", bytes32(merchantId));
        }
        return _merchants[merchantId];
    }

    /**
     * @inheritdoc IDeshare
     */
    function getMerchantById(string calldata merchantId)
        external
        view
        override
        returns (MerchantInfo memory)
    {
        bytes32 merchantIdHash = keccak256(abi.encodePacked(merchantId));
        uint256 id = _merchantIdToId[merchantIdHash];
        if (id == 0) {
            revert EntityNotFound("merchant", merchantIdHash);
        }
        return _merchants[id];
    }

    /**
     * @inheritdoc IDeshare
     */
    function merchantExists(string calldata merchantId)
        external
        view
        override
        returns (bool exists)
    {
        bytes32 merchantIdHash = keccak256(abi.encodePacked(merchantId));
        exists = _merchantIdToId[merchantIdHash] != 0;
    }

    /**
     * @inheritdoc IDeshare
     */
    function getDevice(uint256 deviceId) external view override returns (DeviceInfo memory) {
        if (deviceId == 0 || deviceId > _counters.deviceCounter) {
            revert EntityNotFound("device", bytes32(deviceId));
        }
        return _devices[deviceId];
    }

    /**
     * @inheritdoc IDeshare
     */
    function getDeviceById(string calldata deviceId)
        external
        view
        override
        returns (DeviceInfo memory)
    {
        bytes32 deviceIdHash = keccak256(abi.encodePacked(deviceId));
        uint256 id = _deviceIdToId[deviceIdHash];
        if (id == 0) {
            revert EntityNotFound("device", deviceIdHash);
        }
        return _devices[id];
    }

    /**
     * @inheritdoc IDeshare
     */
    function deviceExists(string calldata deviceId) external view override returns (bool exists) {
        bytes32 deviceIdHash = keccak256(abi.encodePacked(deviceId));
        exists = _deviceIdToId[deviceIdHash] != 0;
    }

    /**
     * @inheritdoc IDeshare
     */
    function getTransactionBatch(uint256 batchId)
        external
        view
        override
        returns (TransactionBatch memory)
    {
        if (batchId == 0 || batchId > _counters.batchCounter) {
            revert EntityNotFound("batch", bytes32(batchId));
        }
        return _transactionBatches[batchId];
    }

    /**
     * @inheritdoc IDeshare
     */
    function getTransactionData(uint256 batchId)
        external
        view
        override
        returns (string memory jsonData)
    {
        if (batchId == 0 || batchId > _counters.batchCounter) {
            revert EntityNotFound("batch", bytes32(batchId));
        }

        bytes memory compressedData = _transactionData[batchId];
        if (compressedData.length == 0) {
            return "";
        }

        bytes memory decompressedData = LibZip.flzDecompress(compressedData);
        return string(decompressedData);
    }

    /**
     * @inheritdoc IDeshare
     */
    function getCountry(bytes2 iso2) external view override returns (CountryInfo memory) {
        CountryInfo memory country = _countries[iso2];
        if (country.timestamp == 0) {
            revert EntityNotFound("country", bytes32(iso2));
        }
        return country;
    }

    /**
     * @inheritdoc IDeshare
     */
    function countryExists(bytes2 iso2) external view override returns (bool exists) {
        exists = _countries[iso2].timestamp != 0;
    }

    /**
     * @inheritdoc IDeshare
     */
    function getPartnerCountByBusinessType(string calldata businessType)
        external
        view
        override
        returns (uint256 count)
    {
        bytes32 businessTypeHash = keccak256(abi.encodePacked(businessType));
        count = _partnerStatsByBusinessType[businessTypeHash];
    }

    /**
     * @inheritdoc IDeshare
     */
    function getMerchantCountByRegion(bytes2 iso2, string calldata locationId)
        external
        view
        override
        returns (uint256 count)
    {
        bytes32 locationIdHash = keccak256(abi.encodePacked(locationId));
        count = _merchantStatsByRegion[iso2][locationIdHash];
    }

    /**
     * @dev Returns the count of registered countries
     * @return count The number of registered countries
     */
    function _getCountriesCount() internal view returns (uint256 count) {
        count = _counters.countriesCounter;
    }

    /**
     * @dev Creates and stores a new transaction batch
     * @param params The upload batch parameters
     * @return batchId The ID of the created batch
     */
    function _createTransactionBatch(UploadBatchParams calldata params)
        private
        returns (uint64 batchId)
    {
        uint32 timestamp = uint32(block.timestamp);
        unchecked {
            _counters.batchCounter++;
            batchId = _counters.batchCounter;
        }

        TransactionBatch storage batch = _transactionBatches[batchId];
        batch.id = batchId;
        batch.deviceId = params.deviceId;
        batch.totalAmount = params.totalAmount;
        batch.dateComparable = params.dateComparable;
        batch.orderCount = params.orderCount;
        batch.batchTimestamp = timestamp;
    }

    /**
     * @dev Stores transaction data for a batch
     * @param batchId The batch ID to store data for
     * @param transactionData The transaction data to store
     */
    function _storeTransactionData(uint64 batchId, bytes calldata transactionData) private {
        _transactionData[batchId] = transactionData;
    }

    /**
     * @dev Emits events for transaction batch upload
     * @param batchId The batch ID
     * @param deviceIdHash The hash of the device ID
     * @param params The upload batch parameters
     */
    function _emitBatchEvents(
        uint64 batchId,
        bytes32 deviceIdHash,
        UploadBatchParams calldata params
    ) private {
        emit TransactionBatchUploaded(
            batchId,
            deviceIdHash,
            params.orderCount,
            params.totalAmount,
            params.dateComparable,
            block.timestamp
        );
        emit TransactionDataUploaded(batchId, params.orderCount, block.timestamp);
    }

    /**
     * @dev Validates the upload batch parameters
     * @param params The upload batch parameters to validate
     * @return deviceIdHash The hash of the device ID for later use
     */
    function _validateUploadBatchParams(UploadBatchParams calldata params)
        private
        view
        returns (bytes32 deviceIdHash)
    {
        if (params.transactionData.length == 0) {
            revert EmptyTransactionData();
        }
        if (params.orderCount == 0) {
            revert OrderCountMismatch();
        }
        if (params.orderCount > MAX_BATCH_SIZE) {
            revert TooManyTransactions();
        }
        deviceIdHash = keccak256(abi.encodePacked(params.deviceId));
        if (_deviceIdToId[deviceIdHash] == 0) {
            revert EntityNotFound("device", deviceIdHash);
        }
    }
}
