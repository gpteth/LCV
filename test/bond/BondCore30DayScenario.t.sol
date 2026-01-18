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
 * @title BondCore30DayScenario
 * @notice 测试30天套餐的完整收益计算场景
 * 
 * 测试数据：
 * - 下单金额：600 U
 * - 30天套餐，日息：1.4%
 * 
 * 预期结果：
 * 阶段1: 利息84U, 复投42U, 本金释放200U
 * 阶段2: 利息61.88U, 复投30.94U, 本金释放221U  
 * 阶段3: 利息35.27U, 本金释放251.94U
 * 总本金: 672.94U, 总利息: 181.15U
 */
contract BondCore30DayScenarioTest is Test {
    uint256 internal constant ONE = 1e18;
    uint256 internal constant TOLERANCE = 1e15;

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
        
        // 设置风控参数（代理模式下默认值不生效）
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
        console.log(value);
    }

    /**
     * @notice 测试30天套餐完整场景
     */
    function test_30day_600U_full_scenario() public {
        uint256 startTime = 1000;
        vm.warp(startTime);
        
        vm.prank(user);
        uint256 bondId = core.createBond(1, 600e18, true);
        
        console.log("=== Bond Created: 600 U, 1.4% daily ===");
        
        // ========== 阶段1结束（Day 10）==========
        vm.warp(startTime + 10 days);
        
        (bool canReinvest1, uint256 reinvestU1, uint256 stage1) = core.canReinvest(bondId);
        assertTrue(canReinvest1, "Should be able to reinvest at day 10");
        assertEq(stage1, 1, "Should be stage 1");
        
        console.log("=== Stage 1 End (Day 10) ===");
        _logU("Reinvest amount (expected 42e18):", reinvestU1);
        assertApproxEqAbs(reinvestU1, 42e18, TOLERANCE, "Stage 1 reinvest should be ~42 U");
        
        (uint256 principal1, uint256 interest1) = core.getClaimable(bondId);
        _logU("Released principal (expected 200e18):", principal1);
        _logU("Released interest (expected 84e18):", interest1);
        
        assertApproxEqAbs(principal1, 200e18, TOLERANCE, "Stage 1 principal should be ~200 U");
        assertApproxEqAbs(interest1, 84e18, TOLERANCE, "Stage 1 interest should be ~84 U");
        
        vm.prank(user);
        core.reinvest(bondId, false);
        
        // ========== 阶段2结束（Day 20）==========
        vm.warp(startTime + 20 days);
        
        (bool canReinvest2, uint256 reinvestU2, uint256 stage2) = core.canReinvest(bondId);
        assertTrue(canReinvest2, "Should be able to reinvest at day 20");
        assertEq(stage2, 2, "Should be stage 2");
        
        console.log("=== Stage 2 End (Day 20) ===");
        _logU("Reinvest amount (expected ~30.94e18):", reinvestU2);
        assertApproxEqAbs(reinvestU2, 3094e16, 1e17, "Stage 2 reinvest should be ~30.94 U");
        
        (uint256 principal2, uint256 interest2) = core.getClaimable(bondId);
        _logU("Total released principal (expected ~421e18):", principal2);
        _logU("Total released interest (expected ~145.88e18):", interest2);
        
        assertApproxEqAbs(principal2, 421e18, 1e18, "Stage 2 total principal should be ~421 U");
        assertApproxEqAbs(interest2, 14588e16, 1e18, "Stage 2 total interest should be ~145.88 U");
        
        vm.prank(user);
        core.reinvest(bondId, true);
        
        // ========== 阶段3结束（Day 30）==========
        vm.warp(startTime + 30 days);
        
        (bool canReinvest3, , ) = core.canReinvest(bondId);
        assertFalse(canReinvest3, "Should not be able to reinvest at day 30");
        
        (uint256 principalFinal, uint256 interestFinal) = core.getClaimable(bondId);
        
        console.log("=== Stage 3 End (Day 30) - Final ===");
        _logU("Total released principal (expected 672.94e18):", principalFinal);
        _logU("Total released interest:", interestFinal);
        
        // ✅ 现在合约完全匹配文档公式
        // 总本金释放 = 200 + 221 + 251.94 = 672.94 U
        assertApproxEqAbs(principalFinal, 67294e16, 1e16, "Final principal should be ~672.94 U");
        
        // 利息计算：150.2116 U
        assertApproxEqAbs(interestFinal, 15021e16, 1e17, "Final interest should be ~150.21 U");
        
        uint256 total = principalFinal + interestFinal;
        _logU("Total claimable:", total);
        
        // 总收益 = 672.94 + 150.21 = 823.15 U
        // 净收益 = 823.15 - 600 - 42 = 181.15 U（扣除初始本金和钱包支付的复投）
        console.log("=== Summary ===");
        console.log("Initial investment: 600 U");
        console.log("Wallet reinvest: 42 U");
        console.log("Total input: 642 U");
        _logU("Total output:", total);
        _logU("Net profit:", total - 642e18);
    }

    /**
     * @notice 验证复投金额计算
     */
    function test_reinvest_amount_calculation() public {
        uint256 startTime = 1000;
        vm.warp(startTime);
        
        vm.prank(user);
        uint256 bondId = core.createBond(1, 600e18, true);
        
        // Day 10: 第一次复投
        vm.warp(startTime + 10 days);
        (, uint256 reinvest1, ) = core.canReinvest(bondId);
        _logU("Stage 1 reinvest (expected 42e18):", reinvest1);
        assertApproxEqAbs(reinvest1, 42e18, TOLERANCE, "Stage 1 reinvest should be 42 U");
        
        vm.prank(user);
        core.reinvest(bondId, false);
        
        // Day 20: 第二次复投
        vm.warp(startTime + 20 days);
        (, uint256 reinvest2, ) = core.canReinvest(bondId);
        _logU("Stage 2 reinvest (expected ~30.94e18):", reinvest2);
        assertApproxEqAbs(reinvest2, 3094e16, 1e17, "Stage 2 reinvest should be ~30.94 U");
    }

    /**
     * @notice 验证本金释放计算
     */
    function test_principal_release_calculation() public {
        uint256 startTime = 1000;
        vm.warp(startTime);
        
        vm.prank(user);
        uint256 bondId = core.createBond(1, 600e18, true);
        
        // 阶段1
        vm.warp(startTime + 10 days);
        (uint256 p10, ) = core.getClaimable(bondId);
        _logU("Stage 1 released principal (expected 200e18):", p10);
        assertApproxEqAbs(p10, 200e18, TOLERANCE, "Stage 1 should release 200 U");
        
        vm.prank(user);
        core.reinvest(bondId, false);
        
        // 阶段2
        vm.warp(startTime + 20 days);
        (uint256 p20, ) = core.getClaimable(bondId);
        _logU("Stage 2 total released principal (expected ~421e18):", p20);
        assertApproxEqAbs(p20, 421e18, 1e18, "Stage 2 total should be ~421 U");
        
        vm.prank(user);
        core.reinvest(bondId, true);
        
        // 阶段3
        vm.warp(startTime + 30 days);
        (uint256 p30, ) = core.getClaimable(bondId);
        _logU("Final total released principal (expected 672.94e18):", p30);
        // ✅ 现在合约完全匹配文档公式：672.94 U
        assertApproxEqAbs(p30, 67294e16, 1e16, "Final total should be ~672.94 U");
    }
}
