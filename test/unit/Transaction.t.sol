// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Deshare} from "../../src/Deshare.sol";
import {
    DeviceParams,
    MerchantParams,
    PartnerParams,
    StatsInfo,
    TransactionBatch,
    UploadBatchParams
} from "../../src/libraries/DataTypes.sol";
import {LibZip} from "@solady/utils/LibZip.sol";

import {
    EmptyTransactionData,
    EntityNotFound,
    OrderCountMismatch,
    TooManyTransactions
} from "../../src/libraries/Errors.sol";
import {TransactionBatchUploaded, TransactionDataUploaded} from "../../src/libraries/Events.sol";

import {EncryptionTestHelpers} from "../helpers/EncryptionTestHelpers.sol";
import {
    TransparentUpgradeableProxy
} from "@openzeppelin/contracts/proxy/transparent/TransparentUpgradeableProxy.sol";
import {console2 as console} from "forge-std/console2.sol";

contract DeshareTransactionTest is EncryptionTestHelpers {
    bytes32 public constant OPERATOR_ROLE = keccak256("OPERATOR_ROLE");

    // ================================================================
    // State Variables
    // ================================================================

    Deshare public deshare;

    address public admin = makeAddr("admin");
    address public operator = makeAddr("operator");
    address public user = makeAddr("user");

    function setUp() public {
        // Deploy implementation
        Deshare implementation = new Deshare(admin);

        // Deploy proxy with initialization
        bytes memory initData = abi.encodeWithSignature("initialize(address)", admin);
        TransparentUpgradeableProxy proxy = new TransparentUpgradeableProxy(
            address(implementation),
            admin, // proxy admin owner
            initData
        );

        // Cast proxy to Deshare interface
        deshare = Deshare(payable(address(proxy)));

        vm.startPrank(admin);
        deshare.grantRole(OPERATOR_ROLE, operator);
        vm.stopPrank();

        // Register dependencies for transaction tests
        _registerTestPartner();
        _registerTestMerchant();
        _registerTestDevice();
    }

    function testUploadTransactionBatchSuccess() public {
        string memory testJson = "{\"transactions\":[{\"userId\":\"USER001\",\"amount\":\"150\"}]}";
        bytes memory compressedData = LibZip.flzCompress(bytes(testJson));

        // Simulate encrypted values for sensitive data (dateComparable and totalAmount)
        // In production, these values would be encrypted on the business side before being sent to
        // the contract
        uint32 rawDate = 20231115;
        uint128 rawAmount = 225;
        (string memory encryptedDate, string memory encryptedAmount) =
            _getExpectedEncryptedValues(rawDate, rawAmount);

        vm.expectEmit(true, true, false, true);
        emit TransactionBatchUploaded(
            1,
            keccak256(abi.encodePacked("DEVICE001")),
            2,
            encryptedAmount,
            encryptedDate,
            block.timestamp
        );

        vm.expectEmit(true, false, false, true);
        emit TransactionDataUploaded(1, 2, block.timestamp);

        vm.prank(operator);
        UploadBatchParams memory params = UploadBatchParams({
            deviceId: "DEVICE001",
            dateComparable: encryptedDate,
            orderCount: 2,
            totalAmount: encryptedAmount,
            transactionData: compressedData
        });
        deshare.uploadTransactionBatch(params);

        // Verify transaction batch was created with encrypted values
        TransactionBatch memory batch = deshare.getTransactionBatch(1);
        assertEq(batch.id, 1);
        assertEq(batch.deviceId, "DEVICE001");
        assertEq(batch.orderCount, 2);
        assertEq(batch.totalAmount, encryptedAmount);
        assertEq(batch.dateComparable, encryptedDate);
        assertEq(batch.batchTimestamp, uint32(block.timestamp));

        // Verify transaction data can be retrieved
        string memory retrievedJson = deshare.getTransactionData(1);
        assertEq(keccak256(bytes(retrievedJson)), keccak256(bytes(testJson)));
    }

    function testUploadTransactionBatchEmptyData() public {
        vm.prank(operator);
        vm.expectRevert(EmptyTransactionData.selector);
        // Use encrypted values for sensitive data
        uint32 rawDate = 20231115;
        uint128 rawAmount = 225;
        (string memory encryptedDate, string memory encryptedAmount) =
            _getExpectedEncryptedValues(rawDate, rawAmount);

        UploadBatchParams memory params = UploadBatchParams({
            deviceId: "DEVICE001",
            dateComparable: encryptedDate,
            orderCount: 0,
            totalAmount: encryptedAmount,
            transactionData: bytes("")
        });
        deshare.uploadTransactionBatch(params);
    }

    function testUploadTransactionBatchOrderCountZero() public {
        string memory testJson = "{\"transactions\":[{\"userId\":\"USER001\",\"amount\":\"150\"}]}";
        bytes memory compressedData = LibZip.flzCompress(bytes(testJson));

        vm.prank(operator);
        vm.expectRevert(OrderCountMismatch.selector);
        UploadBatchParams memory params = UploadBatchParams({
            deviceId: "DEVICE001",
            dateComparable: "20231115",
            orderCount: 0,
            totalAmount: "225",
            transactionData: compressedData
        });
        deshare.uploadTransactionBatch(params);
    }

    function testUploadTransactionBatchDeviceNotFound() public {
        string memory testJson = "{\"transactions\":[{\"userId\":\"USER001\",\"amount\":\"150\"}]}";
        bytes memory compressedData = LibZip.flzCompress(bytes(testJson));
        string memory nonExistentDeviceId = "NONEXISTENT_DEVICE";

        vm.prank(operator);
        vm.expectRevert(
            abi.encodeWithSelector(
                EntityNotFound.selector, "device", keccak256(abi.encodePacked(nonExistentDeviceId))
            )
        );
        UploadBatchParams memory params = UploadBatchParams({
            deviceId: nonExistentDeviceId,
            dateComparable: _encryptDate(20231115),
            orderCount: 2,
            totalAmount: _encryptAmount(225),
            transactionData: compressedData
        });
        deshare.uploadTransactionBatch(params);
    }

    function testUploadTransactionBatchTooManyTransactions() public {
        string memory testJson = "{\"transactions\":[{\"userId\":\"USER001\",\"amount\":\"150\"}]}";
        bytes memory compressedData = LibZip.flzCompress(bytes(testJson));

        vm.prank(operator);
        vm.expectRevert(TooManyTransactions.selector);
        // Use helper to create batch params with raw values (encrypted automatically)
        uint32 rawDate = 20231115;
        uint128 rawAmount = 225;

        UploadBatchParams memory params = UploadBatchParams({
            deviceId: "DEVICE001",
            dateComparable: _encryptDate(rawDate),
            orderCount: 101,
            totalAmount: _encryptAmount(rawAmount),
            transactionData: compressedData
        });
        deshare.uploadTransactionBatch(params);
    }

    function testCompressionAndDecompression() public {
        string memory originalJson = _readTestTransactionData();
        bytes memory compressedData = LibZip.flzCompress(bytes(originalJson));

        uint256 originalSize = bytes(originalJson).length;
        uint256 compressedSize = compressedData.length;
        uint256 compressionRatio = (100 * (originalSize - compressedSize)) / originalSize;

        console.log("Original size:", originalSize);
        console.log("Compressed size:", compressedSize);
        console.log("Compression ratio: %d%%", compressionRatio);

        // Assert that we achieve meaningful compression
        assertGt(compressionRatio, 30, "Compression ratio should be at least 30%");

        // Upload compressed batch
        UploadBatchParams memory params = UploadBatchParams({
            deviceId: "DEVICE001",
            dateComparable: _encryptDate(20240101),
            orderCount: 100,
            totalAmount: _encryptAmount(2587500),
            transactionData: compressedData
        });

        vm.prank(operator);
        deshare.uploadTransactionBatch(params);

        // Retrieve and verify decompressed data
        string memory decompressedJson = deshare.getTransactionData(1);
        assertEq(keccak256(bytes(decompressedJson)), keccak256(bytes(originalJson)));
    }

    function testMultipleTransactionBatches() public {
        string memory testJson = "{\"transactions\":[{\"userId\":\"USER001\",\"amount\":\"150\"}]}";
        bytes memory compressedData = LibZip.flzCompress(bytes(testJson));

        // Upload multiple batches
        for (uint256 i = 1; i <= 3; i++) {
            UploadBatchParams memory params = UploadBatchParams({
                deviceId: "DEVICE001",
                dateComparable: _encryptDate(uint32(20240100 + i)),
                orderCount: 100,
                totalAmount: _encryptAmount(2587500),
                transactionData: compressedData
            });

            vm.prank(operator);
            deshare.uploadTransactionBatch(params);
        }

        // Verify all batches exist and have correct data
        for (uint256 i = 1; i <= 3; i++) {
            TransactionBatch memory batch = deshare.getTransactionBatch(i);
            assertEq(batch.id, i);
            assertEq(batch.orderCount, 100);

            string memory decompressedJson = deshare.getTransactionData(i);
            assertEq(keccak256(bytes(decompressedJson)), keccak256(bytes(testJson)));
        }
    }

    function testRetrieveNonExistentBatch() public {
        vm.expectRevert();
        deshare.getTransactionData(999);
    }

    function testGetStats() public {
        // Deploy a fresh deshare for testing initial stats
        Deshare freshDeshare = new Deshare(admin);
        StatsInfo memory stats = freshDeshare.getStats();
        assertEq(stats.partnersCount, 0);
        assertEq(stats.merchantsCount, 0);
        assertEq(stats.devicesCount, 0);
        assertEq(stats.transactionBatchesCount, 0);
        assertEq(stats.countriesCount, 0);
    }

    function testGasConsumptionAnalysis() public {
        console.log("\n=== GAS CONSUMPTION ANALYSIS ===");

        (bytes memory originalData, bytes memory compressedData, uint256 compressionRatio) =
            _prepareCompressionTestData();

        uint256 gasUsed = _measureGasConsumption(compressedData);
        uint256 costInUSD =
            _calculateEthereumCosts(gasUsed, compressedData.length, originalData.length);

        _verifyDataIntegrity(originalData);
        _performGasAnalysisAssertions(compressionRatio, gasUsed, costInUSD);
    }

    function testScalabilityAnalysis() public {
        console.log("\n=== SCALABILITY ANALYSIS ===");

        string memory jsonData = _readTestTransactionData();
        bytes memory compressedData = LibZip.flzCompress(bytes(jsonData));

        // Test multiple batch uploads to simulate real usage
        uint256[] memory gasUsages = new uint256[](5);

        for (uint256 i = 1; i <= 5; i++) {
            UploadBatchParams memory params = UploadBatchParams({
                deviceId: "DEVICE001",
                dateComparable: _encryptDate(uint32(20240100 + i)),
                orderCount: 100,
                totalAmount: _encryptAmount(2587500),
                transactionData: compressedData
            });

            uint256 gasBefore = gasleft();
            vm.prank(operator);
            deshare.uploadTransactionBatch(params);
            gasUsages[i - 1] = gasBefore - gasleft();

            console.log("Batch %d gas usage: %d", i, gasUsages[i - 1]);
        }

        // Calculate average and check for gas increases
        uint256 totalGas = 0;
        for (uint256 i = 0; i < 5; i++) {
            totalGas += gasUsages[i];
        }
        uint256 avgGas = totalGas / 5;

        console.log("Average gas per batch: %d", avgGas);

        // Check that gas usage doesn't increase significantly over multiple batches
        for (uint256 i = 1; i < 5; i++) {
            uint256 gasIncrease = gasUsages[i] > gasUsages[0] ? gasUsages[i] - gasUsages[0] : 0;
            uint256 increasePercent = gasIncrease * 100 / gasUsages[0];
            assertTrue(increasePercent < 10, "Gas increase should be less than 10% between batches");
        }

        console.log("Gas usage remains consistent across multiple batches");
    }

    function testBSCMainnetCostAnalysis() public {
        console.log("\n=== BSC MAINNET COST ANALYSIS ===");

        (bytes memory originalData, bytes memory compressedData, uint256 compressionRatio) =
            _setupBSCTestData();

        uint256 gasUsed = _measureBSCGasUsage(compressedData);
        uint256 costInUSDCents = _calculateBSCCosts(gasUsed);

        _verifyBSCDataIntegrity(originalData, compressionRatio, gasUsed, costInUSDCents);
        _performEthereumComparison(gasUsed, costInUSDCents);
    }

    function testCompressionEfficiencyWithRealData() public view {
        console.log("\n=== COMPRESSION EFFICIENCY TEST ===");

        string memory jsonData = _readTestTransactionData();
        bytes memory originalData = bytes(jsonData);

        // Test compression
        uint256 gasBeforeCompress = gasleft();
        bytes memory compressedData = LibZip.flzCompress(originalData);
        uint256 compressGas = gasBeforeCompress - gasleft();

        // Test decompression
        uint256 gasBeforeDecompress = gasleft();
        bytes memory decompressedData = LibZip.flzDecompress(compressedData);
        uint256 decompressGas = gasBeforeDecompress - gasleft();

        console.log("Compression gas cost: %d", compressGas);
        console.log("Decompression gas cost: %d", decompressGas);
        console.log("Storage savings: %d bytes", originalData.length - compressedData.length);

        // Verify data integrity
        assertEq(keccak256(originalData), keccak256(decompressedData));
        console.log("Compression/decompression maintains data integrity");

        // Calculate storage cost savings
        uint256 storageCostPerByte = 20000; // Gas cost per byte in contract storage
        uint256 savingsInGas = (originalData.length - compressedData.length) * storageCostPerByte;
        console.log("Storage gas savings: %d", savingsInGas);

        bool isCompressionWorthwhile = savingsInGas > (compressGas + decompressGas);
        assertTrue(isCompressionWorthwhile, "Compression should save more gas than it costs");
        console.log("Compression is gas-efficient for this data size");
    }

    function _measureGasConsumption(bytes memory compressedData)
        internal
        returns (uint256 gasUsed)
    {
        UploadBatchParams memory params = UploadBatchParams({
            deviceId: "DEVICE001",
            dateComparable: _encryptDate(20240101),
            orderCount: 100,
            totalAmount: _encryptAmount(2587500),
            transactionData: compressedData
        });

        uint256 gasBefore = gasleft();
        vm.prank(operator);
        deshare.uploadTransactionBatch(params);
        gasUsed = gasBefore - gasleft();

        console.log("\n=== GAS USAGE BREAKDOWN ===");
        console.log("Total gas used: %d", gasUsed);
        console.log("Gas per transaction: %d", gasUsed / 100);
    }

    function _measureBSCGasUsage(bytes memory compressedData) internal returns (uint256 gasUsed) {
        UploadBatchParams memory params = UploadBatchParams({
            deviceId: "DEVICE001",
            dateComparable: _encryptDate(20240101),
            orderCount: 100,
            totalAmount: _encryptAmount(2587500),
            transactionData: compressedData
        });

        uint256 gasBefore = gasleft();
        vm.prank(operator);
        deshare.uploadTransactionBatch(params);
        gasUsed = gasBefore - gasleft();

        console.log("\n=== BSC MAINNET GAS ANALYSIS ===");
        console.log("Total gas used: %d", gasUsed);
        console.log("Gas per transaction: %d", gasUsed / 100);
    }

    function _registerTestPartner() internal {
        PartnerParams memory partnerParams = PartnerParams({
            partnerCode: "PARTNER001",
            partnerName: "Test Partner",
            iso2: "US",
            verification: "VER123",
            description: "Test Description",
            businessType: "Retail"
        });

        vm.prank(operator);
        deshare.registerPartner(partnerParams);
    }

    function _registerTestMerchant() internal {
        MerchantParams memory merchantParams = MerchantParams({
            merchantName: "Test Merchant",
            merchantId: "MERCHANT001",
            description: "Test merchant description",
            iso2: "US",
            locationId: "NYC001",
            location: "New York City",
            merchantType: "Retail",
            verification: "VER123"
        });

        vm.prank(operator);
        deshare.registerMerchant(merchantParams);
    }

    function _registerTestDevice() internal {
        DeviceParams memory deviceParams = DeviceParams({
            deviceId: "DEVICE001",
            deviceType: "POS_TERMINAL",
            partnerCode: "PARTNER001",
            merchantId: "MERCHANT001"
        });

        vm.prank(operator);
        deshare.registerDevice(deviceParams);
    }

    function _prepareCompressionTestData()
        internal
        view
        returns (bytes memory originalData, bytes memory compressedData, uint256 compressionRatio)
    {
        string memory jsonData = _readTestTransactionData();
        originalData = bytes(jsonData);
        console.log("Original JSON size: %d bytes", originalData.length);

        compressedData = LibZip.flzCompress(originalData);
        console.log("Compressed size: %d bytes", compressedData.length);

        compressionRatio =
            ((originalData.length - compressedData.length) * 100) / originalData.length;
        console.log("Compression ratio: %d%%", compressionRatio);
    }

    function _verifyDataIntegrity(bytes memory originalData) internal view {
        TransactionBatch memory batch = deshare.getTransactionBatch(1);
        assertEq(batch.orderCount, 100);

        string memory retrievedData = deshare.getTransactionData(1);
        assertEq(keccak256(bytes(retrievedData)), keccak256(originalData));
    }

    function _setupBSCTestData()
        internal
        view
        returns (bytes memory originalData, bytes memory compressedData, uint256 compressionRatio)
    {
        string memory jsonData = _readTestTransactionData();
        originalData = bytes(jsonData);
        compressedData = LibZip.flzCompress(originalData);

        console.log("Original JSON size: %d bytes", originalData.length);
        console.log("Compressed size: %d bytes", compressedData.length);

        compressionRatio =
            ((originalData.length - compressedData.length) * 100) / originalData.length;
        console.log("Compression ratio: %d%%", compressionRatio);
    }

    function _verifyBSCDataIntegrity(
        bytes memory originalData,
        uint256 compressionRatio,
        uint256 gasUsed,
        uint256 costInUSDCents
    ) internal view {
        TransactionBatch memory batch = deshare.getTransactionBatch(1);
        assertEq(batch.orderCount, 100);

        string memory retrievedData = deshare.getTransactionData(1);
        assertEq(keccak256(bytes(retrievedData)), keccak256(originalData));

        console.log("\n=== BSC EFFICIENCY ANALYSIS ===");
        console.log("Data successfully compressed by %d%%", compressionRatio);
        console.log("All 100 transactions uploaded in single batch");
        console.log("Data integrity verified on BSC");

        assertTrue(compressionRatio > 30, "Should achieve at least 30% compression");
        assertTrue(gasUsed < 5000000, "Gas usage should be under 5M gas for 100 transactions");
        assertTrue(costInUSDCents < 200, "BSC cost should be under 200 cents for 100 transactions");

        console.log("\n=== BSC VERDICT ===");
        if (costInUSDCents < 50) {
            console.log("OUTSTANDING: Ultra cost-effective on BSC");
        } else if (costInUSDCents < 100) {
            console.log("EXCELLENT: Very cost-effective on BSC");
        } else {
            console.log("GOOD: Still very reasonable on BSC");
        }
    }

    function _readTestTransactionData() internal view returns (string memory) {
        string memory inputDir = string.concat(vm.projectRoot(), "/script/input/97/");
        string memory file = string.concat("transactions", ".json");
        return vm.readFile(string.concat(inputDir, file));
    }

    function _calculateEthereumCosts(uint256 gasUsed, uint256 compressedSize, uint256 originalSize)
        internal
        pure
        returns (uint256 costInUSD)
    {
        console.log("Gas per byte (compressed): %d", gasUsed / compressedSize);
        console.log("Gas per byte (original): %d", gasUsed / originalSize);

        uint256 gasPrice = 20 gwei;
        uint256 ethPrice = 2000;
        uint256 costInWei = gasUsed * gasPrice;
        costInUSD = (costInWei * ethPrice) / 1e18;

        console.log("\n=== COST ANALYSIS ===");
        console.log("Cost in ETH (20 gwei): %d wei", costInWei);
        console.log("Estimated cost in USD: $%d", costInUSD);
        console.log("Cost per transaction: $%d", costInUSD / 100);
    }

    function _performGasAnalysisAssertions(
        uint256 compressionRatio,
        uint256 gasUsed,
        uint256 costInUSD
    ) internal pure {
        console.log("\n=== EFFICIENCY ANALYSIS ===");
        console.log("Data successfully compressed by %d%%", compressionRatio);
        console.log("All 100 transactions uploaded in single batch");
        console.log("Data integrity verified - compression/decompression works perfectly");

        assertTrue(compressionRatio > 30, "Should achieve at least 30% compression");
        assertTrue(gasUsed < 5000000, "Gas usage should be under 5M gas for 100 transactions");
        assertTrue(gasUsed > 100000, "Sanity check: should use more than 100k gas");

        assertTrue(costInUSD < 200, "Cost should be under $200 for 100 transactions");
        console.log("\n=== VERDICT ===");
        if (costInUSD < 50) {
            console.log("EXCELLENT: Very cost-effective transaction processing");
        } else if (costInUSD < 150) {
            console.log("GOOD: Reasonable cost for batch processing");
        } else {
            console.log("MODERATE: Consider optimization for high-volume usage");
        }
    }

    function _calculateBSCCosts(uint256 gasUsed) internal pure returns (uint256 costInUSDCents) {
        uint256 bscGasPriceWei = 474900;
        uint256 bnbPrice = 655;

        uint256 totalWeiCost = gasUsed * bscGasPriceWei;
        uint256 costInUSDMillicents = (totalWeiCost * bnbPrice) / 1e12;
        costInUSDCents = costInUSDMillicents / 10;

        console.log("\n=== BSC MAINNET COST BREAKDOWN ===");
        console.log("BSC Gas Price: 0.4749 Gwei");
        console.log("BNB Price: $655 USD");
        console.log("Cost in BNB wei (scaled): %d", totalWeiCost);
        console.log("Total cost in USD cents: %d cents", costInUSDCents);
        console.log("Cost per transaction: %d cents", costInUSDCents / 100);
    }

    function _performEthereumComparison(uint256 gasUsed, uint256 costInUSDCents) internal pure {
        uint256 ethGasPrice = 20000000000;
        uint256 ethPrice = 2000;
        uint256 ethCostInWei = gasUsed * ethGasPrice;
        uint256 ethCostInUSD = (ethCostInWei * ethPrice) / 1e18;

        console.log("\n=== COMPARISON WITH ETHEREUM ===");
        console.log("ETH cost would be: $%d", ethCostInUSD);
        console.log("BSC cost: %d cents", costInUSDCents);
        if (ethCostInUSD > 0 && costInUSDCents > 0) {
            uint256 savingsMultiplier = (ethCostInUSD * 100) / costInUSDCents;
            console.log("BSC is %dx cheaper than Ethereum", savingsMultiplier);
        } else if (costInUSDCents == 0) {
            console.log("BSC costs are essentially free compared to Ethereum!");
        }
    }
}
