// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Deshare} from "../../src/Deshare.sol";
import {
    DeviceInfo,
    DeviceParams,
    MerchantParams,
    PartnerParams
} from "../../src/libraries/DataTypes.sol";

import {EntityAlreadyExists, EntityNotFound} from "../../src/libraries/Errors.sol";
import {DeviceRegistered} from "../../src/libraries/Events.sol";
import {
    TransparentUpgradeableProxy
} from "@openzeppelin/contracts/proxy/transparent/TransparentUpgradeableProxy.sol";
import {Test} from "forge-std/Test.sol";
import {Strings} from "openzeppelin-contracts/contracts/utils/Strings.sol";

contract DeshareDeviceTest is Test {
    // ================================================================
    // Constants
    // ================================================================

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

        // Register a partner and merchant for dependency tests
        _registerTestPartner();
        _registerTestMerchant();
    }

    function testRegisterDeviceSuccess() public {
        DeviceParams memory params = _createValidDeviceParams();

        vm.expectEmit(true, false, false, true);
        emit DeviceRegistered(
            1,
            keccak256(abi.encodePacked(params.deviceId)),
            keccak256(abi.encodePacked(params.deviceType)),
            keccak256(abi.encodePacked(params.partnerCode)),
            keccak256(abi.encodePacked(params.merchantId)),
            block.timestamp
        );

        vm.prank(operator);
        deshare.registerDevice(params);

        // Verify device was registered
        DeviceInfo memory device = deshare.getDevice(1);
        assertEq(device.id, 1);
        assertEq(device.deviceId, params.deviceId);
        assertEq(device.deviceType, params.deviceType);
        assertEq(device.partnerCode, params.partnerCode);
        assertEq(device.merchantId, params.merchantId);
        assertEq(device.timestamp, block.timestamp);

        // Verify device exists
        assertTrue(deshare.deviceExists(params.deviceId));

        // Verify device can be retrieved by ID
        DeviceInfo memory deviceById = deshare.getDeviceById(params.deviceId);
        assertEq(deviceById.id, device.id);
        assertEq(deviceById.deviceId, device.deviceId);
    }

    function testRegisterDeviceDuplicate() public {
        DeviceParams memory params = _createValidDeviceParams();

        // Register first device
        vm.prank(operator);
        deshare.registerDevice(params);

        // Try to register duplicate
        vm.prank(operator);
        vm.expectRevert(
            abi.encodeWithSelector(
                EntityAlreadyExists.selector, "device", keccak256(abi.encodePacked(params.deviceId))
            )
        );
        deshare.registerDevice(params);
    }

    function testRegisterDevicePartnerNotFound() public {
        DeviceParams memory params = DeviceParams({
            deviceId: "DEVICE001",
            deviceType: "POS_TERMINAL",
            partnerCode: "NONEXISTENT_PARTNER",
            merchantId: "MERCHANT001"
        });

        vm.prank(operator);
        vm.expectRevert(
            abi.encodeWithSelector(
                EntityNotFound.selector, "partner", keccak256(abi.encodePacked(params.partnerCode))
            )
        );
        deshare.registerDevice(params);
    }

    function testRegisterDeviceMerchantNotFound() public {
        DeviceParams memory params = DeviceParams({
            deviceId: "DEVICE001",
            deviceType: "POS_TERMINAL",
            partnerCode: "PARTNER001",
            merchantId: "NONEXISTENT_MERCHANT"
        });

        vm.prank(operator);
        vm.expectRevert(
            abi.encodeWithSelector(
                EntityNotFound.selector, "merchant", keccak256(abi.encodePacked(params.merchantId))
            )
        );
        deshare.registerDevice(params);
    }

    function testRegisterDeviceUnauthorized() public {
        DeviceParams memory params = _createValidDeviceParams();

        vm.prank(user);
        vm.expectRevert();
        deshare.registerDevice(params);
    }

    function testRegisterDeviceMultipleDevices() public {
        // Register multiple devices
        for (uint256 i = 1; i <= 5; i++) {
            DeviceParams memory params = DeviceParams({
                deviceId: string(abi.encodePacked("DEVICE", Strings.toString(i))),
                deviceType: "POS_TERMINAL",
                partnerCode: "PARTNER001",
                merchantId: "MERCHANT001"
            });

            vm.prank(operator);
            deshare.registerDevice(params);

            // Verify device exists
            assertTrue(deshare.deviceExists(params.deviceId));
        }
    }

    function testGetDeviceNotFound() public {
        vm.expectRevert(
            abi.encodeWithSelector(EntityNotFound.selector, "device", bytes32(uint256(1)))
        );
        deshare.getDevice(1);

        string memory nonExistentId = "NONEXISTENT";
        vm.expectRevert(
            abi.encodeWithSelector(
                EntityNotFound.selector, "device", keccak256(abi.encodePacked(nonExistentId))
            )
        );
        deshare.getDeviceById(nonExistentId);
    }

    function testDeviceExistsFalse() public view {
        assertFalse(deshare.deviceExists("NONEXISTENT"));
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

    function _createValidDeviceParams() internal pure returns (DeviceParams memory) {
        return DeviceParams({
            deviceId: "DEVICE001",
            deviceType: "POS_TERMINAL",
            partnerCode: "PARTNER001",
            merchantId: "MERCHANT001"
        });
    }

    function _generateLongString(uint256 length) internal pure returns (string memory) {
        bytes memory buffer = new bytes(length);
        for (uint256 i = 0; i < length; i++) {
            buffer[i] = bytes1(uint8(65 + (i % 26))); // A-Z repeating
        }
        return string(buffer);
    }
}
