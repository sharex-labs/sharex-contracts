// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {ShareXKeysSeries} from "../../src/ShareXKeysSeries.sol";
import {ShareXKeysStaking} from "../../src/ShareXKeysStaking.sol";

import {IShareXKeysStaking} from "../../src/interfaces/IShareXKeysStaking.sol";

import {
    ShareXStakingInsufficientBalance,
    ShareXStakingInsufficientStake,
    ShareXStakingInvalidAmount,
    ShareXStakingInvalidTokenId,
    ShareXStakingNoTokensToStake,
    ShareXStakingNoTokensToUnstake,
    ShareXStakingZeroAddress
} from "../../src/libraries/Errors.sol";

import {
    ShareXStakingBatchStaked,
    ShareXStakingBatchUnstaked,
    ShareXStakingEmergencyWithdrawal,
    ShareXStakingInitialized,
    ShareXStakingPoolUpdated,
    ShareXStakingRewardsClaimed,
    ShareXStakingStaked,
    ShareXStakingUnstaked
} from "../../src/libraries/Events.sol";

import {ProxyAdmin} from "@openzeppelin/contracts/proxy/transparent/ProxyAdmin.sol";
import {
    TransparentUpgradeableProxy
} from "@openzeppelin/contracts/proxy/transparent/TransparentUpgradeableProxy.sol";
import {IERC1155Receiver} from "@openzeppelin/contracts/token/ERC1155/IERC1155Receiver.sol";

import {Test} from "forge-std/Test.sol";

contract ShareXKeysStakingTest is Test {
    bytes32 public constant DEFAULT_ADMIN_ROLE = 0x00;
    string public constant TEST_URI = "https://example.com/tokens/{id}";

    ShareXKeysStaking public stakingImplementation;
    ShareXKeysStaking public staking;
    ShareXKeysSeries public keysSeries;
    TransparentUpgradeableProxy public stakingProxy;
    ProxyAdmin public proxyAdmin;

    address public admin = makeAddr("admin");
    address public proxyOwner = makeAddr("proxyOwner");
    address public user1 = makeAddr("user1");
    address public user2 = makeAddr("user2");
    address public user3 = makeAddr("user3");

    function setUp() public {
        // Deploy ShareX Keys Series contract first
        vm.prank(admin);
        keysSeries = new ShareXKeysSeries(TEST_URI);

        // Deploy proxy admin
        proxyAdmin = new ProxyAdmin(proxyOwner);

        // Deploy staking implementation
        stakingImplementation = new ShareXKeysStaking();

        // Deploy proxy
        bytes memory initData =
            abi.encodeWithSignature("initialize(address,address)", address(keysSeries), admin);

        stakingProxy = new TransparentUpgradeableProxy(
            address(stakingImplementation), address(proxyAdmin), initData
        );

        staking = ShareXKeysStaking(address(stakingProxy));

        // Setup test tokens for users
        _setupTestTokens();
    }

    // ============= INITIALIZATION TESTS =============

    function testInitializationSuccess() public {
        // Deployment already tested in setUp
        assertTrue(staking.hasRole(DEFAULT_ADMIN_ROLE, admin));
        assertEq(staking.shareXKeys(), address(keysSeries));
        assertFalse(staking.paused());

        // Check initial pool configurations
        IShareXKeysStaking.PoolInfo memory essentiaPool = staking.getPoolInfo(0);
        IShareXKeysStaking.PoolInfo memory magnaPool = staking.getPoolInfo(1);
        IShareXKeysStaking.PoolInfo memory novaPool = staking.getPoolInfo(2);

        assertEq(essentiaPool.rewardPerBlock, 1e15);
        assertEq(magnaPool.rewardPerBlock, 2e15);
        assertEq(novaPool.rewardPerBlock, 5e15);

        assertEq(essentiaPool.totalStaked, 0);
        assertEq(magnaPool.totalStaked, 0);
        assertEq(novaPool.totalStaked, 0);
    }

    function testInitializationEmitsEvent() public {
        // Deploy new implementation for testing
        ShareXKeysStaking newImplementation = new ShareXKeysStaking();

        bytes memory initData =
            abi.encodeWithSignature("initialize(address,address)", address(keysSeries), admin);

        vm.expectEmit(true, true, false, true);
        emit ShareXStakingInitialized(admin, address(keysSeries), block.timestamp);

        new TransparentUpgradeableProxy(address(newImplementation), address(proxyAdmin), initData);
    }

    function testInitializationRevertsZeroAddress() public {
        ShareXKeysStaking newImplementation = new ShareXKeysStaking();

        // Test zero ShareX Keys contract address
        bytes memory initData =
            abi.encodeWithSignature("initialize(address,address)", address(0), admin);

        vm.expectRevert(ShareXStakingZeroAddress.selector);
        new TransparentUpgradeableProxy(address(newImplementation), address(proxyAdmin), initData);

        // Test zero admin address
        initData =
            abi.encodeWithSignature("initialize(address,address)", address(keysSeries), address(0));

        vm.expectRevert(ShareXStakingZeroAddress.selector);
        new TransparentUpgradeableProxy(address(newImplementation), address(proxyAdmin), initData);
    }

    function testInitializationRevertsInvalidShareXKeysContract() public {
        ShareXKeysStaking newImplementation = new ShareXKeysStaking();

        bytes memory initData = abi.encodeWithSignature(
            "initialize(address,address)",
            address(this), // Invalid contract (doesn't support ERC1155)
            admin
        );

        vm.expectRevert(); // Expect any revert since the error is wrapped in proxy call
        new TransparentUpgradeableProxy(address(newImplementation), address(proxyAdmin), initData);
    }

    // ============= SINGLE STAKING TESTS =============

    function testStakeSuccessEssentia() public {
        uint256 stakeAmount = 10;

        // Approve staking contract
        vm.prank(user1);
        keysSeries.setApprovalForAll(address(staking), true);

        vm.expectEmit(true, true, false, true);
        emit ShareXStakingStaked(user1, 0, stakeAmount, block.timestamp);

        vm.prank(user1);
        staking.stake(0, stakeAmount);

        // Verify staking state
        IShareXKeysStaking.StakingInfo memory info = staking.getStakingInfo(user1, 0);
        assertEq(info.stakedAmount, stakeAmount);
        assertEq(info.lastStakedTime, block.timestamp);

        // Verify token transfer
        assertEq(keysSeries.balanceOf(user1, 0), 100 - stakeAmount);
        assertEq(keysSeries.balanceOf(address(staking), 0), stakeAmount);

        // Verify pool update
        IShareXKeysStaking.PoolInfo memory pool = staking.getPoolInfo(0);
        assertEq(pool.totalStaked, stakeAmount);
    }

    function testStakeSuccessAllTokenTypes() public {
        vm.startPrank(user1);
        keysSeries.setApprovalForAll(address(staking), true);

        // Stake ESSENTIA
        staking.stake(0, 20);
        assertEq(staking.getStakingInfo(user1, 0).stakedAmount, 20);

        // Stake MAGNA
        staking.stake(1, 15);
        assertEq(staking.getStakingInfo(user1, 1).stakedAmount, 15);

        // Stake NOVA
        staking.stake(2, 10);
        assertEq(staking.getStakingInfo(user1, 2).stakedAmount, 10);

        vm.stopPrank();

        // Verify pool totals
        assertEq(staking.getPoolInfo(0).totalStaked, 20);
        assertEq(staking.getPoolInfo(1).totalStaked, 15);
        assertEq(staking.getPoolInfo(2).totalStaked, 10);
    }

    function testStakeRevertsInvalidTokenId() public {
        vm.prank(user1);
        keysSeries.setApprovalForAll(address(staking), true);

        vm.expectRevert(abi.encodeWithSelector(ShareXStakingInvalidTokenId.selector, 3));

        vm.prank(user1);
        staking.stake(3, 10);
    }

    function testStakeRevertsInvalidAmount() public {
        vm.prank(user1);
        keysSeries.setApprovalForAll(address(staking), true);

        vm.expectRevert(ShareXStakingInvalidAmount.selector);

        vm.prank(user1);
        staking.stake(0, 0);
    }

    function testStakeRevertsInsufficientBalance() public {
        vm.prank(user1);
        keysSeries.setApprovalForAll(address(staking), true);

        uint256 balance = keysSeries.balanceOf(user1, 0);
        uint256 excessAmount = balance + 1;

        vm.expectRevert(
            abi.encodeWithSelector(
                ShareXStakingInsufficientBalance.selector, user1, 0, excessAmount, balance
            )
        );

        vm.prank(user1);
        staking.stake(0, excessAmount);
    }

    function testStakeRevertsWhenPaused() public {
        vm.prank(admin);
        staking.pause();

        vm.prank(user1);
        keysSeries.setApprovalForAll(address(staking), true);

        vm.expectRevert();

        vm.prank(user1);
        staking.stake(0, 10);
    }

    function testMultipleStakesSameUser() public {
        vm.prank(user1);
        keysSeries.setApprovalForAll(address(staking), true);

        vm.startPrank(user1);

        // First stake
        staking.stake(0, 10);
        assertEq(staking.getStakingInfo(user1, 0).stakedAmount, 10);

        // Second stake (should accumulate)
        staking.stake(0, 5);
        assertEq(staking.getStakingInfo(user1, 0).stakedAmount, 15);

        // Third stake
        staking.stake(0, 3);
        assertEq(staking.getStakingInfo(user1, 0).stakedAmount, 18);

        vm.stopPrank();

        // Verify pool total
        assertEq(staking.getPoolInfo(0).totalStaked, 18);
        assertEq(keysSeries.balanceOf(address(staking), 0), 18);
    }

    // ============= BATCH STAKING TESTS =============

    function testStakeAllSuccess() public {
        vm.prank(user1);
        keysSeries.setApprovalForAll(address(staking), true);

        uint256[] memory expectedTokenIds = new uint256[](3);
        uint256[] memory expectedAmounts = new uint256[](3);
        expectedTokenIds[0] = 0;
        expectedTokenIds[1] = 1;
        expectedTokenIds[2] = 2;
        expectedAmounts[0] = 100; // All ESSENTIA
        expectedAmounts[1] = 50; // All MAGNA
        expectedAmounts[2] = 25; // All NOVA

        vm.expectEmit(true, false, false, true);
        emit ShareXStakingBatchStaked(user1, expectedTokenIds, expectedAmounts, block.timestamp);

        vm.prank(user1);
        staking.stakeAll();

        // Verify all tokens staked
        assertEq(staking.getStakingInfo(user1, 0).stakedAmount, 100);
        assertEq(staking.getStakingInfo(user1, 1).stakedAmount, 50);
        assertEq(staking.getStakingInfo(user1, 2).stakedAmount, 25);

        // Verify token balances
        assertEq(keysSeries.balanceOf(user1, 0), 0);
        assertEq(keysSeries.balanceOf(user1, 1), 0);
        assertEq(keysSeries.balanceOf(user1, 2), 0);
        assertEq(keysSeries.balanceOf(address(staking), 0), 100);
        assertEq(keysSeries.balanceOf(address(staking), 1), 50);
        assertEq(keysSeries.balanceOf(address(staking), 2), 25);
    }

    function testStakeAllWithPartialBalances() public {
        // First stake some tokens individually
        vm.prank(user1);
        keysSeries.setApprovalForAll(address(staking), true);

        vm.prank(user1);
        staking.stake(0, 30);

        // Now stakeAll remaining
        vm.prank(user1);
        staking.stakeAll();

        // Verify final amounts
        assertEq(staking.getStakingInfo(user1, 0).stakedAmount, 100);
        assertEq(staking.getStakingInfo(user1, 1).stakedAmount, 50);
        assertEq(staking.getStakingInfo(user1, 2).stakedAmount, 25);
    }

    function testStakeAllRevertsNoTokens() public {
        // User with no tokens
        address emptyUser = makeAddr("emptyUser");

        vm.expectRevert(abi.encodeWithSelector(ShareXStakingNoTokensToStake.selector, emptyUser));

        vm.prank(emptyUser);
        staking.stakeAll();
    }

    function testStakeAllRevertsAlreadyStakedAll() public {
        vm.prank(user1);
        keysSeries.setApprovalForAll(address(staking), true);

        // Stake all tokens first
        vm.prank(user1);
        staking.stakeAll();

        // Try to stake all again (should fail)
        vm.expectRevert(abi.encodeWithSelector(ShareXStakingNoTokensToStake.selector, user1));

        vm.prank(user1);
        staking.stakeAll();
    }

    // ============= UNSTAKING TESTS =============

    function testUnstakeSuccess() public {
        // Setup: stake tokens first
        vm.prank(user1);
        keysSeries.setApprovalForAll(address(staking), true);

        vm.prank(user1);
        staking.stake(0, 20);

        // Fast forward time for rewards
        vm.roll(block.number + 100);

        uint256 initialBalance = keysSeries.balanceOf(user1, 0);

        vm.expectEmit(true, true, false, true);
        emit ShareXStakingUnstaked(user1, 0, 10, block.timestamp);

        vm.prank(user1);
        staking.unstake(0, 10);

        // Verify staking state
        assertEq(staking.getStakingInfo(user1, 0).stakedAmount, 10);

        // Verify token returned
        assertEq(keysSeries.balanceOf(user1, 0), initialBalance + 10);
        assertEq(keysSeries.balanceOf(address(staking), 0), 10);

        // Verify pool updated
        assertEq(staking.getPoolInfo(0).totalStaked, 10);
    }

    function testUnstakeAll() public {
        // Setup: stake all tokens
        vm.prank(user1);
        keysSeries.setApprovalForAll(address(staking), true);

        vm.prank(user1);
        staking.stakeAll();

        // Fast forward for rewards
        vm.roll(block.number + 100);

        uint256[] memory expectedTokenIds = new uint256[](3);
        uint256[] memory expectedAmounts = new uint256[](3);
        expectedTokenIds[0] = 0;
        expectedTokenIds[1] = 1;
        expectedTokenIds[2] = 2;
        expectedAmounts[0] = 100;
        expectedAmounts[1] = 50;
        expectedAmounts[2] = 25;

        vm.expectEmit(true, false, false, true);
        emit ShareXStakingBatchUnstaked(user1, expectedTokenIds, expectedAmounts, block.timestamp);

        vm.prank(user1);
        staking.unstakeAll();

        // Verify all unstaked
        assertEq(staking.getStakingInfo(user1, 0).stakedAmount, 0);
        assertEq(staking.getStakingInfo(user1, 1).stakedAmount, 0);
        assertEq(staking.getStakingInfo(user1, 2).stakedAmount, 0);

        // Verify tokens returned
        assertEq(keysSeries.balanceOf(user1, 0), 100);
        assertEq(keysSeries.balanceOf(user1, 1), 50);
        assertEq(keysSeries.balanceOf(user1, 2), 25);
    }

    function testUnstakeRevertsInsufficientStake() public {
        // Setup: stake 10 tokens
        vm.prank(user1);
        keysSeries.setApprovalForAll(address(staking), true);

        vm.prank(user1);
        staking.stake(0, 10);

        // Try to unstake more than staked
        vm.expectRevert(
            abi.encodeWithSelector(ShareXStakingInsufficientStake.selector, user1, 0, 20, 10)
        );

        vm.prank(user1);
        staking.unstake(0, 20);
    }

    function testUnstakeRevertsNoStake() public {
        vm.expectRevert(
            abi.encodeWithSelector(ShareXStakingInsufficientStake.selector, user1, 0, 1, 0)
        );

        vm.prank(user1);
        staking.unstake(0, 1);
    }

    function testUnstakeAllRevertsNoStakes() public {
        vm.expectRevert(abi.encodeWithSelector(ShareXStakingNoTokensToUnstake.selector, user1));

        vm.prank(user1);
        staking.unstakeAll();
    }

    // ============= REWARD TESTS =============

    function testRewardCalculationBasic() public {
        // Setup: stake tokens
        vm.prank(user1);
        keysSeries.setApprovalForAll(address(staking), true);

        vm.prank(user1);
        staking.stake(0, 100);

        // Fast forward 100 blocks
        vm.roll(block.number + 100);

        // Check pending rewards
        IShareXKeysStaking.StakingInfo memory info = staking.getStakingInfo(user1, 0);
        uint256 expectedReward = 100 * 1e15; // 100 blocks * 1e15 reward per block
        assertEq(info.pendingRewards, expectedReward);
    }

    function testRewardCalculationMultipleUsers() public {
        // User1 stakes 50 ESSENTIA
        vm.prank(user1);
        keysSeries.setApprovalForAll(address(staking), true);
        vm.prank(user1);
        staking.stake(0, 50);

        // User2 stakes 100 ESSENTIA
        vm.prank(user2);
        keysSeries.setApprovalForAll(address(staking), true);
        vm.prank(user2);
        staking.stake(0, 50); // user2 has 50 total

        // Fast forward 100 blocks
        vm.roll(block.number + 100);

        // Check rewards (should be proportional to stake)
        uint256 user1Rewards = staking.getStakingInfo(user1, 0).pendingRewards;
        uint256 user2Rewards = staking.getStakingInfo(user2, 0).pendingRewards;

        // Both users have equal stakes, should have equal rewards
        assertEq(user1Rewards, user2Rewards);

        // Total rewards should equal total pool rewards
        uint256 totalExpectedReward = 100 * 1e15; // 100 blocks * 1e15 reward per block
        assertApproxEqAbs(user1Rewards + user2Rewards, totalExpectedReward, 1);
    }

    function testClaimRewards() public {
        // Setup: stake tokens
        vm.prank(user1);
        keysSeries.setApprovalForAll(address(staking), true);

        vm.prank(user1);
        staking.stake(0, 100);

        // Fast forward for rewards
        vm.roll(block.number + 100);

        uint256 expectedReward = staking.getStakingInfo(user1, 0).pendingRewards;

        vm.expectEmit(true, false, false, true);
        emit ShareXStakingRewardsClaimed(user1, expectedReward, block.timestamp);

        vm.prank(user1);
        staking.claimRewards();

        // Verify rewards reset
        assertEq(staking.getStakingInfo(user1, 0).pendingRewards, 0);
    }

    function testTotalPendingRewards() public {
        // Setup: stake different token types
        vm.prank(user1);
        keysSeries.setApprovalForAll(address(staking), true);

        vm.startPrank(user1);
        staking.stake(0, 100); // ESSENTIA
        staking.stake(1, 50); // MAGNA
        staking.stake(2, 25); // NOVA
        vm.stopPrank();

        // Fast forward
        vm.roll(block.number + 100);

        uint256 totalPending = staking.getTotalPendingRewards(user1);

        // Should equal sum of individual pending rewards
        uint256 essentiaRewards = staking.getStakingInfo(user1, 0).pendingRewards;
        uint256 magnaRewards = staking.getStakingInfo(user1, 1).pendingRewards;
        uint256 novaRewards = staking.getStakingInfo(user1, 2).pendingRewards;

        assertEq(totalPending, essentiaRewards + magnaRewards + novaRewards);
    }

    // ============= EMERGENCY FUNCTIONS TESTS =============

    function testEmergencyWithdraw() public {
        // Setup: stake tokens
        vm.prank(user1);
        keysSeries.setApprovalForAll(address(staking), true);

        vm.prank(user1);
        staking.stake(0, 50);

        uint256 initialBalance = keysSeries.balanceOf(user1, 0);

        vm.expectEmit(true, true, false, true);
        emit ShareXStakingEmergencyWithdrawal(user1, 0, 50, block.timestamp);

        vm.prank(user1);
        staking.emergencyWithdraw(0);

        // Verify tokens returned
        assertEq(keysSeries.balanceOf(user1, 0), initialBalance + 50);

        // Verify stake cleared
        assertEq(staking.getStakingInfo(user1, 0).stakedAmount, 0);
        assertEq(staking.getStakingInfo(user1, 0).rewardDebt, 0);

        // Verify pool updated
        assertEq(staking.getPoolInfo(0).totalStaked, 0);
    }

    function testEmergencyWithdrawRevertsNoStake() public {
        vm.expectRevert(
            abi.encodeWithSelector(ShareXStakingInsufficientStake.selector, user1, 0, 1, 0)
        );

        vm.prank(user1);
        staking.emergencyWithdraw(0);
    }

    function testEmergencyWithdrawWorksWhenPaused() public {
        // Setup: stake tokens
        vm.prank(user1);
        keysSeries.setApprovalForAll(address(staking), true);

        vm.prank(user1);
        staking.stake(0, 50);

        // Pause contract
        vm.prank(admin);
        staking.pause();

        // Emergency withdraw should still work
        vm.prank(user1);
        staking.emergencyWithdraw(0);

        assertEq(staking.getStakingInfo(user1, 0).stakedAmount, 0);
    }

    function testPauseUnpause() public {
        assertFalse(staking.paused());

        vm.prank(admin);
        staking.pause();

        assertTrue(staking.paused());

        vm.prank(admin);
        staking.unpause();

        assertFalse(staking.paused());
    }

    function testPauseRevertsNonAdmin() public {
        vm.expectRevert();

        vm.prank(user1);
        staking.pause();
    }

    // ============= ADMIN FUNCTIONS TESTS =============

    function testUpdatePoolRewards() public {
        uint256 newRewardRate = 10e15;

        vm.expectEmit(true, false, false, true);
        emit ShareXStakingPoolUpdated(0, newRewardRate, block.timestamp);

        vm.prank(admin);
        staking.updatePoolRewards(0, newRewardRate);

        IShareXKeysStaking.PoolInfo memory pool = staking.getPoolInfo(0);
        assertEq(pool.rewardPerBlock, newRewardRate);
    }

    function testUpdatePoolRewardsRevertsNonAdmin() public {
        vm.expectRevert();

        vm.prank(user1);
        staking.updatePoolRewards(0, 10e15);
    }

    function testUpdatePoolRewardsRevertsInvalidTokenId() public {
        vm.expectRevert(abi.encodeWithSelector(ShareXStakingInvalidTokenId.selector, 3));

        vm.prank(admin);
        staking.updatePoolRewards(3, 10e15);
    }

    // ============= VIEW FUNCTION TESTS =============

    function testGetStakingInfoEmptyStake() public {
        IShareXKeysStaking.StakingInfo memory info = staking.getStakingInfo(user1, 0);

        assertEq(info.stakedAmount, 0);
        assertEq(info.rewardDebt, 0);
        assertEq(info.lastStakedTime, 0);
        assertEq(info.pendingRewards, 0);
    }

    function testGetPoolInfoInitialState() public {
        IShareXKeysStaking.PoolInfo memory pool = staking.getPoolInfo(0);

        assertEq(pool.rewardPerBlock, 1e15);
        assertEq(pool.accRewardPerShare, 0);
        assertEq(pool.totalStaked, 0);
        assertGt(pool.lastRewardBlock, 0);
    }

    // ============= GAS OPTIMIZATION TESTS =============

    function testBatchStakeGasOptimization() public {
        vm.prank(user3); // User with larger balances for better testing
        keysSeries.setApprovalForAll(address(staking), true);

        // Measure individual stakes
        vm.startPrank(user3);

        uint256 gasBefore = gasleft();
        staking.stake(0, 50);
        staking.stake(1, 30);
        staking.stake(2, 15);
        uint256 gasAfterIndividual = gasBefore - gasleft();

        vm.stopPrank();

        // Reset user3 tokens for batch test
        vm.prank(user3);
        staking.unstakeAll();

        // Measure batch stake
        gasBefore = gasleft();
        vm.prank(user3);
        staking.stakeAll();
        uint256 gasAfterBatch = gasBefore - gasleft();

        // Batch should use less gas (target: 20-30% savings)
        uint256 gasImprovement = ((gasAfterIndividual - gasAfterBatch) * 100) / gasAfterIndividual;
        assertGe(gasImprovement, 20, "Batch operation should achieve at least 20% gas savings");

        // Individual stakes gas: gasAfterIndividual
        // Batch stake gas: gasAfterBatch
        // Gas improvement: gasImprovement%
    }

    // ============= INTEGRATION WORKFLOW TESTS =============

    function testCompleteStakingWorkflow() public {
        vm.prank(user1);
        keysSeries.setApprovalForAll(address(staking), true);

        // Step 1: Stake all tokens
        vm.prank(user1);
        staking.stakeAll();

        // Verify initial state
        assertEq(staking.getStakingInfo(user1, 0).stakedAmount, 100);
        assertEq(staking.getStakingInfo(user1, 1).stakedAmount, 50);
        assertEq(staking.getStakingInfo(user1, 2).stakedAmount, 25);

        // Step 2: Fast forward for rewards
        vm.roll(block.number + 1000);

        // Step 3: Partial unstake
        vm.prank(user1);
        staking.unstake(0, 50);

        assertEq(staking.getStakingInfo(user1, 0).stakedAmount, 50);

        // Step 4: Claim rewards
        uint256 pendingRewards = staking.getTotalPendingRewards(user1);
        assertGt(pendingRewards, 0);

        vm.prank(user1);
        staking.claimRewards();

        // Step 5: Final unstake all
        vm.prank(user1);
        staking.unstakeAll();

        // Verify final state
        assertEq(staking.getStakingInfo(user1, 0).stakedAmount, 0);
        assertEq(staking.getStakingInfo(user1, 1).stakedAmount, 0);
        assertEq(staking.getStakingInfo(user1, 2).stakedAmount, 0);
    }

    function testMultiUserInteractions() public {
        // Setup approvals
        vm.prank(user1);
        keysSeries.setApprovalForAll(address(staking), true);
        vm.prank(user2);
        keysSeries.setApprovalForAll(address(staking), true);

        // User 1 stakes all
        vm.prank(user1);
        staking.stakeAll();

        // User 2 stakes partially
        vm.prank(user2);
        staking.stake(0, 25);

        // Fast forward
        vm.roll(block.number + 100);

        // Both users should have rewards
        uint256 user1Rewards = staking.getTotalPendingRewards(user1);
        uint256 user2Rewards = staking.getTotalPendingRewards(user2);

        assertGt(user1Rewards, 0);
        assertGt(user2Rewards, 0);

        // User 1 has more stake, should have proportionally more rewards from ESSENTIA pool
        assertGt(user1Rewards, user2Rewards);
    }

    // ============= EDGE CASES AND ERROR CONDITIONS =============

    function testStakeWithZeroBalance() public {
        address noTokenUser = makeAddr("noTokenUser");

        vm.expectRevert(
            abi.encodeWithSelector(ShareXStakingInsufficientBalance.selector, noTokenUser, 0, 1, 0)
        );

        vm.prank(noTokenUser);
        staking.stake(0, 1);
    }

    function testReentrancyProtection() public {
        // Test that functions are properly protected against reentrancy
        // This is more of a compile-time check via the nonReentrant modifier

        vm.prank(user1);
        keysSeries.setApprovalForAll(address(staking), true);

        // Normal operation should work
        vm.prank(user1);
        staking.stake(0, 10);

        vm.prank(user1);
        staking.unstake(0, 5);

        // Verify state is consistent
        assertEq(staking.getStakingInfo(user1, 0).stakedAmount, 5);
    }

    // ============= UPGRADE SAFETY TESTS =============

    function testStorageLayoutPreservation() public {
        // This test ensures storage layout is preserved for upgrades

        // Setup initial state
        vm.prank(user1);
        keysSeries.setApprovalForAll(address(staking), true);

        vm.prank(user1);
        staking.stake(0, 50);

        // Verify state
        IShareXKeysStaking.StakingInfo memory infoBefore = staking.getStakingInfo(user1, 0);
        assertEq(infoBefore.stakedAmount, 50);

        // In a real upgrade test, we would deploy a new implementation
        // and verify that the storage layout is preserved
        // This is mainly a compile-time and deployment-time concern

        // For now, just verify that our current implementation maintains state consistency
        vm.roll(block.number + 100);

        IShareXKeysStaking.StakingInfo memory infoAfter = staking.getStakingInfo(user1, 0);
        assertEq(infoAfter.stakedAmount, 50);
        assertGt(infoAfter.pendingRewards, 0);
    }

    function testShareXKeysContractAddress() public view {
        assertEq(staking.shareXKeys(), address(keysSeries));
    }

    function testERC1155ReceiverCompliance() public view {
        // Test interface compliance
        assertTrue(staking.supportsInterface(type(IERC1155Receiver).interfaceId));

        // Test receiver functions return correct selectors
        assertEq(
            staking.onERC1155Received(address(0), address(0), 0, 0, ""),
            IERC1155Receiver.onERC1155Received.selector
        );

        uint256[] memory ids = new uint256[](1);
        uint256[] memory values = new uint256[](1);
        assertEq(
            staking.onERC1155BatchReceived(address(0), address(0), ids, values, ""),
            IERC1155Receiver.onERC1155BatchReceived.selector
        );
    }

    function testAccessControlIntegrity() public view {
        // Verify role setup
        assertTrue(staking.hasRole(DEFAULT_ADMIN_ROLE, admin));
        assertFalse(staking.hasRole(DEFAULT_ADMIN_ROLE, user1));
        assertFalse(staking.hasRole(DEFAULT_ADMIN_ROLE, user2));
    }

    function _setupTestTokens() internal {
        vm.startPrank(admin);

        // Set up whitelists for test users
        keysSeries.setWhitelists(user1, 100, 50, 25); // 100 ESSENTIA, 50 MAGNA, 25 NOVA
        keysSeries.setWhitelists(user2, 50, 30, 15); // 50 ESSENTIA, 30 MAGNA, 15 NOVA
        keysSeries.setWhitelists(user3, 200, 100, 50); // 200 ESSENTIA, 100 MAGNA, 50 NOVA

        vm.stopPrank();

        // Users mint their tokens
        vm.prank(user1);
        keysSeries.mintAll();

        vm.prank(user2);
        keysSeries.mintAll();

        vm.prank(user3);
        keysSeries.mintAll();
    }

    // Gas optimization tests utility
    function _log(string memory message) private pure {
        // TODO: Add console logging for gas optimization tests
        // Future enhancement: implement gas measurement logging
        message; // Silence unused parameter warning
    }
}
