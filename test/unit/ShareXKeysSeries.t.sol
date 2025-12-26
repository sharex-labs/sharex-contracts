// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {ShareXKeysSeries} from "../../src/ShareXKeysSeries.sol";
import {IShareXKeysSeries} from "../../src/interfaces/IShareXKeysSeries.sol";
import {
    ShareXKeysExceedsAllocation,
    ShareXKeysInvalidAmount,
    ShareXKeysInvalidArrayLength,
    ShareXKeysInvalidTokenId,
    ShareXKeysNoTokensToMint,
    ShareXKeysNoWhitelistAllocation,
    ShareXKeysZeroAddress
} from "../../src/libraries/Errors.sol";
import {
    ShareXKeysBatchMinted,
    ShareXKeysBatchWhitelistsSet,
    ShareXKeysInitialized,
    ShareXKeysMinted,
    ShareXKeysWhitelistsSet
} from "../../src/libraries/Events.sol";

import {IERC1155} from "@openzeppelin/contracts/token/ERC1155/IERC1155.sol";
import {Test} from "forge-std/Test.sol";

contract ShareXKeysSeriesTest is Test {
    bytes32 public constant DEFAULT_ADMIN_ROLE = 0x00;
    string public constant TEST_URI = "https://example.com/tokens/{id}";

    ShareXKeysSeries public keySeries;

    address public admin = makeAddr("admin");
    address public user1 = makeAddr("user1");
    address public user2 = makeAddr("user2");
    address public user3 = makeAddr("user3");

    // ERC1155 URI event
    event URI(string value, uint256 indexed id);

    function setUp() public {
        vm.prank(admin);
        keySeries = new ShareXKeysSeries(TEST_URI);
    }

    function testConstructorEmitsEvent() public {
        vm.expectEmit(true, false, false, true);
        emit ShareXKeysInitialized(admin, block.timestamp);

        vm.prank(admin);
        new ShareXKeysSeries(TEST_URI);
    }

    function testSetWhitelistsSuccess() public {
        vm.expectEmit(true, false, false, true);
        emit ShareXKeysWhitelistsSet(user1, 10, 5, 0);

        vm.prank(admin);
        keySeries.setWhitelists(user1, 10, 5, 0);

        (uint256 essentia, uint256 magna, uint256 nova) = keySeries.getWhitelisted(user1);
        assertEq(essentia, 10);
        assertEq(magna, 5);
        assertEq(nova, 0);
    }

    function testSetWhitelistsRevertsZeroAddress() public {
        vm.expectRevert(ShareXKeysZeroAddress.selector);

        vm.prank(admin);
        keySeries.setWhitelists(address(0), 10, 5, 2);
    }

    function testSetWhitelistsRevertsWhenNotAdmin() public {
        vm.expectRevert();

        vm.prank(user1);
        keySeries.setWhitelists(user1, 10, 5, 2);
    }

    function testBatchSetWhitelistsSuccess() public {
        address[] memory accounts = new address[](3);
        uint256[] memory essentiaAmounts = new uint256[](3);
        uint256[] memory magnaAmounts = new uint256[](3);
        uint256[] memory novaAmounts = new uint256[](3);

        accounts[0] = user1;
        accounts[1] = user2;
        accounts[2] = user3;
        essentiaAmounts[0] = 10;
        essentiaAmounts[1] = 0;
        essentiaAmounts[2] = 15;
        magnaAmounts[0] = 5;
        magnaAmounts[1] = 8;
        magnaAmounts[2] = 0;
        novaAmounts[0] = 0;
        novaAmounts[1] = 3;
        novaAmounts[2] = 7;

        vm.expectEmit(false, false, false, true);
        emit ShareXKeysBatchWhitelistsSet(accounts, essentiaAmounts, magnaAmounts, novaAmounts);

        vm.prank(admin);
        keySeries.batchSetWhitelists(accounts, essentiaAmounts, magnaAmounts, novaAmounts);

        (uint256 essentia1, uint256 magna1, uint256 nova1) = keySeries.getWhitelisted(user1);
        assertEq(essentia1, 10);
        assertEq(magna1, 5);
        assertEq(nova1, 0);

        (uint256 essentia2, uint256 magna2, uint256 nova2) = keySeries.getWhitelisted(user2);
        assertEq(essentia2, 0);
        assertEq(magna2, 8);
        assertEq(nova2, 3);

        (uint256 essentia3, uint256 magna3, uint256 nova3) = keySeries.getWhitelisted(user3);
        assertEq(essentia3, 15);
        assertEq(magna3, 0);
        assertEq(nova3, 7);
    }

    function testBatchSetWhitelistsRevertsInvalidArrayLength() public {
        address[] memory accounts = new address[](2);
        uint256[] memory essentiaAmounts = new uint256[](2);
        uint256[] memory magnaAmounts = new uint256[](3); // Wrong length
        uint256[] memory novaAmounts = new uint256[](2);

        vm.expectRevert(ShareXKeysInvalidArrayLength.selector);

        vm.prank(admin);
        keySeries.batchSetWhitelists(accounts, essentiaAmounts, magnaAmounts, novaAmounts);
    }

    function testBatchSetWhitelistsRevertsZeroAddress() public {
        address[] memory accounts = new address[](2);
        uint256[] memory essentiaAmounts = new uint256[](2);
        uint256[] memory magnaAmounts = new uint256[](2);
        uint256[] memory novaAmounts = new uint256[](2);

        accounts[0] = user1;
        accounts[1] = address(0); // Zero address
        essentiaAmounts[0] = 10;
        essentiaAmounts[1] = 5;
        magnaAmounts[0] = 3;
        magnaAmounts[1] = 2;
        novaAmounts[0] = 1;
        novaAmounts[1] = 1;

        vm.expectRevert(ShareXKeysZeroAddress.selector);

        vm.prank(admin);
        keySeries.batchSetWhitelists(accounts, essentiaAmounts, magnaAmounts, novaAmounts);
    }

    function testMintSuccess() public {
        vm.prank(admin);
        keySeries.setWhitelists(user1, 10, 0, 0);

        vm.expectEmit(true, true, false, true);
        emit ShareXKeysMinted(user1, 0, 5);

        vm.prank(user1);
        keySeries.mint(0, 5);

        assertEq(keySeries.balanceOf(user1, 0), 5);
        assertEq(keySeries.totalSupply(0), 5);
    }

    function testMintRevertsInvalidTokenId() public {
        vm.expectRevert(abi.encodeWithSelector(ShareXKeysInvalidTokenId.selector, 3));

        vm.prank(user1);
        keySeries.mint(3, 1);
    }

    function testMintRevertsInvalidAmount() public {
        vm.prank(admin);
        keySeries.setWhitelists(user1, 10, 0, 0);

        vm.expectRevert(ShareXKeysInvalidAmount.selector);

        vm.prank(user1);
        keySeries.mint(0, 0);
    }

    function testMintRevertsNoWhitelistAllocation() public {
        vm.expectRevert(abi.encodeWithSelector(ShareXKeysNoWhitelistAllocation.selector, user1, 0));

        vm.prank(user1);
        keySeries.mint(0, 1);
    }

    function testGetWhitelistedSuccess() public {
        (uint256 essentia, uint256 magna, uint256 nova) = keySeries.getWhitelisted(user1);
        assertEq(essentia, 0);
        assertEq(magna, 0);
        assertEq(nova, 0);

        vm.prank(admin);
        keySeries.setWhitelists(user1, 100, 0, 50);

        (essentia, magna, nova) = keySeries.getWhitelisted(user1);
        assertEq(essentia, 100);
        assertEq(magna, 0);
        assertEq(nova, 50);
    }

    function testCompleteWorkflow() public {
        vm.prank(admin);
        keySeries.setWhitelists(user1, 100, 50, 25);

        vm.prank(user1);
        keySeries.mint(0, 5);
        vm.prank(user1);
        keySeries.mint(1, 3);
        vm.prank(user1);
        keySeries.mint(2, 1);

        assertEq(keySeries.balanceOf(user1, 0), 5);
        assertEq(keySeries.balanceOf(user1, 1), 3);
        assertEq(keySeries.balanceOf(user1, 2), 1);

        (uint256 essentia, uint256 magna, uint256 nova) = keySeries.getWhitelisted(user1);
        assertEq(essentia, 100);
        assertEq(magna, 50);
        assertEq(nova, 25);
    }

    function testMultipleUsersMinting() public {
        vm.prank(admin);
        keySeries.setWhitelists(user1, 50, 0, 0);
        vm.prank(admin);
        keySeries.setWhitelists(user2, 30, 0, 0);
        vm.prank(admin);
        keySeries.setWhitelists(user3, 0, 20, 0);

        vm.prank(user1);
        keySeries.mint(0, 10);
        vm.prank(user2);
        keySeries.mint(0, 5);
        vm.prank(user3);
        keySeries.mint(1, 2);

        assertEq(keySeries.balanceOf(user1, 0), 10);
        assertEq(keySeries.balanceOf(user2, 0), 5);
        assertEq(keySeries.balanceOf(user3, 1), 2);
        assertEq(keySeries.totalSupply(0), 15);
        assertEq(keySeries.totalSupply(1), 2);
        assertEq(keySeries.totalSupply(2), 0);

        (uint256 essentia1, uint256 magna1, uint256 nova1) = keySeries.getWhitelisted(user1);
        assertEq(essentia1, 50);
        assertEq(magna1, 0);
        assertEq(nova1, 0);

        (uint256 essentia2, uint256 magna2, uint256 nova2) = keySeries.getWhitelisted(user2);
        assertEq(essentia2, 30);
        assertEq(magna2, 0);
        assertEq(nova2, 0);

        (uint256 essentia3, uint256 magna3, uint256 nova3) = keySeries.getWhitelisted(user3);
        assertEq(essentia3, 0);
        assertEq(magna3, 20);
        assertEq(nova3, 0);
    }

    function testAllNftTypesWork() public {
        vm.prank(admin);
        keySeries.setWhitelists(user1, 10, 5, 2);

        vm.prank(user1);
        keySeries.mint(0, 1);
        vm.prank(user1);
        keySeries.mint(1, 1);
        vm.prank(user1);
        keySeries.mint(2, 1);

        assertEq(keySeries.balanceOf(user1, 0), 1);
        assertEq(keySeries.balanceOf(user1, 1), 1);
        assertEq(keySeries.balanceOf(user1, 2), 1);
    }

    function testWhitelistCanBeDisabled() public {
        vm.prank(admin);
        keySeries.setWhitelists(user1, 10, 0, 0);

        (uint256 essentia, uint256 magna, uint256 nova) = keySeries.getWhitelisted(user1);
        assertEq(essentia, 10);
        assertEq(magna, 0);
        assertEq(nova, 0);

        vm.prank(admin);
        keySeries.setWhitelists(user1, 0, 0, 0);

        (essentia, magna, nova) = keySeries.getWhitelisted(user1);
        assertEq(essentia, 0);
        assertEq(magna, 0);
        assertEq(nova, 0);
    }

    function testUnlimitedMintingWhenWhitelisted() public {
        vm.prank(admin);
        keySeries.setWhitelists(user1, 1000, 0, 0);

        vm.prank(user1);
        keySeries.mint(0, 100);

        vm.prank(user1);
        keySeries.mint(0, 200);

        assertEq(keySeries.balanceOf(user1, 0), 300);
        assertEq(keySeries.totalSupply(0), 300);

        (uint256 essentia, uint256 magna, uint256 nova) = keySeries.getWhitelisted(user1);
        assertEq(essentia, 1000);
        assertEq(magna, 0);
        assertEq(nova, 0);
    }

    function testZeroAmountWhitelist() public {
        vm.prank(admin);
        keySeries.setWhitelists(user1, 0, 10, 5);

        // Should not be able to mint Essentia (amount is 0)
        vm.expectRevert(abi.encodeWithSelector(ShareXKeysNoWhitelistAllocation.selector, user1, 0));
        vm.prank(user1);
        keySeries.mint(0, 1);

        // Should be able to mint Magna (amount is 10)
        vm.prank(user1);
        keySeries.mint(1, 5);

        assertEq(keySeries.balanceOf(user1, 1), 5);
    }

    // ============= ENHANCED MINT VALIDATION TESTS =============

    function testMintSuccessWithinAllocation() public {
        vm.prank(admin);
        keySeries.setWhitelists(user1, 10, 5, 0);

        vm.expectEmit(true, true, false, true);
        emit ShareXKeysMinted(user1, 0, 3);

        vm.prank(user1);
        keySeries.mint(0, 3);

        assertEq(keySeries.balanceOf(user1, 0), 3);
        assertEq(keySeries.totalSupply(0), 3);
    }

    function testMintRevertsWhenExceedsRemainingAllocation() public {
        vm.prank(admin);
        keySeries.setWhitelists(user1, 5, 0, 0);

        // First mint 3 tokens
        vm.prank(user1);
        keySeries.mint(0, 3);

        // Try to mint 5 more (should fail, only 2 remaining)
        vm.expectRevert(
            abi.encodeWithSelector(ShareXKeysExceedsAllocation.selector, user1, 0, 5, 2)
        );
        vm.prank(user1);
        keySeries.mint(0, 5);
    }

    function testMintRevertsWhenExceedsTotalAllocation() public {
        vm.prank(admin);
        keySeries.setWhitelists(user1, 5, 0, 0);

        // Try to mint more than total allocation
        vm.expectRevert(
            abi.encodeWithSelector(ShareXKeysExceedsAllocation.selector, user1, 0, 10, 5)
        );
        vm.prank(user1);
        keySeries.mint(0, 10);
    }

    function testMultiplePartialMintsUpToLimit() public {
        vm.prank(admin);
        keySeries.setWhitelists(user1, 10, 0, 0);

        // First mint
        vm.prank(user1);
        keySeries.mint(0, 3);
        assertEq(keySeries.balanceOf(user1, 0), 3);

        // Second mint
        vm.prank(user1);
        keySeries.mint(0, 4);
        assertEq(keySeries.balanceOf(user1, 0), 7);

        // Third mint (remaining 3)
        vm.prank(user1);
        keySeries.mint(0, 3);
        assertEq(keySeries.balanceOf(user1, 0), 10);

        // Try to mint more (should fail)
        vm.expectRevert(
            abi.encodeWithSelector(ShareXKeysExceedsAllocation.selector, user1, 0, 1, 0)
        );
        vm.prank(user1);
        keySeries.mint(0, 1);
    }

    function testAllocationTrackingAcrossTokenTypes() public {
        vm.prank(admin);
        keySeries.setWhitelists(user1, 5, 3, 2);

        // Mint ESSENTIA tokens
        vm.prank(user1);
        keySeries.mint(0, 5);
        assertEq(keySeries.balanceOf(user1, 0), 5);

        // Mint MAGNA tokens
        vm.prank(user1);
        keySeries.mint(1, 2);
        assertEq(keySeries.balanceOf(user1, 1), 2);

        // Mint NOVA tokens
        vm.prank(user1);
        keySeries.mint(2, 1);
        assertEq(keySeries.balanceOf(user1, 2), 1);

        // Try to exceed ESSENTIA (should fail)
        vm.expectRevert(
            abi.encodeWithSelector(ShareXKeysExceedsAllocation.selector, user1, 0, 1, 0)
        );
        vm.prank(user1);
        keySeries.mint(0, 1);

        // Try to mint remaining MAGNA (should succeed)
        vm.prank(user1);
        keySeries.mint(1, 1);
        assertEq(keySeries.balanceOf(user1, 1), 3);

        // Try to mint remaining NOVA (should succeed)
        vm.prank(user1);
        keySeries.mint(2, 1);
        assertEq(keySeries.balanceOf(user1, 2), 2);
    }

    // ============= MINT ALL FUNCTIONALITY TESTS =============

    function testMintAllSuccessAllTokens() public {
        vm.prank(admin);
        keySeries.setWhitelists(user1, 10, 5, 2);

        uint256[] memory expectedTokenIds = new uint256[](3);
        uint256[] memory expectedAmounts = new uint256[](3);
        expectedTokenIds[0] = 0;
        expectedTokenIds[1] = 1;
        expectedTokenIds[2] = 2;
        expectedAmounts[0] = 10;
        expectedAmounts[1] = 5;
        expectedAmounts[2] = 2;

        vm.expectEmit(true, false, false, true);
        emit ShareXKeysBatchMinted(user1, expectedTokenIds, expectedAmounts);

        vm.prank(user1);
        keySeries.mintAll();

        assertEq(keySeries.balanceOf(user1, 0), 10);
        assertEq(keySeries.balanceOf(user1, 1), 5);
        assertEq(keySeries.balanceOf(user1, 2), 2);
        assertEq(keySeries.totalSupply(0), 10);
        assertEq(keySeries.totalSupply(1), 5);
        assertEq(keySeries.totalSupply(2), 2);
    }

    function testMintAllWithPartiallyMintedTokens() public {
        vm.prank(admin);
        keySeries.setWhitelists(user1, 10, 5, 3);

        // Partially mint ESSENTIA and MAGNA
        vm.prank(user1);
        keySeries.mint(0, 3);
        vm.prank(user1);
        keySeries.mint(1, 2);

        uint256[] memory expectedTokenIds = new uint256[](3);
        uint256[] memory expectedAmounts = new uint256[](3);
        expectedTokenIds[0] = 0;
        expectedTokenIds[1] = 1;
        expectedTokenIds[2] = 2;
        expectedAmounts[0] = 7; // 10 - 3 already minted
        expectedAmounts[1] = 3; // 5 - 2 already minted
        expectedAmounts[2] = 3; // 3 - 0 already minted

        vm.expectEmit(true, false, false, true);
        emit ShareXKeysBatchMinted(user1, expectedTokenIds, expectedAmounts);

        vm.prank(user1);
        keySeries.mintAll();

        assertEq(keySeries.balanceOf(user1, 0), 10);
        assertEq(keySeries.balanceOf(user1, 1), 5);
        assertEq(keySeries.balanceOf(user1, 2), 3);
    }

    function testMintAllRevertsWhenNoTokensAvailable() public {
        // User has no whitelist allocation
        vm.expectRevert(abi.encodeWithSelector(ShareXKeysNoTokensToMint.selector, user1));
        vm.prank(user1);
        keySeries.mintAll();
    }

    function testMintAllRevertsWhenAllTokensAlreadyMinted() public {
        vm.prank(admin);
        keySeries.setWhitelists(user1, 5, 3, 2);

        // Mint all tokens individually first
        vm.prank(user1);
        keySeries.mint(0, 5);
        vm.prank(user1);
        keySeries.mint(1, 3);
        vm.prank(user1);
        keySeries.mint(2, 2);

        // Try to mintAll again (should fail)
        vm.expectRevert(abi.encodeWithSelector(ShareXKeysNoTokensToMint.selector, user1));
        vm.prank(user1);
        keySeries.mintAll();
    }

    // ============= MINT STATUS QUERY TESTS =============

    function testGetMintStatusUnmintedAllocations() public {
        vm.prank(admin);
        keySeries.setWhitelists(user1, 10, 5, 0);

        (
            IShareXKeysSeries.MintStatus memory essentia,
            IShareXKeysSeries.MintStatus memory magna,
            IShareXKeysSeries.MintStatus memory nova
        ) = keySeries.getMintStatus(user1);

        // ESSENTIA status
        assertEq(essentia.whitelisted, 10);
        assertEq(essentia.minted, 0);
        assertEq(essentia.remaining, 10);

        // MAGNA status
        assertEq(magna.whitelisted, 5);
        assertEq(magna.minted, 0);
        assertEq(magna.remaining, 5);

        // NOVA status
        assertEq(nova.whitelisted, 0);
        assertEq(nova.minted, 0);
        assertEq(nova.remaining, 0);
    }

    function testGetMintStatusAfterPartialMinting() public {
        vm.prank(admin);
        keySeries.setWhitelists(user1, 10, 5, 0);

        // Mint some tokens
        vm.prank(user1);
        keySeries.mint(0, 3);
        vm.prank(user1);
        keySeries.mint(1, 2);

        (
            IShareXKeysSeries.MintStatus memory essentia,
            IShareXKeysSeries.MintStatus memory magna,
            IShareXKeysSeries.MintStatus memory nova
        ) = keySeries.getMintStatus(user1);

        // ESSENTIA status
        assertEq(essentia.whitelisted, 10);
        assertEq(essentia.minted, 3);
        assertEq(essentia.remaining, 7);

        // MAGNA status
        assertEq(magna.whitelisted, 5);
        assertEq(magna.minted, 2);
        assertEq(magna.remaining, 3);

        // NOVA status (unchanged)
        assertEq(nova.whitelisted, 0);
        assertEq(nova.minted, 0);
        assertEq(nova.remaining, 0);
    }

    function testGetMintStatusAfterCompleteMinting() public {
        vm.prank(admin);
        keySeries.setWhitelists(user1, 10, 5, 2);

        // Mint all tokens individually
        vm.prank(user1);
        keySeries.mint(0, 10);
        vm.prank(user1);
        keySeries.mint(1, 5);
        vm.prank(user1);
        keySeries.mint(2, 2);

        (
            IShareXKeysSeries.MintStatus memory essentia,
            IShareXKeysSeries.MintStatus memory magna,
            IShareXKeysSeries.MintStatus memory nova
        ) = keySeries.getMintStatus(user1);

        // ESSENTIA status
        assertEq(essentia.whitelisted, 10);
        assertEq(essentia.minted, 10);
        assertEq(essentia.remaining, 0);

        // MAGNA status
        assertEq(magna.whitelisted, 5);
        assertEq(magna.minted, 5);
        assertEq(magna.remaining, 0);

        // NOVA status
        assertEq(nova.whitelisted, 2);
        assertEq(nova.minted, 2);
        assertEq(nova.remaining, 0);
    }

    // ============= INTEGRATION WORKFLOW TESTS =============

    function testCompleteWorkflowPartialMints() public {
        // Step 1: Admin sets whitelist
        vm.expectEmit(true, false, false, true);
        emit ShareXKeysWhitelistsSet(user1, 10, 5, 3);

        vm.prank(admin);
        keySeries.setWhitelists(user1, 10, 5, 3);

        // Step 2: User does partial mints
        vm.expectEmit(true, true, false, true);
        emit ShareXKeysMinted(user1, 0, 3);

        vm.prank(user1);
        keySeries.mint(0, 3);

        vm.expectEmit(true, true, false, true);
        emit ShareXKeysMinted(user1, 1, 2);

        vm.prank(user1);
        keySeries.mint(1, 2);

        // Step 3: Check status after partial mints
        (
            IShareXKeysSeries.MintStatus memory essentia,
            IShareXKeysSeries.MintStatus memory magna,
            IShareXKeysSeries.MintStatus memory nova
        ) = keySeries.getMintStatus(user1);

        assertEq(essentia.whitelisted, 10);
        assertEq(essentia.minted, 3);
        assertEq(essentia.remaining, 7);

        assertEq(magna.whitelisted, 5);
        assertEq(magna.minted, 2);
        assertEq(magna.remaining, 3);

        assertEq(nova.whitelisted, 3);
        assertEq(nova.minted, 0);
        assertEq(nova.remaining, 3);
    }

    function testCompleteWorkflowMintAllAndVerify() public {
        // Setup from previous test
        vm.prank(admin);
        keySeries.setWhitelists(user1, 10, 5, 3);

        vm.prank(user1);
        keySeries.mint(0, 3);
        vm.prank(user1);
        keySeries.mint(1, 2);

        // Step 4: MintAll remaining tokens
        uint256[] memory expectedTokenIds = new uint256[](3);
        uint256[] memory expectedAmounts = new uint256[](3);
        expectedTokenIds[0] = 0;
        expectedTokenIds[1] = 1;
        expectedTokenIds[2] = 2;
        expectedAmounts[0] = 7; // remaining ESSENTIA
        expectedAmounts[1] = 3; // remaining MAGNA
        expectedAmounts[2] = 3; // remaining NOVA

        vm.expectEmit(true, false, false, true);
        emit ShareXKeysBatchMinted(user1, expectedTokenIds, expectedAmounts);

        vm.prank(user1);
        keySeries.mintAll();

        // Step 5: Verify final status and balances
        (
            IShareXKeysSeries.MintStatus memory essentia,
            IShareXKeysSeries.MintStatus memory magna,
            IShareXKeysSeries.MintStatus memory nova
        ) = keySeries.getMintStatus(user1);

        assertEq(essentia.minted, 10);
        assertEq(magna.minted, 5);
        assertEq(nova.minted, 3);

        assertEq(keySeries.balanceOf(user1, 0), 10);
        assertEq(keySeries.balanceOf(user1, 1), 5);
        assertEq(keySeries.balanceOf(user1, 2), 3);
    }

    function testEdgeCaseMinimalAllocations() public {
        // Setup edge case scenario
        vm.prank(admin);
        keySeries.setWhitelists(user1, 1, 1, 1); // Minimal allocations

        // Test 1: Mint exactly the allocation
        vm.prank(user1);
        keySeries.mint(0, 1);
        vm.prank(user1);
        keySeries.mint(1, 1);
        vm.prank(user1);
        keySeries.mint(2, 1);

        // All should be fully minted
        (
            IShareXKeysSeries.MintStatus memory essentia,
            IShareXKeysSeries.MintStatus memory magna,
            IShareXKeysSeries.MintStatus memory nova
        ) = keySeries.getMintStatus(user1);

        assertEq(essentia.remaining, 0);
        assertEq(magna.remaining, 0);
        assertEq(nova.remaining, 0);

        // Test 2: Try to mintAll when nothing left (should fail)
        vm.expectRevert(abi.encodeWithSelector(ShareXKeysNoTokensToMint.selector, user1));
        vm.prank(user1);
        keySeries.mintAll();

        // Test 3: Try to mint more individual tokens (should fail)
        vm.expectRevert(
            abi.encodeWithSelector(ShareXKeysExceedsAllocation.selector, user1, 0, 1, 0)
        );
        vm.prank(user1);
        keySeries.mint(0, 1);
    }

    // ============= VIEW FUNCTION TESTS =============

    function testRoleManagement() public view {
        assertTrue(keySeries.hasRole(DEFAULT_ADMIN_ROLE, admin));
        assertFalse(keySeries.hasRole(DEFAULT_ADMIN_ROLE, user1));
        assertFalse(keySeries.hasRole(DEFAULT_ADMIN_ROLE, user2));
    }

    function testConstantsAreCorrect() public view {
        assertEq(keySeries.ESSENTIA(), 0);
        assertEq(keySeries.MAGNA(), 1);
        assertEq(keySeries.NOVA(), 2);
    }

    function testSupportsInterface() public view {
        assertTrue(keySeries.supportsInterface(0x7965db0b)); // AccessControl
        assertTrue(keySeries.supportsInterface(0xd9b67a26)); // ERC1155
        assertTrue(keySeries.supportsInterface(0x0e89341c)); // ERC1155MetadataURI
        assertTrue(keySeries.supportsInterface(0x01ffc9a7)); // ERC165
    }

    function testGetMintStatusNoAllocation() public view {
        // User has no whitelist allocation
        (
            IShareXKeysSeries.MintStatus memory essentia,
            IShareXKeysSeries.MintStatus memory magna,
            IShareXKeysSeries.MintStatus memory nova
        ) = keySeries.getMintStatus(user1);

        // All should be zero
        assertEq(essentia.whitelisted, 0);
        assertEq(essentia.minted, 0);
        assertEq(essentia.remaining, 0);

        assertEq(magna.whitelisted, 0);
        assertEq(magna.minted, 0);
        assertEq(magna.remaining, 0);

        assertEq(nova.whitelisted, 0);
        assertEq(nova.minted, 0);
        assertEq(nova.remaining, 0);
    }

    // ============ URI Functionality Tests ============

    function testSetTokenURISuccess() public {
        string memory essentiaURI = "https://ipfs.io/ipfs/essentia";
        uint256 essentiaTokenId = keySeries.ESSENTIA();

        vm.expectEmit(true, true, false, true, address(keySeries));
        emit URI(essentiaURI, essentiaTokenId);

        vm.prank(admin);
        keySeries.setTokenURI(essentiaTokenId, essentiaURI);

        assertEq(keySeries.uri(essentiaTokenId), essentiaURI);
    }

    function testSetTokenURIForAllTokenTypes() public {
        string memory essentiaURI = "https://example.com/essentia.json";
        string memory magnaURI = "https://example.com/magna.json";
        string memory novaURI = "https://example.com/nova.json";

        vm.startPrank(admin);

        keySeries.setTokenURI(keySeries.ESSENTIA(), essentiaURI);
        keySeries.setTokenURI(keySeries.MAGNA(), magnaURI);
        keySeries.setTokenURI(keySeries.NOVA(), novaURI);

        vm.stopPrank();

        assertEq(keySeries.uri(keySeries.ESSENTIA()), essentiaURI);
        assertEq(keySeries.uri(keySeries.MAGNA()), magnaURI);
        assertEq(keySeries.uri(keySeries.NOVA()), novaURI);
    }

    function testSetTokenURIRevertsInvalidTokenId() public {
        vm.expectRevert(abi.encodeWithSelector(ShareXKeysInvalidTokenId.selector, 3));

        vm.prank(admin);
        keySeries.setTokenURI(3, "https://invalid.com");
    }

    function testSetTokenURIRevertsWhenNotAdmin() public {
        uint256 essentiaTokenId = keySeries.ESSENTIA();

        vm.expectRevert(
            abi.encodeWithSignature(
                "AccessControlUnauthorizedAccount(address,bytes32)", user1, DEFAULT_ADMIN_ROLE
            )
        );

        vm.prank(user1);
        keySeries.setTokenURI(essentiaTokenId, "https://unauthorized.com");
    }

    function testURIFallsBackToBaseURI() public view {
        // When token-specific URI is not set, should fall back to base URI
        assertEq(keySeries.uri(keySeries.ESSENTIA()), TEST_URI);
        assertEq(keySeries.uri(keySeries.MAGNA()), TEST_URI);
        assertEq(keySeries.uri(keySeries.NOVA()), TEST_URI);
    }

    function testURIOverridesBaseURI() public {
        string memory customURI = "https://custom.com/token.json";
        uint256 essentiaTokenId = keySeries.ESSENTIA();
        uint256 magnaTokenId = keySeries.MAGNA();
        uint256 novaTokenId = keySeries.NOVA();

        vm.prank(admin);
        keySeries.setTokenURI(essentiaTokenId, customURI);

        // ESSENTIA should return custom URI
        assertEq(keySeries.uri(essentiaTokenId), customURI);

        // Other tokens should still return base URI
        assertEq(keySeries.uri(magnaTokenId), TEST_URI);
        assertEq(keySeries.uri(novaTokenId), TEST_URI);
    }

    function testSetTokenURICanBeUpdated() public {
        string memory firstURI = "https://first.com/token.json";
        string memory secondURI = "https://second.com/token.json";

        vm.startPrank(admin);

        // Set initial URI
        keySeries.setTokenURI(keySeries.MAGNA(), firstURI);
        assertEq(keySeries.uri(keySeries.MAGNA()), firstURI);

        // Update URI
        keySeries.setTokenURI(keySeries.MAGNA(), secondURI);
        assertEq(keySeries.uri(keySeries.MAGNA()), secondURI);

        vm.stopPrank();
    }

    function testSetTokenURIEmptyString() public {
        string memory customURI = "https://custom.com/token.json";

        vm.startPrank(admin);

        // Set custom URI first
        keySeries.setTokenURI(keySeries.NOVA(), customURI);
        assertEq(keySeries.uri(keySeries.NOVA()), customURI);

        // Set to empty string - should fall back to base URI
        keySeries.setTokenURI(keySeries.NOVA(), "");
        assertEq(keySeries.uri(keySeries.NOVA()), TEST_URI);

        vm.stopPrank();
    }
}
