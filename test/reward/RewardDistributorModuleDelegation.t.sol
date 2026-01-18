// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Test.sol";

import {MockERC20} from "../mocks/MockERC20.sol";
import {RewardDistributor} from "../../src/reward/RewardDistributor.sol";
import {ReferralReward} from "../../src/reward/ReferralReward.sol";
import {PerformanceReward} from "../../src/reward/PerformanceReward.sol";
import {BombPool} from "../../src/reward/BombPool.sol";
import {NodeReward} from "../../src/reward/NodeReward.sol";
import {OnchainRewardsController} from "../../src/reward/OnchainRewardsController.sol";
import {MockAccountManagerB2} from "../mocks/MockAccountManagerB2.sol";
import {MockBondCoreActiveU} from "../mocks/MockBondCoreActiveU.sol";
import {MockNodeManagerB2} from "../mocks/MockNodeManagerB2.sol";

contract RewardDistributorModuleDelegationTest is Test {
    address owner = address(0xA11CE);
    address interaction = address(0x1C);
    address lp = address(0x1001);
    address tax = address(0x1002);

    MockERC20 lcv;
    RewardDistributor rd;
    ReferralReward rr;
    PerformanceReward pr;
    BombPool bp;
    NodeReward nr;
    OnchainRewardsController oc;
    MockAccountManagerB2 am;
    MockBondCoreActiveU bc;
    MockNodeManagerB2 nm;

    function setUp() public {
        lcv = new MockERC20("LCV", "LCV");
        rd = new RewardDistributor();
        rd.initialize(owner, address(lcv), interaction);

        vm.startPrank(owner);
        rd.setLPReceiver(lp);
        rd.setDynamicTaxReceiver(tax);
        vm.stopPrank();

        am = new MockAccountManagerB2();
        oc = new OnchainRewardsController();
        oc.initialize(owner, address(am));
        bc = new MockBondCoreActiveU();
        nm = new MockNodeManagerB2(address(am));

        rr = new ReferralReward();
        rr.initialize(owner, address(lcv), address(rd), address(am), address(oc));
        pr = new PerformanceReward();
        pr.initialize(owner, address(lcv), address(rd), address(am), address(oc), address(bc));
        bp = new BombPool();
        bp.initialize(owner, address(lcv), address(rd), address(am), address(oc));
        nr = new NodeReward();
        nr.initialize(owner, address(lcv), address(rd), address(nm));

        vm.startPrank(owner);
        rd.setReferralReward(address(rr));
        rd.setPerformanceReward(address(pr));
        rd.setBombPool(address(bp));
        rd.setNodeReward(address(nr));
        vm.stopPrank();
    }

    function test_finalizeDay_delegates_ref_team_bomb_to_modules() public {
        uint256 day = 21;
        uint256 total = 1_000e18;
        uint256 priceU = 2e18;

        // 把当天总奖励 LCV 打到 RewardDistributor
        lcv.mint(address(rd), total);

        // notify 必须由 interaction 调用
        vm.prank(interaction);
        rd.notifyDailyRewards(day, total, priceU);

        vm.prank(owner);
        rd.finalizeDay(day);

        // 计算拆分（bps）— 避免过多局部变量导致 stack too deep（逐段断言）
        {
            uint256 lpAmount = (total * 1500) / 10_000;
            assertEq(lcv.balanceOf(lp), lpAmount);
        }
        {
            uint256 taxAmount = (total * 700) / 10_000;
            assertEq(lcv.balanceOf(tax), taxAmount);
        }
        {
            uint256 refDirect = (total * 500) / 10_000;
            uint256 refIndirect = (total * 1000) / 10_000;
            assertEq(lcv.balanceOf(address(rr)), refDirect + refIndirect);
            assertEq(rr.dayPriceU(day), priceU);
            assertEq(rr.dayAvailable(day), refDirect + refIndirect);
        }
        {
            uint256 bomb = (total * 500) / 10_000;
            uint256 payoutDay = day + 1;
            uint256 carry = (bomb * 2000) / 10_000;
            uint256 distributable = bomb - carry;
            assertEq(lcv.balanceOf(address(bp)), bomb);
            assertEq(bp.dayPriceU(payoutDay), priceU);
            assertEq(bp.dayTotalPool(payoutDay), bomb);
            assertEq(bp.dayAvailable(payoutDay), distributable);
            assertEq(bp.carryInLCV(payoutDay + 1), carry);
        }
        {
            uint256 nodeSmall = (total * 500) / 10_000;
            uint256 nodeBig = (total * 300) / 10_000;
            assertEq(lcv.balanceOf(address(nr)), nodeSmall + nodeBig);
            assertEq(nr.dayPriceU(day), priceU);
            assertEq(nr.dayAvailable(day), nodeSmall + nodeBig);
        }
        {
            uint256 lpAmount = (total * 1500) / 10_000;
            uint256 taxAmount = (total * 700) / 10_000;
            uint256 nodeSmall = (total * 500) / 10_000;
            uint256 nodeBig = (total * 300) / 10_000;
            uint256 refDirect = (total * 500) / 10_000;
            uint256 refIndirect = (total * 1000) / 10_000;
            uint256 bomb = (total * 500) / 10_000;
            uint256 team = total - (lpAmount + taxAmount + nodeSmall + nodeBig + refDirect + refIndirect + bomb);
            assertEq(lcv.balanceOf(address(pr)), team);
            assertEq(pr.dayPriceU(day), priceU);
            assertEq(pr.dayAvailable(day), team);
        }

        // RD 不再保留节点桶（已委托给 NodeReward），因此本日 RD 剩余应为 0
        assertEq(rd.dayAvailable(day), 0);
        assertEq(rd.kindAvailable(day, RewardDistributor.RewardKind.NodeSmall), 0);
        assertEq(rd.kindAvailable(day, RewardDistributor.RewardKind.NodeBig), 0);

        // 委托的 kind 在 RD 上不可再设置 root / claim
        vm.prank(owner);
        vm.expectRevert("RD: kind delegated");
        rd.setKindRoot(day, RewardDistributor.RewardKind.Team, bytes32(uint256(1)));

        vm.prank(address(0xB0B));
        vm.expectRevert("RD: kind delegated");
        rd.claim(day, RewardDistributor.RewardKind.RefDirect, address(0x123), 1e18, new bytes32[](0));

        vm.prank(owner);
        vm.expectRevert("RD: kind delegated");
        rd.setKindRoot(day, RewardDistributor.RewardKind.NodeSmall, bytes32(uint256(2)));
    }
}


