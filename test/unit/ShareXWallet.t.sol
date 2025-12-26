// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {PowerPass} from "../../src/PowerPass.sol";
import {ShareXWallet} from "../../src/ShareXWallet.sol";
import {IShareXWallet} from "../../src/interfaces/IShareXWallet.sol";
import {
    ShareXWalletInvalidArrayLength,
    ShareXWalletPowerPassApprovalFailed
} from "../../src/libraries/Errors.sol";
import {PowerPassApprovalForAllSet, PowerPassApprovalSet} from "../../src/libraries/Events.sol";
import {ERC20Mock} from "@openzeppelin/contracts/mocks/token/ERC20Mock.sol";
import {Test} from "forge-std/Test.sol";

contract ShareXWalletTest is Test {
    ShareXWallet public wallet;
    ERC20Mock public token;
    PowerPass public powerPass;

    address public owner;
    address public user1;
    address public user2;

    bytes32 public minterRole;

    event Transfer(address indexed from, address indexed to, uint256 value);

    function setUp() public {
        owner = makeAddr("owner");
        user1 = makeAddr("user1");
        user2 = makeAddr("user2");

        vm.startPrank(owner);
        wallet = new ShareXWallet();
        token = new ERC20Mock();
        powerPass = new PowerPass();
        powerPass.initialize(owner, "");
        minterRole = powerPass.MINTER_ROLE();
        vm.stopPrank();

        // Fund wallet with ETH and tokens
        vm.deal(address(wallet), 10 ether);
        token.mint(address(wallet), 1000 ether);

        address[] memory accounts = new address[](3);
        uint256[] memory allocations = new uint256[](3);
        accounts[0] = address(wallet);
        allocations[0] = 10;
        accounts[1] = user1;
        allocations[1] = 10;
        accounts[2] = user2;
        allocations[2] = 10;
        vm.prank(owner);
        powerPass.batchSetCustodialWhitelists(accounts, allocations);
    }

    function _setCustodialWhitelist(address account, uint256 allocation) internal {
        address[] memory accounts = new address[](1);
        uint256[] memory allocations = new uint256[](1);
        accounts[0] = account;
        allocations[0] = allocation;
        vm.prank(owner);
        powerPass.batchSetCustodialWhitelists(accounts, allocations);
    }

    function testReceiveEther() public {
        uint256 initialBalance = address(wallet).balance;

        (bool success,) = address(wallet).call{value: 1 ether}("");
        assertTrue(success);
        assertEq(address(wallet).balance, initialBalance + 1 ether);
    }

    function testWithdrawNative() public {
        uint256 withdrawAmount = 1 ether;
        uint256 initialBalance = user1.balance;

        vm.prank(owner);
        wallet.withdraw(payable(user1), withdrawAmount);

        assertEq(user1.balance, initialBalance + withdrawAmount);
    }

    function testWithdrawNativeOnlyOwner() public {
        vm.prank(user1);
        vm.expectRevert();
        wallet.withdraw(payable(user2), 1 ether);
    }

    function testWithdrawToken() public {
        uint256 withdrawAmount = 100 ether;
        uint256 initialBalance = token.balanceOf(user1);

        vm.prank(owner);
        wallet.withdrawToken(address(token), user1, withdrawAmount);

        assertEq(token.balanceOf(user1), initialBalance + withdrawAmount);
    }

    function testWithdrawTokenOnlyOwner() public {
        vm.prank(user1);
        vm.expectRevert();
        wallet.withdrawToken(address(token), user2, 100 ether);
    }

    function testAggregate() public {
        IShareXWallet.Call[] memory calls = new IShareXWallet.Call[](2);
        calls[0] = IShareXWallet.Call({
            target: address(token), callData: abi.encodeCall(token.transfer, (user1, 50 ether))
        });
        calls[1] = IShareXWallet.Call({
            target: address(token), callData: abi.encodeCall(token.transfer, (user2, 30 ether))
        });

        vm.prank(owner);
        (uint256 blockNumber, bytes[] memory returnData) = wallet.aggregate(calls);

        assertEq(blockNumber, block.number);
        assertEq(returnData.length, 2);
        assertEq(token.balanceOf(user1), 50 ether);
        assertEq(token.balanceOf(user2), 30 ether);
    }

    function testAggregateOnlyOwner() public {
        IShareXWallet.Call[] memory calls = new IShareXWallet.Call[](1);
        calls[0] = IShareXWallet.Call({
            target: address(token), callData: abi.encodeCall(token.transfer, (user1, 50 ether))
        });

        vm.prank(user1);
        vm.expectRevert();
        wallet.aggregate(calls);
    }

    function testBatchTransferNative() public {
        address[] memory tokens = new address[](2);
        address[] memory recipients = new address[](2);
        uint256[] memory amounts = new uint256[](2);

        tokens[0] = address(0);
        tokens[1] = address(0);
        recipients[0] = user1;
        recipients[1] = user2;
        amounts[0] = 1 ether;
        amounts[1] = 2 ether;

        uint256 user1InitialBalance = user1.balance;
        uint256 user2InitialBalance = user2.balance;

        vm.prank(owner);
        wallet.batchTransfer(tokens, recipients, amounts);

        assertEq(user1.balance, user1InitialBalance + 1 ether);
        assertEq(user2.balance, user2InitialBalance + 2 ether);
    }

    function testBatchTransferToken() public {
        address[] memory tokens = new address[](2);
        address[] memory recipients = new address[](2);
        uint256[] memory amounts = new uint256[](2);

        tokens[0] = address(token);
        tokens[1] = address(token);
        recipients[0] = user1;
        recipients[1] = user2;
        amounts[0] = 100 ether;
        amounts[1] = 200 ether;

        vm.prank(owner);
        wallet.batchTransfer(tokens, recipients, amounts);

        assertEq(token.balanceOf(user1), 100 ether);
        assertEq(token.balanceOf(user2), 200 ether);
    }

    function testBatchTransferMixed() public {
        address[] memory tokens = new address[](2);
        address[] memory recipients = new address[](2);
        uint256[] memory amounts = new uint256[](2);

        tokens[0] = address(0); // Native token
        tokens[1] = address(token); // ERC20 token
        recipients[0] = user1;
        recipients[1] = user2;
        amounts[0] = 1 ether;
        amounts[1] = 100 ether;

        uint256 user1InitialBalance = user1.balance;

        vm.prank(owner);
        wallet.batchTransfer(tokens, recipients, amounts);

        assertEq(user1.balance, user1InitialBalance + 1 ether);
        assertEq(token.balanceOf(user2), 100 ether);
    }

    function testBatchTransferInvalidArrayLength() public {
        address[] memory tokens = new address[](2);
        address[] memory recipients = new address[](1);
        uint256[] memory amounts = new uint256[](2);

        vm.prank(owner);
        vm.expectRevert(ShareXWalletInvalidArrayLength.selector);
        wallet.batchTransfer(tokens, recipients, amounts);
    }

    function testMintPowerPass() public {
        string memory tokenURI = "https://example.com/token/1";

        // Grant MINTER_ROLE to the wallet
        vm.startPrank(owner);
        powerPass.grantRole(minterRole, address(wallet));

        uint256 tokenId = wallet.mintPowerPass(address(powerPass), user1, tokenURI);
        vm.stopPrank();

        assertEq(powerPass.ownerOf(tokenId), user1);
        assertEq(powerPass.tokenURI(tokenId), tokenURI);
    }

    function testTransferPowerPass() public {
        string memory tokenURI = "https://example.com/token/1";

        // Grant MINTER_ROLE to the wallet
        vm.startPrank(owner);
        powerPass.grantRole(minterRole, address(wallet));

        // First mint a token
        uint256 tokenId = wallet.mintPowerPass(address(powerPass), user1, tokenURI);
        vm.stopPrank();

        // Approve wallet to transfer
        vm.prank(user1);
        powerPass.approve(address(wallet), tokenId);

        // Transfer token
        vm.prank(owner);
        wallet.transferPowerPass(address(powerPass), user1, user2, tokenId);

        assertEq(powerPass.ownerOf(tokenId), user2);
    }

    function testBurnPowerPass() public {
        string memory tokenURI = "https://example.com/token/1";

        // Grant MINTER_ROLE to the wallet
        vm.startPrank(owner);
        powerPass.grantRole(minterRole, address(wallet));

        // First mint a token to the wallet itself
        uint256 tokenId = wallet.mintPowerPass(address(powerPass), address(wallet), tokenURI);

        assertEq(powerPass.ownerOf(tokenId), address(wallet));

        // Burn the token
        wallet.burnPowerPass(address(powerPass), tokenId);
        vm.stopPrank();

        // Token should no longer exist
        vm.expectRevert();
        powerPass.ownerOf(tokenId);
    }

    function testPowerPassOperationsOnlyOwner() public {
        string memory tokenURI = "https://example.com/token/1";

        vm.startPrank(user1);
        vm.expectRevert();
        wallet.mintPowerPass(address(powerPass), user1, tokenURI);

        vm.expectRevert();
        wallet.transferPowerPass(address(powerPass), user1, user2, 0);

        vm.expectRevert();
        wallet.burnPowerPass(address(powerPass), 0);
        vm.stopPrank();
    }

    // ========== NEW POWERPASS APPROVAL AND QUERY TESTS ==========

    function testApprovePowerPass() public {
        string memory tokenURI = "https://example.com/token/1";

        // Grant MINTER_ROLE to the wallet
        vm.startPrank(owner);
        powerPass.grantRole(minterRole, address(wallet));

        // Mint a token to the wallet itself
        uint256 tokenId = wallet.mintPowerPass(address(powerPass), address(wallet), tokenURI);

        // Approve user1 to transfer this token
        vm.expectEmit(true, true, true, true);
        emit PowerPassApprovalSet(address(powerPass), address(wallet), user1, tokenId);
        wallet.approvePowerPass(address(powerPass), user1, tokenId);
        vm.stopPrank();

        // Verify approval was set
        assertEq(powerPass.getApproved(tokenId), user1);
    }

    function testApprovePowerPassOnlyOwner() public {
        vm.prank(user1);
        vm.expectRevert();
        wallet.approvePowerPass(address(powerPass), user2, 1);
    }

    function testSetApprovalForAllPowerPass() public {
        vm.startPrank(owner);

        vm.expectEmit(true, true, true, true);
        emit PowerPassApprovalForAllSet(address(powerPass), address(wallet), user1, true);
        wallet.setApprovalForAllPowerPass(address(powerPass), user1, true);
        vm.stopPrank();

        // Verify approval for all was set
        assertTrue(powerPass.isApprovedForAll(address(wallet), user1));
    }

    function testSetApprovalForAllPowerPassDisable() public {
        vm.startPrank(owner);

        // First enable approval for all
        wallet.setApprovalForAllPowerPass(address(powerPass), user1, true);
        assertTrue(powerPass.isApprovedForAll(address(wallet), user1));

        // Then disable it
        vm.expectEmit(true, true, true, true);
        emit PowerPassApprovalForAllSet(address(powerPass), address(wallet), user1, false);
        wallet.setApprovalForAllPowerPass(address(powerPass), user1, false);
        vm.stopPrank();

        // Verify approval for all was disabled
        assertFalse(powerPass.isApprovedForAll(address(wallet), user1));
    }

    function testSetApprovalForAllPowerPassOnlyOwner() public {
        vm.prank(user1);
        vm.expectRevert();
        wallet.setApprovalForAllPowerPass(address(powerPass), user2, true);
    }

    function testGetPowerPassBalance() public {
        string memory tokenURI1 = "https://example.com/token/1";
        string memory tokenURI2 = "https://example.com/token/2";

        // Initially should have 0 balance
        assertEq(wallet.getPowerPassBalance(address(powerPass)), 0);

        // Grant MINTER_ROLE to the wallet
        vm.startPrank(owner);
        powerPass.grantRole(minterRole, address(wallet));

        // Mint first token to wallet
        wallet.mintPowerPass(address(powerPass), address(wallet), tokenURI1);
        assertEq(wallet.getPowerPassBalance(address(powerPass)), 1);

        // Mint second token to wallet
        wallet.mintPowerPass(address(powerPass), address(wallet), tokenURI2);
        assertEq(wallet.getPowerPassBalance(address(powerPass)), 2);

        // Mint token to user1 (should not affect wallet balance)
        wallet.mintPowerPass(address(powerPass), user1, tokenURI1);
        assertEq(wallet.getPowerPassBalance(address(powerPass)), 2);
        vm.stopPrank();
    }

    function testGetPowerPassApproved() public {
        string memory tokenURI = "https://example.com/token/1";

        // Grant MINTER_ROLE to the wallet
        vm.startPrank(owner);
        powerPass.grantRole(minterRole, address(wallet));

        // Mint a token to the wallet
        uint256 tokenId = wallet.mintPowerPass(address(powerPass), address(wallet), tokenURI);

        // Initially no approval
        assertEq(wallet.getPowerPassApproved(address(powerPass), tokenId), address(0));

        // Approve user1
        wallet.approvePowerPass(address(powerPass), user1, tokenId);
        assertEq(wallet.getPowerPassApproved(address(powerPass), tokenId), user1);

        // Change approval to user2
        wallet.approvePowerPass(address(powerPass), user2, tokenId);
        assertEq(wallet.getPowerPassApproved(address(powerPass), tokenId), user2);
        vm.stopPrank();
    }

    function testApprovePowerPassInvalidToken() public {
        vm.startPrank(owner);

        // Try to approve a non-existent token - should revert with approval failed
        vm.expectRevert(
            abi.encodeWithSelector(
                ShareXWalletPowerPassApprovalFailed.selector, address(powerPass), 999
            )
        );
        wallet.approvePowerPass(address(powerPass), user1, 999);
        vm.stopPrank();
    }

    function testPowerPassApprovalWorkflow() public {
        string memory tokenURI = "https://example.com/token/1";

        // Grant MINTER_ROLE to the wallet
        vm.startPrank(owner);
        powerPass.grantRole(minterRole, address(wallet));

        // Mint a token to the wallet
        uint256 tokenId = wallet.mintPowerPass(address(powerPass), address(wallet), tokenURI);

        // Approve user1 for this specific token
        wallet.approvePowerPass(address(powerPass), user1, tokenId);

        // Set user2 as approved for all wallet's tokens
        wallet.setApprovalForAllPowerPass(address(powerPass), user2, true);
        vm.stopPrank();

        // Verify both approvals work
        assertEq(wallet.getPowerPassApproved(address(powerPass), tokenId), user1);
        assertTrue(powerPass.isApprovedForAll(address(wallet), user2));

        // user1 should be able to transfer the specific token
        vm.prank(user1);
        powerPass.transferFrom(address(wallet), user1, tokenId);
        assertEq(powerPass.ownerOf(tokenId), user1);
    }

    function testGetPowerPassBalanceEmptyWallet() public {
        // Create a new empty wallet
        ShareXWallet emptyWallet = new ShareXWallet();
        assertEq(emptyWallet.getPowerPassBalance(address(powerPass)), 0);
    }
}
