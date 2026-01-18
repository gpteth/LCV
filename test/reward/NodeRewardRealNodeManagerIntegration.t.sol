// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Test.sol";

import {MockERC20} from "../mocks/MockERC20.sol";
import {MockInteractionContract} from "../mocks/MockInteractionContract.sol";

import {UserWallet} from "../../src/account/UserWallet.sol";
import {UserWalletFactory} from "../../src/account/UserWalletFactory.sol";
import {AccountManager} from "../../src/account/AccountManager.sol";
import {NodeManager} from "../../src/node/NodeManager.sol";

import {RewardDistributor} from "../../src/reward/RewardDistributor.sol";
import {NodeReward} from "../../src/reward/NodeReward.sol";

/**
 * @notice 集成测试：让 B2 的 NodeReward 读取真实 NodeManager（而不是 Mock）
 *
 * 闭环目标：
 * - AccountManager.register → 创建真实 UserWallet(代理)
 * - NodeManager.recordPurchase → 产生 holders/权重/份额
 * - RewardDistributor.finalizeDay → 把节点桶(小5%+大3%)转给 NodeReward 并回调 notifyDay
 * - NodeReward.computeDay → 读取 NodeManager holders 分批计算 pending
 * - 用户 claim → LCV 打到 UserWallet，并能成功 recordDappLCV（靠 interaction.rewardRecorders 授权 NodeReward）
 */
contract NodeRewardRealNodeManagerIntegrationTest is Test {
    address owner = makeAddr("owner");
    address alice = makeAddr("alice");
    address bob = makeAddr("bob");

    address lp = makeAddr("lp");
    address tax = makeAddr("tax");

    // tokens
    MockERC20 eph;
    MockERC20 lcv;

    // core
    MockInteractionContract ic;
    UserWalletFactory factory;
    AccountManager am;
    NodeManager nm;
    RewardDistributor rd;
    NodeReward nr;

    // helper: as "purchase entry contract"
    address purchaseCaller = makeAddr("purchaseCaller");

    function setUp() public {
        eph = new MockERC20("EPH", "EPH");
        lcv = new MockERC20("LCV", "LCV");

        // 先部署一个 mock interaction（UserWallet.recordDappLCV 会查它的 rewardReceiver/rewardRecorders）
        ic = new MockInteractionContract(address(0xBEEF));

        // 部署钱包工厂 + 账号管理 + 节点管理（都用 owner 作为 Ownable.owner）
        vm.startPrank(owner);
        UserWallet impl = new UserWallet();
        factory = new UserWalletFactory();
        factory.initialize(owner, address(impl), address(eph), address(lcv), address(ic));
        am = new AccountManager();
        am.initialize(owner, address(factory));

        nm = new NodeManager();
        nm.initialize(owner, address(am), address(lcv));
        am.setNodeManager(address(nm)); // 让 NodeManager 能 bumpLevelToAtLeast

        // 配置节点：小/大各自 maxSupply 与 rewardWeight（权重只是用来算分配比例）
        nm.setNodeConfig(0, 1_000, 1); // SMALL: weight=1
        nm.setNodeConfig(1, 1_000, 2); // BIG: weight=2

        // 允许 purchaseCaller 调用 recordPurchase
        nm.setPurchaseCaller(purchaseCaller, true);
        vm.stopPrank();

        // 注册用户（AccountManager.register 会创建 UserWallet 代理）
        vm.prank(alice);
        am.register(address(0));
        vm.prank(bob);
        am.register(address(0));

        // 部署 RD / NodeReward
        rd = new RewardDistributor();
        rd.initialize(owner, address(lcv), address(ic));
        nr = new NodeReward();
        nr.initialize(owner, address(lcv), address(rd), address(nm));

        // RD 配置
        vm.startPrank(owner);
        rd.setLPReceiver(lp);
        rd.setDynamicTaxReceiver(tax);
        rd.setNodeReward(address(nr));
        vm.stopPrank();

        // 让 UserWallet 允许 NodeReward 记 DAPP 成本：把 NodeReward 加到 interaction.rewardRecorders 白名单
        // （UserWallet.recordDappLCV 允许：interaction 本体 / rewardReceiver / rewardRecorders）
        ic.setRewardReceiver(address(rd));
        ic.setRewardRecorder(address(nr), true);

        // 造节点数据：alice 只买小节点，bob 只买大节点（这样断言更直观：各自 100%）
        vm.startPrank(purchaseCaller);
        nm.recordPurchase(alice, 0, 10); // smallShares=10
        nm.recordPurchase(bob, 1, 5); // bigShares=5
        vm.stopPrank();
    }

    function test_nodeReward_reads_real_nodeManager_and_claim_records_dapp_cost() public {
        uint256 day = 7;
        uint256 total = 1000e18;
        uint256 priceU = 2e18;

        // 把当天总奖励打给 RD 并 notify（必须由 interaction 调用）
        lcv.mint(address(rd), total);
        vm.prank(address(ic));
        rd.notifyDailyRewards(day, total, priceU);

        // finalize：节点桶转给 NodeReward，并回调 NodeReward.notifyDay
        vm.prank(owner);
        rd.finalizeDay(day);

        uint256 nodeSmall = (total * 500) / 10_000;
        uint256 nodeBig = (total * 300) / 10_000;

        assertEq(lcv.balanceOf(address(nr)), nodeSmall + nodeBig, "NodeReward should receive node buckets");
        assertEq(nr.kindAvailable(day, 0), nodeSmall, "small kind pool");
        assertEq(nr.kindAvailable(day, 1), nodeBig, "big kind pool");

        // 计算（NodeReward 会调用真实 NodeManager 的 holdersCount/getHolders/userNodes/nodeConfigs/totalWeight）
        vm.prank(owner);
        nr.computeDay(day, 100);

        // 领取：必须由钱包所属 user 发起
        address wAlice = am.getWallet(alice);
        address wBob = am.getWallet(bob);
        assertTrue(wAlice != address(0) && wBob != address(0), "wallets should exist");

        // alice 领小节点：她应得 100%（因为只有她有 smallShares）
        vm.prank(alice);
        nr.claim(day, 0, wAlice);
        assertEq(lcv.balanceOf(wAlice), nodeSmall, "alice wallet should receive small pool");

        // 并且钱包里 DAPP 来源记账应该同步更新（dappSourceLCVBalance + totalCostU）
        assertEq(UserWallet(wAlice).dappSourceLCVBalance(), nodeSmall, "dapp LCV balance tracked");
        assertEq(UserWallet(wAlice).dappSourceTotalCostU(), (nodeSmall * priceU) / 1e18, "dapp total cost U tracked");

        // bob 领大节点：他应得 100%
        vm.prank(bob);
        nr.claim(day, 1, wBob);
        assertEq(lcv.balanceOf(wBob), nodeBig, "bob wallet should receive big pool");
        assertEq(UserWallet(wBob).dappSourceLCVBalance(), nodeBig, "bob dapp LCV balance tracked");
    }
}


