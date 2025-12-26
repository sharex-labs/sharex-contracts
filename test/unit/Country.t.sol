// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Deshare} from "../../src/Deshare.sol";
import {CountryInfo, Version} from "../../src/libraries/DataTypes.sol";

import {
    EntityAlreadyExists,
    EntityNotFound,
    InvalidAdminAddress
} from "../../src/libraries/Errors.sol";
import {CountryRegistered} from "../../src/libraries/Events.sol";
import {
    TransparentUpgradeableProxy
} from "@openzeppelin/contracts/proxy/transparent/TransparentUpgradeableProxy.sol";
import {Test} from "forge-std/Test.sol";

contract DeshareCountryTest is Test {
    bytes32 public constant OPERATOR_ROLE = keccak256("OPERATOR_ROLE");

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

    function testConstructorFail() public {
        vm.expectRevert(InvalidAdminAddress.selector);
        new Deshare(address(0));
    }

    function testRegisterCountrySuccess() public {
        bytes2 iso2 = "US";

        vm.expectEmit(true, false, false, true);
        emit CountryRegistered(iso2, block.timestamp);

        vm.prank(operator);
        deshare.registerCountry(iso2);

        // Verify country was registered
        CountryInfo memory country = deshare.getCountry(iso2);
        assertEq(country.iso2, iso2);
        assertEq(country.timestamp, block.timestamp);

        // Verify country exists
        assertTrue(deshare.countryExists(iso2));
    }

    function testRegisterCountryDuplicate() public {
        bytes2 iso2 = "US";

        // Register first country
        vm.prank(operator);
        deshare.registerCountry(iso2);

        // Try to register duplicate
        vm.prank(operator);
        vm.expectRevert(
            abi.encodeWithSelector(EntityAlreadyExists.selector, "country", bytes32(iso2))
        );
        deshare.registerCountry(iso2);
    }

    function testRegisterCountryUnauthorized() public {
        vm.prank(user);
        vm.expectRevert();
        deshare.registerCountry(bytes2("US"));
    }

    function testRegisterCountryMultipleCountries() public {
        bytes2[10] memory countries = [
            bytes2("US"),
            bytes2("CA"),
            bytes2("GB"),
            bytes2("FR"),
            bytes2("DE"),
            bytes2("JP"),
            bytes2("AU"),
            bytes2("BR"),
            bytes2("IN"),
            bytes2("CN")
        ];

        for (uint256 i = 0; i < countries.length; i++) {
            vm.prank(operator);
            deshare.registerCountry(countries[i]);

            CountryInfo memory country = deshare.getCountry(countries[i]);
            assertEq(country.iso2, countries[i]);
            assertTrue(deshare.countryExists(countries[i]));
        }
    }

    function testGetCountryNotFound() public {
        vm.expectRevert(
            abi.encodeWithSelector(EntityNotFound.selector, "country", bytes32(bytes2("US")))
        );
        deshare.getCountry("US");
    }

    function testRegisterCountryCaseInsensitive() public {
        // Test lowercase
        vm.prank(operator);
        deshare.registerCountry("us");

        // Test uppercase (should be different)
        vm.prank(operator);
        deshare.registerCountry("US");

        // Both should exist as different entries
        assertTrue(deshare.countryExists("us"));
        assertTrue(deshare.countryExists("US"));

        CountryInfo memory countryLower = deshare.getCountry("us");
        CountryInfo memory countryUpper = deshare.getCountry("US");

        assertEq(countryLower.iso2, "us");
        assertEq(countryUpper.iso2, "US");
    }

    function testRegisterCountrySpecialCharacters() public {
        // These are not valid ISO codes but test the system's handling
        bytes2[4] memory specialCodes = [bytes2("X1"), bytes2("Z9"), bytes2("00"), bytes2("!@")];

        for (uint256 i = 0; i < specialCodes.length; i++) {
            vm.prank(operator);
            deshare.registerCountry(specialCodes[i]);

            assertTrue(deshare.countryExists(specialCodes[i]));
        }
    }

    function testRegisterCountryRealIsoCodes() public {
        // Test with real ISO 3166-1 alpha-2 codes
        bytes2[20] memory realCodes = [
            bytes2("AD"),
            bytes2("AE"),
            bytes2("AF"),
            bytes2("AG"),
            bytes2("AI"),
            bytes2("AL"),
            bytes2("AM"),
            bytes2("AO"),
            bytes2("AQ"),
            bytes2("AR"),
            bytes2("AS"),
            bytes2("AT"),
            bytes2("AU"),
            bytes2("AW"),
            bytes2("AX"),
            bytes2("AZ"),
            bytes2("BA"),
            bytes2("BB"),
            bytes2("BD"),
            bytes2("BE")
        ];

        for (uint256 i = 0; i < realCodes.length; i++) {
            vm.prank(operator);
            deshare.registerCountry(realCodes[i]);

            assertTrue(deshare.countryExists(realCodes[i]));
        }
    }

    function testAccessControl() public view {
        // Test DEFAULT_ADMIN_ROLE
        assertTrue(deshare.hasRole(deshare.DEFAULT_ADMIN_ROLE(), admin));
        assertFalse(deshare.hasRole(deshare.DEFAULT_ADMIN_ROLE(), user));

        // Test OPERATOR_ROLE
        assertTrue(deshare.hasRole(OPERATOR_ROLE, admin));
        assertTrue(deshare.hasRole(OPERATOR_ROLE, operator));
        assertFalse(deshare.hasRole(OPERATOR_ROLE, user));
    }

    function testGetVersion() public view {
        Version memory version = deshare.getVersion();
        assertEq(version.major, 1);
        assertEq(version.minor, 0);
        assertEq(version.patch, 0);
    }

    function testCountryExistsFalse() public view {
        assertFalse(deshare.countryExists("US"));
        assertFalse(deshare.countryExists("XX"));
    }

    function testProxyInitialization() public view {
        // Test that the proxy is properly initialized
        assertTrue(deshare.hasRole(deshare.DEFAULT_ADMIN_ROLE(), admin));
        assertTrue(deshare.hasRole(OPERATOR_ROLE, admin));

        // Check initial version
        Version memory version = deshare.getVersion();
        assertEq(version.major, 1);
        assertEq(version.minor, 0);
        assertEq(version.patch, 0);
    }
}
