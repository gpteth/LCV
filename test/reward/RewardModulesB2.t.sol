// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Test.sol";

import {MockERC20} from "../mocks/MockERC20.sol";
import {MockAccountManagerB2} from "../mocks/MockAccountManagerB2.sol";
import {MockBondCoreActiveU} from "../mocks/MockBondCoreActiveU.sol";
import {MockUserWalletDapp} from "../mocks/MockUserWalletDapp.sol";

import {OnchainRewardsController} from "../../src/reward/OnchainRewardsController.sol";
import {ReferralReward} from "../../src/reward/ReferralReward.sol";
import {PerformanceReward} from "../../src/reward/PerformanceReward.sol";
import {BombPool} from "../../src/reward/BombPool.sol";

contract RewardModulesB2Test is Test {
    address owner = address(0xA11CE);
    address distributor = address(this); // 让测试合约充当 rewardDistributor（方便调用 notifyDay）

    MockERC20 lcv;
    MockAccountManagerB2 am;
    MockBondCoreActiveU bc;
    OnchainRewardsController oc;

    ReferralReward rr;
    PerformanceReward pr;
    BombPool bp;

    address alice = address(0xA);
    address bob = address(0xB);
    address carol = address(0xC);
    address dave = address(0xD);

    MockUserWalletDapp wAlice;
    MockUserWalletDapp wBob;
    MockUserWalletDapp wCarol;
    MockUserWalletDapp wDave;

    function setUp() public {
        lcv = new MockERC20("LCV", "LCV");
        am = new MockAccountManagerB2();
        bc = new MockBondCoreActiveU();
        oc = new OnchainRewardsController();
        oc.initialize(owner, address(am));

        wAlice = new MockUserWalletDapp(alice);
        wBob = new MockUserWalletDapp(bob);
        wCarol = new MockUserWalletDapp(carol);
        wDave = new MockUserWalletDapp(dave);

        // 推荐关系：
        // alice <- bob <- carol
        // alice <- dave
        am.addUser(alice, address(wAlice), address(0));
        am.addUser(bob, address(wBob), alice);
        am.addUser(carol, address(wCarol), bob);
        am.addUser(dave, address(wDave), alice);

        rr = new ReferralReward();
        rr.initialize(owner, address(lcv), distributor, address(am), address(oc));
        pr = new PerformanceReward();
        pr.initialize(owner, address(lcv), distributor, address(am), address(oc), address(bc));
        bp = new BombPool();
        bp.initialize(owner, address(lcv), distributor, address(am), address(oc));

        // 让测试合约可以写 controller（模拟 BondCore）
        vm.prank(owner);
        oc.setBondCore(address(this));
    }

    function test_referralReward_b2_compute_and_claim() public {
        uint256 day = 10;
        uint256 priceU = 2e18;

        // 当天活动：carol 下单/复投合计 100U（①C）
        vm.warp(day * 1 days + 1 hours);
        oc.recordActivity(carol, 100e18);

        // RD finalizeDay 后会把份额打到模块并 notifyDay，这里手动模拟
        uint256 direct = 50e18;
        uint256 indirect = 100e18;
        lcv.mint(address(rr), direct + indirect);
        rr.notifyDay(day, direct, indirect, priceU);

        // 批量计算 entitlement（permissionless）
        rr.computeDay(day, 10);

        uint256 start = rr.dayVestingStart(day);

        // start 当天：不可释放
        vm.warp(start + 1);
        vm.expectRevert("RR: nothing");
        rr.claim(day, 2, address(wBob));

        // 满 24 小时：可释放 1/7
        vm.warp(start + 1 days + 1);
        rr.claim(day, 2, address(wBob));
        assertEq(lcv.balanceOf(address(wBob)), direct / 7);

        rr.claim(day, 3, address(wAlice));
        assertEq(lcv.balanceOf(address(wAlice)), indirect / 7);

        // 推进到“第 7 天”：应能领完剩余
        vm.warp(start + 7 days + 1);
        rr.claim(day, 2, address(wBob));
        rr.claim(day, 3, address(wAlice));
        assertEq(lcv.balanceOf(address(wBob)), direct);
        assertEq(lcv.balanceOf(address(wAlice)), indirect);
    }

    function test_performanceReward_b2_compute_and_claim() public {
        uint256 day = 11;
        uint256 priceU = 2e18;

        // ✅ 新口径：只看“小区”（total legs - max leg）。
        // 让 alice 有两条腿：bob 腿 + dave 腿。
        // - carol 活跃 +100U => bob 腿贡献给 alice +100U
        // - dave 活跃 +50U  => dave 腿贡献给 alice +50U
        // 那么：
        // alice.totalLeg=150, alice.maxLeg=100 => alice.smallArea=50
        // bob 只有一条腿（carol），bob.smallArea=0
        vm.warp(day * 1 days + 1 hours);
        oc.updateTeamPerformance(carol, int256(100e18));
        oc.updateTeamPerformance(dave, int256(50e18));

        // 设置 activeTotalU（用于等级加成）：alice=1000U(110%), bob=0, carol=0, dave=0
        bc.setActiveTotalU(alice, 1000e18);
        bc.setActiveTotalU(bob, 0);
        bc.setActiveTotalU(carol, 0);
        bc.setActiveTotalU(dave, 0);

        uint256 teamPool = 200e18;
        lcv.mint(address(pr), teamPool);
        pr.notifyDay(day, teamPool, priceU);

        // 先算 totalWeighted（分批）
        vm.startPrank(owner);
        pr.computeWeights(day, 10);
        // 再分配 pending（分批）
        pr.distributePending(day, 10);
        vm.stopPrank();

        // ✅ 由于本用例里只有 alice.smallAreaU > 0，因此她的 entitlement=teamPool

        uint256 start = pr.dayVestingStart(day);

        // start 当天：不可领
        vm.warp(start + 1);
        vm.prank(alice);
        vm.expectRevert("PR: nothing");
        pr.claim(day, address(wAlice));

        // 满 24 小时：可领 1/7
        vm.warp(start + 1 days + 1);
        vm.prank(alice);
        pr.claim(day, address(wAlice));
        assertEq(lcv.balanceOf(address(wAlice)), teamPool / 7);

        // 同一天重复领：不可领
        vm.prank(alice);
        vm.expectRevert("PR: nothing");
        pr.claim(day, address(wAlice));

        // 推进到“第 7 天”：应能领完剩余（elapsedDays=7 => tranches=7）
        vm.warp(start + 7 days + 1);
        vm.prank(alice);
        pr.claim(day, address(wAlice));
        assertEq(lcv.balanceOf(address(wAlice)), teamPool);
    }

    function test_bombPool_b2_compute_entitlement_and_vesting_claim() public {
        uint256 day = 12; // activityDay
        uint256 payoutDay = day + 1;
        uint256 priceU = 2e18;

        uint256 bombPool = 1000e18;
        lcv.mint(address(bp), bombPool);
        bp.notifyDay(day, bombPool, priceU); // 记到 payoutDay

        // 授权测试合约记录订单（模拟 BondCore）
        vm.prank(owner);
        bp.setOrderRecorder(address(this), true);

        // 记录多笔“下单入金”（都在 14:00 前，作为 14:00/18:00 的 last10 权重）
        // 同时包含两笔 1000U（用于 06:00~24:00 时间片）
        vm.warp(payoutDay * 1 days + 8 hours);
        bp.recordOrder(bob, 1000e18); // 第 1 笔 1000U
        vm.warp(payoutDay * 1 days + 10 hours);
        bp.recordOrder(bob, 600e18);
        bp.recordOrder(carol, 400e18);
        vm.warp(payoutDay * 1 days + 12 hours);
        bp.recordOrder(carol, 1000e18); // 第 2 笔 1000U

        // 14:00 结算（分配总池的 32%）
        vm.warp(payoutDay * 1 days + 14 hours);
        vm.prank(owner);
        bp.settleAt14(payoutDay);

        // 14:00/18:00：last10 权重包含 4 笔订单：bob(1000+600), carol(400+1000)
        uint256 seg14 = (bombPool * 3200) / 10_000;
        uint256 totalWeight = 3000e18;
        // 按合约实现：逐笔 floor 分配（dust 给最后一笔=carol 的 1000U 订单）
        uint256 bob14 = (seg14 * 1000e18) / totalWeight + (seg14 * 600e18) / totalWeight;
        assertEq(bp.claimableNow(payoutDay, address(wBob)), bob14);

        vm.prank(bob);
        bp.claim(payoutDay, address(wBob));
        assertEq(lcv.balanceOf(address(wBob)), bob14);

        // 18:00 结算（再分配总池的 32%）
        vm.warp(payoutDay * 1 days + 18 hours);
        vm.prank(owner);
        bp.settleAt18(payoutDay);

        // bob 再领一次（同样的 last10 权重）
        uint256 bob18 = (seg14 * 1000e18) / totalWeight + (seg14 * 600e18) / totalWeight;
        assertEq(bp.claimableNow(payoutDay, address(wBob)), bob18);
        vm.prank(bob);
        bp.claim(payoutDay, address(wBob));
        assertEq(lcv.balanceOf(address(wBob)), bob14 + bob18);

        // 24:00 结算时间片（分配总池的 16%）
        vm.warp(payoutDay * 1 days + 24 hours);
        vm.prank(owner);
        bp.settleMinute(payoutDay);

        // segMinute = 16% of total pool
        uint256 segMin = (bombPool * 1600) / 10_000;
        // total window = 18h
        uint256 totalSec = 18 hours;
        // rewards: bob gets (06->08)=2h, carol gets (08->12)=4h, remainder (12->24 + rounding) -> bob
        uint256 bobPart1 = (segMin * (2 hours)) / totalSec;
        uint256 carolPart = (segMin * (4 hours)) / totalSec;
        uint256 assigned = bobPart1 + carolPart;
        uint256 bobRemainder = segMin - assigned; // remainder to first 1000U (bob)

        // bob 可领的时间片奖励 = bobRemainder（因为 bobPart1 已在 settleMinute 时写入 entitlement，但 bob 已 claim 过两次（只会结清到当时 entitlement），此处只测最终净到账）
        vm.prank(bob);
        bp.claim(payoutDay, address(wBob));
        assertEq(lcv.balanceOf(address(wBob)), bob14 + bob18 + bobPart1 + bobRemainder);

        // carol：直接断言“领取后到账 = 合约记账 entitlement”（避免因 rounding dust 分配导致测试堆栈过深）
        uint256 carolEnt = bp.entitlementAmount(payoutDay, address(wCarol));
        vm.prank(carol);
        bp.claim(payoutDay, address(wCarol));
        assertEq(lcv.balanceOf(address(wCarol)), carolEnt);
    }
}


