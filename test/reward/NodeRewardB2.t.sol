// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Test.sol";

import {MockERC20} from "../mocks/MockERC20.sol";
import {MockAccountManagerB2} from "../mocks/MockAccountManagerB2.sol";
import {MockUserWalletDapp} from "../mocks/MockUserWalletDapp.sol";
import {MockNodeManagerB2} from "../mocks/MockNodeManagerB2.sol";

import {RewardDistributor} from "../../src/reward/RewardDistributor.sol";
import {NodeReward} from "../../src/reward/NodeReward.sol";

contract NodeRewardB2Test is Test {
    address owner = address(0xA11CE);
    address interaction = address(0x1C);

    MockERC20 lcv;
    MockAccountManagerB2 am;
    MockNodeManagerB2 nm;
    RewardDistributor rd;
    NodeReward nr;
    address lp = address(0x1001);
    address tax = address(0x1002);

    address alice = address(0xA);
    address bob = address(0xB);
    MockUserWalletDapp wAlice;
    MockUserWalletDapp wBob;

    function setUp() public {
        lcv = new MockERC20("LCV", "LCV");
        am = new MockAccountManagerB2();
        nm = new MockNodeManagerB2(address(am));

        // 两个用户+钱包
        wAlice = new MockUserWalletDapp(alice);
        wBob = new MockUserWalletDapp(bob);
        am.addUser(alice, address(wAlice), address(0));
        am.addUser(bob, address(wBob), address(0));

        // 节点权重：小=1，大=2（每份大节点权重更高）
        nm.setRewardWeights(1, 2);
        // alice：小节点 10 份；bob：大节点 5 份
        nm.addUserNodes(alice, 10, 0);
        nm.addUserNodes(bob, 0, 5);

        rd = new RewardDistributor();
        rd.initialize(owner, address(lcv), interaction);
        nr = new NodeReward();
        nr.initialize(owner, address(lcv), address(rd), address(nm));
        vm.startPrank(owner);
        rd.setLPReceiver(lp);
        rd.setDynamicTaxReceiver(tax);
        rd.setNodeReward(address(nr));
        vm.stopPrank();
    }

    function test_nodeReward_compute_and_claim_small_and_big() public {
        uint256 day = 7;
        uint256 total = 1000e18;
        uint256 priceU = 2e18;

        // 把当天总奖励打给 RD 并 notify
        lcv.mint(address(rd), total);
        vm.prank(interaction);
        rd.notifyDailyRewards(day, total, priceU);

        // finalize：节点桶(8%)应转入 NodeReward（小5%+大3%）
        vm.prank(owner);
        rd.finalizeDay(day);

        uint256 nodeSmall = (total * 500) / 10_000;
        uint256 nodeBig = (total * 300) / 10_000;

        assertEq(lcv.balanceOf(address(nr)), nodeSmall + nodeBig);
        assertEq(nr.kindAvailable(day, 0), nodeSmall);
        assertEq(nr.kindAvailable(day, 1), nodeBig);

        // owner 计算（一次算完）
        vm.prank(owner);
        nr.computeDay(day, 10);

        // 小节点池：只有 alice 有 smallShares，因此她应得=100%
        vm.prank(alice);
        nr.claim(day, 0, address(wAlice));
        assertEq(lcv.balanceOf(address(wAlice)), nodeSmall);

        // 大节点池：只有 bob 有 bigShares，因此他应得=100%
        vm.prank(bob);
        nr.claim(day, 1, address(wBob));
        assertEq(lcv.balanceOf(address(wBob)), nodeBig);
    }
}


