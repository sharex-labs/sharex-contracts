// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {AccessControl} from "@openzeppelin/contracts/access/AccessControl.sol";
import {Initializable} from "@openzeppelin/contracts/proxy/utils/Initializable.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";

import {ShareXWallet} from "./ShareXWallet.sol";
import {IShareXWallet} from "./interfaces/IShareXWallet.sol";
import {IShareXWalletManager} from "./interfaces/IShareXWalletManager.sol";

import {
    ShareXWalletInvalidAdminAddress,
    ShareXWalletInvalidArrayLength,
    ShareXWalletInvalidUserId,
    ShareXWalletInvalidWalletId,
    ShareXWalletNoRoleToCreateWallet,
    ShareXWalletPowerPassBatchOperationFailed,
    ShareXWalletWalletNotFound
} from "./libraries/Errors.sol";
import {
    PowerPassAllRewardsClaimedViaWallet,
    PowerPassApprovalForAllSet,
    PowerPassApprovalSet,
    PowerPassBatchApproved,
    PowerPassBatchStakedViaWallet,
    PowerPassBatchTransferred,
    PowerPassBatchUnstakedViaWallet,
    PowerPassClaimRequestedViaWallet,
    PowerPassRewardClaimedViaWallet,
    PowerPassStakedViaWallet,
    PowerPassUnstakedViaWallet
} from "./libraries/Events.sol";

contract ShareXWalletManager is IShareXWalletManager, Initializable, AccessControl {
    using SafeERC20 for IERC20;

    mapping(uint256 userId => mapping(uint256 walletId => address walletAddr)) private _wallets;
    uint256 private _walletIndex;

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
    event PowerPassMinted(address indexed to, uint256 indexed tokenId, address powerPassContract);
    event PowerPassTransferred(
        address indexed from, address indexed to, uint256 indexed tokenId, address powerPassContract
    );
    event PowerPassBurned(uint256 indexed tokenId, address powerPassContract);

    modifier validUserId(uint256 userId) {
        if (userId == 0) revert ShareXWalletInvalidUserId(userId);
        _;
    }

    modifier validWalletId(uint256 walletId) {
        if (walletId == 0) revert ShareXWalletInvalidWalletId(walletId);
        _;
    }

    modifier onlyAdmin() {
        if (!hasRole(DEFAULT_ADMIN_ROLE, msg.sender)) {
            revert ShareXWalletNoRoleToCreateWallet(msg.sender);
        }
        _;
    }

    constructor(address admin) payable {
        if (admin == address(0)) {
            revert ShareXWalletInvalidAdminAddress();
        }
        _disableInitializers();
    }

    function initialize(address admin) external override initializer {
        if (admin == address(0)) {
            revert ShareXWalletInvalidAdminAddress();
        }
        _grantRole(DEFAULT_ADMIN_ROLE, admin);
    }

    // This function allows the contract to receive ETH
    // solhint-disable-next-line no-empty-blocks
    function fund() external payable override {}

    function batchTransfer(
        uint256 userId,
        uint256 walletId,
        address[] calldata tokens,
        address[] calldata recipients,
        uint256[] calldata amounts
    ) external override validUserId(userId) validWalletId(walletId) onlyAdmin {
        address walletAddr = _getWalletAddr(userId, walletId);
        IShareXWallet shareXWallet = IShareXWallet(payable(walletAddr));

        shareXWallet.batchTransfer(tokens, recipients, amounts);
    }

    function mintPowerPass(
        uint256 userId,
        uint256 walletId,
        address powerPassContract,
        address to,
        string calldata tokenURI
    )
        external
        override
        validUserId(userId)
        validWalletId(walletId)
        onlyAdmin
        returns (uint256 tokenId)
    {
        address walletAddr = _getWalletAddr(userId, walletId);
        IShareXWallet shareXWallet = IShareXWallet(payable(walletAddr));

        tokenId = shareXWallet.mintPowerPass(powerPassContract, to, tokenURI);
        emit PowerPassMinted(to, tokenId, powerPassContract);
    }

    function transferPowerPass(
        uint256 userId,
        uint256 walletId,
        address powerPassContract,
        address from,
        address to,
        uint256 tokenId
    ) external override validUserId(userId) validWalletId(walletId) onlyAdmin {
        address walletAddr = _getWalletAddr(userId, walletId);
        IShareXWallet shareXWallet = IShareXWallet(payable(walletAddr));

        shareXWallet.transferPowerPass(powerPassContract, from, to, tokenId);
        emit PowerPassTransferred(from, to, tokenId, powerPassContract);
    }

    function burnPowerPass(
        uint256 userId,
        uint256 walletId,
        address powerPassContract,
        uint256 tokenId
    ) external override validUserId(userId) validWalletId(walletId) onlyAdmin {
        address walletAddr = _getWalletAddr(userId, walletId);
        IShareXWallet shareXWallet = IShareXWallet(payable(walletAddr));

        shareXWallet.burnPowerPass(powerPassContract, tokenId);
        emit PowerPassBurned(tokenId, powerPassContract);
    }

    function approvePowerPass(
        uint256 userId,
        uint256 walletId,
        address powerPassContract,
        address to,
        uint256 tokenId
    ) external override validUserId(userId) validWalletId(walletId) onlyAdmin {
        address walletAddr = _getWalletAddr(userId, walletId);
        IShareXWallet shareXWallet = IShareXWallet(payable(walletAddr));

        shareXWallet.approvePowerPass(powerPassContract, to, tokenId);
        emit PowerPassApprovalSet(powerPassContract, walletAddr, to, tokenId);
    }

    function setApprovalForAllPowerPass(
        uint256 userId,
        uint256 walletId,
        address powerPassContract,
        address operator,
        bool approved
    ) external override validUserId(userId) validWalletId(walletId) onlyAdmin {
        address walletAddr = _getWalletAddr(userId, walletId);
        IShareXWallet shareXWallet = IShareXWallet(payable(walletAddr));

        shareXWallet.setApprovalForAllPowerPass(powerPassContract, operator, approved);
        emit PowerPassApprovalForAllSet(powerPassContract, walletAddr, operator, approved);
    }

    function batchApprovePowerPass(
        uint256 userId,
        uint256 walletId,
        address powerPassContract,
        uint256[] calldata tokenIds,
        address[] calldata operators
    ) external override validUserId(userId) validWalletId(walletId) onlyAdmin {
        uint256 length = tokenIds.length;
        if (length != operators.length) {
            revert ShareXWalletInvalidArrayLength();
        }

        address walletAddr = _getWalletAddr(userId, walletId);
        IShareXWallet shareXWallet = IShareXWallet(payable(walletAddr));

        address[] memory owners = new address[](length);
        unchecked {
            for (uint256 i = 0; i < length; ++i) {
                try shareXWallet.approvePowerPass(powerPassContract, operators[i], tokenIds[i]) {
                    owners[i] = walletAddr;
                } catch {
                    revert ShareXWalletPowerPassBatchOperationFailed(i, "Approval failed");
                }
            }
        }

        emit PowerPassBatchApproved(powerPassContract, owners, tokenIds, address(this));
    }

    function approveAndTransferPowerPass(
        uint256 fromUserId,
        uint256 fromWalletId,
        address powerPassContract,
        address to,
        uint256 tokenId
    ) external override validUserId(fromUserId) validWalletId(fromWalletId) onlyAdmin {
        address walletAddr = _getWalletAddr(fromUserId, fromWalletId);
        IShareXWallet shareXWallet = IShareXWallet(payable(walletAddr));

        shareXWallet.approvePowerPass(powerPassContract, walletAddr, tokenId);
        shareXWallet.transferPowerPass(powerPassContract, walletAddr, to, tokenId);

        emit PowerPassApprovalSet(powerPassContract, walletAddr, walletAddr, tokenId);
        emit PowerPassTransferred(walletAddr, to, tokenId, powerPassContract);
    }

    function batchTransferPowerPass(
        uint256 userId,
        uint256 walletId,
        address powerPassContract,
        address[] calldata from,
        address[] calldata to,
        uint256[] calldata tokenIds
    ) external override validUserId(userId) validWalletId(walletId) onlyAdmin {
        uint256 length = from.length;
        if (length != to.length || length != tokenIds.length) {
            revert ShareXWalletInvalidArrayLength();
        }

        address walletAddr = _getWalletAddr(userId, walletId);
        IShareXWallet shareXWallet = IShareXWallet(payable(walletAddr));

        unchecked {
            for (uint256 i = 0; i < length; ++i) {
                try shareXWallet.transferPowerPass(powerPassContract, from[i], to[i], tokenIds[i]) {
                // Transfer successful
                }
                catch {
                    revert ShareXWalletPowerPassBatchOperationFailed(i, "Transfer failed");
                }
            }
        }

        emit PowerPassBatchTransferred(powerPassContract, from, to, tokenIds);
    }

    function getPowerPassBalance(uint256 userId, uint256 walletId, address powerPassContract)
        external
        view
        override
        validUserId(userId)
        validWalletId(walletId)
        returns (uint256 balance)
    {
        address walletAddr = _getWalletAddr(userId, walletId);
        IShareXWallet shareXWallet = IShareXWallet(payable(walletAddr));
        return shareXWallet.getPowerPassBalance(powerPassContract);
    }

    function getPowerPassApproved(
        uint256 userId,
        uint256 walletId,
        address powerPassContract,
        uint256 tokenId
    )
        external
        view
        override
        validUserId(userId)
        validWalletId(walletId)
        returns (address approved)
    {
        address walletAddr = _getWalletAddr(userId, walletId);
        IShareXWallet shareXWallet = IShareXWallet(payable(walletAddr));
        return shareXWallet.getPowerPassApproved(powerPassContract, tokenId);
    }

    function isApprovedForAllPowerPass(
        uint256 userId,
        uint256 walletId,
        address powerPassContract,
        address operator
    ) external view override validUserId(userId) validWalletId(walletId) returns (bool approved) {
        address walletAddr = _getWalletAddr(userId, walletId);
        return IERC721(powerPassContract).isApprovedForAll(walletAddr, operator);
    }

    function createWallet(uint256 userId)
        public
        override
        validUserId(userId)
        onlyAdmin
        returns (uint256 walletId, address walletAddr)
    {
        ShareXWallet shareXWallet = new ShareXWallet();
        walletAddr = address(shareXWallet);

        unchecked {
            _walletIndex++;
        }

        _wallets[userId][_walletIndex] = walletAddr;
        walletId = _walletIndex;

        emit WalletCreated(userId, _walletIndex, walletAddr);
    }

    function deposit(uint256 userId, uint256 walletId, address token, uint256 amount)
        public
        payable
        override
        validUserId(userId)
        validWalletId(walletId)
        onlyAdmin
    {
        address walletAddr = _getWalletAddr(userId, walletId);
        IShareXWallet shareXWallet = IShareXWallet(payable(walletAddr));

        if (token != address(0)) {
            // Manager transfers tokens directly to wallet (manager has approval)
            IERC20(token).safeTransferFrom(msg.sender, walletAddr, amount);
        } else {
            IShareXWallet.Call[] memory calls = new IShareXWallet.Call[](0);
            shareXWallet.aggregate{value: amount}(calls);
        }

        emit TokensDeposited(walletAddr, amount, token);
    }

    function withdraw(
        uint256 userId,
        uint256 walletId,
        address payable to,
        address token,
        uint256 amount
    ) public override validUserId(userId) validWalletId(walletId) onlyAdmin {
        address walletAddr = _getWalletAddr(userId, walletId);
        IShareXWallet shareXWallet = IShareXWallet(payable(walletAddr));

        if (token != address(0)) {
            shareXWallet.withdrawToken(token, to, amount);
        } else {
            shareXWallet.withdraw(to, amount);
        }

        emit TokensWithdrawn(walletAddr, to, amount, token);
    }

    function transfer(
        uint256 fromUserId,
        uint256 fromWalletId,
        uint256 toUserId,
        uint256 toWalletId,
        address token,
        uint256 amount
    )
        public
        override
        validUserId(fromUserId)
        validUserId(toUserId)
        validWalletId(fromWalletId)
        validWalletId(toWalletId)
        onlyAdmin
    {
        address fromWalletAddr = _getWalletAddr(fromUserId, fromWalletId);
        address toWalletAddr = _getWalletAddr(toUserId, toWalletId);

        IShareXWallet fromWallet = IShareXWallet(payable(fromWalletAddr));

        if (token != address(0)) {
            fromWallet.withdrawToken(token, toWalletAddr, amount);
        } else {
            fromWallet.withdraw(payable(toWalletAddr), amount);
        }

        emit TokensTransferred(fromWalletAddr, toWalletAddr, amount, token);
    }

    function getNativeTokenBalance(uint256 userId, uint256 walletId)
        public
        view
        override
        validUserId(userId)
        validWalletId(walletId)
        returns (uint256 nativeBalance)
    {
        address walletAddr = _wallets[userId][walletId];
        if (walletAddr == address(0)) revert ShareXWalletWalletNotFound();
        return walletAddr.balance;
    }

    function getTokenBalance(uint256 userId, uint256 walletId, address token)
        public
        view
        override
        validUserId(userId)
        validWalletId(walletId)
        returns (uint256 tokenBalance)
    {
        address walletAddr = _wallets[userId][walletId];
        if (walletAddr == address(0)) revert ShareXWalletWalletNotFound();
        return IERC20(token).balanceOf(walletAddr);
    }

    function getWalletAddr(uint256 userId, uint256 walletId)
        public
        view
        override
        validUserId(userId)
        validWalletId(walletId)
        returns (address)
    {
        address walletAddr = _wallets[userId][walletId];
        if (walletAddr == address(0)) revert ShareXWalletWalletNotFound();
        return walletAddr;
    }

    function getWalletIndex() public view override returns (uint256) {
        return _walletIndex;
    }

    function _getWalletAddr(uint256 userId, uint256 walletId) private view returns (address) {
        address walletAddr = _wallets[userId][walletId];
        if (walletAddr == address(0)) revert ShareXWalletWalletNotFound();
        return walletAddr;
    }

    // ============ PowerPass Staking Functions ============

    function stakePowerPass(
        uint256 userId,
        uint256 walletId,
        address stakingContract,
        uint256 tokenId
    ) external override validUserId(userId) validWalletId(walletId) onlyAdmin {
        address walletAddr = _getWalletAddr(userId, walletId);
        IShareXWallet shareXWallet = IShareXWallet(payable(walletAddr));

        shareXWallet.stakePowerPass(stakingContract, tokenId);
        emit PowerPassStakedViaWallet(stakingContract, walletAddr, tokenId, block.timestamp);
    }

    function stakePowerPassBatch(
        uint256 userId,
        uint256 walletId,
        address stakingContract,
        uint256[] calldata tokenIds
    ) external override validUserId(userId) validWalletId(walletId) onlyAdmin {
        address walletAddr = _getWalletAddr(userId, walletId);
        IShareXWallet shareXWallet = IShareXWallet(payable(walletAddr));

        shareXWallet.stakePowerPassBatch(stakingContract, tokenIds);
        emit PowerPassBatchStakedViaWallet(stakingContract, walletAddr, tokenIds, block.timestamp);
    }

    function unstakePowerPass(
        uint256 userId,
        uint256 walletId,
        address stakingContract,
        uint256 tokenId
    ) external override validUserId(userId) validWalletId(walletId) onlyAdmin {
        address walletAddr = _getWalletAddr(userId, walletId);
        IShareXWallet shareXWallet = IShareXWallet(payable(walletAddr));

        shareXWallet.unstakePowerPass(stakingContract, tokenId);
        emit PowerPassUnstakedViaWallet(stakingContract, walletAddr, tokenId, block.timestamp);
    }

    function unstakePowerPassBatch(
        uint256 userId,
        uint256 walletId,
        address stakingContract,
        uint256[] calldata tokenIds
    ) external override validUserId(userId) validWalletId(walletId) onlyAdmin {
        address walletAddr = _getWalletAddr(userId, walletId);
        IShareXWallet shareXWallet = IShareXWallet(payable(walletAddr));

        shareXWallet.unstakePowerPassBatch(stakingContract, tokenIds);
        emit PowerPassBatchUnstakedViaWallet(stakingContract, walletAddr, tokenIds, block.timestamp);
    }

    function requestPowerPassClaim(
        uint256 userId,
        uint256 walletId,
        address stakingContract,
        uint256 amount
    )
        external
        override
        validUserId(userId)
        validWalletId(walletId)
        onlyAdmin
        returns (uint256 requestId)
    {
        address walletAddr = _getWalletAddr(userId, walletId);
        IShareXWallet shareXWallet = IShareXWallet(payable(walletAddr));

        requestId = shareXWallet.requestPowerPassClaim(stakingContract, amount);
        emit PowerPassClaimRequestedViaWallet(
            stakingContract, walletAddr, requestId, amount, block.timestamp
        );
    }

    function claimPowerPassReward(
        uint256 userId,
        uint256 walletId,
        address stakingContract,
        uint256 requestId
    ) external override validUserId(userId) validWalletId(walletId) onlyAdmin {
        address walletAddr = _getWalletAddr(userId, walletId);
        IShareXWallet shareXWallet = IShareXWallet(payable(walletAddr));

        shareXWallet.claimPowerPassReward(stakingContract, requestId);
        emit PowerPassRewardClaimedViaWallet(
            stakingContract, walletAddr, requestId, block.timestamp
        );
    }

    function claimAllApprovedPowerPassRewards(
        uint256 userId,
        uint256 walletId,
        address stakingContract
    ) external override validUserId(userId) validWalletId(walletId) onlyAdmin {
        address walletAddr = _getWalletAddr(userId, walletId);
        IShareXWallet shareXWallet = IShareXWallet(payable(walletAddr));

        shareXWallet.claimAllApprovedPowerPassRewards(stakingContract);
        emit PowerPassAllRewardsClaimedViaWallet(stakingContract, walletAddr, block.timestamp);
    }
}
