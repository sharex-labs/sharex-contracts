// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Test} from "forge-std/Test.sol";

/// @title EncryptionTestHelpers
/// @dev Shared base contract providing encryption simulation helpers for tests
/// @notice This contract provides standardized encryption simulation logic
///         that can be reused across multiple test files. This approach:
///         - Eliminates code duplication between test files
///         - Ensures consistent encryption simulation across all tests
///         - Makes it easy to update encryption logic in one place
///         - Provides additional helper functions for common patterns
abstract contract EncryptionTestHelpers is Test {
    // ================================================================
    // Encryption Simulation Helpers
    // ================================================================

    /// @dev Simulates encrypting a date value (YYYYMMDD format)
    /// @param dateValue The raw date value to encrypt
    /// @return The simulated encrypted date string
    /// @notice In production, this would use proper encryption algorithms on the business side
    ///         before sending data to the smart contract
    function _encryptDate(uint32 dateValue) internal pure returns (string memory) {
        // Simple simulation: convert to string and add prefix/suffix to simulate encryption
        return string(abi.encodePacked("ENC_DATE_", vm.toString(dateValue), "_END"));
    }

    /// @dev Simulates encrypting an amount value
    /// @param amountValue The raw amount value to encrypt
    /// @return The simulated encrypted amount string
    /// @notice In production, this would use proper encryption algorithms on the business side
    ///         before sending data to the smart contract
    function _encryptAmount(uint128 amountValue) internal pure returns (string memory) {
        // Simple simulation: convert to string and add prefix/suffix to simulate encryption
        return string(abi.encodePacked("ENC_AMT_", vm.toString(amountValue), "_END"));
    }

    /// @dev Helper to get expected encrypted values for event testing
    /// @param date The raw date value to encrypt
    /// @param amount The raw amount value to encrypt
    /// @return encryptedDate The encrypted date string
    /// @return encryptedAmount The encrypted amount string
    /// @notice This helper is useful for tests that need both encrypted values
    ///         and want to ensure consistency in event expectations
    function _getExpectedEncryptedValues(uint32 date, uint128 amount)
        internal
        pure
        returns (string memory encryptedDate, string memory encryptedAmount)
    {
        encryptedDate = _encryptDate(date);
        encryptedAmount = _encryptAmount(amount);
    }

    /// @dev Helper to create encrypted batch parameters with raw values
    /// @param deviceId The device identifier
    /// @param rawDate The raw date value (will be encrypted)
    /// @param orderCount The number of orders in the batch
    /// @param rawAmount The raw amount value (will be encrypted)
    /// @param transactionData The compressed transaction data
    /// @return encryptedDeviceId The device identifier (not encrypted)
    /// @return encryptedDate The encrypted date string
    /// @return encryptedOrderCount The order count (not encrypted)
    /// @return encryptedAmount The encrypted amount string
    /// @return encryptedTransactionData The transaction data (compressed, not encrypted)
    /// @notice This helper encapsulates the common pattern of creating batch parameters
    ///         with encrypted sensitive data
    function _createEncryptedBatchParams(
        string memory deviceId,
        uint32 rawDate,
        uint32 orderCount,
        uint128 rawAmount,
        bytes memory transactionData
    )
        internal
        pure
        returns (
            string memory encryptedDeviceId,
            string memory encryptedDate,
            uint32 encryptedOrderCount,
            string memory encryptedAmount,
            bytes memory encryptedTransactionData
        )
    {
        encryptedDeviceId = deviceId; // Device ID is not encrypted in this implementation
        encryptedDate = _encryptDate(rawDate);
        encryptedOrderCount = orderCount; // Order count is not encrypted
        encryptedAmount = _encryptAmount(rawAmount);
        encryptedTransactionData = transactionData; // Transaction data is compressed, not encrypted
    }
}
