// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {PowerPass} from "../../src/PowerPass.sol";
import {IPowerPass} from "../../src/interfaces/IPowerPass.sol";

import {
    PowerPassCustodialExceedsAllocation,
    PowerPassCustodialNotWhitelisted,
    PowerPassDiscountCodeInvalid,
    PowerPassExceedsAllocation,
    PowerPassInvalidDiscountAmount,
    PowerPassMaxSupplyExceeded,
    PowerPassNoActiveRound,
    PowerPassNoActiveSalesRound,
    PowerPassNotOwnerOrApproved,
    PowerPassRoundLimitExceeded,
    PowerPassTokenNotFound
} from "../../src/libraries/Errors.sol";
import {
    PowerPassBatchMinted,
    PowerPassBatchWhitelistSet,
    PowerPassBurned,
    PowerPassNewRoundStarted
} from "../../src/libraries/Events.sol";
import {ERC20Mock} from "@openzeppelin/contracts/mocks/token/ERC20Mock.sol";

import {Test} from "forge-std/Test.sol";

// Mock ShareXKeysStaking contract for testing
// Staking mock removed — whitelist is off-chain

contract PowerPassTest is Test {
    bytes32 public constant DEFAULT_ADMIN_ROLE = 0x00;
    string public constant TEST_URI = "https://example.com/powerpass/";

    PowerPass public powerPass;
    ERC20Mock public usdt;

    address public admin = makeAddr("admin");
    address public user = makeAddr("user");
    address public user2 = makeAddr("user2");

    function setUp() public {
        // Deploy PowerPass as upgradeable contract
        vm.prank(admin);
        powerPass = new PowerPass();

        // Initialize the PowerPass contract
        vm.prank(admin);
        powerPass.initialize(admin, TEST_URI);

        // Setup USDT mock and set as payment token
        usdt = new ERC20Mock();
        vm.prank(admin);
        powerPass.setPaymentToken(address(usdt));
    }

    function testWhitelistMintSuccess() public {
        // Set up whitelist allocation for user
        vm.startPrank(admin);
        address[] memory accounts = new address[](1);
        uint256[] memory priorityAmounts = new uint256[](1);
        uint256[] memory generalAmounts = new uint256[](1);

        accounts[0] = user;
        priorityAmounts[0] = 5; // 5 NFTs in priority round
        generalAmounts[0] = 5; // Total cap across both rounds

        // Configure sales rounds - priority round active
        IPowerPass.SalesConfig memory config = IPowerPass.SalesConfig({
            priorityStartTime: uint128(block.timestamp),
            priorityEndTime: uint128(block.timestamp + 2 hours),
            generalStartTime: uint128(block.timestamp + 2 hours),
            generalEndTime: uint128(block.timestamp + 4 hours),
            standardPrice: 50 ether,
            discountCodeDiscount: 5 ether
        });
        powerPass.startNewRound(config, 0); // 0 = unlimited

        powerPass.batchSetWhitelists(accounts, priorityAmounts, generalAmounts);
        vm.stopPrank();

        // User mints during priority round
        usdt.mint(user, 1000 ether);
        vm.prank(user);
        usdt.approve(address(powerPass), 1000 ether);
        vm.prank(user);
        powerPass.mint(1, "");

        assertEq(powerPass.totalSupply(), 1);
        assertEq(powerPass.ownerOf(0), user);
    }

    function testMintEmitsEvent() public {
        // Set up whitelist and sales round
        vm.startPrank(admin);
        address[] memory accounts = new address[](1);
        uint256[] memory priorityAmounts = new uint256[](1);
        uint256[] memory generalAmounts = new uint256[](1);

        accounts[0] = user;
        priorityAmounts[0] = 5;
        generalAmounts[0] = 5;

        IPowerPass.SalesConfig memory config = IPowerPass.SalesConfig({
            priorityStartTime: uint128(block.timestamp),
            priorityEndTime: uint128(block.timestamp + 2 hours),
            generalStartTime: uint128(block.timestamp + 2 hours),
            generalEndTime: uint128(block.timestamp + 4 hours),
            standardPrice: 50 ether,
            discountCodeDiscount: 5 ether
        });
        powerPass.startNewRound(config, 0);
        powerPass.batchSetWhitelists(accounts, priorityAmounts, generalAmounts);
        vm.stopPrank();

        usdt.mint(user, 1000 ether);
        vm.prank(user);
        usdt.approve(address(powerPass), 1000 ether);
        vm.expectEmit(true, false, false, false);
        emit PowerPassBatchMinted(user, 1, 50 ether, true, block.timestamp);
        vm.prank(user);
        powerPass.mint(1, "");
    }

    function testMintRevertsWhenNotWhitelisted() public {
        // Configure no active round, but snapshot taken
        vm.startPrank(admin);
        IPowerPass.SalesConfig memory config = IPowerPass.SalesConfig({
            priorityStartTime: uint128(block.timestamp),
            priorityEndTime: uint128(block.timestamp + 2 hours),
            generalStartTime: uint128(block.timestamp + 2 hours),
            generalEndTime: uint128(block.timestamp + 4 hours),
            standardPrice: 50 ether,
            discountCodeDiscount: 5 ether
        });
        powerPass.startNewRound(config, 0);
        vm.stopPrank();

        usdt.mint(user, 1000 ether);
        vm.prank(user);
        usdt.approve(address(powerPass), 1000 ether);
        vm.prank(user);
        vm.expectRevert(abi.encodeWithSelector(PowerPassExceedsAllocation.selector, user, 1, 0));
        powerPass.mint(1, "");
    }

    function testMintRevertsWhenNoActiveSalesRound() public {
        // Set up whitelist but no active sales round
        vm.startPrank(admin);
        address[] memory accounts = new address[](1);
        uint256[] memory priorityAmounts = new uint256[](1);
        uint256[] memory generalAmounts = new uint256[](1);

        accounts[0] = user;
        priorityAmounts[0] = 5;
        generalAmounts[0] = 5;

        IPowerPass.SalesConfig memory config2 = IPowerPass.SalesConfig({
            priorityStartTime: uint128(block.timestamp + 10 hours),
            priorityEndTime: uint128(block.timestamp + 12 hours),
            generalStartTime: uint128(block.timestamp + 12 hours),
            generalEndTime: uint128(block.timestamp + 14 hours),
            standardPrice: 50 ether,
            discountCodeDiscount: 5 ether
        });
        powerPass.startNewRound(config2, 0);
        powerPass.batchSetWhitelists(accounts, priorityAmounts, generalAmounts);
        vm.stopPrank();

        usdt.mint(user, 1000 ether);
        vm.prank(user);
        usdt.approve(address(powerPass), 1000 ether);
        vm.prank(user);
        vm.expectRevert(PowerPassNoActiveSalesRound.selector);
        powerPass.mint(1, "");
    }

    function testCombinedAllocationAcrossRounds() public {
        vm.startPrank(admin);
        address[] memory accounts = new address[](1);
        uint256[] memory priority = new uint256[](1);
        uint256[] memory general = new uint256[](1);

        accounts[0] = user;
        priority[0] = 8;
        general[0] = 8;

        uint256 priorityStart = block.timestamp + 1 hours;
        uint256 generalStart = block.timestamp + 3 hours;
        IPowerPass.SalesConfig memory config = IPowerPass.SalesConfig({
            priorityStartTime: uint128(priorityStart),
            priorityEndTime: uint128(priorityStart + 1 hours),
            generalStartTime: uint128(generalStart),
            generalEndTime: uint128(generalStart + 2 hours),
            standardPrice: 50 ether,
            discountCodeDiscount: 5 ether
        });
        powerPass.startNewRound(config, 0);
        powerPass.batchSetWhitelists(accounts, priority, general);
        vm.stopPrank();

        usdt.mint(user, 1000 ether);
        vm.startPrank(user);
        usdt.approve(address(powerPass), 1000 ether);

        vm.warp(priorityStart + 1);
        powerPass.mint(5, "");

        vm.warp(generalStart + 1);
        vm.expectRevert(abi.encodeWithSelector(PowerPassExceedsAllocation.selector, user, 4, 3));
        powerPass.mint(4, "");

        powerPass.mint(3, "");
        vm.stopPrank();

        assertEq(powerPass.totalSupply(), 8);
    }

    function testNovaDiscountAppliesPricing() public {
        vm.startPrank(admin);
        address[] memory accounts = new address[](1);
        uint256[] memory priorityAmounts = new uint256[](1);
        uint256[] memory generalAmounts = new uint256[](1);

        accounts[0] = user;
        priorityAmounts[0] = 5;
        generalAmounts[0] = 5;

        IPowerPass.SalesConfig memory config = IPowerPass.SalesConfig({
            priorityStartTime: uint128(block.timestamp + 1),
            priorityEndTime: uint128(block.timestamp + 2 hours),
            generalStartTime: uint128(block.timestamp + 2 hours),
            generalEndTime: uint128(block.timestamp + 4 hours),
            standardPrice: 50 ether,
            discountCodeDiscount: 5 ether
        });
        powerPass.startNewRound(config, 0);
        powerPass.batchSetWhitelists(accounts, priorityAmounts, generalAmounts);
        uint256[] memory novaDiscounts = new uint256[](1);
        novaDiscounts[0] = 5;
        powerPass.batchSetNovaDiscounts(accounts, novaDiscounts);
        vm.stopPrank();

        usdt.mint(user, 1000 ether);
        vm.startPrank(user);
        usdt.approve(address(powerPass), 1000 ether);
        vm.warp(uint256(config.priorityStartTime) + 1);
        powerPass.mint(2, "");
        vm.stopPrank();

        assertEq(usdt.balanceOf(user), 1000 ether - 80 ether);
    }

    function testDiscountCodeAppliesReduction() public {
        vm.startPrank(admin);
        address[] memory accounts = new address[](1);
        uint256[] memory priorityAmounts = new uint256[](1);
        uint256[] memory generalAmounts = new uint256[](1);

        accounts[0] = user;
        priorityAmounts[0] = 0;
        generalAmounts[0] = 5;

        uint256 priorityStart = block.timestamp + 1 hours;
        uint256 generalStart = block.timestamp + 3 hours;
        IPowerPass.SalesConfig memory config = IPowerPass.SalesConfig({
            priorityStartTime: uint128(priorityStart),
            priorityEndTime: uint128(priorityStart + 30 minutes),
            generalStartTime: uint128(generalStart),
            generalEndTime: uint128(generalStart + 2 hours),
            standardPrice: 50 ether,
            discountCodeDiscount: 5 ether
        });
        powerPass.startNewRound(config, 0);
        powerPass.batchSetWhitelists(accounts, priorityAmounts, generalAmounts);

        bytes32 codeHash = keccak256(bytes("POWER5"));
        bytes32[] memory codeHashes = new bytes32[](1);
        codeHashes[0] = codeHash;
        powerPass.addDiscountCodes(codeHashes);
        vm.stopPrank();

        usdt.mint(user, 1000 ether);
        vm.startPrank(user);
        usdt.approve(address(powerPass), 1000 ether);
        vm.warp(generalStart + 1);
        powerPass.mint(2, "POWER5");
        vm.stopPrank();

        assertEq(usdt.balanceOf(user), 1000 ether - 90 ether);
    }

    function testMintWithInvalidDiscountCodeReverts() public {
        vm.startPrank(admin);
        address[] memory accounts = new address[](1);
        uint256[] memory priorityAmounts = new uint256[](1);
        uint256[] memory generalAmounts = new uint256[](1);

        accounts[0] = user;
        priorityAmounts[0] = 0;
        generalAmounts[0] = 5;

        uint256 priorityStart = block.timestamp + 1 hours;
        uint256 generalStart = block.timestamp + 2 hours;
        IPowerPass.SalesConfig memory config = IPowerPass.SalesConfig({
            priorityStartTime: uint128(priorityStart),
            priorityEndTime: uint128(priorityStart + 30 minutes),
            generalStartTime: uint128(generalStart),
            generalEndTime: uint128(generalStart + 2 hours),
            standardPrice: 50 ether,
            discountCodeDiscount: 5 ether
        });
        powerPass.startNewRound(config, 0);
        powerPass.batchSetWhitelists(accounts, priorityAmounts, generalAmounts);
        vm.stopPrank();

        usdt.mint(user, 1000 ether);
        vm.startPrank(user);
        usdt.approve(address(powerPass), 1000 ether);
        vm.warp(generalStart + 1);
        vm.expectRevert(PowerPassDiscountCodeInvalid.selector);
        powerPass.mint(1, "BADCODE");
        vm.stopPrank();
    }

    function testSetDiscountCodeDiscountCannotExceedStandard() public {
        vm.startPrank(admin);
        IPowerPass.SalesConfig memory config = IPowerPass.SalesConfig({
            priorityStartTime: uint128(block.timestamp + 1 hours),
            priorityEndTime: uint128(block.timestamp + 2 hours),
            generalStartTime: uint128(block.timestamp + 2 hours),
            generalEndTime: uint128(block.timestamp + 4 hours),
            standardPrice: 50 ether,
            discountCodeDiscount: 5 ether
        });
        powerPass.startNewRound(config, 0);
        vm.expectRevert(PowerPassInvalidDiscountAmount.selector);
        powerPass.setDiscountCodeDiscount(60 ether);
        vm.stopPrank();
    }

    function testDiscountCodeValidityView() public {
        bytes32 codeHash = keccak256(bytes("POWER5"));
        bytes32[] memory codeHashes = new bytes32[](1);
        codeHashes[0] = codeHash;

        vm.prank(admin);
        powerPass.addDiscountCodes(codeHashes);
        assertTrue(powerPass.isDiscountCodeValid(codeHash));

        vm.prank(admin);
        powerPass.removeDiscountCodes(codeHashes);
        assertFalse(powerPass.isDiscountCodeValid(codeHash));
    }

    function testBurnSuccess() public {
        // First mint a token through whitelist system
        vm.startPrank(admin);
        address[] memory accounts = new address[](1);
        uint256[] memory priorityAmounts = new uint256[](1);
        uint256[] memory generalAmounts = new uint256[](1);

        accounts[0] = user;
        priorityAmounts[0] = 5;
        generalAmounts[0] = 5;

        IPowerPass.SalesConfig memory config = IPowerPass.SalesConfig({
            priorityStartTime: uint128(block.timestamp),
            priorityEndTime: uint128(block.timestamp + 2 hours),
            generalStartTime: uint128(block.timestamp + 2 hours),
            generalEndTime: uint128(block.timestamp + 4 hours),
            standardPrice: 50 ether,
            discountCodeDiscount: 5 ether
        });
        powerPass.startNewRound(config, 0);
        powerPass.batchSetWhitelists(accounts, priorityAmounts, generalAmounts);
        vm.stopPrank();

        // Mint token
        usdt.mint(user, 1000 ether);
        vm.prank(user);
        usdt.approve(address(powerPass), 1000 ether);
        vm.prank(user);
        powerPass.mint(1, "");

        uint256 tokenId = 0;

        // Burn token
        vm.prank(user);
        powerPass.burn(tokenId);

        assertEq(powerPass.totalSupply(), 0);

        vm.expectRevert();
        powerPass.ownerOf(tokenId);
    }

    function testBurnEmitsEvent() public {
        // Set up and mint token
        vm.startPrank(admin);
        address[] memory accounts = new address[](1);
        uint256[] memory priorityAmounts = new uint256[](1);
        uint256[] memory generalAmounts = new uint256[](1);

        accounts[0] = user;
        priorityAmounts[0] = 5;
        generalAmounts[0] = 5;

        IPowerPass.SalesConfig memory config = IPowerPass.SalesConfig({
            priorityStartTime: uint128(block.timestamp),
            priorityEndTime: uint128(block.timestamp + 2 hours),
            generalStartTime: uint128(block.timestamp + 2 hours),
            generalEndTime: uint128(block.timestamp + 4 hours),
            standardPrice: 50 ether,
            discountCodeDiscount: 5 ether
        });
        powerPass.startNewRound(config, 0);
        powerPass.batchSetWhitelists(accounts, priorityAmounts, generalAmounts);
        vm.stopPrank();

        usdt.mint(user, 1000 ether);
        vm.prank(user);
        usdt.approve(address(powerPass), 1000 ether);
        vm.prank(user);
        powerPass.mint(1, "");

        uint256 tokenId = 0;

        vm.expectEmit(true, false, false, true);
        emit PowerPassBurned(tokenId);

        vm.prank(user);
        powerPass.burn(tokenId);
    }

    function testBurnRevertsWhenTokenNotFound() public {
        vm.expectRevert(PowerPassTokenNotFound.selector);

        vm.prank(user);
        powerPass.burn(999);
    }

    function testBurnRevertsWhenNotOwnerOrApproved() public {
        // Set up and mint token
        vm.startPrank(admin);
        address[] memory accounts = new address[](1);
        uint256[] memory priorityAmounts = new uint256[](1);
        uint256[] memory generalAmounts = new uint256[](1);

        accounts[0] = user;
        priorityAmounts[0] = 5;
        generalAmounts[0] = 5;

        IPowerPass.SalesConfig memory config = IPowerPass.SalesConfig({
            priorityStartTime: uint128(block.timestamp),
            priorityEndTime: uint128(block.timestamp + 2 hours),
            generalStartTime: uint128(block.timestamp + 2 hours),
            generalEndTime: uint128(block.timestamp + 4 hours),
            standardPrice: 50 ether,
            discountCodeDiscount: 5 ether
        });
        powerPass.startNewRound(config, 0);
        powerPass.batchSetWhitelists(accounts, priorityAmounts, generalAmounts);
        vm.stopPrank();

        usdt.mint(user, 1000 ether);
        vm.prank(user);
        usdt.approve(address(powerPass), 1000 ether);
        vm.prank(user);
        powerPass.mint(1, "");

        uint256 tokenId = 0;
        address notOwner = makeAddr("notOwner");

        vm.expectRevert(PowerPassNotOwnerOrApproved.selector);

        vm.prank(notOwner);
        powerPass.burn(tokenId);
    }

    function testBurnSuccessWhenApproved() public {
        // Set up and mint token
        vm.startPrank(admin);
        address[] memory accounts = new address[](1);
        uint256[] memory priorityAmounts = new uint256[](1);
        uint256[] memory generalAmounts = new uint256[](1);

        accounts[0] = user;
        priorityAmounts[0] = 5;
        generalAmounts[0] = 5;

        IPowerPass.SalesConfig memory config = IPowerPass.SalesConfig({
            priorityStartTime: uint128(block.timestamp),
            priorityEndTime: uint128(block.timestamp + 2 hours),
            generalStartTime: uint128(block.timestamp + 2 hours),
            generalEndTime: uint128(block.timestamp + 4 hours),
            standardPrice: 50 ether,
            discountCodeDiscount: 5 ether
        });
        powerPass.startNewRound(config, 0);
        powerPass.batchSetWhitelists(accounts, priorityAmounts, generalAmounts);
        vm.stopPrank();

        usdt.mint(user, 1000 ether);
        vm.prank(user);
        usdt.approve(address(powerPass), 1000 ether);
        vm.prank(user);
        powerPass.mint(1, "");

        uint256 tokenId = 0;
        address approved = makeAddr("approved");

        vm.prank(user);
        powerPass.approve(approved, tokenId);

        vm.prank(approved);
        powerPass.burn(tokenId);

        assertEq(powerPass.totalSupply(), 0);
    }

    function testSetTokenUriSuccess() public {
        // Set up and mint token
        vm.startPrank(admin);
        address[] memory accounts = new address[](1);
        uint256[] memory priorityAmounts = new uint256[](1);
        uint256[] memory generalAmounts = new uint256[](1);

        accounts[0] = user;
        priorityAmounts[0] = 5;
        generalAmounts[0] = 5;

        IPowerPass.SalesConfig memory config = IPowerPass.SalesConfig({
            priorityStartTime: uint128(block.timestamp),
            priorityEndTime: uint128(block.timestamp + 2 hours),
            generalStartTime: uint128(block.timestamp + 2 hours),
            generalEndTime: uint128(block.timestamp + 4 hours),
            standardPrice: 50 ether,
            discountCodeDiscount: 5 ether
        });
        powerPass.startNewRound(config, 0);
        powerPass.batchSetWhitelists(accounts, priorityAmounts, generalAmounts);
        vm.stopPrank();

        usdt.mint(user, 1000 ether);
        vm.prank(user);
        usdt.approve(address(powerPass), 1000 ether);
        vm.prank(user);
        powerPass.mint(1, "");

        uint256 tokenId = 0;
        string memory newURI = "https://example.com/token/1-updated";

        vm.prank(admin);
        powerPass.setBaseURI("");
        vm.prank(admin);
        powerPass.setTokenURI(tokenId, newURI);

        assertEq(powerPass.tokenURI(tokenId), newURI);
    }

    function testSetTokenUriRevertsWhenNotAdmin() public {
        // Set up and mint token
        vm.startPrank(admin);
        address[] memory accounts = new address[](1);
        uint256[] memory priorityAmounts = new uint256[](1);
        uint256[] memory generalAmounts = new uint256[](1);

        accounts[0] = user;
        priorityAmounts[0] = 5;
        generalAmounts[0] = 5;

        IPowerPass.SalesConfig memory config = IPowerPass.SalesConfig({
            priorityStartTime: uint128(block.timestamp),
            priorityEndTime: uint128(block.timestamp + 2 hours),
            generalStartTime: uint128(block.timestamp + 2 hours),
            generalEndTime: uint128(block.timestamp + 4 hours),
            standardPrice: 50 ether,
            discountCodeDiscount: 5 ether
        });
        powerPass.startNewRound(config, 0);
        powerPass.batchSetWhitelists(accounts, priorityAmounts, generalAmounts);
        vm.stopPrank();

        usdt.mint(user, 1000 ether);
        vm.prank(user);
        usdt.approve(address(powerPass), 1000 ether);
        vm.prank(user);
        powerPass.mint(1, "");

        uint256 tokenId = 0;
        string memory newURI = "https://example.com/token/1-updated";

        vm.expectRevert();

        vm.prank(user);
        powerPass.setTokenURI(tokenId, newURI);
    }

    function testSetTokenUriRevertsWhenTokenNotFound() public {
        vm.expectRevert(PowerPassTokenNotFound.selector);

        vm.prank(admin);
        powerPass.setTokenURI(999, "https://example.com/token/999");
    }

    function testConstruction() public view {
        assertEq(powerPass.name(), "PowerPass");
        assertEq(powerPass.symbol(), "POWERPASS");
        assertEq(powerPass.maxSupply(), 5000);
        assertEq(powerPass.totalSupply(), 0);
        assertTrue(powerPass.hasRole(DEFAULT_ADMIN_ROLE, admin));
    }

    function testSupportsInterface() public view {
        assertTrue(powerPass.supportsInterface(0x7965db0b)); // AccessControl
        assertTrue(powerPass.supportsInterface(0x80ac58cd)); // ERC721
        assertTrue(powerPass.supportsInterface(0x5b5e139f)); // ERC721Metadata
        assertTrue(powerPass.supportsInterface(0x01ffc9a7)); // ERC165
    }

    // ========================================
    // New Whitelist Allocation Tests
    // ========================================

    function testPriorityAllocationCalculation() public {
        // Test priority allocation logic: +5 per MAGNA/NOVA token (max 10)

        // 1 MAGNA should give 5 allocation
        vm.startPrank(admin);
        // Start a round first
        IPowerPass.SalesConfig memory config = IPowerPass.SalesConfig({
            priorityStartTime: uint128(block.timestamp + 1 hours),
            priorityEndTime: uint128(block.timestamp + 3 hours),
            generalStartTime: uint128(block.timestamp + 3 hours),
            generalEndTime: uint128(block.timestamp + 5 hours),
            standardPrice: 50 ether,
            discountCodeDiscount: 5 ether
        });
        powerPass.startNewRound(config, 0);

        address[] memory accounts = new address[](1);
        uint256[] memory priorityAmounts = new uint256[](1);
        uint256[] memory generalAmounts = new uint256[](1);

        accounts[0] = user;
        priorityAmounts[0] = 5; // 1 MAGNA * 5 = 5
        generalAmounts[0] = 0;

        powerPass.batchSetWhitelists(accounts, priorityAmounts, generalAmounts);
        vm.stopPrank();

        // Check whitelist info
        IPowerPass.WhitelistInfo memory info = powerPass.getWhitelistInfo(user);
        assertEq(info.priorityAllocation, 5);
        assertEq(info.generalAllocation, 5);
    }

    function testPriorityAllocationMax() public {
        // Test max allocation: Should cap at 10 even with more tokens
        vm.startPrank(admin);
        // Start a round first
        IPowerPass.SalesConfig memory config = IPowerPass.SalesConfig({
            priorityStartTime: uint128(block.timestamp + 1 hours),
            priorityEndTime: uint128(block.timestamp + 3 hours),
            generalStartTime: uint128(block.timestamp + 3 hours),
            generalEndTime: uint128(block.timestamp + 5 hours),
            standardPrice: 50 ether,
            discountCodeDiscount: 5 ether
        });
        powerPass.startNewRound(config, 0);

        address[] memory accounts = new address[](1);
        uint256[] memory priorityAmounts = new uint256[](1);
        uint256[] memory generalAmounts = new uint256[](1);

        accounts[0] = user;
        priorityAmounts[0] = 10; // Max allocation (2+ MAGNA/NOVA tokens)
        generalAmounts[0] = 0;

        powerPass.batchSetWhitelists(accounts, priorityAmounts, generalAmounts);
        vm.stopPrank();

        IPowerPass.WhitelistInfo memory info = powerPass.getWhitelistInfo(user);
        assertEq(info.priorityAllocation, 10);
        assertEq(info.generalAllocation, 10);
    }

    function testGeneralAllocationCalculation() public {
        // Test general allocation logic: +2 per ESSENTIA, +5 per MAGNA/NOVA (max 10)

        // 2 ESSENTIA + 1 MAGNA should give 2*2 + 1*5 = 9 allocation
        vm.startPrank(admin);
        // Start a round first
        IPowerPass.SalesConfig memory config = IPowerPass.SalesConfig({
            priorityStartTime: uint128(block.timestamp + 1 hours),
            priorityEndTime: uint128(block.timestamp + 3 hours),
            generalStartTime: uint128(block.timestamp + 3 hours),
            generalEndTime: uint128(block.timestamp + 5 hours),
            standardPrice: 50 ether,
            discountCodeDiscount: 5 ether
        });
        powerPass.startNewRound(config, 0);

        address[] memory accounts = new address[](1);
        uint256[] memory priorityAmounts = new uint256[](1);
        uint256[] memory generalAmounts = new uint256[](1);

        accounts[0] = user;
        priorityAmounts[0] = 5; // 1 MAGNA for priority
        generalAmounts[0] = 9; // 2 ESSENTIA + 1 MAGNA = 4 + 5 = 9

        powerPass.batchSetWhitelists(accounts, priorityAmounts, generalAmounts);
        vm.stopPrank();

        IPowerPass.WhitelistInfo memory info = powerPass.getWhitelistInfo(user);
        assertEq(info.priorityAllocation, 5);
        assertEq(info.generalAllocation, 9);
    }

    function testGeneralAllocationMax() public {
        // Test max allocation for general round
        vm.startPrank(admin);
        // Start a round first
        IPowerPass.SalesConfig memory config = IPowerPass.SalesConfig({
            priorityStartTime: uint128(block.timestamp + 1 hours),
            priorityEndTime: uint128(block.timestamp + 3 hours),
            generalStartTime: uint128(block.timestamp + 3 hours),
            generalEndTime: uint128(block.timestamp + 5 hours),
            standardPrice: 50 ether,
            discountCodeDiscount: 5 ether
        });
        powerPass.startNewRound(config, 0);

        address[] memory accounts = new address[](1);
        uint256[] memory priorityAmounts = new uint256[](1);
        uint256[] memory generalAmounts = new uint256[](1);

        accounts[0] = user;
        priorityAmounts[0] = 10;
        generalAmounts[0] = 10; // Should cap at 10

        powerPass.batchSetWhitelists(accounts, priorityAmounts, generalAmounts);
        vm.stopPrank();

        IPowerPass.WhitelistInfo memory info = powerPass.getWhitelistInfo(user);
        assertEq(info.generalAllocation, 10);
    }

    function testEssentiaOnlyAllocation() public {
        // Test user with only ESSENTIA tokens (general round only)
        vm.startPrank(admin);
        // Start a round first
        IPowerPass.SalesConfig memory config = IPowerPass.SalesConfig({
            priorityStartTime: uint128(block.timestamp + 1 hours),
            priorityEndTime: uint128(block.timestamp + 3 hours),
            generalStartTime: uint128(block.timestamp + 3 hours),
            generalEndTime: uint128(block.timestamp + 5 hours),
            standardPrice: 50 ether,
            discountCodeDiscount: 5 ether
        });
        powerPass.startNewRound(config, 0);

        address[] memory accounts = new address[](1);
        uint256[] memory priorityAmounts = new uint256[](1);
        uint256[] memory generalAmounts = new uint256[](1);

        accounts[0] = user;
        priorityAmounts[0] = 0; // No MAGNA/NOVA, not eligible for priority
        generalAmounts[0] = 6; // 3 ESSENTIA * 2 = 6

        powerPass.batchSetWhitelists(accounts, priorityAmounts, generalAmounts);
        vm.stopPrank();

        IPowerPass.WhitelistInfo memory info = powerPass.getWhitelistInfo(user);
        assertEq(info.priorityAllocation, 0);
        assertEq(info.generalAllocation, 6);
    }

    function testNoTokensNoAllocation() public {
        // Test user with no staked tokens should have no allocation
        IPowerPass.WhitelistInfo memory info = powerPass.getWhitelistInfo(user);
        assertEq(info.priorityAllocation, 0);
        assertEq(info.generalAllocation, 0);
    }

    function testMintStatusWithAllocations() public {
        // Set up whitelist with both allocations
        vm.startPrank(admin);
        // Configure sales rounds for testing - must be done first
        IPowerPass.SalesConfig memory config = IPowerPass.SalesConfig({
            priorityStartTime: uint128(block.timestamp + 1 hours),
            priorityEndTime: uint128(block.timestamp + 3 hours),
            generalStartTime: uint128(block.timestamp + 3 hours),
            generalEndTime: uint128(block.timestamp + 5 hours),
            standardPrice: 50 ether,
            discountCodeDiscount: 5 ether // 50 USDT equivalent
        });
        powerPass.startNewRound(config, 0);

        address[] memory accounts = new address[](1);
        uint256[] memory priorityAmounts = new uint256[](1);
        uint256[] memory generalAmounts = new uint256[](1);

        accounts[0] = user;
        priorityAmounts[0] = 5;
        generalAmounts[0] = 8;

        powerPass.batchSetWhitelists(accounts, priorityAmounts, generalAmounts);
        uint256[] memory novaDiscounts = new uint256[](1);
        novaDiscounts[0] = 5;
        powerPass.batchSetNovaDiscounts(accounts, novaDiscounts);
        vm.stopPrank();

        // Check mint status
        IPowerPass.MintStatus memory status = powerPass.getMintStatus(user);
        assertEq(status.priorityRemaining, 5);
        assertEq(status.generalRemaining, 8);
        assertEq(status.novaDiscountRemaining, 5);
        assertEq(status.standardPrice, 50 ether);
        assertEq(status.novaDiscountPrice, 40 ether);
        assertEq(status.discountCodeDiscount, 5 ether);
        assertTrue(status.hasNovaDiscount);
        assertFalse(status.isPriorityActive); // Not started yet
        assertFalse(status.isGeneralActive); // Not started yet
    }

    function testCustodialMintRequiresWhitelist() public {
        address custodialWallet = makeAddr("custodialWallet");

        vm.startPrank(admin);
        powerPass.grantRole(powerPass.MINTER_ROLE(), admin);

        vm.expectRevert(
            abi.encodeWithSelector(PowerPassCustodialNotWhitelisted.selector, custodialWallet)
        );
        powerPass.mint(custodialWallet, "https://example.com/custodial/1");
        vm.stopPrank();
    }

    function testCustodialMintRespectsAllocation() public {
        address custodialWallet = makeAddr("custodialWallet");

        vm.startPrank(admin);
        powerPass.grantRole(powerPass.MINTER_ROLE(), admin);

        address[] memory accounts = new address[](1);
        uint256[] memory allocations = new uint256[](1);
        accounts[0] = custodialWallet;
        allocations[0] = 2;
        powerPass.batchSetCustodialWhitelists(accounts, allocations);

        uint256 tokenId1 = powerPass.mint(custodialWallet, "https://example.com/custodial/1");
        uint256 tokenId2 = powerPass.mint(custodialWallet, "https://example.com/custodial/2");

        assertEq(powerPass.ownerOf(tokenId1), custodialWallet);
        assertEq(powerPass.ownerOf(tokenId2), custodialWallet);

        vm.expectRevert(
            abi.encodeWithSelector(
                PowerPassCustodialExceedsAllocation.selector, custodialWallet, 1, 0
            )
        );
        powerPass.mint(custodialWallet, "https://example.com/custodial/3");
        vm.stopPrank();

        IPowerPass.CustodialWhitelistInfo memory info =
            powerPass.getCustodialWhitelistInfo(custodialWallet);
        assertEq(info.minted, 2);
        assertEq(info.allocation, 2);
    }

    // ========================================
    // Multi-Round Functionality Tests
    // ========================================

    function testRoundSupplyLimit() public {
        vm.startPrank(admin);
        // Create round with supply limit of 2
        IPowerPass.SalesConfig memory config = IPowerPass.SalesConfig({
            priorityStartTime: uint128(block.timestamp),
            priorityEndTime: uint128(block.timestamp + 2 hours),
            generalStartTime: uint128(block.timestamp + 2 hours),
            generalEndTime: uint128(block.timestamp + 4 hours),
            standardPrice: 50 ether,
            discountCodeDiscount: 5 ether
        });
        powerPass.startNewRound(config, 2); // Limit to 2 NFTs for this round

        address[] memory accounts = new address[](1);
        uint256[] memory priorityAmounts = new uint256[](1);
        uint256[] memory generalAmounts = new uint256[](1);
        accounts[0] = user;
        priorityAmounts[0] = 10;
        generalAmounts[0] = 10;
        powerPass.batchSetWhitelists(accounts, priorityAmounts, generalAmounts);
        vm.stopPrank();

        usdt.mint(user, 1000 ether);
        vm.startPrank(user);
        usdt.approve(address(powerPass), 1000 ether);

        // First mint of 2 should succeed
        powerPass.mint(2, "");
        assertEq(powerPass.totalSupply(), 2);

        // Trying to mint more should fail due to round limit
        vm.expectRevert(abi.encodeWithSelector(PowerPassRoundLimitExceeded.selector, 1, 0));
        powerPass.mint(1, "");
        vm.stopPrank();
    }

    function testMultipleRoundsIndependentWhitelists() public {
        // Round 1
        vm.startPrank(admin);
        IPowerPass.SalesConfig memory config1 = IPowerPass.SalesConfig({
            priorityStartTime: uint128(block.timestamp),
            priorityEndTime: uint128(block.timestamp + 1 hours),
            generalStartTime: uint128(block.timestamp + 1 hours),
            generalEndTime: uint128(block.timestamp + 2 hours),
            standardPrice: 50 ether,
            discountCodeDiscount: 5 ether
        });
        powerPass.startNewRound(config1, 100);

        address[] memory accounts = new address[](1);
        uint256[] memory priorityAmounts = new uint256[](1);
        uint256[] memory generalAmounts = new uint256[](1);
        accounts[0] = user;
        priorityAmounts[0] = 3;
        generalAmounts[0] = 3;
        powerPass.batchSetWhitelists(accounts, priorityAmounts, generalAmounts);
        vm.stopPrank();

        usdt.mint(user, 1000 ether);
        vm.prank(user);
        usdt.approve(address(powerPass), 1000 ether);

        // Mint all 3 in round 1
        vm.prank(user);
        powerPass.mint(3, "");
        assertEq(powerPass.totalSupply(), 3);

        // User should have 0 remaining in round 1
        IPowerPass.MintStatus memory status1 = powerPass.getMintStatus(user);
        assertEq(status1.priorityRemaining, 0);

        // Start Round 2 with new whitelist
        vm.startPrank(admin);
        IPowerPass.SalesConfig memory config2 = IPowerPass.SalesConfig({
            priorityStartTime: uint128(block.timestamp),
            priorityEndTime: uint128(block.timestamp + 1 hours),
            generalStartTime: uint128(block.timestamp + 1 hours),
            generalEndTime: uint128(block.timestamp + 2 hours),
            standardPrice: 60 ether,
            discountCodeDiscount: 10 ether
        });
        powerPass.startNewRound(config2, 100);

        // User gets new allocation in round 2
        priorityAmounts[0] = 5;
        generalAmounts[0] = 5;
        powerPass.batchSetWhitelists(accounts, priorityAmounts, generalAmounts);
        vm.stopPrank();

        // User can mint again in round 2
        IPowerPass.MintStatus memory status2 = powerPass.getMintStatus(user);
        assertEq(status2.priorityRemaining, 5);
        assertEq(status2.standardPrice, 60 ether);

        vm.prank(user);
        powerPass.mint(2, "");
        assertEq(powerPass.totalSupply(), 5);
    }

    function testGetCurrentRoundInfo() public {
        vm.startPrank(admin);
        IPowerPass.SalesConfig memory config = IPowerPass.SalesConfig({
            priorityStartTime: uint128(block.timestamp),
            priorityEndTime: uint128(block.timestamp + 2 hours),
            generalStartTime: uint128(block.timestamp + 2 hours),
            generalEndTime: uint128(block.timestamp + 4 hours),
            standardPrice: 50 ether,
            discountCodeDiscount: 5 ether
        });
        powerPass.startNewRound(config, 1000);

        address[] memory accounts = new address[](1);
        uint256[] memory priorityAmounts = new uint256[](1);
        uint256[] memory generalAmounts = new uint256[](1);
        accounts[0] = user;
        priorityAmounts[0] = 10;
        generalAmounts[0] = 10;
        powerPass.batchSetWhitelists(accounts, priorityAmounts, generalAmounts);
        vm.stopPrank();

        // Check round info
        IPowerPass.RoundInfo memory roundInfo = powerPass.getCurrentRoundInfo();
        assertEq(roundInfo.roundId, 1);
        assertEq(roundInfo.supplyLimit, 1000);
        assertEq(roundInfo.mintedCount, 0);
        assertEq(roundInfo.remaining, 1000);

        // Mint some tokens
        usdt.mint(user, 500 ether);
        vm.startPrank(user);
        usdt.approve(address(powerPass), 500 ether);
        powerPass.mint(5, "");
        vm.stopPrank();

        // Check updated round info
        roundInfo = powerPass.getCurrentRoundInfo();
        assertEq(roundInfo.mintedCount, 5);
        assertEq(roundInfo.remaining, 995);
    }

    function testGetRoundConfig() public {
        vm.startPrank(admin);
        IPowerPass.SalesConfig memory config = IPowerPass.SalesConfig({
            priorityStartTime: uint128(block.timestamp + 100),
            priorityEndTime: uint128(block.timestamp + 200),
            generalStartTime: uint128(block.timestamp + 200),
            generalEndTime: uint128(block.timestamp + 300),
            standardPrice: 75 ether,
            discountCodeDiscount: 15 ether
        });
        powerPass.startNewRound(config, 500);
        vm.stopPrank();

        (IPowerPass.SalesConfig memory retrievedConfig, uint256 supplyLimit, uint256 mintedCount) =
            powerPass.getRoundConfig(1);

        assertEq(retrievedConfig.priorityStartTime, config.priorityStartTime);
        assertEq(retrievedConfig.priorityEndTime, config.priorityEndTime);
        assertEq(retrievedConfig.generalStartTime, config.generalStartTime);
        assertEq(retrievedConfig.generalEndTime, config.generalEndTime);
        assertEq(retrievedConfig.standardPrice, 75 ether);
        assertEq(retrievedConfig.discountCodeDiscount, 15 ether);
        assertEq(supplyLimit, 500);
        assertEq(mintedCount, 0);
    }

    function testGetWhitelistInfoForRound() public {
        // Round 1
        vm.startPrank(admin);
        IPowerPass.SalesConfig memory config1 = IPowerPass.SalesConfig({
            priorityStartTime: uint128(block.timestamp),
            priorityEndTime: uint128(block.timestamp + 1 hours),
            generalStartTime: uint128(block.timestamp + 1 hours),
            generalEndTime: uint128(block.timestamp + 2 hours),
            standardPrice: 50 ether,
            discountCodeDiscount: 5 ether
        });
        powerPass.startNewRound(config1, 100);

        address[] memory accounts = new address[](1);
        uint256[] memory priorityAmounts = new uint256[](1);
        uint256[] memory generalAmounts = new uint256[](1);
        accounts[0] = user;
        priorityAmounts[0] = 3;
        generalAmounts[0] = 5;
        powerPass.batchSetWhitelists(accounts, priorityAmounts, generalAmounts);

        // Start Round 2
        IPowerPass.SalesConfig memory config2 = IPowerPass.SalesConfig({
            priorityStartTime: uint128(block.timestamp),
            priorityEndTime: uint128(block.timestamp + 1 hours),
            generalStartTime: uint128(block.timestamp + 1 hours),
            generalEndTime: uint128(block.timestamp + 2 hours),
            standardPrice: 60 ether,
            discountCodeDiscount: 10 ether
        });
        powerPass.startNewRound(config2, 100);

        priorityAmounts[0] = 7;
        generalAmounts[0] = 10;
        powerPass.batchSetWhitelists(accounts, priorityAmounts, generalAmounts);
        vm.stopPrank();

        // Check round 1 whitelist (should still be preserved)
        IPowerPass.WhitelistInfo memory info1 = powerPass.getWhitelistInfoForRound(1, user);
        assertEq(info1.priorityAllocation, 3);
        assertEq(info1.generalAllocation, 5);

        // Check round 2 whitelist
        IPowerPass.WhitelistInfo memory info2 = powerPass.getWhitelistInfoForRound(2, user);
        assertEq(info2.priorityAllocation, 7);
        assertEq(info2.generalAllocation, 10);
    }

    function testStartNewRoundEmitsEvent() public {
        IPowerPass.SalesConfig memory config = IPowerPass.SalesConfig({
            priorityStartTime: uint128(block.timestamp + 100),
            priorityEndTime: uint128(block.timestamp + 200),
            generalStartTime: uint128(block.timestamp + 200),
            generalEndTime: uint128(block.timestamp + 300),
            standardPrice: 50 ether,
            discountCodeDiscount: 5 ether
        });

        vm.expectEmit(true, false, false, true);
        emit PowerPassNewRoundStarted(
            1,
            uint128(block.timestamp + 100),
            uint128(block.timestamp + 200),
            uint128(block.timestamp + 200),
            uint128(block.timestamp + 300),
            50 ether,
            5 ether,
            1000,
            block.timestamp
        );

        vm.prank(admin);
        powerPass.startNewRound(config, 1000);
    }

    function testBatchSetWhitelistsRequiresActiveRound() public {
        address[] memory accounts = new address[](1);
        uint256[] memory priorityAmounts = new uint256[](1);
        uint256[] memory generalAmounts = new uint256[](1);
        accounts[0] = user;
        priorityAmounts[0] = 5;
        generalAmounts[0] = 5;

        // Should revert because no round has been started
        vm.prank(admin);
        vm.expectRevert(PowerPassNoActiveRound.selector);
        powerPass.batchSetWhitelists(accounts, priorityAmounts, generalAmounts);
    }

    function testBatchSetNovaDiscountsRequiresActiveRound() public {
        address[] memory accounts = new address[](1);
        uint256[] memory discountAllocations = new uint256[](1);
        accounts[0] = user;
        discountAllocations[0] = 5;

        // Should revert because no round has been started
        vm.prank(admin);
        vm.expectRevert(PowerPassNoActiveRound.selector);
        powerPass.batchSetNovaDiscounts(accounts, discountAllocations);
    }

    function testUnlimitedRoundSupply() public {
        vm.startPrank(admin);
        // Create round with 0 supply limit (unlimited)
        IPowerPass.SalesConfig memory config = IPowerPass.SalesConfig({
            priorityStartTime: uint128(block.timestamp),
            priorityEndTime: uint128(block.timestamp + 2 hours),
            generalStartTime: uint128(block.timestamp + 2 hours),
            generalEndTime: uint128(block.timestamp + 4 hours),
            standardPrice: 50 ether,
            discountCodeDiscount: 5 ether
        });
        powerPass.startNewRound(config, 0); // 0 = unlimited

        address[] memory accounts = new address[](1);
        uint256[] memory priorityAmounts = new uint256[](1);
        uint256[] memory generalAmounts = new uint256[](1);
        accounts[0] = user;
        priorityAmounts[0] = 10;
        generalAmounts[0] = 10;
        powerPass.batchSetWhitelists(accounts, priorityAmounts, generalAmounts);
        vm.stopPrank();

        // Check round info shows unlimited
        IPowerPass.RoundInfo memory roundInfo = powerPass.getCurrentRoundInfo();
        assertEq(roundInfo.supplyLimit, 0);
        // When supplyLimit is 0, remaining shows MAX_SUPPLY minus total minted
        assertEq(roundInfo.remaining, 5000);

        // Minting should work without round limit check
        usdt.mint(user, 1000 ether);
        vm.startPrank(user);
        usdt.approve(address(powerPass), 1000 ether);
        powerPass.mint(10, "");
        vm.stopPrank();

        assertEq(powerPass.totalSupply(), 10);
    }
}
