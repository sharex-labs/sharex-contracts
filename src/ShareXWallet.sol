// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";

import {IShareXWallet} from "./interfaces/IShareXWallet.sol";
import {
    ShareXWalletBurnFailed,
    ShareXWalletCallFailed,
    ShareXWalletClaimRewardsFailed,
    ShareXWalletInvalidArrayLength,
    ShareXWalletMintFailed,
    ShareXWalletPowerPassApprovalFailed,
    ShareXWalletPowerPassNotOwned,
    ShareXWalletStakeFailed,
    ShareXWalletTransferFailed,
    ShareXWalletUnstakeFailed,
    ShareXWalletWithdrawFailed
} from "./libraries/Errors.sol";
import {PowerPassApprovalForAllSet, PowerPassApprovalSet} from "./libraries/Events.sol";

contract ShareXWallet is IShareXWallet, Ownable {
    using SafeERC20 for IERC20;

    constructor() payable Ownable(msg.sender) {}

    receive() external payable override {}

    fallback() external payable override {}

    function batchTransfer(
        address[] calldata tokens,
        address[] calldata recipients,
        uint256[] calldata amounts
    ) external override onlyOwner {
        uint256 length = tokens.length;
        if (length != recipients.length || length != amounts.length) {
            revert ShareXWalletInvalidArrayLength();
        }

        for (uint256 i; i < length;) {
            address token = tokens[i];
            address recipient = recipients[i];
            uint256 amount = amounts[i];

            if (token == address(0)) {
                // solhint-disable-next-line avoid-low-level-calls
                (bool success,) = recipient.call{value: amount}("");
                if (!success) {
                    revert ShareXWalletTransferFailed();
                }
            } else {
                IERC20(token).safeTransfer(recipient, amount);
            }

            unchecked {
                ++i;
            }
        }
    }

    function mintPowerPass(address powerPassContract, address to, string calldata tokenURI)
        external
        override
        onlyOwner
        returns (uint256 tokenId)
    {
        bytes memory callData = abi.encodeWithSignature("mint(address,string)", to, tokenURI);
        // solhint-disable-next-line avoid-low-level-calls
        (bool success, bytes memory result) = powerPassContract.call(callData);
        if (!success) {
            revert ShareXWalletMintFailed();
        }
        tokenId = abi.decode(result, (uint256));
    }

    function transferPowerPass(address powerPassContract, address from, address to, uint256 tokenId)
        external
        override
        onlyOwner
    {
        IERC721(powerPassContract).transferFrom(from, to, tokenId);
    }

    function burnPowerPass(address powerPassContract, uint256 tokenId) external override onlyOwner {
        bytes memory callData = abi.encodeWithSignature("burn(uint256)", tokenId);
        // solhint-disable-next-line avoid-low-level-calls
        (bool success,) = powerPassContract.call(callData);
        if (!success) {
            revert ShareXWalletBurnFailed();
        }
    }

    function approvePowerPass(address powerPassContract, address to, uint256 tokenId)
        external
        override
        onlyOwner
    {
        try IERC721(powerPassContract).approve(to, tokenId) {
            emit PowerPassApprovalSet(powerPassContract, address(this), to, tokenId);
        } catch {
            revert ShareXWalletPowerPassApprovalFailed(powerPassContract, tokenId);
        }
    }

    function setApprovalForAllPowerPass(address powerPassContract, address operator, bool approved)
        external
        override
        onlyOwner
    {
        IERC721(powerPassContract).setApprovalForAll(operator, approved);
        emit PowerPassApprovalForAllSet(powerPassContract, address(this), operator, approved);
    }

    function getPowerPassBalance(address powerPassContract)
        external
        view
        override
        returns (uint256 balance)
    {
        return IERC721(powerPassContract).balanceOf(address(this));
    }

    function getPowerPassApproved(address powerPassContract, uint256 tokenId)
        external
        view
        override
        returns (address approved)
    {
        return IERC721(powerPassContract).getApproved(tokenId);
    }

    function aggregate(Call[] calldata calls)
        public
        payable
        override
        onlyOwner
        returns (uint256 blockNumber, bytes[] memory returnData)
    {
        blockNumber = block.number;
        uint256 length = calls.length;
        returnData = new bytes[](length);

        for (uint256 i; i < length;) {
            Call calldata call = calls[i];
            // solhint-disable-next-line avoid-low-level-calls
            (bool success, bytes memory result) = call.target.call(call.callData);
            if (!success) {
                revert ShareXWalletCallFailed();
            }
            returnData[i] = result;
            unchecked {
                ++i;
            }
        }
    }

    function withdraw(address payable to, uint256 amount) public override onlyOwner {
        // solhint-disable-next-line avoid-low-level-calls
        (bool success,) = to.call{value: amount}("");
        if (!success) {
            revert ShareXWalletWithdrawFailed();
        }
    }

    function withdrawToken(address token, address to, uint256 amount) public override onlyOwner {
        IERC20(token).safeTransfer(to, amount);
    }

    // ============ PowerPass Staking Functions ============

    function stakePowerPass(address stakingContract, uint256 tokenId) external override onlyOwner {
        bytes memory callData = abi.encodeWithSignature("stake(uint256)", tokenId);
        // solhint-disable-next-line avoid-low-level-calls
        (bool success,) = stakingContract.call(callData);
        if (!success) {
            revert ShareXWalletStakeFailed();
        }
    }

    function stakePowerPassBatch(address stakingContract, uint256[] calldata tokenIds)
        external
        override
        onlyOwner
    {
        bytes memory callData = abi.encodeWithSignature("stakeBatch(uint256[])", tokenIds);
        // solhint-disable-next-line avoid-low-level-calls
        (bool success,) = stakingContract.call(callData);
        if (!success) {
            revert ShareXWalletStakeFailed();
        }
    }

    function unstakePowerPass(address stakingContract, uint256 tokenId)
        external
        override
        onlyOwner
    {
        bytes memory callData = abi.encodeWithSignature("unstake(uint256)", tokenId);
        // solhint-disable-next-line avoid-low-level-calls
        (bool success,) = stakingContract.call(callData);
        if (!success) {
            revert ShareXWalletUnstakeFailed();
        }
    }

    function unstakePowerPassBatch(address stakingContract, uint256[] calldata tokenIds)
        external
        override
        onlyOwner
    {
        bytes memory callData = abi.encodeWithSignature("unstakeBatch(uint256[])", tokenIds);
        // solhint-disable-next-line avoid-low-level-calls
        (bool success,) = stakingContract.call(callData);
        if (!success) {
            revert ShareXWalletUnstakeFailed();
        }
    }

    function requestPowerPassClaim(address stakingContract, uint256 amount)
        external
        override
        onlyOwner
        returns (uint256 requestId)
    {
        bytes memory callData = abi.encodeWithSignature("requestClaim(uint256)", amount);
        // solhint-disable-next-line avoid-low-level-calls
        (bool success, bytes memory result) = stakingContract.call(callData);
        if (!success) {
            revert ShareXWalletClaimRewardsFailed();
        }
        requestId = abi.decode(result, (uint256));
    }

    function claimPowerPassReward(address stakingContract, uint256 requestId)
        external
        override
        onlyOwner
    {
        bytes memory callData = abi.encodeWithSignature("claimRewards(uint256)", requestId);
        // solhint-disable-next-line avoid-low-level-calls
        (bool success,) = stakingContract.call(callData);
        if (!success) {
            revert ShareXWalletClaimRewardsFailed();
        }
    }

    function claimAllApprovedPowerPassRewards(address stakingContract) external override onlyOwner {
        bytes memory callData = abi.encodeWithSignature("claimAllApprovedRewards()");
        // solhint-disable-next-line avoid-low-level-calls
        (bool success,) = stakingContract.call(callData);
        if (!success) {
            revert ShareXWalletClaimRewardsFailed();
        }
    }
}
