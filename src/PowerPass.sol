// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {
    AccessControlUpgradeable
} from "@openzeppelin/contracts-upgradeable/access/AccessControlUpgradeable.sol";

import {Initializable} from "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import {
    ERC721Upgradeable
} from "@openzeppelin/contracts-upgradeable/token/ERC721/ERC721Upgradeable.sol";
import {
    ERC721URIStorageUpgradeable
} from "@openzeppelin/contracts-upgradeable/token/ERC721/extensions/ERC721URIStorageUpgradeable.sol";
import {
    ReentrancyGuardUpgradeable
} from "@openzeppelin/contracts-upgradeable/utils/ReentrancyGuardUpgradeable.sol";

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {IERC165} from "@openzeppelin/contracts/utils/introspection/IERC165.sol";

import {IPowerPass} from "./interfaces/IPowerPass.sol";

import {
    PowerPassCustodialWhitelistInfo,
    PowerPassRoundConfig,
    PowerPassWhitelistInfo
} from "./libraries/DataTypes.sol";
import {
    PowerPassCustodialExceedsAllocation,
    PowerPassCustodialNotWhitelisted,
    PowerPassDiscountCodeAlreadyExists,
    PowerPassDiscountCodeInvalid,
    PowerPassExceedsAllocation,
    PowerPassInvalidAmount,
    PowerPassInvalidArrayLength,
    PowerPassInvalidDiscountAmount,
    PowerPassInvalidSalesConfig,
    PowerPassMaxSupplyExceeded,
    PowerPassNativePaymentNotSupported,
    PowerPassNoActiveRound,
    PowerPassNoActiveSalesRound,
    PowerPassNotOwnerOrApproved,
    PowerPassPaymentTokenNotSet,
    PowerPassRoundLimitExceeded,
    PowerPassTokenNotFound,
    PowerPassWithdrawFailed,
    PowerPassZeroAddress
} from "./libraries/Errors.sol";
import {
    PowerPassBaseURIUpdated,
    PowerPassBatchMinted,
    PowerPassBatchWhitelistSet,
    PowerPassBurned,
    PowerPassCustodialWhitelistsSet,
    PowerPassDiscountCodeDiscountUpdated,
    PowerPassDiscountCodeUsed,
    PowerPassDiscountCodesAdded,
    PowerPassDiscountCodesRemoved,
    PowerPassFundsWithdrawn,
    PowerPassInitialized,
    PowerPassNewRoundStarted,
    PowerPassNovaDiscountsSet
} from "./libraries/Events.sol";

/**
 * @title PowerPass - ShareX Ecosystem Premium Access NFT
 * @author ShareX Team
 * @dev Upgradeable ERC721 contract with time-based whitelist sales rounds
 *
 * PowerPass implements sophisticated whitelist-based sales with two rounds:
 * - Priority Round: Exclusive access for MAGNA/NOVA stakers
 * - General Round: Access for all ShareX Keys stakers
 *
 * Features:
 * - Gas-optimized struct packing and unchecked arithmetic
 * - Snapshot-based whitelist eligibility tied to ShareXKeysStaking
 * - Admin-configurable sales rounds and pricing
 * - Upgradeable proxy pattern for future enhancements
 * - Comprehensive validation and error handling
 */
contract PowerPass is
    Initializable,
    ERC721Upgradeable,
    ERC721URIStorageUpgradeable,
    AccessControlUpgradeable,
    ReentrancyGuardUpgradeable,
    IPowerPass
{
    using SafeERC20 for IERC20;

    /// @dev Maximum supply of PowerPass NFTs
    uint256 public constant MAX_SUPPLY = 5000;
    /// @dev Basis points denominator for discount calculations
    uint16 private constant BPS_DENOMINATOR = 10_000;
    /// @dev Nova discount expressed in basis points (80%)
    uint16 private constant NOVA_DISCOUNT_BPS = 8_000;
    /// @dev Maximum number of discounted NFTs per address for Nova holders
    uint64 private constant MAX_NOVA_DISCOUNT_PER_ADDRESS = 10;

    // ============ State Variables ============

    /// @dev ERC20 payment token (e.g., USDT on BSC)
    IERC20 private _paymentToken;

    /// @dev Optional direct mint role for operational tooling
    bytes32 public constant MINTER_ROLE = keccak256("MINTER_ROLE");

    /// @dev Current active round ID (starts from 1, 0 = no round started)
    uint64 private _currentRoundId;

    /// @dev Round configurations: roundId => RoundConfig
    mapping(uint64 roundId => PowerPassRoundConfig config) private _roundConfigs;

    /// @dev Round whitelists: roundId => user => WhitelistInfo
    mapping(uint64 roundId => mapping(address user => PowerPassWhitelistInfo whitelist)) private
        _roundWhitelists;

    /// @dev Custodial whitelist allocations for ShareX wallet flow (independent of rounds)
    mapping(address account => PowerPassCustodialWhitelistInfo whitelist) private
        _custodialWhitelists;

    /// @dev Base URI for token metadata
    string private _baseTokenURI;

    /// @dev Active discount code hashes
    mapping(bytes32 codeHash => bool isActive) private _discountCodes;

    /// @dev Current token supply
    uint256 private _totalSupply;

    /// @dev Current token ID counter
    uint256 private _currentTokenId;

    /// @dev Web3 channel minted count (via public mint function)
    uint256 private _web3MintedCount;

    /// @dev Custodial/Web2 channel minted count (via MINTER_ROLE)
    uint256 private _custodialMintedCount;

    /// @dev Discount code usage count: codeHash => number of NFTs minted using this code
    mapping(bytes32 codeHash => uint256 usageCount) private _discountCodeUsageCount;

    /// @dev Storage gap for upgrade safety
    uint256[30] private __gap;

    /// @notice Modifier to validate non-zero addresses
    modifier validAddress(address addr) {
        if (addr == address(0)) revert PowerPassZeroAddress();
        _;
    }

    /// @notice Modifier to validate non-zero amounts
    modifier validAmount(uint256 amount) {
        if (amount == 0) revert PowerPassInvalidAmount();
        _;
    }

    /**
     * @notice Initialize the PowerPass contract
     * @dev Replaces constructor for upgradeable pattern
     * @param _admin Address to grant admin role to
     * @param baseURI_ Base URI for token metadata
     */
    function initialize(address _admin, string calldata baseURI_)
        external
        initializer
        validAddress(_admin)
    {
        __ERC721_init("PowerPass", "POWERPASS");
        __ERC721URIStorage_init();
        __AccessControl_init();
        __ReentrancyGuard_init();

        _grantRole(DEFAULT_ADMIN_ROLE, _admin);
        _baseTokenURI = baseURI_;

        emit PowerPassInitialized(_admin, address(0), baseURI_, block.timestamp);
    }

    /**
     * @notice Initialize with admin, baseURI and payment token
     * @param _admin Address to grant admin role to
     * @param baseURI_ Base URI for token metadata
     * @param paymentToken_ ERC20 token used for payments (e.g., USDT)
     */
    function initializeWithToken(address _admin, string calldata baseURI_, address paymentToken_)
        external
        initializer
        validAddress(_admin)
        validAddress(paymentToken_)
    {
        __ERC721_init("PowerPass", "POWERPASS");
        __ERC721URIStorage_init();
        __AccessControl_init();
        __ReentrancyGuard_init();

        _grantRole(DEFAULT_ADMIN_ROLE, _admin);
        _baseTokenURI = baseURI_;
        _paymentToken = IERC20(paymentToken_);

        emit PowerPassInitialized(_admin, address(0), baseURI_, block.timestamp);
    }

    /**
     * @inheritdoc IPowerPass
     */
    function startNewRound(SalesConfig calldata config, uint256 supplyLimit)
        external
        override
        onlyRole(DEFAULT_ADMIN_ROLE)
    {
        // Validate sales configuration
        // Reason: Short-circuit evaluation - place cheap checks first
        if (config.standardPrice == 0) revert PowerPassInvalidSalesConfig();
        if (config.discountCodeDiscount > config.standardPrice) {
            revert PowerPassInvalidSalesConfig();
        }
        if (
            config.priorityStartTime >= config.priorityEndTime
                || config.priorityEndTime > config.generalStartTime
                || config.generalStartTime >= config.generalEndTime
                || config.priorityStartTime < block.timestamp
        ) {
            revert PowerPassInvalidSalesConfig();
        }

        // Increment round ID (starts from 1)
        uint64 roundId;
        unchecked {
            roundId = ++_currentRoundId;
        }

        // Store round configuration with gas-optimized packing
        _roundConfigs[roundId] = PowerPassRoundConfig({
            priorityStartTime: config.priorityStartTime,
            priorityEndTime: config.priorityEndTime,
            generalStartTime: config.generalStartTime,
            generalEndTime: config.generalEndTime,
            standardPrice: config.standardPrice,
            discountCodeDiscount: config.discountCodeDiscount,
            roundSupplyLimit: uint128(supplyLimit),
            roundMintedCount: 0
        });

        emit PowerPassNewRoundStarted(
            roundId,
            config.priorityStartTime,
            config.priorityEndTime,
            config.generalStartTime,
            config.generalEndTime,
            config.standardPrice,
            config.discountCodeDiscount,
            uint128(supplyLimit),
            block.timestamp
        );
    }

    /**
     * @inheritdoc IPowerPass
     */
    // takeSnapshot removed: whitelist is provided off-chain; no unlock step

    /**
     * @inheritdoc IPowerPass
     */
    function setPaymentToken(address token) external override onlyRole(DEFAULT_ADMIN_ROLE) {
        if (token == address(0)) revert PowerPassZeroAddress();
        _paymentToken = IERC20(token);
    }

    /**
     * @notice Set discount code discount amount for current round
     * @dev Updates discountCodeDiscount in current round config
     * @param discountAmount New discount amount per NFT
     */
    function setDiscountCodeDiscount(uint256 discountAmount)
        external
        override
        onlyRole(DEFAULT_ADMIN_ROLE)
    {
        uint64 roundId = _currentRoundId;
        if (roundId == 0) revert PowerPassNoActiveRound();

        PowerPassRoundConfig storage roundConfig = _roundConfigs[roundId];
        if (discountAmount > roundConfig.standardPrice) {
            revert PowerPassInvalidDiscountAmount();
        }
        roundConfig.discountCodeDiscount = uint128(discountAmount);
        emit PowerPassDiscountCodeDiscountUpdated(discountAmount, block.timestamp);
    }

    /**
     * @inheritdoc IPowerPass
     */
    function addDiscountCodes(bytes32[] calldata codeHashes)
        external
        override
        onlyRole(DEFAULT_ADMIN_ROLE)
    {
        uint256 length = codeHashes.length;
        if (length == 0) revert PowerPassInvalidArrayLength();

        unchecked {
            for (uint256 i = 0; i < length; ++i) {
                bytes32 codeHash = codeHashes[i];
                if (codeHash == bytes32(0)) revert PowerPassDiscountCodeInvalid();
                if (_discountCodes[codeHash]) revert PowerPassDiscountCodeAlreadyExists(codeHash);
                _discountCodes[codeHash] = true;
            }
        }

        emit PowerPassDiscountCodesAdded(codeHashes, block.timestamp);
    }

    /**
     * @inheritdoc IPowerPass
     */
    function removeDiscountCodes(bytes32[] calldata codeHashes)
        external
        override
        onlyRole(DEFAULT_ADMIN_ROLE)
    {
        uint256 length = codeHashes.length;
        if (length == 0) revert PowerPassInvalidArrayLength();

        unchecked {
            for (uint256 i = 0; i < length; ++i) {
                bytes32 codeHash = codeHashes[i];
                if (!_discountCodes[codeHash]) revert PowerPassDiscountCodeInvalid();
                delete _discountCodes[codeHash];
            }
        }

        emit PowerPassDiscountCodesRemoved(codeHashes, block.timestamp);
    }

    /**
     * @inheritdoc IPowerPass
     */
    function isDiscountCodeValid(bytes32 codeHash) external view override returns (bool) {
        return _discountCodes[codeHash];
    }

    /**
     * @inheritdoc IPowerPass
     */
    function getDiscountCodeUsageCount(bytes32 codeHash) external view override returns (uint256) {
        return _discountCodeUsageCount[codeHash];
    }

    // takeSnapshotWithAccounts removed: whitelist is provided off-chain via batchSetWhitelists

    /**
     * @inheritdoc IPowerPass
     */
    function mint(uint256 amount, string calldata discountCode)
        external
        payable
        override
        nonReentrant
        validAmount(amount)
    {
        // Reason: Short-circuit - cheap checks first
        if (msg.value != 0) revert PowerPassNativePaymentNotSupported();
        if (address(_paymentToken) == address(0)) revert PowerPassPaymentTokenNotSet();

        // Cache round ID to avoid repeated storage reads
        uint64 roundId = _currentRoundId;
        if (roundId == 0) revert PowerPassNoActiveRound();

        // Cache round config in memory for gas efficiency
        PowerPassRoundConfig storage roundConfig = _roundConfigs[roundId];

        (bool isPriorityActive, bool isGeneralActive) = _checkRoundActive(roundConfig);
        if (!isPriorityActive && !isGeneralActive) {
            revert PowerPassNoActiveSalesRound();
        }

        // Check round supply limit before proceeding
        {
            uint256 roundLimit = roundConfig.roundSupplyLimit;
            uint256 roundMinted = roundConfig.roundMintedCount;
            if (roundLimit != 0 && roundMinted + amount > roundLimit) {
                revert PowerPassRoundLimitExceeded(amount, roundLimit - roundMinted);
            }
        }

        // Validate and update user allocation from current round's whitelist
        uint256 novaEligible = _validateAndUpdateAllocation(
            _roundWhitelists[roundId][msg.sender], amount, isPriorityActive
        );

        // Calculate total price with discounts
        uint256 totalPrice = _calculateTotalPrice(roundConfig, amount, novaEligible, discountCode);

        // Check and update global supply
        {
            uint256 newSupply = _totalSupply + amount;
            if (newSupply > MAX_SUPPLY) {
                revert PowerPassMaxSupplyExceeded();
            }
            _totalSupply = newSupply;
        }

        // Update round minted count
        unchecked {
            roundConfig.roundMintedCount += uint128(amount);
        }
        _web3MintedCount += amount;

        // Pull USDT (or configured ERC20) from buyer
        _paymentToken.safeTransferFrom(msg.sender, address(this), totalPrice);
        _mintTokens(amount);

        emit PowerPassBatchMinted(msg.sender, amount, totalPrice, isPriorityActive, block.timestamp);
    }

    /**
     * @dev Calculate total price with Nova and discount code discounts
     * @param roundConfig Round configuration containing prices
     * @param amount Total amount to mint
     * @param novaEligible Amount eligible for Nova discount
     * @param discountCode Discount code string
     * @return totalPrice Final price after discounts
     */
    function _calculateTotalPrice(
        PowerPassRoundConfig storage roundConfig,
        uint256 amount,
        uint256 novaEligible,
        string calldata discountCode
    ) private returns (uint256 totalPrice) {
        uint256 standardPrice = roundConfig.standardPrice;
        totalPrice = amount * standardPrice;

        // Apply Nova discount if eligible
        if (novaEligible != 0) {
            uint256 novaDiscountPerToken =
                standardPrice - _calculateNovaDiscountPrice(standardPrice);
            totalPrice -= novaEligible * novaDiscountPerToken;
        }

        // Apply discount code if provided and valid
        uint256 discountCodeDiscount = roundConfig.discountCodeDiscount;
        if (discountCodeDiscount != 0 && bytes(discountCode).length != 0) {
            bytes32 codeHash = keccak256(bytes(discountCode));
            if (!_discountCodes[codeHash]) revert PowerPassDiscountCodeInvalid();

            uint256 standardQuantity = amount - novaEligible;
            if (standardQuantity != 0) {
                totalPrice -= discountCodeDiscount * standardQuantity;

                // Track discount code usage (only for non-Nova quantity)
                uint256 newUsageCount;
                unchecked {
                    newUsageCount = _discountCodeUsageCount[codeHash] + standardQuantity;
                }
                _discountCodeUsageCount[codeHash] = newUsageCount;

                emit PowerPassDiscountCodeUsed(
                    codeHash, msg.sender, standardQuantity, newUsageCount
                );
            }
        }
    }

    /**
     * @inheritdoc IPowerPass
     */
    function batchSetWhitelists(
        address[] calldata accounts,
        uint256[] calldata priorityAmounts,
        uint256[] calldata generalAmounts
    ) external override onlyRole(DEFAULT_ADMIN_ROLE) {
        // Cache round ID - avoids repeated storage reads
        uint64 roundId = _currentRoundId;
        if (roundId == 0) revert PowerPassNoActiveRound();

        uint256 length = accounts.length;
        if (length != priorityAmounts.length || length != generalAmounts.length) {
            revert PowerPassInvalidArrayLength();
        }

        // Prepare arrays of effective values we actually applied (after clamping)
        uint256[] memory effectivePriority = new uint256[](length);
        uint256[] memory effectiveGeneral = new uint256[](length);

        // Gas-optimized batch setting with unchecked arithmetic
        unchecked {
            for (uint256 i = 0; i < length; ++i) {
                address account = accounts[i];
                if (account == address(0)) revert PowerPassZeroAddress();

                // Write to current round's whitelist
                PowerPassWhitelistInfo storage current = _roundWhitelists[roundId][account];

                uint64 currentPriorityMinted = current.priorityMinted;
                uint64 currentGeneralMinted = current.generalMinted;

                uint64 newPrio = uint64(priorityAmounts[i]);
                uint64 newGen = uint64(generalAmounts[i]);

                // Clamp so allocations are never below already minted amounts
                if (newPrio < currentPriorityMinted) newPrio = currentPriorityMinted;

                uint256 mintedTotal = uint256(currentPriorityMinted) + uint256(currentGeneralMinted);
                uint256 minGeneral = mintedTotal;
                if (minGeneral < newPrio) {
                    minGeneral = newPrio;
                }
                if (newGen < minGeneral) newGen = uint64(minGeneral);

                current.priorityAllocation = newPrio;
                current.generalAllocation = newGen;
                if (current.novaDiscountAllocation > newGen) {
                    current.novaDiscountAllocation = uint64(newGen);
                    if (current.novaDiscountMinted > current.novaDiscountAllocation) {
                        current.novaDiscountMinted = current.novaDiscountAllocation;
                    }
                }
                // Preserve existing minted counters

                effectivePriority[i] = newPrio;
                effectiveGeneral[i] = newGen;
            }
        }

        emit PowerPassBatchWhitelistSet(
            roundId, accounts, effectivePriority, effectiveGeneral, block.timestamp
        );
    }

    /**
     * @inheritdoc IPowerPass
     */
    function batchSetNovaDiscounts(
        address[] calldata accounts,
        uint256[] calldata discountAllocations
    ) external override onlyRole(DEFAULT_ADMIN_ROLE) {
        // Cache round ID - avoids repeated storage reads
        uint64 roundId = _currentRoundId;
        if (roundId == 0) revert PowerPassNoActiveRound();

        uint256 length = accounts.length;
        if (length != discountAllocations.length) {
            revert PowerPassInvalidArrayLength();
        }

        uint256[] memory effectiveDiscounts = new uint256[](length);

        unchecked {
            for (uint256 i = 0; i < length; ++i) {
                address account = accounts[i];
                if (account == address(0)) revert PowerPassZeroAddress();

                // Write to current round's whitelist
                PowerPassWhitelistInfo storage current = _roundWhitelists[roundId][account];

                uint64 newDiscount = uint64(discountAllocations[i]);
                if (newDiscount > MAX_NOVA_DISCOUNT_PER_ADDRESS) {
                    newDiscount = MAX_NOVA_DISCOUNT_PER_ADDRESS;
                }
                if (newDiscount > current.generalAllocation) {
                    newDiscount = uint64(current.generalAllocation);
                }
                if (newDiscount < current.novaDiscountMinted) {
                    newDiscount = current.novaDiscountMinted;
                }

                current.novaDiscountAllocation = newDiscount;
                effectiveDiscounts[i] = newDiscount;
            }
        }

        emit PowerPassNovaDiscountsSet(roundId, accounts, effectiveDiscounts, block.timestamp);
    }

    /**
     * @inheritdoc IPowerPass
     */
    function batchSetCustodialWhitelists(
        address[] calldata accounts,
        uint256[] calldata allocations
    ) external override onlyRole(DEFAULT_ADMIN_ROLE) {
        uint256 length = accounts.length;
        if (length != allocations.length) {
            revert PowerPassInvalidArrayLength();
        }

        uint256[] memory effectiveAllocations = new uint256[](length);

        unchecked {
            for (uint256 i = 0; i < length; ++i) {
                address account = accounts[i];
                if (account == address(0)) revert PowerPassZeroAddress();

                PowerPassCustodialWhitelistInfo storage current = _custodialWhitelists[account];
                uint64 newAllocation = uint64(allocations[i]);
                if (newAllocation < current.minted) {
                    newAllocation = current.minted;
                }
                current.allocation = newAllocation;
                effectiveAllocations[i] = newAllocation;
            }
        }

        emit PowerPassCustodialWhitelistsSet(accounts, effectiveAllocations, block.timestamp);
    }

    /**
     * @inheritdoc IPowerPass
     */
    function setBaseURI(string calldata baseURI) external override onlyRole(DEFAULT_ADMIN_ROLE) {
        _baseTokenURI = baseURI;
        emit PowerPassBaseURIUpdated(baseURI, block.timestamp);
    }

    /**
     * @inheritdoc IPowerPass
     */
    function withdrawFunds() external override onlyRole(DEFAULT_ADMIN_ROLE) {
        if (address(_paymentToken) == address(0)) revert PowerPassPaymentTokenNotSet();
        uint256 balance = _paymentToken.balanceOf(address(this));
        if (balance == 0) revert PowerPassWithdrawFailed();
        _paymentToken.safeTransfer(msg.sender, balance);
        emit PowerPassFundsWithdrawn(msg.sender, balance, block.timestamp);
    }
    /**
     * @inheritdoc IPowerPass
     */

    function paymentToken() external view override returns (address) {
        return address(_paymentToken);
    }

    /**
     * @notice Direct mint by operators with MINTER_ROLE
     */
    function mint(address to, string calldata tokenURI_)
        external
        onlyRole(MINTER_ROLE)
        returns (uint256 tokenId)
    {
        PowerPassCustodialWhitelistInfo storage whitelist = _custodialWhitelists[to];
        if (whitelist.allocation == 0 && whitelist.minted == 0) {
            revert PowerPassCustodialNotWhitelisted(to);
        }

        if (whitelist.minted >= whitelist.allocation) {
            revert PowerPassCustodialExceedsAllocation(to, 1, 0);
        }

        uint256 currentSupply = _totalSupply;
        if (currentSupply + 1 > MAX_SUPPLY) revert PowerPassMaxSupplyExceeded();
        tokenId = _currentTokenId;
        _mint(to, tokenId);
        _setTokenURI(tokenId, tokenURI_);
        _currentTokenId = tokenId + 1;
        _totalSupply = currentSupply + 1;
        _custodialMintedCount += 1;

        unchecked {
            whitelist.minted += 1;
        }
    }

    /**
     * @notice Direct mint by operators with MINTER_ROLE using automatic token URI formatting
     */
    function mint(address to) external onlyRole(MINTER_ROLE) returns (uint256 tokenId) {
        PowerPassCustodialWhitelistInfo storage whitelist = _custodialWhitelists[to];
        if (whitelist.allocation == 0 && whitelist.minted == 0) {
            revert PowerPassCustodialNotWhitelisted(to);
        }

        if (whitelist.minted >= whitelist.allocation) {
            revert PowerPassCustodialExceedsAllocation(to, 1, 0);
        }

        uint256 currentSupply = _totalSupply;
        if (currentSupply + 1 > MAX_SUPPLY) revert PowerPassMaxSupplyExceeded();
        tokenId = _currentTokenId;
        _mint(to, tokenId);
        _setTokenURI(tokenId, _formatTokenURI(tokenId));
        _currentTokenId = tokenId + 1;
        _totalSupply = currentSupply + 1;
        _custodialMintedCount += 1;

        unchecked {
            whitelist.minted += 1;
        }
    }
    /**
     * @notice Burn a token (legacy compatibility)
     * @param tokenId Token ID to burn
     */

    function burn(uint256 tokenId) external {
        address owner = _ownerOf(tokenId);
        if (owner == address(0)) {
            revert PowerPassTokenNotFound();
        }

        if (!_isAuthorized(owner, msg.sender, tokenId)) {
            revert PowerPassNotOwnerOrApproved();
        }

        unchecked {
            _totalSupply--;
        }
        _burn(tokenId);

        emit PowerPassBurned(tokenId);
    }

    /**
     * @notice Set token URI for a specific token (admin only)
     * @param tokenId Token ID to set URI for
     * @param newTokenURI New URI for the token
     */
    function setTokenURI(uint256 tokenId, string calldata newTokenURI)
        external
        onlyRole(DEFAULT_ADMIN_ROLE)
    {
        if (_ownerOf(tokenId) == address(0)) {
            revert PowerPassTokenNotFound();
        }
        _setTokenURI(tokenId, newTokenURI);
    }

    /**
     * @notice Set the next token ID counter (admin only)
     * @dev Use this to skip token ID 0 and start from 1, or resume from a specific ID
     * @param newTokenId The next token ID to be minted
     */
    function setCurrentTokenId(uint256 newTokenId) external onlyRole(DEFAULT_ADMIN_ROLE) {
        // Reason: Allow admin to adjust token ID counter, typically to start from 1 instead of 0
        // Must be >= current to avoid minting duplicate IDs
        if (newTokenId < _currentTokenId) {
            revert PowerPassInvalidAmount();
        }
        _currentTokenId = newTokenId;
    }

    /**
     * @notice Get the current token ID counter
     * @return The next token ID that will be minted
     */
    function currentTokenId() external view returns (uint256) {
        return _currentTokenId;
    }

    /**
     * @inheritdoc IPowerPass
     */
    function getMintStatus(address account)
        external
        view
        override
        returns (MintStatus memory status)
    {
        uint64 roundId = _currentRoundId;
        if (roundId == 0) {
            // No active round - return empty status
            return status;
        }

        PowerPassRoundConfig storage roundConfig = _roundConfigs[roundId];
        PowerPassWhitelistInfo storage whitelist = _roundWhitelists[roundId][account];

        (bool isPriorityActive, bool isGeneralActive) = _checkRoundActive(roundConfig);

        uint256 priorityRemaining = _priorityRemaining(whitelist);
        uint256 generalRemaining = _generalRemaining(whitelist);
        uint256 novaRemaining = _novaDiscountRemaining(whitelist);

        // Cache prices for return
        uint256 standardPrice = roundConfig.standardPrice;
        uint256 discountCodeDiscount = roundConfig.discountCodeDiscount;

        status = MintStatus({
            priorityRemaining: priorityRemaining,
            generalRemaining: generalRemaining,
            novaDiscountRemaining: novaRemaining,
            standardPrice: standardPrice,
            novaDiscountPrice: _calculateNovaDiscountPrice(standardPrice),
            discountCodeDiscount: discountCodeDiscount,
            isPriorityActive: isPriorityActive,
            isGeneralActive: isGeneralActive,
            hasNovaDiscount: novaRemaining > 0
        });
    }

    /**
     * @inheritdoc IPowerPass
     */
    function getWhitelistInfo(address account)
        external
        view
        override
        returns (WhitelistInfo memory info)
    {
        uint64 roundId = _currentRoundId;
        if (roundId == 0) {
            return info;
        }

        PowerPassWhitelistInfo storage whitelist = _roundWhitelists[roundId][account];
        info = WhitelistInfo({
            priorityAllocation: whitelist.priorityAllocation,
            generalAllocation: whitelist.generalAllocation,
            priorityMinted: whitelist.priorityMinted,
            generalMinted: whitelist.generalMinted,
            novaDiscountAllocation: whitelist.novaDiscountAllocation,
            novaDiscountMinted: whitelist.novaDiscountMinted
        });
    }

    /**
     * @inheritdoc IPowerPass
     */
    function getCustodialWhitelistInfo(address account)
        external
        view
        override
        returns (CustodialWhitelistInfo memory info)
    {
        PowerPassCustodialWhitelistInfo storage whitelist = _custodialWhitelists[account];
        info = CustodialWhitelistInfo({allocation: whitelist.allocation, minted: whitelist.minted});
    }

    /**
     * @inheritdoc IPowerPass
     */
    function getSalesConfig() external view override returns (SalesConfig memory config) {
        uint64 roundId = _currentRoundId;
        if (roundId == 0) {
            return config;
        }

        PowerPassRoundConfig storage roundConfig = _roundConfigs[roundId];
        config = SalesConfig({
            priorityStartTime: roundConfig.priorityStartTime,
            priorityEndTime: roundConfig.priorityEndTime,
            generalStartTime: roundConfig.generalStartTime,
            generalEndTime: roundConfig.generalEndTime,
            standardPrice: roundConfig.standardPrice,
            discountCodeDiscount: roundConfig.discountCodeDiscount
        });
    }

    /**
     * @inheritdoc IPowerPass
     */
    function getCurrentRoundId() external view override returns (uint64) {
        return _currentRoundId;
    }

    /**
     * @inheritdoc IPowerPass
     */
    function getCurrentRoundInfo() external view override returns (RoundInfo memory info) {
        uint64 roundId = _currentRoundId;
        if (roundId == 0) {
            return info;
        }

        PowerPassRoundConfig storage roundConfig = _roundConfigs[roundId];
        uint256 supplyLimit = roundConfig.roundSupplyLimit;
        uint256 mintedCount = roundConfig.roundMintedCount;

        uint256 remaining;
        if (supplyLimit == 0) {
            // No round limit - remaining is based on MAX_SUPPLY
            remaining = MAX_SUPPLY - _totalSupply;
        } else {
            remaining = supplyLimit > mintedCount ? supplyLimit - mintedCount : 0;
        }

        info = RoundInfo({
            roundId: roundId,
            supplyLimit: supplyLimit,
            mintedCount: mintedCount,
            remaining: remaining
        });
    }

    /**
     * @inheritdoc IPowerPass
     */
    function getRoundConfig(uint64 roundId)
        external
        view
        override
        returns (SalesConfig memory config, uint256 supplyLimit, uint256 mintedCount)
    {
        PowerPassRoundConfig storage roundConfig = _roundConfigs[roundId];
        config = SalesConfig({
            priorityStartTime: roundConfig.priorityStartTime,
            priorityEndTime: roundConfig.priorityEndTime,
            generalStartTime: roundConfig.generalStartTime,
            generalEndTime: roundConfig.generalEndTime,
            standardPrice: roundConfig.standardPrice,
            discountCodeDiscount: roundConfig.discountCodeDiscount
        });
        supplyLimit = roundConfig.roundSupplyLimit;
        mintedCount = roundConfig.roundMintedCount;
    }

    /**
     * @inheritdoc IPowerPass
     */
    function getWhitelistInfoForRound(uint64 roundId, address account)
        external
        view
        override
        returns (WhitelistInfo memory info)
    {
        PowerPassWhitelistInfo storage whitelist = _roundWhitelists[roundId][account];
        info = WhitelistInfo({
            priorityAllocation: whitelist.priorityAllocation,
            generalAllocation: whitelist.generalAllocation,
            priorityMinted: whitelist.priorityMinted,
            generalMinted: whitelist.generalMinted,
            novaDiscountAllocation: whitelist.novaDiscountAllocation,
            novaDiscountMinted: whitelist.novaDiscountMinted
        });
    }

    /**
     * @inheritdoc IPowerPass
     */
    function totalSupply() external view override returns (uint256) {
        return _totalSupply;
    }

    /**
     * @notice Get minted counts by channel (Web3 vs Custodial/Web2)
     * @return web3Count Number of NFTs minted via Web3 public mint
     * @return custodialCount Number of NFTs minted via custodial/Web2 channel
     */
    function getChannelMintedCounts()
        external
        view
        returns (uint256 web3Count, uint256 custodialCount)
    {
        return (_web3MintedCount, _custodialMintedCount);
    }

    /**
     * @inheritdoc IPowerPass
     */
    // stakingContract() removed from interface; no on-chain staking dependency

    /**
     * @inheritdoc IPowerPass
     */
    function maxSupply() external pure override returns (uint256) {
        return MAX_SUPPLY;
    }

    /**
     * @inheritdoc ERC721URIStorageUpgradeable
     */
    function supportsInterface(bytes4 interfaceId)
        public
        view
        override(ERC721Upgradeable, ERC721URIStorageUpgradeable, AccessControlUpgradeable, IERC165)
        returns (bool)
    {
        return super.supportsInterface(interfaceId);
    }

    /**
     * @inheritdoc ERC721URIStorageUpgradeable
     */
    function tokenURI(uint256 tokenId)
        public
        view
        override(ERC721Upgradeable, ERC721URIStorageUpgradeable)
        returns (string memory)
    {
        return super.tokenURI(tokenId);
    }

    /**
     * @inheritdoc ERC721Upgradeable
     */
    function _update(address to, uint256 tokenId, address auth)
        internal
        override(ERC721Upgradeable)
        returns (address)
    {
        return super._update(to, tokenId, auth);
    }

    /**
     * @inheritdoc ERC721Upgradeable
     */
    function _increaseBalance(address account, uint128 value) internal override(ERC721Upgradeable) {
        super._increaseBalance(account, value);
    }

    /**
     * @dev Base URI for tokens
     */
    function _baseURI() internal view override returns (string memory) {
        return _baseTokenURI;
    }

    /**
     * @dev Validate and update allocation for minting
     * @param amount Amount to mint
     * @param isPriorityActive Whether priority round is active
     */
    function _validateAndUpdateAllocation(
        PowerPassWhitelistInfo storage userWhitelist,
        uint256 amount,
        bool isPriorityActive
    ) private returns (uint256 novaEligible) {
        uint256 generalRemaining = _generalRemaining(userWhitelist);
        if (generalRemaining == 0) {
            revert PowerPassExceedsAllocation(msg.sender, amount, 0);
        }

        uint256 novaRemainingPre = _novaDiscountRemainingRaw(userWhitelist);

        if (isPriorityActive) {
            uint256 priorityRemaining = _priorityRemaining(userWhitelist);
            uint256 available =
                priorityRemaining < generalRemaining ? priorityRemaining : generalRemaining;
            if (amount > available) {
                revert PowerPassExceedsAllocation(msg.sender, amount, available);
            }
            unchecked {
                userWhitelist.priorityMinted += uint64(amount);
            }
        } else {
            if (amount > generalRemaining) {
                revert PowerPassExceedsAllocation(msg.sender, amount, generalRemaining);
            }
            unchecked {
                userWhitelist.generalMinted += uint64(amount);
            }
        }

        if (novaRemainingPre != 0) {
            novaEligible = novaRemainingPre < amount ? novaRemainingPre : amount;
            unchecked {
                userWhitelist.novaDiscountMinted += uint64(novaEligible);
            }
        }
    }

    /**
     * @dev Mint tokens with gas-optimized loop and proper token URI formatting
     * @param amount Amount of tokens to mint
     */
    function _mintTokens(uint256 amount) private {
        unchecked {
            uint256 tokenId = _currentTokenId;
            for (uint256 i = 0; i < amount; ++i) {
                uint256 mintTokenId = tokenId + i;
                _mint(msg.sender, mintTokenId);
                _setTokenURI(mintTokenId, _formatTokenURI(mintTokenId));
            }
            _currentTokenId = tokenId + amount;
        }
    }

    /**
     * @dev Format token URI properly as {tokenId}.json
     * @param tokenId Token ID to format
     * @return Formatted token URI relative path
     */
    function _formatTokenURI(uint256 tokenId) private pure returns (string memory) {
        return string(abi.encodePacked(_toString(tokenId), ".json"));
    }

    /**
     * @dev Convert uint256 to string (gas-optimized)
     * @param value Number to convert
     * @return String representation of the number
     */
    function _toString(uint256 value) private pure returns (string memory) {
        if (value == 0) {
            return "0";
        }
        uint256 temp = value;
        uint256 digits;
        while (temp != 0) {
            digits++;
            temp /= 10;
        }
        bytes memory buffer = new bytes(digits);
        while (value != 0) {
            digits -= 1;
            buffer[digits] = bytes1(uint8(48 + uint256(value % 10)));
            value /= 10;
        }
        return string(buffer);
    }

    /**
     * @dev Check if priority or general round is active for given config
     * @param config Round configuration to check
     * @return isPriorityActive Whether priority round is active
     * @return isGeneralActive Whether general round is active
     */
    function _checkRoundActive(PowerPassRoundConfig storage config)
        private
        view
        returns (bool isPriorityActive, bool isGeneralActive)
    {
        uint256 currentTime = block.timestamp;
        isPriorityActive =
            currentTime >= config.priorityStartTime && currentTime < config.priorityEndTime;
        isGeneralActive =
            currentTime >= config.generalStartTime && currentTime < config.generalEndTime;
    }

    function _priorityRemaining(PowerPassWhitelistInfo storage info)
        private
        view
        returns (uint256)
    {
        if (info.priorityAllocation <= info.priorityMinted) {
            return 0;
        }
        return uint256(info.priorityAllocation - info.priorityMinted);
    }

    function _generalRemaining(PowerPassWhitelistInfo storage info) private view returns (uint256) {
        uint256 totalAllocated = info.generalAllocation;
        uint256 mintedTotal = uint256(info.priorityMinted) + uint256(info.generalMinted);
        if (mintedTotal >= totalAllocated) {
            return 0;
        }
        return totalAllocated - mintedTotal;
    }

    function _novaDiscountRemainingRaw(PowerPassWhitelistInfo storage info)
        private
        view
        returns (uint256)
    {
        if (info.novaDiscountAllocation <= info.novaDiscountMinted) {
            return 0;
        }
        return uint256(info.novaDiscountAllocation - info.novaDiscountMinted);
    }

    function _novaDiscountRemaining(PowerPassWhitelistInfo storage info)
        private
        view
        returns (uint256)
    {
        uint256 remaining = _novaDiscountRemainingRaw(info);
        if (remaining == 0) {
            return 0;
        }
        uint256 generalRemaining = _generalRemaining(info);
        if (generalRemaining == 0) {
            return 0;
        }
        return remaining < generalRemaining ? remaining : generalRemaining;
    }

    function _calculateNovaDiscountPrice(uint256 standardPrice) private pure returns (uint256) {
        return (standardPrice * NOVA_DISCOUNT_BPS) / BPS_DENOMINATOR;
    }

    /**
     * @dev Calculate priority round allocation based on MAGNA/NOVA stakes
     * @param magnaStaked Amount of MAGNA tokens staked
     * @param novaStaked Amount of NOVA tokens staked
     * @return allocation Priority round allocation (max 10 NFTs)
     */
    function _calculatePriorityAllocation(uint256 magnaStaked, uint256 novaStaked)
        private
        pure
        returns (uint64 allocation)
    {
        // Priority round eligibility: Must have at least 1 MAGNA or 1 NOVA
        if (magnaStaked == 0 && novaStaked == 0) {
            return 0; // Not eligible for priority round
        }

        // Calculate allocation: +5 per MAGNA/NOVA token (max 10 NFTs)
        uint256 totalAllocation = (magnaStaked + novaStaked) * 5;
        allocation = uint64(totalAllocation > 10 ? 10 : totalAllocation);
    }

    /**
     * @dev Calculate general round allocation based on all stakes
     * @param essentiaStaked Amount of ESSENTIA tokens staked
     * @param magnaStaked Amount of MAGNA tokens staked
     * @param novaStaked Amount of NOVA tokens staked
     * @return allocation General round allocation (max 10 NFTs)
     */
    function _calculateGeneralAllocation(
        uint256 essentiaStaked,
        uint256 magnaStaked,
        uint256 novaStaked
    ) private pure returns (uint64 allocation) {
        // General round eligibility: Must have at least 1 of any token type
        if (essentiaStaked == 0 && magnaStaked == 0 && novaStaked == 0) {
            return 0; // Not eligible for general round
        }

        // Calculate allocation: +2 per ESSENTIA, +5 per MAGNA/NOVA (max 10 NFTs)
        uint256 totalAllocation = (essentiaStaked * 2) + ((magnaStaked + novaStaked) * 5);
        allocation = uint64(totalAllocation > 10 ? 10 : totalAllocation);
    }
}
