// SPDX-License-Identifier: MIT

pragma solidity 0.8.30;

import { Test } from "forge-std/Test.sol";

import { IUniswapV2Factory } from "@uniswap/v2-core/contracts/interfaces/IUniswapV2Factory.sol";
import { IUniswapV2Pair } from "@uniswap/v2-core/contracts/interfaces/IUniswapV2Pair.sol";
import { IUniswapV2Router02 } from "@uniswap/v2-periphery/contracts/interfaces/IUniswapV2Router02.sol";

import { IWETH } from "./interfaces/IWETH.sol";

import { Eco } from "../contracts/Eco.sol";

contract EcoTest is Test {
    /* ========================== STATE VARIABLES ========================== */

    Eco eco;
    IUniswapV2Factory factory;
    IUniswapV2Router02 router;
    IUniswapV2Pair pair;
    IWETH weth;

    address lpProvider = address(0xCAFE);
    address user = address(this);
    address owner = address(0xBEEF);

    address liquidityPoolWallet = address(0x1111);
    address marketingWallet = address(0x3333);
    address devWallet = address(0x4444);
    address communityWallet = address(0x5555);
    address preVestingWallet = address(0x6666);

    uint256 public constant PPM = 1000000;
    uint256 public constant LIQUIDITY_TAX = 20_000;
    uint256 public constant MARKETING_TAX = 20_000;
    uint256 public constant DEVELOPMENT_TAX = 10_000;
    uint256 public constant BURN_TAX = 10_000;
    uint256 public constant TOTAL_TAX = 60_000;

    uint256 public liquidityTax;
    uint256 public marketingTax;
    uint256 public developmentTax;
    uint256 public burnTax;

    /* ========================== SETUP ========================== */

    function setUp() external {
        factory = IUniswapV2Factory(0x5C69bEe701ef814a2B6a3EDD4B1652CB9cc5aA6f);
        router = IUniswapV2Router02(0x7a250d5630B4cF539739dF2C5dAcb4c659F2488D);
        weth = IWETH(router.WETH());

        // Deploy Eco token.
        eco = new Eco(
            owner,
            liquidityPoolWallet,
            marketingWallet,
            devWallet,
            communityWallet,
            preVestingWallet
        );

        // Create UniswapV2 pair.
        address pairAddr = factory.createPair(address(eco), address(weth));
        pair = IUniswapV2Pair(pairAddr);

        // Register pair in Eco.
        vm.prank(owner);
        eco.setAutomatedMarketMakerPair(pairAddr, true);

        // Provide liquidity.
        _addLiquidity(lpProvider, 1_000_000 ether, 1_000_000 ether);

        // Fund this test user.
        deal(address(eco), address(this), 1_000_000 ether);
        vm.deal(address(this), 1_000_000 ether);
        weth.deposit{ value: 1_000_000 ether }();
    }

    /* ========================== TESTS ========================== */

    function testAddLiquidity() public view {
        // checking if the liquidity added in setUp() was added correctly
        uint256 amountAfterTax = 1_000_000 ether - (((1_000_000 ether * TOTAL_TAX) / PPM));
        assertEq(eco.balanceOf(address(pair)), amountAfterTax, "Liquidity should be added");
    }

    function testSwapExactTokensForTokens() public {
        // approve router.
        weth.approve(address(router), type(uint256).max);
        eco.approve(address(router), type(uint256).max);

        // swap WETH → ECO (buy).
        uint256 ecoUserBefore = eco.balanceOf(user);
        uint256 ecoPairBefore = eco.balanceOf(address(pair));
        uint256 ecoLpWalletBefore = eco.balanceOf(address(liquidityPoolWallet));
        uint256 ecoMarketingWalletBefore = eco.balanceOf(address(marketingWallet));
        uint256 ecoDevelopmentWalletBefore = eco.balanceOf(address(devWallet));
        uint256 ecoTotalSupplyBefore = eco.totalSupply();

        address[] memory path = new address[](2);
        path[0] = address(weth);
        path[1] = address(eco);

        router.swapExactTokensForTokens(1 ether, 0, path, user, block.timestamp);

        uint256 ecoUserAfter = eco.balanceOf(user);
        uint256 ecoPairAfter = eco.balanceOf(address(pair));
        uint256 ecoLpWalletAfter = eco.balanceOf(address(liquidityPoolWallet));
        uint256 ecoMarketingWalletAfter = eco.balanceOf(address(marketingWallet));
        uint256 ecoDevelopmentWalletAfter = eco.balanceOf(address(devWallet));
        uint256 ecoTotalSupplyAfter = eco.totalSupply();

        uint256 ecoPairDifference = ecoPairBefore - ecoPairAfter;
        uint256 expectedEcoReceived = ecoPairDifference;
        (liquidityTax, marketingTax, developmentTax, burnTax) = _calculateTax(ecoPairDifference);
        expectedEcoReceived -= liquidityTax;
        expectedEcoReceived -= marketingTax;
        expectedEcoReceived -= developmentTax;
        expectedEcoReceived -= burnTax;

        assertEq(ecoUserAfter - ecoUserBefore, expectedEcoReceived, "ECO received should match expected after tax");
        assertEq(ecoLpWalletAfter - ecoLpWalletBefore, liquidityTax, "2% tax should be sent to liquidity pool wallet");
        assertEq(
            ecoMarketingWalletAfter - ecoMarketingWalletBefore,
            marketingTax,
            "2% tax should be sent to marketing wallet"
        );
        assertEq(
            ecoDevelopmentWalletAfter - ecoDevelopmentWalletBefore,
            developmentTax,
            "1% tax should be sent to development wallet"
        );
        assertEq(ecoTotalSupplyBefore - ecoTotalSupplyAfter, burnTax, "1% tax should be burned");

        // swap ECO → WETH (sell).
        path[0] = address(eco);
        path[1] = address(weth);

        vm.expectRevert();
        router.swapExactTokensForTokens(ecoUserAfter / 2, 0, path, user, block.timestamp);
    }

    function testRemoveLiquidity() public {
        uint256 lpBalance = pair.balanceOf(lpProvider);

        uint256 ecoLpProviderBefore = eco.balanceOf(lpProvider);
        uint256 ecoPairBefore = eco.balanceOf(address(pair));
        uint256 ecoLpWalletBefore = eco.balanceOf(address(liquidityPoolWallet));
        uint256 ecoMarketingWalletBefore = eco.balanceOf(address(marketingWallet));
        uint256 ecoDevelopmentWalletBefore = eco.balanceOf(address(devWallet));
        uint256 ecoTotalSupplyBefore = eco.totalSupply();

        _removeLiquidity(lpProvider, lpBalance);

        uint256 ecoLpProviderAfter = eco.balanceOf(lpProvider);
        uint256 ecoPairAfter = eco.balanceOf(address(pair));
        uint256 ecoLpWalletAfter = eco.balanceOf(address(liquidityPoolWallet));
        uint256 ecoMarketingWalletAfter = eco.balanceOf(address(marketingWallet));
        uint256 ecoDevelopmentWalletAfter = eco.balanceOf(address(devWallet));
        uint256 ecoTotalSupplyAfter = eco.totalSupply();

        uint256 ecoPairDifference = ecoPairBefore - ecoPairAfter;
        uint256 expectedEcoReceived = ecoPairDifference;
        (liquidityTax, marketingTax, developmentTax, burnTax) = _calculateTax(ecoPairDifference);
        expectedEcoReceived -= liquidityTax;
        expectedEcoReceived -= marketingTax;
        expectedEcoReceived -= developmentTax;
        expectedEcoReceived -= burnTax;

        // Verify tokens were received.
        assertEq(
            ecoLpProviderAfter - ecoLpProviderBefore,
            expectedEcoReceived,
            "ECO received should match expected after tax"
        );
        assertEq(ecoLpWalletAfter - ecoLpWalletBefore, liquidityTax, "2% tax should be sent to liquidity pool wallet");
        assertEq(
            ecoMarketingWalletAfter - ecoMarketingWalletBefore,
            marketingTax,
            "2% tax should be sent to marketing wallet"
        );
        assertEq(
            ecoDevelopmentWalletAfter - ecoDevelopmentWalletBefore,
            developmentTax,
            "1% tax should be sent to development wallet"
        );
        assertEq(ecoTotalSupplyBefore - ecoTotalSupplyAfter, burnTax, "1% tax should be burned");

        // Verify LP tokens were burned.
        assertEq(pair.balanceOf(lpProvider), 0, "LP tokens should be burned");
    }

    function testRemoveLiquidityETHSupportingFeeOnTransferTokens() public {
        uint256 lpBalance = pair.balanceOf(lpProvider);
        assertGt(lpBalance, 0, "Should have LP tokens");

        vm.startPrank(lpProvider);
        pair.approve(address(router), lpBalance);

        uint256 ecoLpProviderBefore = eco.balanceOf(lpProvider);
        uint256 ecoPairBefore = eco.balanceOf(address(pair));
        uint256 ecoLpWalletBefore = eco.balanceOf(address(liquidityPoolWallet));
        uint256 ecoMarketingWalletBefore = eco.balanceOf(address(marketingWallet));
        uint256 ecoDevelopmentWalletBefore = eco.balanceOf(address(devWallet));
        uint256 ecoTotalSupplyBefore = eco.totalSupply();

        router.removeLiquidityETHSupportingFeeOnTransferTokens(
            address(eco),
            lpBalance,
            0,
            0,
            lpProvider,
            block.timestamp
        );

        vm.stopPrank();

        uint256 ecoPairAfter = eco.balanceOf(address(pair));
        uint256 ecoLpProviderAfter = eco.balanceOf(lpProvider);
        uint256 ecoLpWalletAfter = eco.balanceOf(address(liquidityPoolWallet));
        uint256 ecoMarketingWalletAfter = eco.balanceOf(address(marketingWallet));
        uint256 ecoDevelopmentWalletAfter = eco.balanceOf(address(devWallet));
        uint256 ecoTotalSupplyAfter = eco.totalSupply();

        uint256 ecoPairDifference = ecoPairBefore - ecoPairAfter;
        uint256 expectedEcoReceived = ecoPairDifference;
        (liquidityTax, marketingTax, developmentTax, burnTax) = _calculateTax(ecoPairDifference);
        expectedEcoReceived -= liquidityTax;
        expectedEcoReceived -= marketingTax;
        expectedEcoReceived -= developmentTax;
        expectedEcoReceived -= burnTax;

        assertEq(
            ecoLpProviderAfter - ecoLpProviderBefore,
            expectedEcoReceived,
            "ECO received should match expected after tax"
        );
        assertEq(ecoLpWalletAfter - ecoLpWalletBefore, liquidityTax, "2% tax should be sent to liquidity pool wallet");
        assertEq(
            ecoMarketingWalletAfter - ecoMarketingWalletBefore,
            marketingTax,
            "2% tax should be sent to marketing wallet"
        );
        assertEq(
            ecoDevelopmentWalletAfter - ecoDevelopmentWalletBefore,
            developmentTax,
            "1% tax should be sent to development wallet"
        );
        assertEq(ecoTotalSupplyBefore - ecoTotalSupplyAfter, burnTax, "1% tax should be burned");
    }

    function testSwapExactTokensForTokensSupportingFeeOnTransferTokens() public {
        // swap WETH → ECO (buy).
        eco.approve(address(router), type(uint256).max);
        weth.approve(address(router), type(uint256).max);

        address[] memory path = new address[](2);
        path[0] = address(weth);
        path[1] = address(eco);

        uint256 ecoUserBefore = eco.balanceOf(user);
        uint256 ecoPairBefore = eco.balanceOf(address(pair));
        uint256 ecoLpWalletBefore = eco.balanceOf(address(liquidityPoolWallet));
        uint256 ecoMarketingWalletBefore = eco.balanceOf(address(marketingWallet));
        uint256 ecoDevelopmentWalletBefore = eco.balanceOf(address(devWallet));
        uint256 ecoTotalSupplyBefore = eco.totalSupply();

        router.swapExactTokensForTokensSupportingFeeOnTransferTokens(2 ether, 0, path, user, block.timestamp);

        uint256 ecoUserAfter = eco.balanceOf(user);
        uint256 ecoPairAfter = eco.balanceOf(address(pair));
        uint256 ecoLpWalletAfter = eco.balanceOf(address(liquidityPoolWallet));
        uint256 ecoMarketingWalletAfter = eco.balanceOf(address(marketingWallet));
        uint256 ecoDevelopmentWalletAfter = eco.balanceOf(address(devWallet));
        uint256 ecoTotalSupplyAfter = eco.totalSupply();

        uint256 ecoPairDifference = ecoPairBefore - ecoPairAfter;
        uint256 expectedEcoReceived = ecoPairDifference;
        (liquidityTax, marketingTax, developmentTax, burnTax) = _calculateTax(ecoPairDifference);
        expectedEcoReceived -= liquidityTax;
        expectedEcoReceived -= marketingTax;
        expectedEcoReceived -= developmentTax;
        expectedEcoReceived -= burnTax;

        assertEq(ecoUserAfter - ecoUserBefore, expectedEcoReceived, "ECO received should match expected after tax");
        assertEq(ecoLpWalletAfter - ecoLpWalletBefore, liquidityTax, "2% tax should be sent to liquidity pool wallet");
        assertEq(
            ecoMarketingWalletAfter - ecoMarketingWalletBefore,
            marketingTax,
            "2% tax should be sent to marketing wallet"
        );
        assertEq(
            ecoDevelopmentWalletAfter - ecoDevelopmentWalletBefore,
            developmentTax,
            "1% tax should be sent to development wallet"
        );
        assertEq(ecoTotalSupplyBefore - ecoTotalSupplyAfter, burnTax, "1% tax should be burned");

        // swap ECO → WETH (sell).
        uint256 ecoToSell = (eco.balanceOf(user) / 2);

        ecoPairBefore = eco.balanceOf(address(pair));
        ecoLpWalletBefore = eco.balanceOf(address(liquidityPoolWallet));
        ecoMarketingWalletBefore = eco.balanceOf(address(marketingWallet));
        ecoDevelopmentWalletBefore = eco.balanceOf(address(devWallet));
        ecoTotalSupplyBefore = eco.totalSupply();

        path[0] = address(eco);
        path[1] = address(weth);

        vm.prank(user);
        router.swapExactTokensForTokensSupportingFeeOnTransferTokens(
            ecoToSell, // sell half.
            0,
            path,
            user,
            block.timestamp
        );

        ecoPairAfter = eco.balanceOf(address(pair));
        ecoLpWalletAfter = eco.balanceOf(address(liquidityPoolWallet));
        ecoMarketingWalletAfter = eco.balanceOf(address(marketingWallet));
        ecoDevelopmentWalletAfter = eco.balanceOf(address(devWallet));
        ecoTotalSupplyAfter = eco.totalSupply();

        uint256 expectedEcoSent = ecoToSell;
        (liquidityTax, marketingTax, developmentTax, burnTax) = _calculateTax(ecoToSell);
        expectedEcoSent -= liquidityTax;
        expectedEcoSent -= marketingTax;
        expectedEcoSent -= developmentTax;
        expectedEcoSent -= burnTax;

        assertEq(expectedEcoSent, ecoPairAfter - ecoPairBefore, "ECO sent should match expected after tax");
        assertEq(ecoLpWalletAfter - ecoLpWalletBefore, liquidityTax, "2% tax should be sent to liquidity pool wallet");
        assertEq(
            ecoMarketingWalletAfter - ecoMarketingWalletBefore,
            marketingTax,
            "2% tax should be sent to marketing wallet"
        );
        assertEq(
            ecoDevelopmentWalletAfter - ecoDevelopmentWalletBefore,
            developmentTax,
            "1% tax should be sent to development wallet"
        );
        assertEq(ecoTotalSupplyBefore - ecoTotalSupplyAfter, burnTax, "1% tax should be burned");
    }

    function testSwapTokensForExactTokens() public {
        // swap WETH → ECO (buy).
        eco.approve(address(router), type(uint256).max);
        weth.approve(address(router), type(uint256).max);

        address[] memory path = new address[](2);
        path[0] = address(weth);
        path[1] = address(eco);

        uint256 ecoToReceive = 5 ether;

        uint256 ecoUserBefore = eco.balanceOf(user);
        uint256 ecoPairBefore = eco.balanceOf(address(pair));
        uint256 ecoLpWalletBefore = eco.balanceOf(address(liquidityPoolWallet));
        uint256 ecoMarketingWalletBefore = eco.balanceOf(address(marketingWallet));
        uint256 ecoDevelopmentWalletBefore = eco.balanceOf(address(devWallet));
        uint256 ecoTotalSupplyBefore = eco.totalSupply();

        router.swapTokensForExactTokens(ecoToReceive, 10 ether, path, user, block.timestamp);

        uint256 ecoUserAfter = eco.balanceOf(user);
        uint256 ecoPairAfter = eco.balanceOf(address(pair));
        uint256 ecoLpWalletAfter = eco.balanceOf(address(liquidityPoolWallet));
        uint256 ecoMarketingWalletAfter = eco.balanceOf(address(marketingWallet));
        uint256 ecoDevelopmentWalletAfter = eco.balanceOf(address(devWallet));
        uint256 ecoTotalSupplyAfter = eco.totalSupply();

        uint256 ecoPairDifference = ecoPairBefore - ecoPairAfter;
        uint256 expectedEcoReceived = ecoPairDifference;
        (liquidityTax, marketingTax, developmentTax, burnTax) = _calculateTax(ecoPairDifference);
        expectedEcoReceived -= liquidityTax;
        expectedEcoReceived -= marketingTax;
        expectedEcoReceived -= developmentTax;
        expectedEcoReceived -= burnTax;

        assertEq(ecoUserAfter - ecoUserBefore, expectedEcoReceived, "ECO received should match expected after tax");
        assertEq(ecoLpWalletAfter - ecoLpWalletBefore, liquidityTax, "2% tax should be sent to liquidity pool wallet");
        assertEq(
            ecoMarketingWalletAfter - ecoMarketingWalletBefore,
            marketingTax,
            "2% tax should be sent to marketing wallet"
        );
        assertEq(
            ecoDevelopmentWalletAfter - ecoDevelopmentWalletBefore,
            developmentTax,
            "1% tax should be sent to development wallet"
        );
        assertEq(ecoTotalSupplyBefore - ecoTotalSupplyAfter, burnTax, "1% tax should be burned");

        // swap ECO → WETH (sell).
        uint256 ecoBalance = eco.balanceOf(user);
        require(ecoBalance > 0, "User has no ECO to sell");

        // build reverse path.
        path[0] = address(eco);
        path[1] = address(weth);

        // sell half of user's ECO.
        uint256 ecoToSell = ecoBalance / 2;
        eco.approve(address(router), ecoToSell);

        vm.expectRevert();
        router.swapExactTokensForTokens(
            ecoToSell,
            0, // accept any WETH out.
            path,
            user,
            block.timestamp
        );
    }

    function testSwapTokensForExactTokensSupportingFeeOnTransferTokens() public {
        // swap WETH → ECO (buy).
        eco.approve(address(router), type(uint256).max);
        weth.approve(address(router), type(uint256).max);

        address[] memory path = new address[](2);
        path[0] = address(weth);
        path[1] = address(eco);

        uint256 ecoDesired = 5 ether;
        uint256[] memory amountsOut = router.getAmountsIn(ecoDesired, path);
        uint256 wethToSpend = amountsOut[0];

        uint256 ecoUserBefore = eco.balanceOf(user);
        uint256 ecoPairBefore = eco.balanceOf(address(pair));
        uint256 ecoLpWalletBefore = eco.balanceOf(address(liquidityPoolWallet));
        uint256 ecoMarketingWalletBefore = eco.balanceOf(address(marketingWallet));
        uint256 ecoDevelopmentWalletBefore = eco.balanceOf(address(devWallet));
        uint256 ecoTotalSupplyBefore = eco.totalSupply();

        router.swapExactTokensForTokensSupportingFeeOnTransferTokens(wethToSpend, 0, path, user, block.timestamp);

        uint256 ecoUserAfter = eco.balanceOf(user);
        uint256 ecoPairAfter = eco.balanceOf(address(pair));
        uint256 ecoLpWalletAfter = eco.balanceOf(address(liquidityPoolWallet));
        uint256 ecoMarketingWalletAfter = eco.balanceOf(address(marketingWallet));
        uint256 ecoDevelopmentWalletAfter = eco.balanceOf(address(devWallet));
        uint256 ecoTotalSupplyAfter = eco.totalSupply();

        uint256 ecoPairDifference = ecoPairBefore - ecoPairAfter;
        uint256 expectedEcoReceived = ecoPairDifference;
        (liquidityTax, marketingTax, developmentTax, burnTax) = _calculateTax(ecoPairDifference);
        expectedEcoReceived -= liquidityTax;
        expectedEcoReceived -= marketingTax;
        expectedEcoReceived -= developmentTax;
        expectedEcoReceived -= burnTax;

        assertEq(ecoUserAfter - ecoUserBefore, expectedEcoReceived, "ECO received should match expected after tax");
        assertEq(ecoLpWalletAfter - ecoLpWalletBefore, liquidityTax, "2% tax should be sent to liquidity pool wallet");
        assertEq(
            ecoMarketingWalletAfter - ecoMarketingWalletBefore,
            marketingTax,
            "2% tax should be sent to marketing wallet"
        );
        assertEq(
            ecoDevelopmentWalletAfter - ecoDevelopmentWalletBefore,
            developmentTax,
            "1% tax should be sent to development wallet"
        );
        assertEq(ecoTotalSupplyBefore - ecoTotalSupplyAfter, burnTax, "1% tax should be burned");

        // swap ECO → WETH (sell).
        ecoUserBefore = eco.balanceOf(user);
        ecoPairBefore = eco.balanceOf(address(pair));
        ecoLpWalletBefore = eco.balanceOf(address(liquidityPoolWallet));
        ecoMarketingWalletBefore = eco.balanceOf(address(marketingWallet));
        ecoDevelopmentWalletBefore = eco.balanceOf(address(devWallet));
        ecoTotalSupplyBefore = eco.totalSupply();

        // reverse path for selling.
        path[0] = address(eco);
        path[1] = address(weth);

        uint256 ecoToSell = eco.balanceOf(user) / 2;
        eco.approve(address(router), ecoToSell);

        router.swapExactTokensForTokensSupportingFeeOnTransferTokens(
            ecoToSell,
            0, // accept any WETH output.
            path,
            user,
            block.timestamp
        );

        ecoPairAfter = eco.balanceOf(address(pair));
        ecoLpWalletAfter = eco.balanceOf(address(liquidityPoolWallet));
        ecoMarketingWalletAfter = eco.balanceOf(address(marketingWallet));
        ecoDevelopmentWalletAfter = eco.balanceOf(address(devWallet));
        ecoTotalSupplyAfter = eco.totalSupply();

        uint256 expectedEcoSent = ecoToSell;
        (liquidityTax, marketingTax, developmentTax, burnTax) = _calculateTax(ecoToSell);
        expectedEcoSent -= liquidityTax;
        expectedEcoSent -= marketingTax;
        expectedEcoSent -= developmentTax;
        expectedEcoSent -= burnTax;

        assertEq(expectedEcoSent, ecoPairAfter - ecoPairBefore, "ECO sent should match expected after tax");
        assertEq(ecoLpWalletAfter - ecoLpWalletBefore, liquidityTax, "2% tax should be sent to liquidity pool wallet");
        assertEq(
            ecoMarketingWalletAfter - ecoMarketingWalletBefore,
            marketingTax,
            "2% tax should be sent to marketing wallet"
        );
        assertEq(
            ecoDevelopmentWalletAfter - ecoDevelopmentWalletBefore,
            developmentTax,
            "1% tax should be sent to development wallet"
        );
        assertEq(ecoTotalSupplyBefore - ecoTotalSupplyAfter, burnTax, "1% tax should be burned");
    }

    /* ========================== HELPERS ========================== */

    function _addLiquidity(address provider, uint256 ecoAmount, uint256 wethAmount) private {
        vm.startPrank(provider);

        deal(address(eco), provider, ecoAmount);
        vm.deal(provider, wethAmount);
        weth.deposit{ value: wethAmount }();

        eco.approve(address(router), ecoAmount);
        weth.approve(address(router), wethAmount);

        router.addLiquidity(address(eco), address(weth), ecoAmount, wethAmount, 0, 0, provider, block.timestamp);

        vm.stopPrank();
    }

    function _removeLiquidity(
        address provider,
        uint256 liquidity
    ) private returns (uint256 ecoAmount, uint256 wethAmount) {
        vm.startPrank(provider);

        // Approve router to spend LP tokens.
        pair.approve(address(router), liquidity);

        // Remove liquidity.
        (ecoAmount, wethAmount) = router.removeLiquidity(
            address(eco),
            address(weth),
            liquidity,
            0, // amountAMin.
            0, // amountBMin.
            provider,
            block.timestamp
        );

        vm.stopPrank();
    }

    function _calculateTax(
        uint256 ecoAmount
    ) private pure returns (uint256 _liquidityTax, uint256 _marketingTax, uint256 _developmentTax, uint256 _burnTax) {
        _liquidityTax = ((ecoAmount * LIQUIDITY_TAX) / PPM);
        _marketingTax = ((ecoAmount * MARKETING_TAX) / PPM);
        _developmentTax = ((ecoAmount * DEVELOPMENT_TAX) / PPM);
        _burnTax = ((ecoAmount * BURN_TAX) / PPM);
    }
}
