// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {AccessControl} from "@openzeppelin/contracts/access/AccessControl.sol";
import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";

/**
 * @title ShareX USDT
 * @dev ERC20 token for ShareX ecosystem testing on BSC testnet
 * @notice This is a test token for development purposes only
 */
contract ShareXUSDT is ERC20, AccessControl {
    bytes32 public constant MINTER_ROLE = keccak256("MINTER_ROLE");

    uint8 private constant DECIMALS = 6; // USDT typically uses 6 decimals
    uint256 public constant MAX_SUPPLY = 1_000_000_000 * 10 ** DECIMALS; // 1B USDT max supply

    error MaxSupplyExceeded();
    error InvalidAmount();

    event TokensMinted(address indexed to, uint256 amount);
    event TokensBurned(address indexed from, uint256 amount);

    /**
     * @dev Constructor that gives DEFAULT_ADMIN_ROLE and MINTER_ROLE to the deployer
     */
    constructor() ERC20("ShareX USDT", "XUSDT") {
        _grantRole(DEFAULT_ADMIN_ROLE, msg.sender);
        _grantRole(MINTER_ROLE, msg.sender);

        // Mint initial supply to deployer (100M tokens for testing)
        _mint(msg.sender, 100_000_000 * 10 ** DECIMALS);
    }

    /**
     * @dev Returns the number of decimals used to get its user representation
     */
    function decimals() public pure override returns (uint8) {
        return DECIMALS;
    }

    /**
     * @dev Mints tokens to a specified address
     * @param to The address to mint tokens to
     * @param amount The amount of tokens to mint
     */
    function mint(address to, uint256 amount) external onlyRole(MINTER_ROLE) {
        if (amount == 0) revert InvalidAmount();
        if (totalSupply() + amount > MAX_SUPPLY) revert MaxSupplyExceeded();

        _mint(to, amount);
        emit TokensMinted(to, amount);
    }

    /**
     * @dev Burns tokens from the caller's account
     * @param amount The amount of tokens to burn
     */
    function burn(uint256 amount) external {
        if (amount == 0) revert InvalidAmount();

        _burn(msg.sender, amount);
        emit TokensBurned(msg.sender, amount);
    }

    /**
     * @dev Burns tokens from a specified account (requires allowance)
     * @param from The account to burn tokens from
     * @param amount The amount of tokens to burn
     */
    function burnFrom(address from, uint256 amount) external {
        if (amount == 0) revert InvalidAmount();

        _spendAllowance(from, msg.sender, amount);
        _burn(from, amount);
        emit TokensBurned(from, amount);
    }

    /**
     * @dev Batch mint tokens to multiple addresses
     * @param recipients Array of addresses to mint to
     * @param amounts Array of amounts to mint
     */
    function batchMint(address[] calldata recipients, uint256[] calldata amounts)
        external
        onlyRole(MINTER_ROLE)
    {
        if (recipients.length != amounts.length) revert InvalidAmount();

        uint256 totalAmount = 0;
        for (uint256 i = 0; i < amounts.length; i++) {
            totalAmount += amounts[i];
        }

        if (totalSupply() + totalAmount > MAX_SUPPLY) revert MaxSupplyExceeded();

        for (uint256 i = 0; i < recipients.length; i++) {
            if (amounts[i] > 0) {
                _mint(recipients[i], amounts[i]);
                emit TokensMinted(recipients[i], amounts[i]);
            }
        }
    }

    /**
     * @dev Faucet function for testnet - allows anyone to mint small amounts for testing
     * @notice Limited to 1000 USDT per call to prevent abuse
     */
    function faucet() external {
        uint256 faucetAmount = 1000 * 10 ** DECIMALS; // 1000 USDT
        if (totalSupply() + faucetAmount > MAX_SUPPLY) revert MaxSupplyExceeded();

        _mint(msg.sender, faucetAmount);
        emit TokensMinted(msg.sender, faucetAmount);
    }
}
