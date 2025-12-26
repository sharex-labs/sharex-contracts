// SPDX-License-Identifier: MIT
// solhint-disable function-max-lines
pragma solidity 0.8.24;

import {Deshare} from "../../src/Deshare.sol";
import {
    CountryInfo,
    DeviceParams,
    MerchantParams,
    PartnerParams,
    StatsInfo,
    TransactionBatch,
    UploadBatchParams
} from "../../src/libraries/DataTypes.sol";

import {EntityAlreadyExists} from "../../src/libraries/Errors.sol";
import {CountryRegistered} from "../../src/libraries/Events.sol";
import {
    TransparentUpgradeableProxy
} from "@openzeppelin/contracts/proxy/transparent/TransparentUpgradeableProxy.sol";

import {EncryptionTestHelpers} from "../helpers/EncryptionTestHelpers.sol";
import {LibZip} from "@solady/utils/LibZip.sol";

contract IntegrationTest is EncryptionTestHelpers {
    bytes32 public constant OPERATOR_ROLE = keccak256("OPERATOR_ROLE");

    address public constant ADMIN = address(0x1111);
    address public constant OPERATOR = address(0x2222);

    Deshare public deshare;

    function setUp() public {
        // Deploy implementation
        Deshare implementation = new Deshare(ADMIN);

        // Deploy proxy with initialization
        bytes memory initData = abi.encodeWithSignature("initialize(address)", ADMIN);
        TransparentUpgradeableProxy proxy = new TransparentUpgradeableProxy(
            address(implementation),
            ADMIN, // proxy admin owner
            initData
        );

        // Cast proxy to Deshare interface
        deshare = Deshare(payable(address(proxy)));

        vm.startPrank(ADMIN);
        deshare.grantRole(OPERATOR_ROLE, OPERATOR);
        vm.stopPrank();
    }

    function testRegisterCountryAndStats() public {
        vm.expectEmit(true, false, false, true);
        emit CountryRegistered(bytes2("US"), block.timestamp);

        vm.prank(OPERATOR);
        deshare.registerCountry(bytes2("US"));

        CountryInfo memory country = deshare.getCountry(bytes2("US"));
        assertEq(country.iso2, bytes2("US"));
        assertEq(country.timestamp, block.timestamp);

        assertTrue(deshare.countryExists(bytes2("US")));

        StatsInfo memory stats = deshare.getStats();
        assertEq(stats.countriesCount, 1);
    }

    function testStatisticsPartnerCounts() public {
        PartnerParams memory partner1 = PartnerParams({
            partnerCode: "RETAIL001",
            partnerName: "Retail Partner One",
            iso2: "US",
            verification: "VERIFIED123",
            description: "First retail partner",
            businessType: "Retail"
        });

        PartnerParams memory partner2 = PartnerParams({
            partnerCode: "FOOD001",
            partnerName: "Food Partner One",
            iso2: "CA",
            verification: "VERIFIED456",
            description: "First food partner",
            businessType: "Food & Beverage"
        });

        PartnerParams memory partner3 = PartnerParams({
            partnerCode: "RETAIL002",
            partnerName: "Retail Partner Two",
            iso2: "GB",
            verification: "VERIFIED789",
            description: "Second retail partner",
            businessType: "Retail"
        });

        vm.startPrank(OPERATOR);
        deshare.registerPartner(partner1);
        deshare.registerPartner(partner2);
        deshare.registerPartner(partner3);
        vm.stopPrank();

        uint256 retailCount = deshare.getPartnerCountByBusinessType("Retail");
        assertEq(retailCount, 2);

        uint256 foodCount = deshare.getPartnerCountByBusinessType("Food & Beverage");
        assertEq(foodCount, 1);

        uint256 nonExistentCount = deshare.getPartnerCountByBusinessType("Technology");
        assertEq(nonExistentCount, 0);

        StatsInfo memory stats = deshare.getStats();
        assertEq(stats.partnersCount, 3);
    }

    function testStatisticsMerchantCounts() public {
        MerchantParams memory merchant1 = MerchantParams({
            merchantName: "NYC Coffee Shop",
            merchantId: "MERCHANT_NYC_001",
            description: "Coffee shop in NYC",
            iso2: "US",
            locationId: "NYC_MANHATTAN",
            location: "Manhattan, New York",
            merchantType: "Food & Beverage",
            verification: "VERIFIED_NYC_001"
        });

        MerchantParams memory merchant2 = MerchantParams({
            merchantName: "NYC Electronics Store",
            merchantId: "MERCHANT_NYC_002",
            description: "Electronics store in NYC",
            iso2: "US",
            locationId: "NYC_MANHATTAN",
            location: "Manhattan, New York",
            merchantType: "Electronics",
            verification: "VERIFIED_NYC_002"
        });

        MerchantParams memory merchant3 = MerchantParams({
            merchantName: "LA Restaurant",
            merchantId: "MERCHANT_LA_001",
            description: "Restaurant in LA",
            iso2: "US",
            locationId: "LA_DOWNTOWN",
            location: "Downtown, Los Angeles",
            merchantType: "Food & Beverage",
            verification: "VERIFIED_LA_001"
        });

        vm.startPrank(OPERATOR);
        deshare.registerMerchant(merchant1);
        deshare.registerMerchant(merchant2);
        deshare.registerMerchant(merchant3);
        vm.stopPrank();

        uint256 nycManhattanCount = deshare.getMerchantCountByRegion(bytes2("US"), "NYC_MANHATTAN");
        assertEq(nycManhattanCount, 2);

        uint256 laDowntownCount = deshare.getMerchantCountByRegion(bytes2("US"), "LA_DOWNTOWN");
        assertEq(laDowntownCount, 1);

        uint256 nonExistentLocationCount =
            deshare.getMerchantCountByRegion(bytes2("US"), "SF_DOWNTOWN");
        assertEq(nonExistentLocationCount, 0);

        uint256 nonExistentCountryCount =
            deshare.getMerchantCountByRegion(bytes2("CA"), "NYC_MANHATTAN");
        assertEq(nonExistentCountryCount, 0);

        StatsInfo memory stats = deshare.getStats();
        assertEq(stats.merchantsCount, 3);
    }

    function testCompleteTransactionBatchWithNftData() public {
        PartnerParams memory partner = PartnerParams({
            partnerCode: "PARTNER001",
            partnerName: "Test Partner",
            iso2: "US",
            verification: "VER123",
            description: "Test Description",
            businessType: "Retail"
        });

        MerchantParams memory merchant = MerchantParams({
            merchantName: "Test Merchant",
            merchantId: "MERCHANT001",
            description: "Test merchant description",
            iso2: "US",
            locationId: "NYC001",
            location: "New York City",
            merchantType: "Retail",
            verification: "VER123"
        });

        DeviceParams memory device = DeviceParams({
            deviceId: "DEVICE001",
            deviceType: "POS_TERMINAL",
            partnerCode: "PARTNER001",
            merchantId: "MERCHANT001"
        });

        string memory testJson = string.concat(
            "{\"transactions\":[{\"userId\":\"USER001\",\"nftReward\":\"50000000000000000000\",",
            "\"nftOwner\":\"0x0000000000000000000000000000000000005678\",",
            "\"nftAddress\":\"0x0000000000000000000000000000000000001234\",\"amount\":\"150\"},",
            "{\"userId\":\"USER002\",\"amount\":\"75\"}]}"
        );
        bytes memory compressedData = LibZip.flzCompress(bytes(testJson));

        uint32 dateComparable = 20231115;
        uint32 orderCount = 2;
        uint128 totalAmount = 225;

        vm.startPrank(OPERATOR);
        deshare.registerPartner(partner);
        deshare.registerMerchant(merchant);
        deshare.registerDevice(device);
        UploadBatchParams memory batchParams = UploadBatchParams({
            deviceId: "DEVICE001",
            dateComparable: _encryptDate(dateComparable),
            orderCount: orderCount,
            totalAmount: _encryptAmount(totalAmount),
            transactionData: compressedData
        });
        deshare.uploadTransactionBatch(batchParams);
        vm.stopPrank();

        TransactionBatch memory batch = deshare.getTransactionBatch(1);
        assertEq(batch.id, 1);
        assertEq(batch.orderCount, 2);
        assertEq(batch.totalAmount, _encryptAmount(totalAmount));
        assertEq(batch.dateComparable, _encryptDate(dateComparable));

        // Verify transaction data can be retrieved and decompressed
        string memory retrievedJson = deshare.getTransactionData(1);
        assertEq(keccak256(bytes(retrievedJson)), keccak256(bytes(testJson)));

        StatsInfo memory stats = deshare.getStats();
        assertEq(stats.partnersCount, 1);
        assertEq(stats.merchantsCount, 1);
        assertEq(stats.devicesCount, 1);
        assertEq(stats.transactionBatchesCount, 1);
    }

    function testCompleteWorkflowWithCountry() public {
        vm.prank(OPERATOR);
        deshare.registerCountry(bytes2("US"));

        assertTrue(deshare.countryExists(bytes2("US")));
        assertFalse(deshare.countryExists(bytes2("CA")));

        CountryInfo memory country = deshare.getCountry(bytes2("US"));
        assertEq(country.iso2, bytes2("US"));
        assertEq(country.timestamp, block.timestamp);
    }

    function testCountryRegistrationValidation() public {
        vm.startPrank(OPERATOR);

        deshare.registerCountry(bytes2("US"));

        vm.expectRevert(
            abi.encodeWithSelector(EntityAlreadyExists.selector, "country", bytes32(bytes2("US")))
        );
        deshare.registerCountry(bytes2("US"));

        vm.stopPrank();
    }

    function testGetStatsComprehensive() public {
        StatsInfo memory initialStats = deshare.getStats();
        assertEq(initialStats.partnersCount, 0);
        assertEq(initialStats.merchantsCount, 0);
        assertEq(initialStats.devicesCount, 0);
        assertEq(initialStats.transactionBatchesCount, 0);
        assertEq(initialStats.countriesCount, 0);

        vm.prank(OPERATOR);
        deshare.registerCountry(bytes2("US"));

        StatsInfo memory statsWithCountry = deshare.getStats();
        assertEq(statsWithCountry.countriesCount, 1);
        assertEq(statsWithCountry.partnersCount, 0);
        assertEq(statsWithCountry.merchantsCount, 0);
        assertEq(statsWithCountry.devicesCount, 0);
        assertEq(statsWithCountry.transactionBatchesCount, 0);
    }
}
