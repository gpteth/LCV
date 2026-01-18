// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Test} from "forge-std/Test.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";

import {BondCore} from "../../src/bond/BondCore.sol";
import {BondPackages} from "../../src/bond/BondPackages.sol";

import {AccountManager} from "../../src/account/AccountManager.sol";
import {UserWalletFactory} from "../../src/account/UserWalletFactory.sol";
import {UserWallet} from "../../src/account/UserWallet.sol";

import {InteractionContract} from "../../src/interaction/InteractionContract.sol";

import {MockERC20} from "../mocks/MockERC20.sol";
import {MockOracleLCVUSDT} from "../mocks/MockOracleLCVUSDT.sol";

contract BondCoreTest is Test {
    uint256 internal constant ONE = 1e18;

    address factoryOwner = makeAddr("factoryOwner");
    address amOwner = makeAddr("amOwner");
    address bondOwner = makeAddr("bondOwner");

    address user = makeAddr("user");

    MockERC20 eph;
    MockERC20 lcv;
    InteractionContract ic;
    MockOracleLCVUSDT oracle;

    UserWallet impl;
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
        impl = new UserWallet();
        UserWalletFactory factoryImpl = new UserWalletFactory();
        bytes memory factoryInitData = abi.encodeWithSelector(
            UserWalletFactory.initialize.selector,
            factoryOwner,
            address(impl),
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

        // 绑定 BondCore
        vm.prank(bondOwner);
        packages.setBondCore(address(core));

        vm.prank(bondOwner);
        ic.setAuthorizedRecorder(address(core), true);

        vm.prank(bondOwner);
        ic.setBondCore(address(core));

        eph.mint(address(ic), 1_000_000e18);

        vm.prank(user);
        am.register(address(0));

        address wallet = am.getWallet(user);
        vm.prank(factoryOwner);
        UserWallet(payable(wallet)).addAuthorizedContract(address(core));

        vm.prank(factoryOwner);
        UserWallet(payable(wallet)).addAuthorizedContract(factoryOwner);

        vm.prank(factoryOwner);
        UserWallet(payable(wallet)).addInternalInterestU(1000e18);
    }

    function test_createBond_useInternal_happy_path() public {
        vm.warp(1000);

        vm.prank(user);
        uint256 bondId = core.createBond(0, 300e18, true);

        (address owner_, uint8 packageId, uint256 principalU,, uint256 dailyRateWad, uint256 claimedP, uint256 claimedI) =
            core.bonds(bondId);

        assertEq(owner_, user);
        assertEq(packageId, 0);
        assertEq(principalU, 300e18);
        assertEq(dailyRateWad, 6e15);
        assertEq(claimedP, 0);
        assertEq(claimedI, 0);
    }

    function test_createBond_useExternal_splits_90_10_to_ic_and_treasury() public {
        vm.warp(1000);

        eph.mint(user, 1000e18);
        vm.prank(user);
        eph.approve(address(core), type(uint256).max);

        address treasury = ic.treasury();
        uint256 icBefore = eph.balanceOf(address(ic));
        uint256 treBefore = eph.balanceOf(treasury);

        vm.prank(user);
        core.createBond(0, 300e18, false);

        uint256 icAfter = eph.balanceOf(address(ic));
        uint256 treAfter = eph.balanceOf(treasury);

        assertEq(icAfter - icBefore, 270e18);
        assertEq(treAfter - treBefore, 30e18);
    }

    function test_claimPrincipal_and_interest_sends_to_userwallet() public {
        vm.warp(1000);
        vm.prank(user);
        uint256 bondId = core.createBond(0, 300e18, true);

        vm.warp(1000 + 1 days);

        address wallet = am.getWallet(user);
        uint256 before = eph.balanceOf(wallet);

        vm.prank(user);
        core.claimPrincipal(bondId);
        assertEq(eph.balanceOf(wallet), before + 30e18);

        before = eph.balanceOf(wallet);
        vm.prank(user);
        core.claimInterest(bondId);
        assertEq(eph.balanceOf(wallet), before + 18e17);
    }

    function test_reinvest_and_skip_affects_interest_for_pkg1() public {
        vm.warp(1000);
        vm.prank(user);
        uint256 bondId = core.createBond(1, 300e18, true);

        vm.warp(1000 + 10 days);
        (bool ok, uint256 reinvestU, uint256 stage) = core.canReinvest(bondId);
        assertTrue(ok);
        assertEq(stage, 1);
        assertGt(reinvestU, 0);

        vm.prank(user);
        core.skipReinvest(bondId);

        vm.warp(1000 + 20 days);
        (, uint256 interestU) = core.getClaimable(bondId);
        assertEq(interestU, 36e18);
    }

    function test_pkg1_on_time_reinvest_matches_doc_stage2_principal_and_interest() public {
        vm.warp(1000);
        vm.prank(user);
        uint256 bondId = core.createBond(1, 300e18, true);

        vm.warp(1000 + 10 days);
        (bool ok, uint256 reinvestU, uint256 stage) = core.canReinvest(bondId);
        assertTrue(ok);
        assertEq(stage, 1);
        assertEq(reinvestU, 18e18);

        vm.prank(user);
        core.reinvest(bondId, true);

        vm.warp(1000 + 20 days);
        (uint256 principalU, uint256 interestU) = core.getClaimable(bondId);
        // 按文档公式：阶段1释放100U，阶段2释放109U，共209U
        assertEq(principalU, 209e18);
        // 利息：stage1: 36U - 18U(复投扣除) + stage2: 26.16U = 44.16U
        // 复投使用 useInternal=true，所以复投金额从可领取利息中扣除
        assertEq(interestU, 4416e16);
    }

    function test_pkg1_delayed_reinvest_penalizes_stage2_interest() public {
        vm.warp(1000);
        vm.prank(user);
        uint256 bondId = core.createBond(1, 300e18, true);

        vm.warp(1000 + 15 days);
        vm.prank(user);
        core.reinvest(bondId, true);

        vm.warp(1000 + 20 days);
        (, uint256 interestU) = core.getClaimable(bondId);
        // 延迟复投惩罚：
        // - 阶段1利息 36U - 18U(复投扣除) = 18U
        // - 延迟天数 = 15 - 10 - 1 = 4天（复投当天开始有利息）
        // - 利息天数 = 10 - 4 = 6天
        // - 延迟期间释放本金 = 10.9 * 4 = 43.6U
        // - 利息基数 = 218 - 43.6 = 174.4U
        // - 阶段2利息 = 174.4 * 1.2% * 6 = 12.5568U
        // - 总利息 = 18 + 12.5568 ≈ 30.56U
        assertEq(interestU, 30556800000000000000);
    }

    function test_reinvest_records_dailyReinvestU_in_interactionContract() public {
        vm.warp(1000);
        vm.prank(user);
        uint256 bondId = core.createBond(1, 300e18, true);

        vm.warp(1000 + 10 days);
        (, uint256 reinvestU, uint256 stage) = core.canReinvest(bondId);
        assertEq(stage, 1);
        assertEq(reinvestU, 18e18);

        uint256 day = block.timestamp / 1 days;
        uint256 beforeU = ic.dailyReinvestU(day);

        vm.prank(user);
        core.reinvest(bondId, true);

        uint256 afterU = ic.dailyReinvestU(day);
        // 复投金额全额记账（不再乘比例）
        assertEq(afterU, beforeU + reinvestU);
    }
}
