// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Deshare} from "../../src/Deshare.sol";
import {MerchantInfo, MerchantParams} from "../../src/libraries/DataTypes.sol";

import {EntityAlreadyExists, EntityNotFound} from "../../src/libraries/Errors.sol";
import {MerchantRegistered} from "../../src/libraries/Events.sol";
import {
    TransparentUpgradeableProxy
} from "@openzeppelin/contracts/proxy/transparent/TransparentUpgradeableProxy.sol";
import {Test} from "forge-std/Test.sol";
import {Strings} from "openzeppelin-contracts/contracts/utils/Strings.sol";

contract DeshareMerchantTest is Test {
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
    }

    function testRegisterMerchantSuccess() public {
        MerchantParams memory params = _createValidMerchantParams();

        vm.expectEmit(true, true, false, true);
        emit MerchantRegistered(
            1,
            keccak256(abi.encodePacked(params.merchantName)),
            keccak256(abi.encodePacked(params.merchantId)),
            params.iso2,
            block.timestamp
        );

        vm.prank(operator);
        deshare.registerMerchant(params);

        // Verify merchant was registered
        MerchantInfo memory merchant = deshare.getMerchant(1);
        assertEq(merchant.id, 1);
        assertEq(merchant.merchantName, params.merchantName);
        assertEq(merchant.merchantId, params.merchantId);
        assertEq(merchant.description, params.description);
        assertEq(merchant.iso2, params.iso2);
        assertEq(merchant.locationId, params.locationId);
        assertEq(merchant.location, params.location);
        assertEq(merchant.merchantType, params.merchantType);
        assertEq(merchant.verification, params.verification);
        assertEq(merchant.timestamp, block.timestamp);

        // Verify merchant exists
        assertTrue(deshare.merchantExists(params.merchantId));

        // Verify merchant can be retrieved by ID
        MerchantInfo memory merchantById = deshare.getMerchantById(params.merchantId);
        assertEq(merchantById.id, merchant.id);
        assertEq(merchantById.merchantId, merchant.merchantId);
    }

    function testRegisterMerchantDuplicate() public {
        MerchantParams memory params = _createValidMerchantParams();

        // Register first merchant
        vm.prank(operator);
        deshare.registerMerchant(params);

        // Try to register duplicate
        vm.prank(operator);
        vm.expectRevert(
            abi.encodeWithSelector(
                EntityAlreadyExists.selector,
                "merchant",
                keccak256(abi.encodePacked(params.merchantId))
            )
        );
        deshare.registerMerchant(params);
    }

    function testRegisterMerchantUnauthorized() public {
        MerchantParams memory params = _createValidMerchantParams();

        vm.prank(user);
        vm.expectRevert();
        deshare.registerMerchant(params);
    }

    function testRegisterMerchantMultipleMerchants() public {
        // Register multiple merchants
        for (uint256 i = 1; i <= 5; i++) {
            string memory merchantId = string(abi.encodePacked("MERCHANT00", Strings.toString(i)));
            MerchantParams memory params = MerchantParams({
                merchantName: string(abi.encodePacked("Merchant ", Strings.toString(i))),
                merchantId: merchantId,
                description: string(
                    abi.encodePacked("Description for merchant ", Strings.toString(i))
                ),
                iso2: "US",
                locationId: string(abi.encodePacked("LOC00", Strings.toString(i))),
                location: string(abi.encodePacked("Location ", Strings.toString(i))),
                merchantType: "Retail",
                verification: string(abi.encodePacked("VER", Strings.toString(i)))
            });

            vm.prank(operator);
            deshare.registerMerchant(params);

            // Verify merchant exists
            assertTrue(deshare.merchantExists(merchantId));
        }
    }

    function testGetMerchantNotFound() public {
        vm.expectRevert(
            abi.encodeWithSelector(EntityNotFound.selector, "merchant", bytes32(uint256(1)))
        );
        deshare.getMerchant(1);

        string memory nonExistentId = "NONEXISTENT";
        vm.expectRevert(
            abi.encodeWithSelector(
                EntityNotFound.selector, "merchant", keccak256(abi.encodePacked(nonExistentId))
            )
        );
        deshare.getMerchantById(nonExistentId);
    }

    function testMerchantExistsFalse() public view {
        assertFalse(deshare.merchantExists("NONEXISTENT"));
    }

    function _createValidMerchantParams() internal pure returns (MerchantParams memory) {
        return MerchantParams({
            merchantName: "Test Merchant",
            merchantId: "MERCHANT001",
            description: "Test merchant description",
            iso2: "US",
            locationId: "NYC001",
            location: "New York City",
            merchantType: "Retail",
            verification: "VER123"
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
