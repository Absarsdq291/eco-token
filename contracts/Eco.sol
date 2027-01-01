// SPDX-License-Identifier: MIT

pragma solidity 0.8.30;

import { ERC20 } from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import { Ownable } from "@openzeppelin/contracts/access/Ownable.sol";

import { IEco } from "./interfaces/IEco.sol";

/**
 * @title Eco.
 * @author Absar Salahuddin.
 * @notice Basic ERC20 token with trading taxes.
 */
contract Eco is ERC20, Ownable, IEco {
    /* ========================== STATE VARIABLES ========================== */

    /// @inheritdoc IEco
    uint256 public constant PPM = 1000000;

    /// @inheritdoc IEco
    uint256 public constant LIQUIDITY_TAX = 20_000;

    /// @inheritdoc IEco
    uint256 public constant MARKETING_TAX = 20_000;

    /// @inheritdoc IEco
    uint256 public constant DEVELOPMENT_TAX = 10_000;

    /// @inheritdoc IEco
    uint256 public constant BURN_TAX = 10_000;

    /// @inheritdoc IEco
    address public marketingWallet;

    /// @inheritdoc IEco
    address public developmentWallet;

    /// @inheritdoc IEco
    address public liquidityPoolWallet;

    /// @inheritdoc IEco
    mapping(address => bool) public automatedMarketMakerPairs;

    /// @inheritdoc IEco
    mapping(address => bool) public isExcludedFromFees;

    /* ========================== CONSTRUCTOR ========================== */

    /**
     * @dev Initializes variables and ownership.
     * @param initialOwner_ The initial owner of the contract.
     * @param liquidityPoolWallet_ The liquidity pool wallet address.
     * @param marketingWallet_ The marketing wallet address.
     * @param developmentWallet_ The development wallet address.
     * @param communityWallet_ The community wallet address.
     * @param preVestingWallet_ The vested wallet address.
     */
    constructor(
        address initialOwner_,
        address liquidityPoolWallet_,
        address marketingWallet_,
        address developmentWallet_,
        address communityWallet_,
        address preVestingWallet_
    ) ERC20("Eco", "ECO") Ownable(initialOwner_) {
        if (
            initialOwner_ == address(0) ||
            liquidityPoolWallet_ == address(0) ||
            marketingWallet_ == address(0) ||
            developmentWallet_ == address(0) ||
            communityWallet_ == address(0) ||
            preVestingWallet_ == address(0)
        ) {
            revert InvalidAddress();
        }

        _updateLiquidityPoolWallet(liquidityPoolWallet_);
        _updateMarketingWallet(marketingWallet_);
        _updateDevelopmentWallet(developmentWallet_);

        isExcludedFromFees[address(this)] = true;
        isExcludedFromFees[initialOwner_] = true;
        isExcludedFromFees[communityWallet_] = true;

        // 50% of total supply.
        _mint(liquidityPoolWallet_, 500_000_000_000 * 10 ** decimals());

        // 3% of total supply, 20% of marketing unlocked.
        _mint(marketingWallet_, 30_000_000_000 * 10 ** decimals());

        // 5% of total supply.
        _mint(communityWallet_, 50_000_000_000 * 10 ** decimals());

        // 42% of total supply, 80% of marketing + 100% of team/advisors and investors tokens to be vested.
        _mint(preVestingWallet_, 420_000_000_000 * 10 ** decimals());
    }

    /* ========================== FUNCTIONS ========================== */

    /**
     * @inheritdoc IEco
     */
    function setAutomatedMarketMakerPair(address pair, bool state) external onlyOwner {
        if (pair == address(0)) {
            revert InvalidAddress();
        }

        if (automatedMarketMakerPairs[pair] == state) {
            revert InvalidAssignment();
        }

        automatedMarketMakerPairs[pair] = state;

        emit SetAutomatedMarketMakerPair(pair, state);
    }

    /**
     * @inheritdoc IEco
     */
    function excludeFromFees(address account, bool excluded) external onlyOwner {
        if (account == address(0)) {
            revert InvalidAddress();
        }

        if (isExcludedFromFees[account] == excluded) {
            revert InvalidAssignment();
        }

        _setExcluded(account, excluded);
    }

    /**
     * @inheritdoc IEco
     */
    function updateLiquidityPoolWallet(address newLiquidityPoolWallet) external onlyOwner {
        _updateLiquidityPoolWallet(newLiquidityPoolWallet);
    }

    /**
     * @inheritdoc IEco
     */
    function updateMarketingWallet(address newMarketingWallet) external onlyOwner {
        _updateMarketingWallet(newMarketingWallet);
    }

    /**
     * @inheritdoc IEco
     */
    function updateDevelopmentWallet(address newDevelopmentWallet) external onlyOwner {
        _updateDevelopmentWallet(newDevelopmentWallet);
    }

    /**
     * @inheritdoc ERC20
     * @dev Overridden to implement tax logic.
     * @param from The address tokens are transferred from.
     * @param to The address tokens are transferred to.
     * @param amount The amount of tokens transferred.
     */
    function _update(address from, address to, uint256 amount) internal override {
        // Determine buy/sell.
        bool takeFee = automatedMarketMakerPairs[from] || automatedMarketMakerPairs[to];

        // Skip fee logic for minting or burning.
        if (from == address(0) || to == address(0)) {
            takeFee = false;
        }

        // Skip fees for excluded addresses.
        if (takeFee && (isExcludedFromFees[from] || isExcludedFromFees[to])) {
            takeFee = false;
        }

        if (takeFee) {
            // Split taxes (parts per million, 1,000,000 = 100%).
            uint256 liquidityFee = (amount * LIQUIDITY_TAX) / PPM;
            uint256 marketingFee = (amount * MARKETING_TAX) / PPM;
            uint256 devFee = (amount * DEVELOPMENT_TAX) / PPM;
            uint256 burnFee = (amount * BURN_TAX) / PPM;

            // Distribute taxes.
            if (liquidityFee > 0) super._update(from, liquidityPoolWallet, liquidityFee);
            if (marketingFee > 0) super._update(from, marketingWallet, marketingFee);
            if (devFee > 0) super._update(from, developmentWallet, devFee);
            if (burnFee > 0) _burn(from, burnFee);

            uint256 totalFee = liquidityFee + marketingFee + devFee + burnFee;

            amount -= totalFee;
        }

        super._update(from, to, amount);
    }

    /**
     * @dev Sets the fee exclusion status of an account.
     * @param account The address of the account.
     * @param excluded True to exclude from fees, false to include.
     */
    function _setExcluded(address account, bool excluded) private {
        isExcludedFromFees[account] = excluded;

        emit ExcludeFromFees(account, excluded);
    }

    /**
     * @dev Moves the fee exclusion from a replaced wallet to its successor.
     * @param oldWallet The replaced wallet address.
     * @param newWallet The new wallet address.
     */
    function _moveExclusion(address oldWallet, address newWallet) private {
        if (oldWallet != address(0)) _setExcluded(oldWallet, false);

        _setExcluded(newWallet, true);
    }

    /**
     * @dev Updates the liquidity pool wallet address.
     * @param newLiquidityPoolWallet The new liquidity pool wallet address.
     */
    function _updateLiquidityPoolWallet(address newLiquidityPoolWallet) private {
        if (newLiquidityPoolWallet == address(0)) {
            revert InvalidAddress();
        }

        if (liquidityPoolWallet == newLiquidityPoolWallet) {
            revert InvalidAssignment();
        }

        _moveExclusion(liquidityPoolWallet, newLiquidityPoolWallet);

        emit UpdateLiquidityPoolWallet({ newLiquidityPoolWallet: newLiquidityPoolWallet, oldLiquidityPoolWallet: liquidityPoolWallet });

        liquidityPoolWallet = newLiquidityPoolWallet;
    }

    /**
     * @dev Updates the marketing wallet address.
     * @param newMarketingWallet The new marketing wallet address.
     */
    function _updateMarketingWallet(address newMarketingWallet) private {
        if (newMarketingWallet == address(0)) {
            revert InvalidAddress();
        }

        if (marketingWallet == newMarketingWallet) {
            revert InvalidAssignment();
        }

        _moveExclusion(marketingWallet, newMarketingWallet);

        emit UpdateMarketingWallet({ newMarketingWallet: newMarketingWallet, oldMarketingWallet: marketingWallet });

        marketingWallet = newMarketingWallet;
    }

    /**
     * @dev Updates the development wallet address.
     * @param newDevelopmentWallet The new development wallet address.
     */
    function _updateDevelopmentWallet(address newDevelopmentWallet) private {
        if (newDevelopmentWallet == address(0)) {
            revert InvalidAddress();
        }

        if (developmentWallet == newDevelopmentWallet) {
            revert InvalidAssignment();
        }

        _moveExclusion(developmentWallet, newDevelopmentWallet);

        emit UpdateDevelopmentWallet({ newDevelopmentWallet: newDevelopmentWallet, oldDevelopmentWallet: developmentWallet });

        developmentWallet = newDevelopmentWallet;
    }
}