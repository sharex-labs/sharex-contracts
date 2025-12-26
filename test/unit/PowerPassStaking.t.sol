// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Test, console} from "forge-std/Test.sol";

import {PowerPassStaking} from "../../src/PowerPassStaking.sol";
import {IPowerPassStaking} from "../../src/interfaces/IPowerPassStaking.sol";
import {
    TransparentUpgradeableProxy
} from "@openzeppelin/contracts/proxy/transparent/TransparentUpgradeableProxy.sol";

import {ERC20Mock} from "@openzeppelin/contracts/mocks/token/ERC20Mock.sol";
import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";

/**
 * @title MockPowerPass
 * @notice Mock ERC721 contract for testing PowerPassStaking
 */
contract MockPowerPass is ERC721 {
    uint256 private _tokenIdCounter;

    constructor() ERC721("PowerPass", "POWERPASS") {}

    function mint(address to) external returns (uint256 tokenId) {
        tokenId = _tokenIdCounter++;
        _mint(to, tokenId);
    }

    function mintBatch(address to, uint256 count) external returns (uint256[] memory tokenIds) {
        tokenIds = new uint256[](count);
        for (uint256 i = 0; i < count; i++) {
            tokenIds[i] = _tokenIdCounter++;
            _mint(to, tokenIds[i]);
        }
    }
}

/**
 * @title PowerPassStakingTest
 * @notice Unit tests for PowerPassStaking contract with claim request/approval workflow
 */
contract PowerPassStakingTest is Test {
    PowerPassStaking public stakingImpl;
    PowerPassStaking public staking;

    MockPowerPass public powerPass;
    ERC20Mock public paymentToken;

    address public proxyOwner = makeAddr("proxyOwner");
    address public admin = makeAddr("admin");
    address public operator = makeAddr("operator");
    address public user1 = makeAddr("user1");
    address public user2 = makeAddr("user2");

    uint256 public constant DEFAULT_REWARD_BPS = 2500; // 25%
    uint256 public constant BPS_DENOMINATOR = 10_000;

    // Role constants
    bytes32 public constant DEFAULT_ADMIN_ROLE = 0x00;
    bytes32 public constant OPERATOR_ROLE = keccak256("OPERATOR_ROLE");

    function setUp() public {
        // Deploy mock contracts
        powerPass = new MockPowerPass();
        paymentToken = new ERC20Mock();

        // Deploy implementation
        stakingImpl = new PowerPassStaking();

        // Deploy proxy with initialization
        bytes memory initData = abi.encodeWithSignature(
            "initialize(address,address,address)", address(powerPass), address(paymentToken), admin
        );
        TransparentUpgradeableProxy proxy =
            new TransparentUpgradeableProxy(address(stakingImpl), proxyOwner, initData);

        staking = PowerPassStaking(address(proxy));

        // Grant operator role
        vm.prank(admin);
        staking.grantRole(OPERATOR_ROLE, operator);

        // Mint payment tokens for rewards
        paymentToken.mint(address(staking), 1_000_000e18);

        // Mint NFTs to users
        powerPass.mint(user1); // tokenId 0
        powerPass.mint(user1); // tokenId 1
        powerPass.mint(user2); // tokenId 2

        // Approve staking contract
        vm.prank(user1);
        powerPass.setApprovalForAll(address(staking), true);
        vm.prank(user2);
        powerPass.setApprovalForAll(address(staking), true);
    }

    // ============ Initialization Tests ============

    function testInitialize() public view {
        assertEq(staking.powerPassContract(), address(powerPass));
        assertEq(staking.paymentToken(), address(paymentToken));
        assertEq(staking.rewardPercentage(), DEFAULT_REWARD_BPS);
        assertEq(staking.totalStaked(), 0);
        assertTrue(staking.hasRole(DEFAULT_ADMIN_ROLE, admin));
        assertTrue(staking.hasRole(OPERATOR_ROLE, operator));
    }

    // ============ Staking Tests ============

    function testStake() public {
        vm.prank(user1);
        staking.stake(0);

        assertTrue(staking.isStaked(0));
        assertEq(staking.getStaker(0), user1);
        assertEq(staking.totalStaked(), 1);
        assertEq(powerPass.ownerOf(0), address(staking));

        uint256[] memory stakedTokens = staking.getStakedTokenIds(user1);
        assertEq(stakedTokens.length, 1);
        assertEq(stakedTokens[0], 0);
    }

    function testStakeBatch() public {
        uint256[] memory tokenIds = new uint256[](2);
        tokenIds[0] = 0;
        tokenIds[1] = 1;

        vm.prank(user1);
        staking.stakeBatch(tokenIds);

        assertTrue(staking.isStaked(0));
        assertTrue(staking.isStaked(1));
        assertEq(staking.totalStaked(), 2);

        uint256[] memory stakedTokens = staking.getStakedTokenIds(user1);
        assertEq(stakedTokens.length, 2);
    }

    function testStakeRevertNotOwner() public {
        vm.prank(user2);
        vm.expectRevert();
        staking.stake(0); // tokenId 0 belongs to user1
    }

    function testStakeRevertAlreadyStaked() public {
        vm.prank(user1);
        staking.stake(0);

        vm.prank(user1);
        vm.expectRevert();
        staking.stake(0);
    }

    // ============ Unstaking Tests ============

    function testUnstake() public {
        vm.prank(user1);
        staking.stake(0);

        vm.prank(user1);
        staking.unstake(0);

        assertFalse(staking.isStaked(0));
        assertEq(staking.totalStaked(), 0);
        assertEq(powerPass.ownerOf(0), user1);
    }

    function testUnstakeBatch() public {
        uint256[] memory tokenIds = new uint256[](2);
        tokenIds[0] = 0;
        tokenIds[1] = 1;

        vm.prank(user1);
        staking.stakeBatch(tokenIds);

        vm.prank(user1);
        staking.unstakeBatch(tokenIds);

        assertFalse(staking.isStaked(0));
        assertFalse(staking.isStaked(1));
        assertEq(staking.totalStaked(), 0);
    }

    function testUnstakeRevertNotStaked() public {
        vm.prank(user1);
        vm.expectRevert();
        staking.unstake(0);
    }

    function testUnstakeRevertUnauthorized() public {
        vm.prank(user1);
        staking.stake(0);

        vm.prank(user2);
        vm.expectRevert();
        staking.unstake(0);
    }

    // ============ Order Upload Tests ============

    function testUploadOrders() public {
        vm.warp(1704067200);

        // Stake NFT first
        vm.prank(user1);
        staking.stake(0);

        // Prepare order data
        uint256[] memory tokenIds = new uint256[](1);
        tokenIds[0] = 0;

        IPowerPassStaking.OrderInfo[][] memory orders = new IPowerPassStaking.OrderInfo[][](1);
        orders[0] = new IPowerPassStaking.OrderInfo[](1);
        orders[0][0] = IPowerPassStaking.OrderInfo({
            orderId: keccak256("order1"),
            powernowDeviceId: keccak256("device1"),
            startTimestamp: uint64(block.timestamp - 1 hours),
            endTimestamp: uint64(block.timestamp),
            amount: int128(100e6) // 100 USDT
        });

        vm.prank(operator);
        staking.uploadOrders(tokenIds, orders);

        // Note: Order deduplication is handled off-chain via event indexing

        // Check rewards accumulated (25% of 100 = 25)
        IPowerPassStaking.StakingInfo memory info = staking.getStakingInfo(0);
        assertEq(info.totalRewards, 25e6);
    }

    function testUploadOrdersNoRewardsIfNotStaked() public {
        vm.warp(1704067200);

        // Don't stake, just upload orders
        uint256[] memory tokenIds = new uint256[](1);
        tokenIds[0] = 0;

        IPowerPassStaking.OrderInfo[][] memory orders = new IPowerPassStaking.OrderInfo[][](1);
        orders[0] = new IPowerPassStaking.OrderInfo[](1);
        orders[0][0] = IPowerPassStaking.OrderInfo({
            orderId: keccak256("order1"),
            powernowDeviceId: keccak256("device1"),
            startTimestamp: uint64(block.timestamp - 1 hours),
            endTimestamp: uint64(block.timestamp),
            amount: int128(100e6)
        });

        vm.prank(operator);
        staking.uploadOrders(tokenIds, orders);

        // No rewards should be accumulated
        IPowerPassStaking.StakingInfo memory info = staking.getStakingInfo(0);
        assertEq(info.totalRewards, 0);
    }

    function testUploadOrdersWithCorrection() public {
        vm.warp(1704067200);

        // Stake NFT
        vm.prank(user1);
        staking.stake(0);

        // Upload initial order: 100 USDT → 25 USDT reward (25%)
        _uploadOrdersForToken(0, int128(100e6));

        IPowerPassStaking.StakingInfo memory info = staking.getStakingInfo(0);
        assertEq(info.totalRewards, 25e6, "Initial reward should be 25 USDT");

        // Upload correction: -50 USDT → -12.5 USDT reward
        // This corrects the order from 100 to 50, so final reward should be 12.5 USDT
        _uploadOrdersForToken(0, int128(-50e6));

        info = staking.getStakingInfo(0);
        // 25 - 12.5 = 12.5 USDT
        assertEq(info.totalRewards, 12.5e6, "Corrected reward should be 12.5 USDT");
    }

    function testUploadOrdersCorrectionCappedAtZero() public {
        vm.warp(1704067200);

        // Stake NFT
        vm.prank(user1);
        staking.stake(0);

        // Upload initial order: 100 USDT → 25 USDT reward
        _uploadOrdersForToken(0, int128(100e6));

        IPowerPassStaking.StakingInfo memory info = staking.getStakingInfo(0);
        assertEq(info.totalRewards, 25e6);

        // Try to deduct more than available: -200 USDT → -50 USDT reward
        // Should be capped at current totalRewards (25 USDT), not go negative
        _uploadOrdersForToken(0, int128(-200e6));

        info = staking.getStakingInfo(0);
        // Should be capped at 0, not negative
        assertEq(info.totalRewards, 0, "Reward should be capped at 0, not negative");
    }

    function testUploadOrdersCorrectionDoesNotAffectOtherNFTs() public {
        vm.warp(1704067200);

        // user1 owns tokens 0 and 1, user2 owns token 2
        // Stake NFT 0 (user1) and NFT 2 (user2)
        vm.prank(user1);
        staking.stake(0);

        vm.prank(user2);
        staking.stake(2);

        // Upload orders for both NFTs
        _uploadOrdersForToken(0, int128(100e6)); // 25 USDT reward
        _uploadOrdersForToken(2, int128(100e6)); // 25 USDT reward

        // Correct only NFT 0
        _uploadOrdersForToken(0, int128(-50e6)); // -12.5 USDT correction

        // Verify NFT 0 is corrected
        IPowerPassStaking.StakingInfo memory info0 = staking.getStakingInfo(0);
        assertEq(info0.totalRewards, 12.5e6, "NFT 0 should have corrected reward");

        // Verify NFT 2 is unchanged
        IPowerPassStaking.StakingInfo memory info2 = staking.getStakingInfo(2);
        assertEq(info2.totalRewards, 25e6, "NFT 2 should be unchanged");
    }

    // ============ Claim Request Tests ============

    function testRequestClaim() public {
        vm.warp(1704067200);

        // Stake and upload orders
        vm.prank(user1);
        staking.stake(0);

        _uploadOrdersForToken(0, int128(100e6));

        // Request claim
        vm.prank(user1);
        uint256 requestId = staking.requestClaim(25e6);

        assertEq(requestId, 1);

        // Check request details
        IPowerPassStaking.ClaimRequest memory request = staking.getClaimRequest(requestId);
        assertEq(request.requestId, requestId);
        assertEq(request.user, user1);
        assertEq(request.amount, 25e6);
        assertEq(uint8(request.status), uint8(IPowerPassStaking.ClaimRequestStatus.Pending));

        // Check user claim info
        IPowerPassStaking.UserClaimInfo memory claimInfo = staking.getUserClaimInfo(user1);
        assertEq(claimInfo.pendingApproval, 25e6);
        assertEq(claimInfo.approved, 0);
        assertEq(claimInfo.claimed, 0);

        // Check pending requests
        assertEq(staking.getPendingClaimRequestCount(), 1);
    }

    function testRequestClaimRevertExceedsClaimable() public {
        vm.warp(1704067200);

        vm.prank(user1);
        staking.stake(0);

        _uploadOrdersForToken(0, int128(100e6));

        // Try to request more than claimable
        vm.prank(user1);
        vm.expectRevert();
        staking.requestClaim(30e6); // Only 25e6 available
    }

    function testRequestClaimRevertZeroAmount() public {
        vm.warp(1704067200);

        vm.prank(user1);
        staking.stake(0);

        _uploadOrdersForToken(0, int128(100e6));

        vm.prank(user1);
        vm.expectRevert();
        staking.requestClaim(0);
    }

    function testRequestClaimMultipleRequests() public {
        vm.warp(1704067200);

        vm.prank(user1);
        staking.stake(0);

        _uploadOrdersForToken(0, int128(100e6));

        // First request
        vm.prank(user1);
        uint256 requestId1 = staking.requestClaim(10e6);

        // Second request
        vm.prank(user1);
        uint256 requestId2 = staking.requestClaim(10e6);

        assertEq(requestId1, 1);
        assertEq(requestId2, 2);

        // Check remaining claimable
        uint256 claimable = staking.getClaimableAmount(user1);
        assertEq(claimable, 5e6); // 25 - 10 - 10 = 5

        // Check active requests
        IPowerPassStaking.ClaimRequest[] memory activeRequests =
            staking.getUserActiveRequests(user1);
        assertEq(activeRequests.length, 2);
    }

    // ============ Approve Claim Tests ============

    function testApproveClaim() public {
        vm.warp(1704067200);

        vm.prank(user1);
        staking.stake(0);

        _uploadOrdersForToken(0, int128(100e6));

        vm.prank(user1);
        uint256 requestId = staking.requestClaim(25e6);

        // Admin approves
        vm.prank(admin);
        staking.approveClaim(requestId);

        // Check request status
        IPowerPassStaking.ClaimRequest memory request = staking.getClaimRequest(requestId);
        assertEq(uint8(request.status), uint8(IPowerPassStaking.ClaimRequestStatus.Approved));

        // Check user claim info
        IPowerPassStaking.UserClaimInfo memory claimInfo = staking.getUserClaimInfo(user1);
        assertEq(claimInfo.pendingApproval, 0);
        assertEq(claimInfo.approved, 25e6);
        assertEq(claimInfo.claimed, 0);

        // Check pending requests is now empty
        assertEq(staking.getPendingClaimRequestCount(), 0);
    }

    function testApproveClaimRevertNotPending() public {
        vm.warp(1704067200);

        vm.prank(user1);
        staking.stake(0);

        _uploadOrdersForToken(0, int128(100e6));

        vm.prank(user1);
        uint256 requestId = staking.requestClaim(25e6);

        // First approval
        vm.prank(admin);
        staking.approveClaim(requestId);

        // Try to approve again
        vm.prank(admin);
        vm.expectRevert();
        staking.approveClaim(requestId);
    }

    function testApproveClaimRevertRequestNotFound() public {
        vm.prank(admin);
        vm.expectRevert();
        staking.approveClaim(999);
    }

    // ============ Reject Claim Tests ============

    function testRejectClaim() public {
        vm.warp(1704067200);

        vm.prank(user1);
        staking.stake(0);

        _uploadOrdersForToken(0, int128(100e6));

        vm.prank(user1);
        uint256 requestId = staking.requestClaim(25e6);

        // Check claimable is now 0
        assertEq(staking.getClaimableAmount(user1), 0);

        // Admin rejects
        vm.prank(admin);
        staking.rejectClaim(requestId);

        // Request should be deleted
        vm.expectRevert();
        staking.getClaimRequest(requestId);

        // Check user claim info - pending should be released
        IPowerPassStaking.UserClaimInfo memory claimInfo = staking.getUserClaimInfo(user1);
        assertEq(claimInfo.pendingApproval, 0);
        assertEq(claimInfo.approved, 0);
        assertEq(claimInfo.claimed, 0);

        // Claimable should be back to full amount
        assertEq(staking.getClaimableAmount(user1), 25e6);
    }

    function testRejectClaimThenReapply() public {
        vm.warp(1704067200);

        vm.prank(user1);
        staking.stake(0);

        _uploadOrdersForToken(0, int128(100e6));

        // First request
        vm.prank(user1);
        uint256 requestId1 = staking.requestClaim(25e6);

        // Reject
        vm.prank(admin);
        staking.rejectClaim(requestId1);

        // Reapply
        vm.prank(user1);
        uint256 requestId2 = staking.requestClaim(25e6);

        assertEq(requestId2, 2); // New request ID

        IPowerPassStaking.ClaimRequest memory request = staking.getClaimRequest(requestId2);
        assertEq(request.amount, 25e6);
    }

    // ============ Claim Rewards Tests ============

    function testClaimRewards() public {
        vm.warp(1704067200);

        vm.prank(user1);
        staking.stake(0);

        _uploadOrdersForToken(0, int128(100e6));

        vm.prank(user1);
        uint256 requestId = staking.requestClaim(25e6);

        vm.prank(admin);
        staking.approveClaim(requestId);

        // Check balance before
        uint256 balanceBefore = paymentToken.balanceOf(user1);

        // Claim
        vm.prank(user1);
        staking.claimRewards(requestId);

        // Check balance after
        uint256 balanceAfter = paymentToken.balanceOf(user1);
        assertEq(balanceAfter - balanceBefore, 25e6);

        // Check user claim info
        IPowerPassStaking.UserClaimInfo memory claimInfo = staking.getUserClaimInfo(user1);
        assertEq(claimInfo.pendingApproval, 0);
        assertEq(claimInfo.approved, 0);
        assertEq(claimInfo.claimed, 25e6);

        // Request should be deleted
        vm.expectRevert();
        staking.getClaimRequest(requestId);
    }

    function testClaimRewardsRevertNotApproved() public {
        vm.warp(1704067200);

        vm.prank(user1);
        staking.stake(0);

        _uploadOrdersForToken(0, int128(100e6));

        vm.prank(user1);
        uint256 requestId = staking.requestClaim(25e6);

        // Try to claim without approval
        vm.prank(user1);
        vm.expectRevert();
        staking.claimRewards(requestId);
    }

    function testClaimRewardsRevertNotOwner() public {
        vm.warp(1704067200);

        vm.prank(user1);
        staking.stake(0);

        _uploadOrdersForToken(0, int128(100e6));

        vm.prank(user1);
        uint256 requestId = staking.requestClaim(25e6);

        vm.prank(admin);
        staking.approveClaim(requestId);

        // User2 tries to claim user1's request
        vm.prank(user2);
        vm.expectRevert();
        staking.claimRewards(requestId);
    }

    // ============ Claim All Approved Rewards Tests ============

    function testClaimAllApprovedRewards() public {
        vm.warp(1704067200);

        vm.prank(user1);
        staking.stake(0);
        vm.prank(user1);
        staking.stake(1);

        _uploadOrdersForToken(0, int128(100e6));
        _uploadOrdersForToken(1, int128(100e6));

        // Create multiple requests
        vm.startPrank(user1);
        uint256 requestId1 = staking.requestClaim(20e6);
        uint256 requestId2 = staking.requestClaim(15e6);
        vm.stopPrank();

        // Approve both
        vm.startPrank(admin);
        staking.approveClaim(requestId1);
        staking.approveClaim(requestId2);
        vm.stopPrank();

        // Check balance before
        uint256 balanceBefore = paymentToken.balanceOf(user1);

        // Claim all
        vm.prank(user1);
        staking.claimAllApprovedRewards();

        // Check balance after
        uint256 balanceAfter = paymentToken.balanceOf(user1);
        assertEq(balanceAfter - balanceBefore, 35e6);

        // Check user claim info
        IPowerPassStaking.UserClaimInfo memory claimInfo = staking.getUserClaimInfo(user1);
        assertEq(claimInfo.claimed, 35e6);
        assertEq(claimInfo.approved, 0);

        // All requests should be deleted
        IPowerPassStaking.ClaimRequest[] memory activeRequests =
            staking.getUserActiveRequests(user1);
        assertEq(activeRequests.length, 0);
    }

    function testClaimAllApprovedRewardsOnlyClaimsApproved() public {
        vm.warp(1704067200);

        vm.prank(user1);
        staking.stake(0);

        _uploadOrdersForToken(0, int128(100e6));

        vm.startPrank(user1);
        uint256 requestId1 = staking.requestClaim(10e6);
        uint256 requestId2 = staking.requestClaim(10e6);
        vm.stopPrank();

        // Only approve first request
        vm.prank(admin);
        staking.approveClaim(requestId1);

        // Claim all - should only get 10e6
        uint256 balanceBefore = paymentToken.balanceOf(user1);

        vm.prank(user1);
        staking.claimAllApprovedRewards();

        uint256 balanceAfter = paymentToken.balanceOf(user1);
        assertEq(balanceAfter - balanceBefore, 10e6);

        // Second request should still be pending
        IPowerPassStaking.ClaimRequest memory request = staking.getClaimRequest(requestId2);
        assertEq(uint8(request.status), uint8(IPowerPassStaking.ClaimRequestStatus.Pending));
    }

    function testClaimAllApprovedRewardsRevertNoApproved() public {
        vm.warp(1704067200);

        vm.prank(user1);
        staking.stake(0);

        _uploadOrdersForToken(0, int128(100e6));

        // Create request but don't approve
        vm.prank(user1);
        staking.requestClaim(10e6);

        // Try to claim all
        vm.prank(user1);
        vm.expectRevert();
        staking.claimAllApprovedRewards();
    }

    // ============ Batch Approve/Reject Tests ============

    function testBatchApproveClaims() public {
        vm.warp(1704067200);

        vm.prank(user1);
        staking.stake(0);
        vm.prank(user2);
        staking.stake(2);

        _uploadOrdersForToken(0, int128(100e6));
        _uploadOrdersForToken(2, int128(100e6));

        vm.prank(user1);
        uint256 requestId1 = staking.requestClaim(25e6);

        vm.prank(user2);
        uint256 requestId2 = staking.requestClaim(25e6);

        // Batch approve
        uint256[] memory requestIds = new uint256[](2);
        requestIds[0] = requestId1;
        requestIds[1] = requestId2;

        vm.prank(admin);
        staking.batchApproveClaims(requestIds);

        // Check both are approved
        IPowerPassStaking.ClaimRequest memory request1 = staking.getClaimRequest(requestId1);
        IPowerPassStaking.ClaimRequest memory request2 = staking.getClaimRequest(requestId2);

        assertEq(uint8(request1.status), uint8(IPowerPassStaking.ClaimRequestStatus.Approved));
        assertEq(uint8(request2.status), uint8(IPowerPassStaking.ClaimRequestStatus.Approved));
    }

    function testBatchRejectClaims() public {
        vm.warp(1704067200);

        vm.prank(user1);
        staking.stake(0);
        vm.prank(user2);
        staking.stake(2);

        _uploadOrdersForToken(0, int128(100e6));
        _uploadOrdersForToken(2, int128(100e6));

        vm.prank(user1);
        uint256 requestId1 = staking.requestClaim(25e6);

        vm.prank(user2);
        uint256 requestId2 = staking.requestClaim(25e6);

        // Batch reject
        uint256[] memory requestIds = new uint256[](2);
        requestIds[0] = requestId1;
        requestIds[1] = requestId2;

        vm.prank(admin);
        staking.batchRejectClaims(requestIds);

        // Both should be deleted
        vm.expectRevert();
        staking.getClaimRequest(requestId1);
        vm.expectRevert();
        staking.getClaimRequest(requestId2);

        // Users can reapply
        assertEq(staking.getClaimableAmount(user1), 25e6);
        assertEq(staking.getClaimableAmount(user2), 25e6);
    }

    // ============ Rewards Summary Tests ============

    function testGetUserRewardsSummary() public {
        vm.warp(1704067200);

        vm.prank(user1);
        staking.stake(0);

        _uploadOrdersForToken(0, int128(100e6));

        // Create a request
        vm.prank(user1);
        uint256 requestId = staking.requestClaim(10e6);

        // Check summary before approval
        IPowerPassStaking.UserRewardsSummary memory summary = staking.getUserRewardsSummary(user1);
        assertEq(summary.totalRewards, 25e6);
        assertEq(summary.claimable, 15e6); // 25 - 10 pending
        assertEq(summary.pendingApproval, 10e6);
        assertEq(summary.approved, 0);
        assertEq(summary.claimed, 0);

        // Approve
        vm.prank(admin);
        staking.approveClaim(requestId);

        // Check summary after approval
        summary = staking.getUserRewardsSummary(user1);
        assertEq(summary.totalRewards, 25e6);
        assertEq(summary.claimable, 15e6);
        assertEq(summary.pendingApproval, 0);
        assertEq(summary.approved, 10e6);
        assertEq(summary.claimed, 0);

        // Claim
        vm.prank(user1);
        staking.claimRewards(requestId);

        // Check summary after claim
        summary = staking.getUserRewardsSummary(user1);
        assertEq(summary.totalRewards, 25e6);
        assertEq(summary.claimable, 15e6);
        assertEq(summary.pendingApproval, 0);
        assertEq(summary.approved, 0);
        assertEq(summary.claimed, 10e6);
    }

    // ============ Rewards Settlement on Unstake Tests ============

    function testRewardsSettledOnUnstake() public {
        vm.warp(1704067200);

        vm.prank(user1);
        staking.stake(0);

        _uploadOrdersForToken(0, int128(100e6));

        // Check rewards before unstake
        IPowerPassStaking.StakingInfo memory infoBefore = staking.getStakingInfo(0);
        assertEq(infoBefore.totalRewards, 25e6);
        assertEq(infoBefore.rewardsAtStake, 0); // Started from 0

        // Unstake
        vm.prank(user1);
        staking.unstake(0);

        // NFT totalRewards should remain cumulative (NOT reset to 0)
        // This is the historical record of this NFT
        IPowerPassStaking.StakingInfo memory infoAfter = staking.getStakingInfo(0);
        assertEq(infoAfter.totalRewards, 25e6); // Cumulative, never resets
        assertEq(infoAfter.stakedAt, 0);

        // User's totalEarned should have the settled rewards
        IPowerPassStaking.UserClaimInfo memory claimInfo = staking.getUserClaimInfo(user1);
        assertEq(claimInfo.totalEarned, 25e6);

        // User's claimable should still be 25e6 (rewards were settled to user account)
        assertEq(staking.getClaimableAmount(user1), 25e6);
    }

    function testCanClaimAfterUnstake() public {
        vm.warp(1704067200);

        vm.prank(user1);
        staking.stake(0);

        _uploadOrdersForToken(0, int128(100e6));

        // Unstake
        vm.prank(user1);
        staking.unstake(0);

        // User can still request claim after unstaking
        vm.prank(user1);
        uint256 requestId = staking.requestClaim(25e6);
        assertEq(requestId, 1);

        // Admin approves
        vm.prank(admin);
        staking.approveClaim(requestId);

        // User can claim
        uint256 balanceBefore = paymentToken.balanceOf(user1);
        vm.prank(user1);
        staking.claimRewards(requestId);
        uint256 balanceAfter = paymentToken.balanceOf(user1);

        assertEq(balanceAfter - balanceBefore, 25e6);
    }

    function testGetStakerReturnsZeroAfterUnstake() public {
        vm.warp(1704067200);

        vm.prank(user1);
        staking.stake(0);

        _uploadOrdersForToken(0, int128(100e6));

        // getStaker returns owner while staked
        assertEq(staking.getStaker(0), user1);

        // Unstake
        vm.prank(user1);
        staking.unstake(0);

        // getStaker returns address(0) after unstake
        assertEq(staking.getStaker(0), address(0));
    }

    function testNewUserCanStakeAfterTransfer() public {
        vm.warp(1704067200);

        // User1 stakes and earns rewards
        vm.prank(user1);
        staking.stake(0);

        _uploadOrdersForToken(0, int128(100e6));

        // User1 unstakes (rewards settled to user1's totalEarned)
        vm.prank(user1);
        staking.unstake(0);

        // User1 transfers NFT to user2
        vm.prank(user1);
        powerPass.transferFrom(user1, user2, 0);

        // User2 stakes the same NFT
        vm.prank(user2);
        staking.stake(0);

        // NFT's totalRewards stays cumulative (historical record)
        // But rewardsAtStake is set to current totalRewards (user2's starting point)
        IPowerPassStaking.StakingInfo memory info = staking.getStakingInfo(0);
        assertEq(info.owner, user2);
        assertEq(info.totalRewards, 25e6); // Cumulative history, never resets
        assertEq(info.rewardsAtStake, 25e6); // User2's starting point
        assertTrue(info.isStaked);

        // User1 still has their settled rewards
        assertEq(staking.getClaimableAmount(user1), 25e6);

        // User2 has no claimable (rewardsAtStake == totalRewards, so earned = 0)
        assertEq(staking.getClaimableAmount(user2), 0);

        // Warp forward to get different orderId
        vm.warp(block.timestamp + 1 days);

        // Upload new orders for NFT 0
        _uploadOrdersForToken(0, int128(200e6));

        // NFT now has 25e6 + 50e6 = 75e6 total rewards
        info = staking.getStakingInfo(0);
        assertEq(info.totalRewards, 75e6); // 25 + 50
        assertEq(info.rewardsAtStake, 25e6); // User2's starting point

        // User2's claimable = totalRewards - rewardsAtStake = 75 - 25 = 50
        assertEq(staking.getClaimableAmount(user2), 50e6);

        // User1's claimable unchanged (from their settled totalEarned)
        assertEq(staking.getClaimableAmount(user1), 25e6);
    }

    // ============ Pending Requests Tests ============

    function testGetPendingClaimRequests() public {
        vm.warp(1704067200);

        vm.prank(user1);
        staking.stake(0);
        vm.prank(user2);
        staking.stake(2);

        _uploadOrdersForToken(0, int128(100e6));
        _uploadOrdersForToken(2, int128(100e6));

        vm.prank(user1);
        staking.requestClaim(25e6);

        vm.prank(user2);
        staking.requestClaim(20e6);

        IPowerPassStaking.ClaimRequest[] memory pendingRequests = staking.getPendingClaimRequests();

        assertEq(pendingRequests.length, 2);
        assertEq(pendingRequests[0].user, user1);
        assertEq(pendingRequests[0].amount, 25e6);
        assertEq(pendingRequests[1].user, user2);
        assertEq(pendingRequests[1].amount, 20e6);
    }

    // ============ Admin Tests ============

    function testSetRewardPercentage() public {
        vm.prank(admin);
        staking.setRewardPercentage(3000); // 30%

        assertEq(staking.rewardPercentage(), 3000);
    }

    function testSetPaymentToken() public {
        ERC20Mock newToken = new ERC20Mock();

        vm.prank(admin);
        staking.setPaymentToken(address(newToken));

        assertEq(staking.paymentToken(), address(newToken));
    }

    function testEmergencyWithdrawNFT() public {
        vm.prank(user1);
        staking.stake(0);

        vm.prank(admin);
        staking.emergencyWithdrawNFT(0, admin);

        assertEq(powerPass.ownerOf(0), admin);
        assertFalse(staking.isStaked(0));
    }

    function testPauseUnpause() public {
        vm.prank(admin);
        staking.pause();

        vm.prank(user1);
        vm.expectRevert();
        staking.stake(0);

        vm.prank(admin);
        staking.unpause();

        vm.prank(user1);
        staking.stake(0);
        assertTrue(staking.isStaked(0));
    }

    // ============ Helper Functions ============

    function _uploadOrdersForToken(uint256 tokenId, int128 orderAmount) internal {
        uint256[] memory tokenIds = new uint256[](1);
        tokenIds[0] = tokenId;

        IPowerPassStaking.OrderInfo[][] memory orders = new IPowerPassStaking.OrderInfo[][](1);
        orders[0] = new IPowerPassStaking.OrderInfo[](1);
        orders[0][0] = IPowerPassStaking.OrderInfo({
            orderId: keccak256(abi.encodePacked("order_", tokenId, block.timestamp)),
            powernowDeviceId: keccak256(abi.encodePacked("device_", tokenId)),
            startTimestamp: uint64(block.timestamp - 1 hours),
            endTimestamp: uint64(block.timestamp),
            amount: orderAmount
        });

        vm.prank(operator);
        staking.uploadOrders(tokenIds, orders);
    }
}
