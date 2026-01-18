// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Test.sol";

import {MockERC20} from "../mocks/MockERC20.sol";
import {MockAccountManagerB2} from "../mocks/MockAccountManagerB2.sol";
import {MockBondCoreActiveU} from "../mocks/MockBondCoreActiveU.sol";
import {MockUserWalletDapp} from "../mocks/MockUserWalletDapp.sol";
import {MockNodeManagerB2} from "../mocks/MockNodeManagerB2.sol";

import {OnchainRewardsController} from "../../src/reward/OnchainRewardsController.sol";
import {ReferralReward} from "../../src/reward/ReferralReward.sol";
import {PerformanceReward} from "../../src/reward/PerformanceReward.sol";
import {BombPool} from "../../src/reward/BombPool.sol";
import {RewardDistributor} from "../../src/reward/RewardDistributor.sol";
import {NodeReward} from "../../src/reward/NodeReward.sol";

/**
 * @notice B2 模块失败路径/边界条件集合：
 * - 提前领取：claimableNow=0，claim 会 revert
 * - 重复领取：claimableNow=0，claim 会 revert
 * - 权限错误：非 wallet.user() 不能领
 * - 未 notify / 未 compute 的调用顺序错误
 */
contract RewardModulesB2RevertsTest is Test {
    address owner = address(0xA11CE);
    address interaction = address(0x1C);

    MockERC20 lcv;
    MockAccountManagerB2 am;
    MockBondCoreActiveU bc;
    OnchainRewardsController oc;

    ReferralReward rr;
    PerformanceReward pr;
    BombPool bp;

    RewardDistributor rd;
    MockNodeManagerB2 nm;
    NodeReward nr;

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

        // wallets
        wAlice = new MockUserWalletDapp(alice);
        wBob = new MockUserWalletDapp(bob);
        wCarol = new MockUserWalletDapp(carol);
        wDave = new MockUserWalletDapp(dave);

        // 推荐关系：alice <- bob <- carol；alice <- dave
        am.addUser(alice, address(wAlice), address(0));
        am.addUser(bob, address(wBob), alice);
        am.addUser(carol, address(wCarol), bob);
        am.addUser(dave, address(wDave), alice);

        // 模块：推荐/团队/爆破池
        rr = new ReferralReward();
        rr.initialize(owner, address(lcv), address(this), address(am), address(oc));
        pr = new PerformanceReward();
        pr.initialize(owner, address(lcv), address(this), address(am), address(oc), address(bc));
        bp = new BombPool();
        bp.initialize(owner, address(lcv), address(this), address(am), address(oc));

        // 让测试合约可以写 controller（模拟 BondCore）
        vm.prank(owner);
        oc.setBondCore(address(this));

        // RD + NodeReward：用于测试节点桶委托后的边界
        rd = new RewardDistributor();
        rd.initialize(owner, address(lcv), interaction);
        vm.startPrank(owner);
        rd.setLPReceiver(address(0x1001));
        rd.setDynamicTaxReceiver(address(0x1002));
        vm.stopPrank();

        nm = new MockNodeManagerB2(address(am));
        nm.setRewardWeights(1, 2);
        nm.addUserNodes(alice, 10, 0);
        nm.addUserNodes(bob, 0, 5);
        nr = new NodeReward();
        nr.initialize(owner, address(lcv), address(rd), address(nm));
        vm.prank(owner);
        rd.setNodeReward(address(nr));
    }

    // -------------------------
    // ReferralReward reverts
    // -------------------------
    function test_referral_claim_wrong_kind_reverts() public {
        vm.prank(alice);
        vm.expectRevert("RR: bad kind");
        rr.claim(1, 9, address(wAlice));
    }

    function test_referral_compute_before_notify_reverts() public {
        vm.expectRevert("RR: day not notified");
        rr.computeDay(1, 10);
    }

    function test_referral_release_permissionless_and_vesting_works() public {
        uint256 day = 5;
        uint256 priceU = 2e18;

        vm.warp(day * 1 days + 1 hours);
        oc.recordActivity(carol, 100e18);

        uint256 direct = 50e18;
        uint256 indirect = 100e18;
        lcv.mint(address(rr), direct + indirect);
        rr.notifyDay(day, direct, indirect, priceU);

        rr.computeDay(day, 10);

        uint256 start = rr.dayVestingStart(day);
        // 24h 内不可释放
        vm.warp(start + 1);
        vm.expectRevert("RR: nothing");
        rr.release(day, 2, address(wBob));

        // 24h 后：任何人都可以 release 到 bob 钱包（资金不会给调用者）
        vm.warp(start + 1 days + 1);
        vm.prank(alice);
        rr.release(day, 2, address(wBob));
        assertEq(lcv.balanceOf(address(wBob)), direct / 7);
    }

    // -------------------------
    // PerformanceReward reverts
    // -------------------------
    function test_performance_compute_before_notify_reverts() public {
        vm.prank(owner);
        vm.expectRevert("PR: day not notified");
        pr.computeWeights(1, 10);
    }

    function test_performance_distribute_before_weights_done_reverts() public {
        uint256 day = 6;
        uint256 priceU = 2e18;
        uint256 teamPool = 200e18;
        lcv.mint(address(pr), teamPool);
        pr.notifyDay(day, teamPool, priceU);

        vm.prank(owner);
        vm.expectRevert("PR: weights not done");
        pr.distributePending(day, 10);
    }

    function test_performance_claim_before_24h_reverts_and_claimable_is_zero() public {
        uint256 day = 7;
        uint256 priceU = 2e18;

        // 构造 alice 有 smallAreaU>0（两条腿），bob smallAreaU=0
        vm.warp(day * 1 days + 1 hours);
        oc.updateTeamPerformance(carol, int256(100e18));
        oc.updateTeamPerformance(dave, int256(50e18));

        bc.setActiveTotalU(alice, 1000e18);
        bc.setActiveTotalU(bob, 0);
        bc.setActiveTotalU(carol, 0);
        bc.setActiveTotalU(dave, 0);

        uint256 teamPool = 140e18;
        lcv.mint(address(pr), teamPool);
        pr.notifyDay(day, teamPool, priceU);

        vm.startPrank(owner);
        pr.computeWeights(day, 10);
        pr.distributePending(day, 10);
        vm.stopPrank();

        uint256 start = pr.dayVestingStart(day);
        vm.warp(start + 1);
        assertEq(pr.claimableNow(day, address(wAlice)), 0);

        vm.prank(alice);
        vm.expectRevert("PR: nothing");
        pr.claim(day, address(wAlice));
    }

    function test_performance_release_permissionless_and_sends_to_wallet() public {
        uint256 day = 8;
        uint256 priceU = 2e18;

        vm.warp(day * 1 days + 1 hours);
        oc.updateTeamPerformance(carol, int256(100e18));
        oc.updateTeamPerformance(dave, int256(50e18));

        bc.setActiveTotalU(alice, 1000e18);

        uint256 teamPool = 140e18;
        lcv.mint(address(pr), teamPool);
        pr.notifyDay(day, teamPool, priceU);

        vm.startPrank(owner);
        pr.computeWeights(day, 10);
        pr.distributePending(day, 10);
        vm.stopPrank();

        // 让可领取>0
        uint256 start = pr.dayVestingStart(day);
        vm.warp(start + 1 days + 1);

        // bob 也可以替 alice 的钱包释放（permissionless），资金只会进 wallet
        vm.prank(bob);
        pr.claim(day, address(wAlice));
        assertEq(lcv.balanceOf(address(wAlice)), teamPool / 7);
    }

    // -------------------------
    // BombPool reverts / edges
    // -------------------------
    function test_bombpool_compute_before_notify_reverts() public {
        vm.prank(owner);
        vm.expectRevert("BP: day not notified");
        bp.settleAt14(1);
    }

    function test_bombpool_claim_too_early_reverts_and_claimable_is_zero() public {
        uint256 day = 9;
        uint256 payoutDay = day + 1;
        uint256 priceU = 2e18;

        uint256 pool = 100e18;
        lcv.mint(address(bp), pool);
        bp.notifyDay(day, pool, priceU);

        // 14:00 前
        vm.warp(payoutDay * 1 days + 13 hours + 59 minutes);
        assertEq(bp.claimableNow(payoutDay, address(wBob)), 0);

        vm.prank(bob);
        vm.expectRevert("BP: no entitlement");
        bp.claim(payoutDay, address(wBob));
    }

    function test_bombpool_repeat_claim_same_timestamp_reverts_and_claimable_is_zero() public {
        uint256 day = 10;
        uint256 payoutDay = day + 1;
        uint256 priceU = 2e18;

        uint256 pool = 100e18;
        lcv.mint(address(bp), pool);
        bp.notifyDay(day, pool, priceU);

        // 授权测试合约记录订单（模拟 BondCore）
        vm.prank(owner);
        bp.setOrderRecorder(address(this), true);

        vm.warp(payoutDay * 1 days + 10 hours);
        bp.recordOrder(bob, 1000e18);

        // 14:00：结算后可领取
        vm.warp(payoutDay * 1 days + 14 hours);
        vm.prank(owner);
        bp.settleAt14(payoutDay);

        uint256 first = bp.claimableNow(payoutDay, address(wBob));
        assertGt(first, 0);

        vm.prank(bob);
        bp.claim(payoutDay, address(wBob));

        // 同一时间点再次领：claimableNow=0，claim 失败
        assertEq(bp.claimableNow(payoutDay, address(wBob)), 0);
        vm.prank(bob);
        vm.expectRevert("BP: nothing");
        bp.claim(payoutDay, address(wBob));
    }

    // -------------------------
    // NodeReward reverts / edges
    // -------------------------
    function test_nodeReward_compute_before_notify_reverts() public {
        vm.prank(owner);
        vm.expectRevert("NR: day not notified");
        nr.computeDay(1, 10);
    }

    function test_nodeReward_claim_bad_kind_reverts() public {
        vm.prank(alice);
        vm.expectRevert("NR: bad kind");
        nr.claim(1, 9, address(wAlice));
    }

    function test_nodeReward_release_permissionless_and_sends_to_wallet() public {
        uint256 day = 11;
        uint256 priceU = 2e18;
        uint256 total = 1000e18;

        // 给 RD 当天总奖励并 notify
        lcv.mint(address(rd), total);
        vm.prank(interaction);
        rd.notifyDailyRewards(day, total, priceU);

        // finalize：节点桶转到 NodeReward
        vm.prank(owner);
        rd.finalizeDay(day);

        vm.prank(owner);
        nr.computeDay(day, 10);

        // bob 也可以替 alice 的钱包释放（permissionless），资金只会进 wallet
        vm.prank(bob);
        nr.claim(day, 0, address(wAlice));
        assertGt(lcv.balanceOf(address(wAlice)), 0);
    }
}


