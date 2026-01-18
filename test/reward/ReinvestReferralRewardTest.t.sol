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
import {RewardDistributor} from "../../src/reward/RewardDistributor.sol";
import {ReferralReward} from "../../src/reward/ReferralReward.sol";
import {OnchainRewardsController} from "../../src/reward/OnchainRewardsController.sol";
import {LCVToken} from "../../src/tokens/LCVToken.sol";

import {MockERC20} from "../mocks/MockERC20.sol";
import {MockOracleLCVUSDT} from "../mocks/MockOracleLCVUSDT.sol";
import {MockV2PairSwap} from "../mocks/MockV2PairSwap.sol";

/**
 * @title ReinvestReferralRewardTest
 * @notice 测试复投时动态奖励（推荐奖励）是否正确分配
 * 
 * 测试场景：
 * 1. 用户A注册，推荐人为用户B
 * 2. 用户A下单 -> 应该记录 dayActivityU
 * 3. 用户A复投 -> 应该记录 dayActivityU（复投也计入动态奖励）
 * 4. T+1 触发兑付 -> ReferralReward 应该给用户B分配推荐奖励
 */
contract ReinvestReferralRewardTest is Test {
    uint256 internal constant ONE = 1e18;

    address factoryOwner = makeAddr("factoryOwner");
    address amOwner = makeAddr("amOwner");
    address bondOwner = makeAddr("bondOwner");
    address lcvOwner = makeAddr("lcvOwner");
    address liquidityReceiver = makeAddr("liquidityReceiver");
    address treasury = makeAddr("treasury");
    address lpReceiver = makeAddr("lpReceiver");
    address dynamicTaxReceiver = makeAddr("dynamicTaxReceiver");

    // 用户A（下单/复投者）
    address userA = makeAddr("userA");
    // 用户B（推荐人，应该收到推荐奖励）
    address userB = makeAddr("userB");

    MockERC20 eph;
    MockOracleLCVUSDT oracle;
    LCVToken lcv;
    MockV2PairSwap pair;
    InteractionContract ic;
    RewardDistributor rd;
    ReferralReward rr;
    OnchainRewardsController orc;

    UserWallet impl;
    UserWalletFactory factory;
    AccountManager am;
    BondPackages packages;
    BondCore core;

    address walletA;
    address walletB;

    function setUp() public {
        eph = new MockERC20("EPH", "EPH");
        oracle = new MockOracleLCVUSDT();
        oracle.setEPHPriceUSDT(1e18);
        oracle.setLCVPriceUSDT(1e18);

        // 部署 LCVToken
        LCVToken lcvImpl = new LCVToken();
        bytes memory lcvInitData = abi.encodeWithSelector(
            LCVToken.initialize.selector,
            lcvOwner,
            liquidityReceiver
        );
        ERC1967Proxy lcvProxy = new ERC1967Proxy(address(lcvImpl), lcvInitData);
        lcv = LCVToken(address(lcvProxy));
        vm.prank(lcvOwner);
        lcv.setInteractionContract(makeAddr("dummyIC"));

        pair = new MockV2PairSwap(address(lcv), address(eph));

        // 部署 InteractionContract
        InteractionContract icImpl = new InteractionContract();
        bytes memory icInitData = abi.encodeWithSelector(
            InteractionContract.initialize.selector,
            bondOwner,
            address(eph),
            address(lcv),
            address(oracle),
            treasury,
            makeAddr("tmpRR")
        );
        ERC1967Proxy icProxy = new ERC1967Proxy(address(icImpl), icInitData);
        ic = InteractionContract(address(icProxy));
        vm.prank(bondOwner);
        ic.setPriceImpactBps(10_000);

        // 部署 RewardDistributor
        RewardDistributor rdImpl = new RewardDistributor();
        bytes memory rdInitData = abi.encodeWithSelector(
            RewardDistributor.initialize.selector,
            bondOwner,
            address(lcv),
            address(ic)
        );
        ERC1967Proxy rdProxy = new ERC1967Proxy(address(rdImpl), rdInitData);
        rd = RewardDistributor(address(rdProxy));

        vm.startPrank(bondOwner);
        rd.setLPReceiver(lpReceiver);
        rd.setDynamicTaxReceiver(dynamicTaxReceiver);
        ic.setRewardReceiver(address(rd));
        vm.stopPrank();

        vm.startPrank(lcvOwner);
        lcv.setPair(address(pair));
        lcv.setBuyEnabled(true);
        lcv.setTaxExempt(address(ic), true);
        lcv.setTaxExempt(liquidityReceiver, true);
        vm.stopPrank();

        vm.prank(liquidityReceiver);
        lcv.transfer(address(pair), 1_000_000e18);
        eph.mint(address(pair), 100_000e18);
        pair.sync();

        // 部署 UserWalletFactory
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

        // 部署 AccountManager
        AccountManager amImpl = new AccountManager();
        bytes memory amInitData = abi.encodeWithSelector(
            AccountManager.initialize.selector,
            amOwner,
            address(factory)
        );
        ERC1967Proxy amProxy = new ERC1967Proxy(address(amImpl), amInitData);
        am = AccountManager(address(amProxy));

        // 部署 OnchainRewardsController
        OnchainRewardsController orcImpl = new OnchainRewardsController();
        bytes memory orcInitData = abi.encodeWithSelector(
            OnchainRewardsController.initialize.selector,
            bondOwner,
            address(am)
        );
        ERC1967Proxy orcProxy = new ERC1967Proxy(address(orcImpl), orcInitData);
        orc = OnchainRewardsController(address(orcProxy));

        // 部署 ReferralReward
        ReferralReward rrImpl = new ReferralReward();
        bytes memory rrInitData = abi.encodeWithSelector(
            ReferralReward.initialize.selector,
            bondOwner,
            address(lcv),
            address(rd),
            address(am),
            address(orc)
        );
        ERC1967Proxy rrProxy = new ERC1967Proxy(address(rrImpl), rrInitData);
        rr = ReferralReward(address(rrProxy));

        // 配置 RewardDistributor 使用 ReferralReward
        vm.prank(bondOwner);
        rd.setReferralReward(address(rr));

        // 部署 BondPackages
        BondPackages packagesImpl = new BondPackages();
        bytes memory packagesInitData = abi.encodeWithSelector(
            BondPackages.initialize.selector,
            bondOwner
        );
        ERC1967Proxy packagesProxy = new ERC1967Proxy(address(packagesImpl), packagesInitData);
        packages = BondPackages(address(packagesProxy));

        // 部署 BondCore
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

        vm.prank(bondOwner);
        core.setMaxActiveBonds(5);
        vm.prank(bondOwner);
        core.setBondAmountLimits(300e18, 1000e18);
        vm.prank(bondOwner);
        packages.setBondCore(address(core));

        // 配置 BondCore 使用 OnchainRewardsController
        vm.prank(bondOwner);
        core.setRewardsController(address(orc));
        vm.prank(bondOwner);
        orc.setBondCore(address(core));

        // 配置 ReferralReward 使用 BondCore（检查活跃订单）
        vm.prank(bondOwner);
        rr.setBondCore(address(core));
        vm.prank(bondOwner);
        rr.setTreasury(treasury);

        vm.startPrank(bondOwner);
        ic.setAuthorizedRecorder(address(core), true);
        ic.setBondCore(address(core));
        vm.stopPrank();

        eph.mint(address(ic), 1_000_000e18);

        // 注册用户B（推荐人）- 先注册，没有推荐人
        vm.prank(userB);
        am.register(address(0));
        walletB = am.getWallet(userB);
        
        // 给用户B一些余额，让他可以下单（这样他才有活跃订单，才能收到推荐奖励）
        vm.startPrank(factoryOwner);
        UserWallet(payable(walletB)).addAuthorizedContract(address(core));
        UserWallet(payable(walletB)).addAuthorizedContract(factoryOwner);
        UserWallet(payable(walletB)).addInternalInterestU(1000e18);
        vm.stopPrank();

        // 注册用户A，推荐人为用户B
        vm.prank(userA);
        am.register(userB);
        walletA = am.getWallet(userA);
        vm.startPrank(factoryOwner);
        UserWallet(payable(walletA)).addAuthorizedContract(address(core));
        UserWallet(payable(walletA)).addAuthorizedContract(factoryOwner);
        UserWallet(payable(walletA)).addInternalInterestU(1000e18);
        vm.stopPrank();
    }

    /**
     * @notice 测试：复投时动态奖励（推荐奖励）是否正确记录和分配
     */
    function test_reinvest_records_activity_and_referrer_gets_reward() public {
        uint256 startTime = 86400 * 100; // day 100
        vm.warp(startTime);
        uint256 createDay = block.timestamp / 86400;
        assertEq(createDay, 100, "createDay should be 100");

        // 用户B先下单（这样他才有活跃订单，才能收到推荐奖励）
        vm.prank(userB);
        core.createBond(1, 300e18, true);

        // 用户A下单
        vm.prank(userA);
        uint256 bondIdA = core.createBond(1, 300e18, true);

        // 检查下单时的 dayActivityU
        uint256 activityAfterCreate = orc.dayActivityU(createDay, userA);
        console.log("Activity after createBond:", activityAfterCreate);
        assertEq(activityAfterCreate, 300e18, "createBond should record 300U activity");

        // 10 天后复投 - 使用 warp 到绝对时间
        vm.warp(86400 * 110);
        
        // 使用 InteractionContract 的 currentDay() 来验证
        uint256 icCurrentDay = ic.currentDay();
        console.log("IC currentDay:", icCurrentDay);
        
        (, uint256 reinvestU,) = core.canReinvest(bondIdA);
        console.log("Reinvest amount:", reinvestU);
        assertEq(reinvestU, 18e18, "reinvestU should be 18e18");

        // 复投前的 dayActivityU (使用 IC 的 currentDay)
        uint256 activityBeforeReinvest = orc.dayActivityU(icCurrentDay, userA);
        console.log("Activity before reinvest on day", icCurrentDay, ":", activityBeforeReinvest);

        // 执行复投
        vm.prank(userA);
        core.reinvest(bondIdA, true);

        // 检查复投后的 dayActivityU
        uint256 activityAfterReinvest = orc.dayActivityU(icCurrentDay, userA);
        console.log("Activity after reinvest on day", icCurrentDay, ":", activityAfterReinvest);
        
        // ✅ 关键断言：复投应该记录 dayActivityU
        assertEq(activityAfterReinvest, reinvestU, "reinvest should record activity");

        // 检查 dailyReinvestU
        uint256 dailyReinvestU = ic.dailyReinvestU(icCurrentDay);
        console.log("dailyReinvestU:", dailyReinvestU);
        assertEq(dailyReinvestU, reinvestU, "dailyReinvestU should equal reinvestU");

        // 给 IC 足够的 EPH 和 LCV
        eph.mint(address(ic), reinvestU);
        vm.prank(liquidityReceiver);
        lcv.transfer(address(ic), reinvestU * 2);

        // T+1 触发兑付
        vm.warp(86400 * 111 + 1);
        ic.triggerDailyRedemption(icCurrentDay);

        // 检查 RD 收到了 LCV
        uint256 rdAvailable = rd.dayAvailable(icCurrentDay);
        console.log("RD dayAvailable:", rdAvailable);
        assertGt(rdAvailable, 0, "RD should have available LCV");

        // finalizeDay 拆分奖励
        vm.prank(bondOwner);
        rd.finalizeDay(icCurrentDay);

        // 检查 ReferralReward 收到了 LCV
        uint256 rrBalance = lcv.balanceOf(address(rr));
        console.log("RR LCV balance:", rrBalance);
        assertGt(rrBalance, 0, "RR should have LCV");

        // 检查 RR 的 kindAvailable
        uint256 directAvail = rr.kindAvailable(icCurrentDay, 2); // KIND_REF_DIRECT
        uint256 indirectAvail = rr.kindAvailable(icCurrentDay, 3); // KIND_REF_INDIRECT
        console.log("RR direct available:", directAvail);
        console.log("RR indirect available:", indirectAvail);
        assertGt(directAvail, 0, "RR should have direct reward available");

        // 计算推荐奖励
        rr.computeDay(icCurrentDay, 100);

        // 检查用户B（推荐人）的 pending
        uint256 pendingB = rr.pending(icCurrentDay, 2, walletB); // KIND_REF_DIRECT
        console.log("UserB pending direct reward:", pendingB);
        
        // ✅ 关键断言：推荐人应该收到推荐奖励
        assertGt(pendingB, 0, "Referrer should have pending reward from reinvest activity");
    }

    /**
     * @notice 测试：只下单不复投时，推荐人也应该收到奖励
     */
    function test_createBond_records_activity_and_referrer_gets_reward() public {
        uint256 startTime = 86400 * 100;
        vm.warp(startTime);
        uint256 createDay = block.timestamp / 86400;

        // 用户B先下单
        vm.prank(userB);
        core.createBond(1, 300e18, true);

        // 用户A下单
        vm.prank(userA);
        core.createBond(1, 300e18, true);

        // 检查 dayActivityU
        uint256 activityA = orc.dayActivityU(createDay, userA);
        console.log("UserA activity:", activityA);
        assertEq(activityA, 300e18, "createBond should record activity");

        // 检查 dailyReinvestU（下单也应该记录）
        uint256 dailyReinvestU = ic.dailyReinvestU(createDay);
        console.log("dailyReinvestU:", dailyReinvestU);
        // 两个用户各下单 300U
        assertEq(dailyReinvestU, 600e18, "dailyReinvestU should include both users");

        // 给 IC 足够的资源
        eph.mint(address(ic), dailyReinvestU);
        vm.prank(liquidityReceiver);
        lcv.transfer(address(ic), dailyReinvestU * 2);

        // T+1 触发兑付
        vm.warp((createDay + 1) * 86400 + 1);
        ic.triggerDailyRedemption(createDay);

        // finalizeDay
        vm.prank(bondOwner);
        rd.finalizeDay(createDay);

        // 计算推荐奖励
        rr.computeDay(createDay, 100);

        // 检查用户B的 pending
        uint256 pendingB = rr.pending(createDay, 2, walletB);
        console.log("UserB pending from createBond:", pendingB);
        assertGt(pendingB, 0, "Referrer should have pending reward from createBond activity");
    }
}
