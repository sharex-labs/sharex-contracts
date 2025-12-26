// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {PowerPass} from "../../src/PowerPass.sol";
import {ShareXWalletManager} from "../../src/ShareXWalletManager.sol";

import {
    PowerPassCustodialNotWhitelisted,
    ShareXWalletInvalidArrayLength,
    ShareXWalletInvalidUserId,
    ShareXWalletInvalidWalletId,
    ShareXWalletMintFailed,
    ShareXWalletNoRoleToCreateWallet,
    ShareXWalletPowerPassBatchOperationFailed,
    ShareXWalletWalletNotFound
} from "../../src/libraries/Errors.sol";
import {
    PowerPassApprovalForAllSet,
    PowerPassApprovalSet,
    PowerPassBatchApproved,
    PowerPassBatchTransferred
} from "../../src/libraries/Events.sol";
import {ERC20Mock} from "@openzeppelin/contracts/mocks/token/ERC20Mock.sol";
import {
    TransparentUpgradeableProxy
} from "@openzeppelin/contracts/proxy/transparent/TransparentUpgradeableProxy.sol";
import {Test} from "forge-std/Test.sol";

contract ShareXWalletManagerTest is Test {
    uint256 public constant USER_ID_1 = 1;
    uint256 public constant USER_ID_2 = 2;

    ShareXWalletManager public manager;
    ERC20Mock public token;
    PowerPass public powerPass;

    bytes32 public minterRole;

    address public admin;
    address public user1;
    address public user2;
    address public nonAdmin;

    event WalletCreated(
        uint256 indexed userId, uint256 indexed walletId, address indexed walletAddr
    );
    event TokensDeposited(address indexed to, uint256 indexed amount, address token);
    event TokensWithdrawn(
        address indexed from, address indexed to, uint256 indexed amount, address token
    );
    event TokensTransferred(
        address indexed from, address indexed to, uint256 indexed amount, address token
    );

    function setUp() public {
        admin = makeAddr("admin");
        user1 = makeAddr("user1");
        user2 = makeAddr("user2");
        nonAdmin = makeAddr("nonAdmin");

        // Deploy implementation
        ShareXWalletManager implementation = new ShareXWalletManager(admin);

        // Deploy proxy with initialization
        bytes memory initData = abi.encodeWithSignature("initialize(address)", admin);
        TransparentUpgradeableProxy proxy = new TransparentUpgradeableProxy(
            address(implementation),
            admin, // proxy admin owner
            initData
        );

        // Cast proxy to manager interface
        manager = ShareXWalletManager(address(proxy));

        token = new ERC20Mock();
        powerPass = new PowerPass();
        vm.prank(admin);
        powerPass.initialize(admin, "");

        minterRole = powerPass.MINTER_ROLE();

        // Mint tokens to admin for testing
        token.mint(admin, 10000 ether);
        vm.deal(admin, 100 ether);

        // MINTER_ROLE will be granted per-test to specific wallets as needed
    }

    function _setCustodialWhitelist(address account, uint256 allocation) internal {
        address[] memory accounts = new address[](1);
        uint256[] memory allocations = new uint256[](1);
        accounts[0] = account;
        allocations[0] = allocation;
        vm.prank(admin);
        powerPass.batchSetCustodialWhitelists(accounts, allocations);
    }

    function testCreateWallet() public {
        vm.prank(admin);
        vm.expectEmit(true, true, false, false);
        emit WalletCreated(USER_ID_1, 1, address(0)); // address will be different

        (uint256 walletId, address walletAddr) = manager.createWallet(USER_ID_1);

        assertEq(walletId, 1);
        assertTrue(walletAddr != address(0));
        assertEq(manager.getWalletAddr(USER_ID_1, walletId), walletAddr);
        assertEq(manager.getWalletIndex(), 1);
    }

    function testCreateWalletInvalidUserId() public {
        vm.prank(admin);
        vm.expectRevert(abi.encodeWithSelector(ShareXWalletInvalidUserId.selector, 0));
        manager.createWallet(0);
    }

    function testCreateWalletOnlyAdmin() public {
        vm.prank(nonAdmin);
        vm.expectRevert(abi.encodeWithSelector(ShareXWalletNoRoleToCreateWallet.selector, nonAdmin));
        manager.createWallet(USER_ID_1);
    }

    function testDepositToken() public {
        // Create wallet first
        vm.prank(admin);
        (uint256 walletId, address walletAddr) = manager.createWallet(USER_ID_1);

        uint256 depositAmount = 100 ether;

        // Approve manager to spend tokens
        vm.prank(admin);
        token.approve(address(manager), depositAmount);

        vm.prank(admin);
        vm.expectEmit(true, true, false, true);
        emit TokensDeposited(walletAddr, depositAmount, address(token));

        manager.deposit(USER_ID_1, walletId, address(token), depositAmount);

        assertEq(token.balanceOf(walletAddr), depositAmount);
        assertEq(manager.getTokenBalance(USER_ID_1, walletId, address(token)), depositAmount);
    }

    function testDepositNative() public {
        // Create wallet first
        vm.prank(admin);
        (uint256 walletId, address walletAddr) = manager.createWallet(USER_ID_1);

        uint256 depositAmount = 5 ether;

        vm.prank(admin);
        manager.deposit{value: depositAmount}(USER_ID_1, walletId, address(0), depositAmount);

        assertEq(address(walletAddr).balance, depositAmount);
        assertEq(manager.getNativeTokenBalance(USER_ID_1, walletId), depositAmount);
    }

    function testWithdrawToken() public {
        // Create wallet and deposit tokens
        vm.prank(admin);
        (uint256 walletId, address walletAddr) = manager.createWallet(USER_ID_1);

        uint256 depositAmount = 100 ether;
        vm.prank(admin);
        token.approve(address(manager), depositAmount);
        vm.prank(admin);
        manager.deposit(USER_ID_1, walletId, address(token), depositAmount);

        // Withdraw tokens
        uint256 withdrawAmount = 50 ether;
        uint256 initialBalance = token.balanceOf(user1);

        vm.prank(admin);
        vm.expectEmit(true, true, true, true);
        emit TokensWithdrawn(walletAddr, user1, withdrawAmount, address(token));

        manager.withdraw(USER_ID_1, walletId, payable(user1), address(token), withdrawAmount);

        assertEq(token.balanceOf(user1), initialBalance + withdrawAmount);
        assertEq(
            manager.getTokenBalance(USER_ID_1, walletId, address(token)),
            depositAmount - withdrawAmount
        );
    }

    function testWithdrawNative() public {
        // Create wallet and deposit native tokens
        vm.prank(admin);
        (uint256 walletId,) = manager.createWallet(USER_ID_1);

        uint256 depositAmount = 5 ether;
        vm.prank(admin);
        manager.deposit{value: depositAmount}(USER_ID_1, walletId, address(0), depositAmount);

        // Withdraw native tokens
        uint256 withdrawAmount = 2 ether;
        uint256 initialBalance = user1.balance;

        vm.prank(admin);
        manager.withdraw(USER_ID_1, walletId, payable(user1), address(0), withdrawAmount);

        assertEq(user1.balance, initialBalance + withdrawAmount);
        assertEq(manager.getNativeTokenBalance(USER_ID_1, walletId), depositAmount - withdrawAmount);
    }

    function testTransferBetweenWallets() public {
        // Create two wallets
        vm.prank(admin);
        (uint256 wallet1Id, address wallet1Addr) = manager.createWallet(USER_ID_1);
        vm.prank(admin);
        (uint256 wallet2Id, address wallet2Addr) = manager.createWallet(USER_ID_2);

        // Deposit tokens to first wallet
        uint256 depositAmount = 100 ether;
        vm.prank(admin);
        token.approve(address(manager), depositAmount);
        vm.prank(admin);
        manager.deposit(USER_ID_1, wallet1Id, address(token), depositAmount);

        // Transfer tokens between wallets
        uint256 transferAmount = 30 ether;

        vm.prank(admin);
        vm.expectEmit(true, true, true, true);
        emit TokensTransferred(wallet1Addr, wallet2Addr, transferAmount, address(token));

        manager.transfer(USER_ID_1, wallet1Id, USER_ID_2, wallet2Id, address(token), transferAmount);

        assertEq(
            manager.getTokenBalance(USER_ID_1, wallet1Id, address(token)),
            depositAmount - transferAmount
        );
        assertEq(manager.getTokenBalance(USER_ID_2, wallet2Id, address(token)), transferAmount);
    }

    function testBatchTransfer() public {
        // Create wallet
        vm.prank(admin);
        (uint256 walletId,) = manager.createWallet(USER_ID_1);

        // Fund wallet with tokens and ETH
        uint256 tokenAmount = 1000 ether;
        vm.prank(admin);
        token.approve(address(manager), tokenAmount);
        vm.prank(admin);
        manager.deposit(USER_ID_1, walletId, address(token), tokenAmount);

        uint256 ethAmount = 10 ether;
        vm.prank(admin);
        manager.deposit{value: ethAmount}(USER_ID_1, walletId, address(0), ethAmount);

        // Prepare batch transfer
        address[] memory tokens = new address[](3);
        address[] memory recipients = new address[](3);
        uint256[] memory amounts = new uint256[](3);

        tokens[0] = address(token);
        tokens[1] = address(0); // Native token
        tokens[2] = address(token);
        recipients[0] = user1;
        recipients[1] = user2;
        recipients[2] = user2;
        amounts[0] = 100 ether;
        amounts[1] = 2 ether;
        amounts[2] = 50 ether;

        uint256 user1TokenBefore = token.balanceOf(user1);
        uint256 user2TokenBefore = token.balanceOf(user2);
        uint256 user2EthBefore = user2.balance;

        vm.prank(admin);
        manager.batchTransfer(USER_ID_1, walletId, tokens, recipients, amounts);

        assertEq(token.balanceOf(user1), user1TokenBefore + 100 ether);
        assertEq(token.balanceOf(user2), user2TokenBefore + 50 ether);
        assertEq(user2.balance, user2EthBefore + 2 ether);
    }

    function testMintPowerPass() public {
        // Create wallet
        vm.prank(admin);
        (uint256 walletId,) = manager.createWallet(USER_ID_1);

        // Grant MINTER_ROLE to wallet
        address walletAddr = manager.getWalletAddr(USER_ID_1, walletId);
        vm.startPrank(admin);
        powerPass.grantRole(minterRole, walletAddr);
        vm.stopPrank();

        _setCustodialWhitelist(user1, 1);

        string memory tokenURI = "https://example.com/token/1";

        vm.prank(admin);
        uint256 tokenId =
            manager.mintPowerPass(USER_ID_1, walletId, address(powerPass), user1, tokenURI);

        assertEq(powerPass.ownerOf(tokenId), user1);
        assertEq(powerPass.tokenURI(tokenId), tokenURI);
    }

    function testMintPowerPassRequiresWhitelist() public {
        vm.prank(admin);
        (uint256 walletId,) = manager.createWallet(USER_ID_1);

        address walletAddr = manager.getWalletAddr(USER_ID_1, walletId);
        vm.prank(admin);
        powerPass.grantRole(minterRole, walletAddr);

        string memory tokenURI = "https://example.com/token/1";
        vm.prank(admin);
        vm.expectRevert(ShareXWalletMintFailed.selector);
        manager.mintPowerPass(USER_ID_1, walletId, address(powerPass), user1, tokenURI);
    }

    function testTransferPowerPass() public {
        // Create wallet and mint NFT
        vm.prank(admin);
        (uint256 walletId,) = manager.createWallet(USER_ID_1);

        address walletAddr = manager.getWalletAddr(USER_ID_1, walletId);
        vm.startPrank(admin);
        powerPass.grantRole(minterRole, walletAddr);
        vm.stopPrank();

        _setCustodialWhitelist(user1, 1);

        string memory tokenURI = "https://example.com/token/1";
        vm.prank(admin);
        uint256 tokenId =
            manager.mintPowerPass(USER_ID_1, walletId, address(powerPass), user1, tokenURI);

        // Approve wallet to transfer
        vm.prank(user1);
        powerPass.approve(walletAddr, tokenId);

        // Transfer NFT
        vm.prank(admin);
        manager.transferPowerPass(USER_ID_1, walletId, address(powerPass), user1, user2, tokenId);

        assertEq(powerPass.ownerOf(tokenId), user2);
    }

    function testBurnPowerPass() public {
        // Create wallet and mint NFT to wallet
        vm.prank(admin);
        (uint256 walletId,) = manager.createWallet(USER_ID_1);

        address walletAddr = manager.getWalletAddr(USER_ID_1, walletId);
        vm.startPrank(admin);
        powerPass.grantRole(minterRole, walletAddr);
        vm.stopPrank();

        _setCustodialWhitelist(walletAddr, 1);

        string memory tokenURI = "https://example.com/token/1";
        vm.prank(admin);
        uint256 tokenId =
            manager.mintPowerPass(USER_ID_1, walletId, address(powerPass), walletAddr, tokenURI);

        assertEq(powerPass.ownerOf(tokenId), walletAddr);

        // Burn NFT
        vm.prank(admin);
        manager.burnPowerPass(USER_ID_1, walletId, address(powerPass), tokenId);

        // Token should no longer exist
        vm.expectRevert();
        powerPass.ownerOf(tokenId);
    }

    // ========== NEW POWERPASS MANAGEMENT TESTS ==========

    function testApprovePowerPass() public {
        // Create wallet and mint NFT to wallet
        vm.prank(admin);
        (uint256 walletId,) = manager.createWallet(USER_ID_1);

        address walletAddr = manager.getWalletAddr(USER_ID_1, walletId);
        vm.startPrank(admin);
        powerPass.grantRole(minterRole, walletAddr);
        vm.stopPrank();

        _setCustodialWhitelist(walletAddr, 1);

        string memory tokenURI = "https://example.com/token/1";
        vm.prank(admin);
        uint256 tokenId =
            manager.mintPowerPass(USER_ID_1, walletId, address(powerPass), walletAddr, tokenURI);

        // Approve user1 for the token
        vm.prank(admin);
        vm.expectEmit(true, true, true, true);
        emit PowerPassApprovalSet(address(powerPass), walletAddr, user1, tokenId);
        manager.approvePowerPass(USER_ID_1, walletId, address(powerPass), user1, tokenId);

        // Verify approval
        assertEq(powerPass.getApproved(tokenId), user1);
    }

    function testApprovePowerPassOnlyAdmin() public {
        vm.prank(admin);
        (uint256 walletId,) = manager.createWallet(USER_ID_1);

        vm.prank(nonAdmin);
        vm.expectRevert(abi.encodeWithSelector(ShareXWalletNoRoleToCreateWallet.selector, nonAdmin));
        manager.approvePowerPass(USER_ID_1, walletId, address(powerPass), user1, 1);
    }

    function testSetApprovalForAllPowerPass() public {
        // Create wallet
        vm.prank(admin);
        (uint256 walletId,) = manager.createWallet(USER_ID_1);

        address walletAddr = manager.getWalletAddr(USER_ID_1, walletId);

        // Set approval for all
        vm.prank(admin);
        vm.expectEmit(true, true, true, true);
        emit PowerPassApprovalForAllSet(address(powerPass), walletAddr, user1, true);
        manager.setApprovalForAllPowerPass(USER_ID_1, walletId, address(powerPass), user1, true);

        // Verify approval for all
        assertTrue(powerPass.isApprovedForAll(walletAddr, user1));
    }

    function testBatchApprovePowerPass() public {
        // Create wallet and mint multiple NFTs to wallet
        vm.prank(admin);
        (uint256 walletId,) = manager.createWallet(USER_ID_1);

        address walletAddr = manager.getWalletAddr(USER_ID_1, walletId);
        vm.prank(admin);
        powerPass.grantRole(minterRole, walletAddr);

        _setCustodialWhitelist(walletAddr, 3);

        // Mint 3 tokens
        string memory tokenURI = "https://example.com/token/";
        vm.prank(admin);
        uint256 tokenId1 =
            manager.mintPowerPass(USER_ID_1, walletId, address(powerPass), walletAddr, tokenURI);
        vm.prank(admin);
        uint256 tokenId2 =
            manager.mintPowerPass(USER_ID_1, walletId, address(powerPass), walletAddr, tokenURI);
        vm.prank(admin);
        uint256 tokenId3 =
            manager.mintPowerPass(USER_ID_1, walletId, address(powerPass), walletAddr, tokenURI);

        // Prepare batch approval data
        uint256[] memory tokenIds = new uint256[](3);
        address[] memory operators = new address[](3);
        tokenIds[0] = tokenId1;
        tokenIds[1] = tokenId2;
        tokenIds[2] = tokenId3;
        operators[0] = user1;
        operators[1] = user2;
        operators[2] = user1;

        // Batch approve
        address[] memory expectedOwners = new address[](3);
        expectedOwners[0] = walletAddr;
        expectedOwners[1] = walletAddr;
        expectedOwners[2] = walletAddr;

        vm.expectEmit(true, false, false, true);
        emit PowerPassBatchApproved(address(powerPass), expectedOwners, tokenIds, address(manager));
        vm.prank(admin);
        manager.batchApprovePowerPass(USER_ID_1, walletId, address(powerPass), tokenIds, operators);

        // Verify approvals
        assertEq(powerPass.getApproved(tokenId1), user1);
        assertEq(powerPass.getApproved(tokenId2), user2);
        assertEq(powerPass.getApproved(tokenId3), user1);
    }

    function testBatchApprovePowerPassInvalidArrayLength() public {
        vm.prank(admin);
        (uint256 walletId,) = manager.createWallet(USER_ID_1);

        uint256[] memory tokenIds = new uint256[](2);
        address[] memory operators = new address[](3);

        vm.prank(admin);
        vm.expectRevert(ShareXWalletInvalidArrayLength.selector);
        manager.batchApprovePowerPass(USER_ID_1, walletId, address(powerPass), tokenIds, operators);
    }

    function testApproveAndTransferPowerPass() public {
        // Create wallet and mint NFT to wallet
        vm.prank(admin);
        (uint256 walletId,) = manager.createWallet(USER_ID_1);

        address walletAddr = manager.getWalletAddr(USER_ID_1, walletId);
        vm.prank(admin);
        powerPass.grantRole(minterRole, walletAddr);

        _setCustodialWhitelist(walletAddr, 1);

        string memory tokenURI = "https://example.com/token/1";
        vm.prank(admin);
        uint256 tokenId =
            manager.mintPowerPass(USER_ID_1, walletId, address(powerPass), walletAddr, tokenURI);

        // Approve and transfer in one call
        vm.expectEmit(true, true, true, true);
        emit PowerPassApprovalSet(address(powerPass), walletAddr, walletAddr, tokenId);
        vm.prank(admin);
        manager.approveAndTransferPowerPass(USER_ID_1, walletId, address(powerPass), user1, tokenId);

        // Verify transfer completed
        assertEq(powerPass.ownerOf(tokenId), user1);
    }

    function testBatchTransferPowerPass() public {
        // Create wallet and mint multiple NFTs to wallet
        vm.prank(admin);
        (uint256 walletId,) = manager.createWallet(USER_ID_1);

        address walletAddr = manager.getWalletAddr(USER_ID_1, walletId);
        vm.prank(admin);
        powerPass.grantRole(minterRole, walletAddr);

        _setCustodialWhitelist(walletAddr, 3);

        // Mint 3 tokens
        string memory tokenURI = "https://example.com/token/";
        vm.prank(admin);
        uint256 tokenId1 =
            manager.mintPowerPass(USER_ID_1, walletId, address(powerPass), walletAddr, tokenURI);
        vm.prank(admin);
        uint256 tokenId2 =
            manager.mintPowerPass(USER_ID_1, walletId, address(powerPass), walletAddr, tokenURI);
        vm.prank(admin);
        uint256 tokenId3 =
            manager.mintPowerPass(USER_ID_1, walletId, address(powerPass), walletAddr, tokenURI);

        // Prepare batch transfer data
        address[] memory from = new address[](3);
        address[] memory to = new address[](3);
        uint256[] memory tokenIds = new uint256[](3);

        from[0] = walletAddr;
        from[1] = walletAddr;
        from[2] = walletAddr;
        to[0] = user1;
        to[1] = user2;
        to[2] = user1;
        tokenIds[0] = tokenId1;
        tokenIds[1] = tokenId2;
        tokenIds[2] = tokenId3;

        // Batch transfer
        vm.expectEmit(true, false, false, true);
        emit PowerPassBatchTransferred(address(powerPass), from, to, tokenIds);
        vm.prank(admin);
        manager.batchTransferPowerPass(USER_ID_1, walletId, address(powerPass), from, to, tokenIds);

        // Verify transfers
        assertEq(powerPass.ownerOf(tokenId1), user1);
        assertEq(powerPass.ownerOf(tokenId2), user2);
        assertEq(powerPass.ownerOf(tokenId3), user1);
    }

    function testBatchTransferPowerPassInvalidArrayLength() public {
        vm.prank(admin);
        (uint256 walletId,) = manager.createWallet(USER_ID_1);

        address[] memory from = new address[](2);
        address[] memory to = new address[](2);
        uint256[] memory tokenIds = new uint256[](3);

        vm.prank(admin);
        vm.expectRevert(ShareXWalletInvalidArrayLength.selector);
        manager.batchTransferPowerPass(USER_ID_1, walletId, address(powerPass), from, to, tokenIds);
    }

    function testGetPowerPassBalance() public {
        // Create wallet
        vm.prank(admin);
        (uint256 walletId,) = manager.createWallet(USER_ID_1);

        address walletAddr = manager.getWalletAddr(USER_ID_1, walletId);

        // Initially should have 0 balance
        assertEq(manager.getPowerPassBalance(USER_ID_1, walletId, address(powerPass)), 0);

        vm.prank(admin);
        powerPass.grantRole(minterRole, walletAddr);

        _setCustodialWhitelist(walletAddr, 2);
        _setCustodialWhitelist(user1, 1);

        // Mint 2 tokens to wallet
        string memory tokenURI = "https://example.com/token/";
        vm.prank(admin);
        manager.mintPowerPass(USER_ID_1, walletId, address(powerPass), walletAddr, tokenURI);
        vm.prank(admin);
        manager.mintPowerPass(USER_ID_1, walletId, address(powerPass), walletAddr, tokenURI);

        // Should now have 2 tokens
        assertEq(manager.getPowerPassBalance(USER_ID_1, walletId, address(powerPass)), 2);

        // Mint 1 token to user1 (should not affect wallet balance)
        vm.prank(admin);
        manager.mintPowerPass(USER_ID_1, walletId, address(powerPass), user1, tokenURI);
        assertEq(manager.getPowerPassBalance(USER_ID_1, walletId, address(powerPass)), 2);
    }

    function testGetPowerPassApproved() public {
        // Create wallet and mint NFT to wallet
        vm.prank(admin);
        (uint256 walletId,) = manager.createWallet(USER_ID_1);

        address walletAddr = manager.getWalletAddr(USER_ID_1, walletId);
        vm.prank(admin);
        powerPass.grantRole(minterRole, walletAddr);

        _setCustodialWhitelist(walletAddr, 1);

        string memory tokenURI = "https://example.com/token/1";
        vm.prank(admin);
        uint256 tokenId =
            manager.mintPowerPass(USER_ID_1, walletId, address(powerPass), walletAddr, tokenURI);

        // Initially no approval
        assertEq(
            manager.getPowerPassApproved(USER_ID_1, walletId, address(powerPass), tokenId),
            address(0)
        );

        // Set approval
        vm.prank(admin);
        manager.approvePowerPass(USER_ID_1, walletId, address(powerPass), user1, tokenId);
        assertEq(
            manager.getPowerPassApproved(USER_ID_1, walletId, address(powerPass), tokenId), user1
        );
    }

    function testIsApprovedForAllPowerPass() public {
        // Create wallet
        vm.prank(admin);
        (uint256 walletId,) = manager.createWallet(USER_ID_1);

        address walletAddr = manager.getWalletAddr(USER_ID_1, walletId);

        // Initially no approval for all
        assertFalse(
            manager.isApprovedForAllPowerPass(USER_ID_1, walletId, address(powerPass), user1)
        );

        // Set approval for all
        vm.prank(admin);
        manager.setApprovalForAllPowerPass(USER_ID_1, walletId, address(powerPass), user1, true);
        assertTrue(
            manager.isApprovedForAllPowerPass(USER_ID_1, walletId, address(powerPass), user1)
        );

        // Disable approval for all
        vm.prank(admin);
        manager.setApprovalForAllPowerPass(USER_ID_1, walletId, address(powerPass), user1, false);
        assertFalse(
            manager.isApprovedForAllPowerPass(USER_ID_1, walletId, address(powerPass), user1)
        );
    }

    function testPowerPassManagementWorkflow() public {
        // Create wallet and setup
        vm.prank(admin);
        (uint256 walletId,) = manager.createWallet(USER_ID_1);

        address walletAddr = manager.getWalletAddr(USER_ID_1, walletId);
        vm.prank(admin);
        powerPass.grantRole(minterRole, walletAddr);

        _setCustodialWhitelist(walletAddr, 1);

        // Mint token to wallet
        string memory tokenURI = "https://example.com/token/1";
        vm.prank(admin);
        uint256 tokenId =
            manager.mintPowerPass(USER_ID_1, walletId, address(powerPass), walletAddr, tokenURI);

        // Check balance
        assertEq(manager.getPowerPassBalance(USER_ID_1, walletId, address(powerPass)), 1);

        // Approve user1
        vm.prank(admin);
        manager.approvePowerPass(USER_ID_1, walletId, address(powerPass), user1, tokenId);
        assertEq(
            manager.getPowerPassApproved(USER_ID_1, walletId, address(powerPass), tokenId), user1
        );

        // Set approval for all for user2
        vm.prank(admin);
        manager.setApprovalForAllPowerPass(USER_ID_1, walletId, address(powerPass), user2, true);
        assertTrue(
            manager.isApprovedForAllPowerPass(USER_ID_1, walletId, address(powerPass), user2)
        );

        // Transfer token using approve and transfer
        vm.prank(admin);
        manager.approveAndTransferPowerPass(USER_ID_1, walletId, address(powerPass), user2, tokenId);
        assertEq(powerPass.ownerOf(tokenId), user2);

        // Wallet balance should now be 0
        assertEq(manager.getPowerPassBalance(USER_ID_1, walletId, address(powerPass)), 0);
    }

    function testGetWalletAddrNotFound() public {
        vm.expectRevert(ShareXWalletWalletNotFound.selector);
        manager.getWalletAddr(USER_ID_1, 999);
    }

    function testGetTokenBalanceNotFound() public {
        vm.expectRevert(ShareXWalletWalletNotFound.selector);
        manager.getTokenBalance(USER_ID_1, 999, address(token));
    }

    function testGetNativeBalanceNotFound() public {
        vm.expectRevert(ShareXWalletWalletNotFound.selector);
        manager.getNativeTokenBalance(USER_ID_1, 999);
    }

    function testValidationModifiers() public {
        vm.prank(admin);

        // Invalid user ID
        vm.expectRevert(abi.encodeWithSelector(ShareXWalletInvalidUserId.selector, 0));
        manager.createWallet(0);

        // Invalid wallet ID
        vm.expectRevert(abi.encodeWithSelector(ShareXWalletInvalidWalletId.selector, 0));
        manager.deposit(USER_ID_1, 0, address(token), 100 ether);
    }

    function testOnlyAdminModifier() public {
        vm.prank(nonAdmin);
        vm.expectRevert(abi.encodeWithSelector(ShareXWalletNoRoleToCreateWallet.selector, nonAdmin));
        manager.createWallet(USER_ID_1);

        vm.prank(nonAdmin);
        vm.expectRevert(abi.encodeWithSelector(ShareXWalletNoRoleToCreateWallet.selector, nonAdmin));
        manager.deposit(USER_ID_1, 1, address(token), 100 ether);
    }

    function testInitialize() public view {
        assertTrue(manager.hasRole(manager.DEFAULT_ADMIN_ROLE(), admin));
    }
}
