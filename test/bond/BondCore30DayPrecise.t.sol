// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Test, console} from "forge-std/Test.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";

import {BondCore} from "../../src/bond/BondCore.sol";
import {BondPackages} from "../../src/bond/BondPackages.sol";

import {AccountManager} from "../../src/account/AccountManager.sol";
import {UserWalletFactory} from "../../src/account/UserWalletFactory.sol";
import {UserWallet} from "../../src/account/UserWallet.sol";

import {InteractionContract} from "../../src/interaction/InteractionContract.sol";

import {MockERC20} from "../mocks/MockERC20.sol";
import {MockOracleLCVUSDT} from "../mocks/MockOracleLCVUSDT.sol";

/**
 * @title BondCore30DayPrecise
 * @notice 精确验证30天套餐的收益计算
 * 
 * 测试数据（模拟准确）：
 * - 下单金额：600 U
 * - 30天套餐，日息：1.4%
 * - 下单时间：10:45:20
 * - 第一次复投时间：12:46:09（钱包支付）
 * - 第二次复投时间：14:50:34（余额支付）
 * 
 * 阶段1（1~10天）准时复投（钱包支付）：
 * - 日息 = 600 × 1.4% = 8.4 U
 * - 10天利息 = 84 U
 * - 应复投1 = 42 U（钱包支付）
 * - 日释本金 = 20 U
 * - 10天释放本金 = 200 U
 * - 本金基数1 = 600 − 200 + 42 = 442 U
 * - 可提利息 = 84 U（未扣）
 * 
 * 阶段2（11~20天）准时复投（利息支付）：
 * - 日息基数 = 442 U
 * - 日息 = 6.188 U
 * - 10天利息 = 61.88 U
 * - 应复投2 = 30.94 U（从利息余额扣除）
 * - 日释本金 = 22.1 U
 * - 10天释放本金 = 221 U
 * - 本金基数2 = 600 − 421 + (42 + 30.94) = 251.94 U
 * - 可提利息累计：84 + 61.88 − 30.94 = 114.94 U
 * 
 * 阶段3（21~30天）利息全拿，不复投：
 * - 日息基数 = 251.94 U
 * - 日息 = 3.52716 U
 * - 10天利息 = 35.2716 U（全拿）
 * - 日释本金 = 25.194 U
 * - 10天释放本金 = 251.94 U
 * 
 * 总累计：
 * - 总释放本金 = 200 + 221 + 251.94 = 672.94 U
 * - 总可提利息 = 114.94 + 35.2716 = 150.2116 U
 */
contract BondCore30DayPreciseTest is Test {
    uint256 internal constant ONE = 1e18;
    uint256 internal constant TOLERANCE = 1e15; // 0.001 U 容差

    address factoryOwner = makeAddr("factoryOwner");
    address amOwner = makeAddr("amOwner");
    address bondOwner = makeAddr("bondOwner");
    address user = makeAddr("user");

    MockERC20 eph;
    MockERC20 lcv;
    InteractionContract ic;
    MockOracleLCVUSDT oracle;

    UserWallet walletImpl;
    UserWalletFactory factory;
    AccountManager am;

    BondPackages packages;
    BondCore core;

    function setUp() public {
        eph = new MockERC20("EPH", "EPH");
        lcv = new MockERC20("LCV", "LCV");
        address treasury = makeAddr("treasury");
        address rewardReceiver = makeAddr("rewardReceiver");
        oracle = new MockOracleLCVUSDT();
        oracle.setEPHPriceUSDT(1e18);
        oracle.setLCVPriceUSDT(1e18);

        // 使用代理部署 InteractionContract
        InteractionContract icImpl = new InteractionContract();
        bytes memory icInitData = abi.encodeWithSelector(
            InteractionContract.initialize.selector,
            bondOwner,
            address(eph),
            address(lcv),
            address(oracle),
            treasury,
            rewardReceiver
        );
        ERC1967Proxy icProxy = new ERC1967Proxy(address(icImpl), icInitData);
        ic = InteractionContract(address(icProxy));

        // 使用代理部署 UserWalletFactory
        walletImpl = new UserWallet();
        UserWalletFactory factoryImpl = new UserWalletFactory();
        bytes memory factoryInitData = abi.encodeWithSelector(
            UserWalletFactory.initialize.selector,
            factoryOwner,
            address(walletImpl),
            address(eph),
            address(lcv),
            address(ic)
        );
        ERC1967Proxy factoryProxy = new ERC1967Proxy(address(factoryImpl), factoryInitData);
        factory = UserWalletFactory(address(factoryProxy));

        // 使用代理部署 AccountManager
        AccountManager amImpl = new AccountManager();
        bytes memory amInitData = abi.encodeWithSelector(
            AccountManager.initialize.selector,
            amOwner,
            address(factory)
        );
        ERC1967Proxy amProxy = new ERC1967Proxy(address(amImpl), amInitData);
        am = AccountManager(address(amProxy));

        // 使用代理部署 BondPackages
        BondPackages packagesImpl = new BondPackages();
        bytes memory packagesInitData = abi.encodeWithSelector(
            BondPackages.initialize.selector,
            bondOwner
        );
        ERC1967Proxy packagesProxy = new ERC1967Proxy(address(packagesImpl), packagesInitData);
        packages = BondPackages(address(packagesProxy));
        
        // 设置30天套餐利率为1.4%
        vm.prank(bondOwner);
        packages.setPackage(1, 30, 14e15, true, 300e18);
        
        // 使用代理部署 BondCore
        BondCore coreImpl = new BondCore();
        bytes memory coreInitData = abi.encodeWithSelector(
            BondCore.initialize.selector,
            bondOwner,
            address(am),
            address(packages),
            address(oracle),
            address(eph),
            address(ic)
        );
        ERC1967Proxy coreProxy = new ERC1967Proxy(address(coreImpl), coreInitData);
        core = BondCore(address(coreProxy));
        
        // 设置风控参数
        vm.prank(bondOwner);
        core.setMaxActiveBonds(5);
        
        vm.prank(bondOwner);
        core.setBondAmountLimits(300e18, 1000e18);
        
        vm.prank(bondOwner);
        packages.setBondCore(address(core));

        vm.prank(bondOwner);
        ic.setAuthorizedRecorder(address(core), true);

        vm.prank(bondOwner);
        ic.setBondCore(address(core));

        eph.mint(address(ic), 10_000_000e18);

        // user 注册
        vm.prank(user);
        am.register(address(0));

        address wallet = am.getWallet(user);
        vm.prank(factoryOwner);
        UserWallet(payable(wallet)).addAuthorizedContract(address(core));

        vm.prank(factoryOwner);
        UserWallet(payable(wallet)).addAuthorizedContract(factoryOwner);

        vm.prank(factoryOwner);
        UserWallet(payable(wallet)).addInternalInterestU(10000e18);
        
        eph.mint(user, 10000e18);
        vm.prank(user);
        eph.approve(address(core), type(uint256).max);
    }

    function _logU(string memory label, uint256 value) internal pure {
        console.log(label);
        console.log("  value (wei):", value);
        console.log("  value (U):", value / 1e18);
    }

    /**
     * @notice 精确验证30天套餐完整场景
     * @dev 按照文档提供的精确数据验证
     */
    function test_30day_600U_precise_scenario() public {
        // 下单时间：10:45:20（用时间戳模拟）
        uint256 day1Start = 1000; // 第1天开始
        uint256 orderTime = day1Start + 10 hours + 45 minutes + 20 seconds;
        vm.warp(orderTime);
        
        vm.prank(user);
        uint256 bondId = core.createBond(1, 600e18, true);
        
        console.log("=== Bond Created: 600 U, 1.4% daily ===");
        console.log("Order time:", orderTime);
        
        // ========== 阶段1结束（Day 10）==========
        // 第一次复投时间：12:46:09（第10天后的某个时间点）
        uint256 reinvest1Time = orderTime + 10 days + 2 hours + 49 seconds;
        vm.warp(reinvest1Time);
        
        console.log("\n=== Stage 1 End (Day 10) ===");
        console.log("Reinvest 1 time:", reinvest1Time);
        
        (bool canReinvest1, uint256 reinvestU1, uint256 stage1) = core.canReinvest(bondId);
        assertTrue(canReinvest1, "Should be able to reinvest at day 10");
        assertEq(stage1, 1, "Should be stage 1");
        
        _logU("Reinvest amount (expected 42 U):", reinvestU1);
        assertApproxEqAbs(reinvestU1, 42e18, TOLERANCE, "Stage 1 reinvest should be 42 U");
        
        (uint256 principal1, uint256 interest1) = core.getClaimable(bondId);
        _logU("Released principal (expected 200 U):", principal1);
        _logU("Released interest (expected 84 U):", interest1);
        
        assertApproxEqAbs(principal1, 200e18, TOLERANCE, "Stage 1 principal should be 200 U");
        assertApproxEqAbs(interest1, 84e18, TOLERANCE, "Stage 1 interest should be 84 U");
        
        // 第一次复投：钱包支付（useInternal=false）
        vm.prank(user);
        core.reinvest(bondId, false);
        
        console.log("Stage 1 reinvest completed (wallet payment)");
        
        // ========== 阶段2结束（Day 20）==========
        // 第二次复投时间：14:50:34（第20天后的某个时间点）
        uint256 reinvest2Time = orderTime + 20 days + 4 hours + 5 minutes + 14 seconds;
        vm.warp(reinvest2Time);
        
        console.log("\n=== Stage 2 End (Day 20) ===");
        console.log("Reinvest 2 time:", reinvest2Time);
        
        (bool canReinvest2, uint256 reinvestU2, uint256 stage2) = core.canReinvest(bondId);
        assertTrue(canReinvest2, "Should be able to reinvest at day 20");
        assertEq(stage2, 2, "Should be stage 2");
        
        _logU("Reinvest amount (expected 30.94 U):", reinvestU2);
        // 30.94 U = 30940000000000000000 wei
        assertApproxEqAbs(reinvestU2, 3094e16, 1e17, "Stage 2 reinvest should be ~30.94 U");
        
        (uint256 principal2, uint256 interest2) = core.getClaimable(bondId);
        _logU("Total released principal (expected 421 U):", principal2);
        _logU("Total released interest (expected 145.88 U):", interest2);
        
        // 阶段2累计本金释放 = 200 + 221 = 421 U
        assertApproxEqAbs(principal2, 421e18, 1e18, "Stage 2 total principal should be ~421 U");
        // 阶段2累计利息 = 84 + 61.88 = 145.88 U
        assertApproxEqAbs(interest2, 14588e16, 1e18, "Stage 2 total interest should be ~145.88 U");
        
        // 第二次复投：余额支付（useInternal=true）
        vm.prank(user);
        core.reinvest(bondId, true);
        
        console.log("Stage 2 reinvest completed (balance payment)");
        
        // 复投后检查可提利息
        // 可提利息累计 = 84 + 61.88 - 30.94 = 114.94 U
        (uint256 principalAfterReinvest2, uint256 interestAfterReinvest2) = core.getClaimable(bondId);
        _logU("Interest after reinvest 2 (expected 114.94 U):", interestAfterReinvest2);
        assertApproxEqAbs(interestAfterReinvest2, 11494e16, 1e18, "Interest after reinvest 2 should be ~114.94 U");
        
        // ========== 阶段3结束（Day 30）==========
        uint256 day30End = orderTime + 30 days;
        vm.warp(day30End);
        
        console.log("\n=== Stage 3 End (Day 30) - Final ===");
        
        (bool canReinvest3, , ) = core.canReinvest(bondId);
        assertFalse(canReinvest3, "Should not be able to reinvest at day 30");
        
        (uint256 principalFinal, uint256 interestFinal) = core.getClaimable(bondId);
        
        _logU("Total released principal (expected 672.94 U):", principalFinal);
        _logU("Total released interest (expected 150.2116 U):", interestFinal);
        
        // 总本金释放 = 200 + 221 + 251.94 = 672.94 U
        assertApproxEqAbs(principalFinal, 67294e16, 1e17, "Final principal should be ~672.94 U");
        
        // 总可提利息 = 114.94 + 35.2716 = 150.2116 U
        assertApproxEqAbs(interestFinal, 15021e16, 1e17, "Final interest should be ~150.21 U");
        
        uint256 total = principalFinal + interestFinal;
        _logU("Total claimable:", total);
        
        // ========== 总结 ==========
        console.log("\n=== Summary ===");
        console.log("Initial investment: 600 U");
        console.log("Wallet reinvest (stage 1): 42 U");
        console.log("Balance reinvest (stage 2): 30.94 U (deducted from interest)");
        console.log("Total input: 642 U (600 + 42 wallet payment)");
        _logU("Total output:", total);
        _logU("Net profit:", total - 642e18);
    }

    /**
     * @notice 验证每个阶段的本金基数计算
     */
    function test_principal_base_calculation() public {
        uint256 startTime = 1000;
        vm.warp(startTime);
        
        vm.prank(user);
        uint256 bondId = core.createBond(1, 600e18, true);
        
        console.log("=== Principal Base Calculation ===");
        
        // 阶段1：本金基数 = 600 U
        // 日释本金 = 600 / 30 = 20 U
        // 10天释放 = 200 U
        vm.warp(startTime + 10 days);
        (uint256 p1, ) = core.getClaimable(bondId);
        _logU("Stage 1 released (expected 200 U):", p1);
        assertApproxEqAbs(p1, 200e18, TOLERANCE, "Stage 1 should release 200 U");
        
        vm.prank(user);
        core.reinvest(bondId, false);
        
        // 阶段2：本金基数 = 600 - 200 + 42 = 442 U
        // 日释本金 = 442 / 20 = 22.1 U
        // 10天释放 = 221 U
        // 累计释放 = 200 + 221 = 421 U
        vm.warp(startTime + 20 days);
        (uint256 p2, ) = core.getClaimable(bondId);
        _logU("Stage 2 total released (expected 421 U):", p2);
        assertApproxEqAbs(p2, 421e18, 1e18, "Stage 2 total should be ~421 U");
        
        vm.prank(user);
        core.reinvest(bondId, true);
        
        // 阶段3：本金基数 = 600 - 421 + (42 + 30.94) = 251.94 U
        // 日释本金 = 251.94 / 10 = 25.194 U
        // 10天释放 = 251.94 U
        // 累计释放 = 421 + 251.94 = 672.94 U
        vm.warp(startTime + 30 days);
        (uint256 p3, ) = core.getClaimable(bondId);
        _logU("Stage 3 total released (expected 672.94 U):", p3);
        assertApproxEqAbs(p3, 67294e16, 1e17, "Stage 3 total should be ~672.94 U");
    }

    /**
     * @notice 验证每个阶段的利息计算
     */
    function test_interest_calculation() public {
        uint256 startTime = 1000;
        vm.warp(startTime);
        
        vm.prank(user);
        uint256 bondId = core.createBond(1, 600e18, true);
        
        console.log("=== Interest Calculation ===");
        
        // 阶段1：利息 = 600 × 1.4% × 10 = 84 U
        vm.warp(startTime + 10 days);
        (, uint256 i1) = core.getClaimable(bondId);
        _logU("Stage 1 interest (expected 84 U):", i1);
        assertApproxEqAbs(i1, 84e18, TOLERANCE, "Stage 1 interest should be 84 U");
        
        vm.prank(user);
        core.reinvest(bondId, false);
        
        // 阶段2：利息 = 442 × 1.4% × 10 = 61.88 U
        // 累计利息 = 84 + 61.88 = 145.88 U
        vm.warp(startTime + 20 days);
        (, uint256 i2) = core.getClaimable(bondId);
        _logU("Stage 2 total interest (expected 145.88 U):", i2);
        assertApproxEqAbs(i2, 14588e16, 1e18, "Stage 2 total interest should be ~145.88 U");
        
        vm.prank(user);
        core.reinvest(bondId, true);
        
        // 复投后可提利息 = 145.88 - 30.94 = 114.94 U
        (, uint256 i2AfterReinvest) = core.getClaimable(bondId);
        _logU("Interest after reinvest 2 (expected 114.94 U):", i2AfterReinvest);
        assertApproxEqAbs(i2AfterReinvest, 11494e16, 1e18, "Interest after reinvest should be ~114.94 U");
        
        // 阶段3：利息 = 251.94 × 1.4% × 10 = 35.2716 U
        // 累计可提利息 = 114.94 + 35.2716 = 150.2116 U
        vm.warp(startTime + 30 days);
        (, uint256 i3) = core.getClaimable(bondId);
        _logU("Stage 3 total interest (expected 150.21 U):", i3);
        assertApproxEqAbs(i3, 15021e16, 1e17, "Stage 3 total interest should be ~150.21 U");
    }

    /**
     * @notice 验证复投金额计算
     */
    function test_reinvest_amount_precise() public {
        uint256 startTime = 1000;
        vm.warp(startTime);
        
        vm.prank(user);
        uint256 bondId = core.createBond(1, 600e18, true);
        
        console.log("=== Reinvest Amount Calculation ===");
        
        // 阶段1复投金额 = 84 / 2 = 42 U
        vm.warp(startTime + 10 days);
        (, uint256 reinvest1, ) = core.canReinvest(bondId);
        _logU("Stage 1 reinvest (expected 42 U):", reinvest1);
        assertApproxEqAbs(reinvest1, 42e18, TOLERANCE, "Stage 1 reinvest should be 42 U");
        
        vm.prank(user);
        core.reinvest(bondId, false);
        
        // 阶段2复投金额 = 61.88 / 2 = 30.94 U
        vm.warp(startTime + 20 days);
        (, uint256 reinvest2, ) = core.canReinvest(bondId);
        _logU("Stage 2 reinvest (expected 30.94 U):", reinvest2);
        assertApproxEqAbs(reinvest2, 3094e16, 1e17, "Stage 2 reinvest should be ~30.94 U");
    }

    /**
     * @notice 验证每日释放本金
     */
    function test_daily_principal_release() public {
        uint256 startTime = 1000;
        vm.warp(startTime);
        
        vm.prank(user);
        uint256 bondId = core.createBond(1, 600e18, true);
        
        console.log("=== Daily Principal Release ===");
        
        // 阶段1：日释本金 = 600 / 30 = 20 U
        vm.warp(startTime + 1 days);
        (uint256 p1d, ) = core.getClaimable(bondId);
        _logU("Day 1 principal (expected 20 U):", p1d);
        assertApproxEqAbs(p1d, 20e18, TOLERANCE, "Day 1 should release 20 U");
        
        vm.warp(startTime + 5 days);
        (uint256 p5d, ) = core.getClaimable(bondId);
        _logU("Day 5 principal (expected 100 U):", p5d);
        assertApproxEqAbs(p5d, 100e18, TOLERANCE, "Day 5 should release 100 U");
        
        // 完成阶段1复投
        vm.warp(startTime + 10 days);
        vm.prank(user);
        core.reinvest(bondId, false);
        
        // 阶段2：日释本金 = 442 / 20 = 22.1 U
        vm.warp(startTime + 11 days);
        (uint256 p11d, ) = core.getClaimable(bondId);
        uint256 stage2Day1 = p11d - 200e18; // 减去阶段1的200U
        _logU("Stage 2 Day 1 principal (expected 22.1 U):", stage2Day1);
        assertApproxEqAbs(stage2Day1, 221e17, 1e17, "Stage 2 Day 1 should release ~22.1 U");
    }
}
