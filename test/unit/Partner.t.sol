// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Deshare} from "../../src/Deshare.sol";
import {PartnerInfo, PartnerParams} from "../../src/libraries/DataTypes.sol";

import {EntityAlreadyExists, EntityNotFound} from "../../src/libraries/Errors.sol";
import {PartnerRegistered} from "../../src/libraries/Events.sol";
import {
    TransparentUpgradeableProxy
} from "@openzeppelin/contracts/proxy/transparent/TransparentUpgradeableProxy.sol";
import {Test} from "forge-std/Test.sol";

contract DesharePartnerTest is Test {
    // ================================================================
    // Constants
    // ================================================================

    bytes32 public constant OPERATOR_ROLE = keccak256("OPERATOR_ROLE");

    address public constant admin = address(0x1111);
    address public constant operator = address(0x2222);
    address public constant user = address(0x3333);

    // ================================================================
    // State Variables
    // ================================================================

    Deshare public deshare;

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

    function testRegisterPartner() public {
        PartnerParams memory params = _createValidPartnerParams();

        vm.expectEmit(true, true, false, true);
        emit PartnerRegistered(
            1,
            keccak256(abi.encodePacked(params.partnerCode)),
            keccak256(abi.encodePacked(params.partnerName)),
            params.iso2,
            block.timestamp
        );

        vm.prank(operator);
        deshare.registerPartner(params);

        // Verify partner was registered
        PartnerInfo memory partner = deshare.getPartner(1);
        assertEq(partner.id, 1);
        assertEq(partner.partnerCode, params.partnerCode);
        assertEq(partner.partnerName, params.partnerName);
        assertEq(partner.iso2, params.iso2);
        assertEq(partner.verification, params.verification);
        assertEq(partner.description, params.description);
        assertEq(partner.businessType, params.businessType);
        assertEq(partner.timestamp, block.timestamp);

        // Verify partner exists
        vm.assertTrue(deshare.partnerExists(params.partnerCode));

        // Verify partner can be retrieved by code
        PartnerInfo memory partnerByCode = deshare.getPartnerByCode(params.partnerCode);
        assertEq(partnerByCode.id, partner.id);
        assertEq(partnerByCode.partnerCode, partner.partnerCode);
    }

    function testRegisterPartnerFail() public {
        PartnerParams memory params = _createValidPartnerParams();

        // Test duplicate registration
        vm.prank(operator);
        deshare.registerPartner(params);

        vm.prank(operator);
        vm.expectRevert(
            abi.encodeWithSelector(
                EntityAlreadyExists.selector,
                "partner",
                keccak256(abi.encodePacked(params.partnerCode))
            )
        );
        deshare.registerPartner(params);

        // Test unauthorized
        vm.prank(user);
        vm.expectRevert();
        deshare.registerPartner(params);
    }

    function testRegisterPartnerMultiplePartners() public {
        // Register first partner
        PartnerParams memory params1 = _createValidPartnerParams();
        vm.prank(operator);
        deshare.registerPartner(params1);

        // Register second partner
        PartnerParams memory params2 = PartnerParams({
            partnerCode: "PARTNER002",
            partnerName: "Second Partner",
            iso2: "CA",
            verification: "VER456",
            description: "Second Description",
            businessType: "Technology"
        });
        vm.prank(operator);
        deshare.registerPartner(params2);

        // Verify both partners exist
        PartnerInfo memory partner1 = deshare.getPartner(1);
        PartnerInfo memory partner2 = deshare.getPartner(2);

        vm.assertEq(partner1.id, 1);
        vm.assertEq(partner2.id, 2);
        vm.assertTrue(deshare.partnerExists(params1.partnerCode));
        vm.assertTrue(deshare.partnerExists(params2.partnerCode));
    }

    function testGetPartnerNotFound() public {
        vm.expectRevert(
            abi.encodeWithSelector(EntityNotFound.selector, "partner", bytes32(uint256(1)))
        );
        deshare.getPartner(1);

        string memory nonExistentCode = "NONEXISTENT";
        vm.expectRevert(
            abi.encodeWithSelector(
                EntityNotFound.selector, "partner", keccak256(abi.encodePacked(nonExistentCode))
            )
        );
        deshare.getPartnerByCode(nonExistentCode);
    }

    function testPartnerExistsFalse() public view {
        vm.assertFalse(deshare.partnerExists("NONEXISTENT"));
    }

    function _createValidPartnerParams() internal pure returns (PartnerParams memory) {
        return PartnerParams({
            partnerCode: "PARTNER001",
            partnerName: "Test Partner",
            iso2: "US",
            verification: "VER123",
            description: "Test Description",
            businessType: "Retail"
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
