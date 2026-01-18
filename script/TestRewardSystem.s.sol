// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import {Script, console} from "forge-std/Script.sol";
import "../src/reward/RewardDistributor.sol";
import "../src/reward/ReferralReward.sol";
import "../src/reward/PerformanceReward.sol";
import "../src/reward/NodeReward.sol";
import "../src/reward/BombPool.sol";
import "../src/interaction/InteractionContract.sol";
import "../src/core/TimeConfig.sol";
import "../src/tokens/LCVToken.sol";
import "../src/account/AccountManager.sol";
import "../src/node/NodeManager.sol";

contract TestRewardSystem is Script {
    // BSC 测试网地址
    address constant REWARD_DISTRIBUTOR = 0x8cffe15d2bdD6a426d978a800d49a8217505C934;
    address constant REFERRAL_REWARD = 0x329969e8E22D5D70d0245EcF3547118ec86E4902;
    address constant PERFORMANCE_REWARD = 0x366aD1abA2Da90348cCdC68304C89321A508f600;
    address constant NODE_REWARD = 0x598039eaaa2929938B7bF02B21f0f64A19DC8f5A;
    address constant BOMB_POOL = 0xb8C9C48b1aACc040c5Ee4c99C6B46E074203A4b4;
    address constant INTERACTION_CONTRACT = 0x0Bc9765c243b2693DF0FE7b9803660af3E90472a;
    address constant TIME_CONFIG = 0x4Fc576B8BEdA5a0AAFE8cE75feF2a952955EF4B4;
    address constant LCV_TOKEN = 0xD39c39c79f2237e0CD0079E995460b52cD96E678;
    address constant ACCOUNT_MANAGER = 0x800872A84d4F71A10b4e31dEb9A3872233C5a065;
    address constant NODE_MANAGER = 0x36bc4cB2A7dAFe4dd0cabcC47FDfB10708Bd0F96;
    
    function run() external view {
        RewardDistributor rd = RewardDistributor(REWARD_DISTRIBUTOR);
        ReferralReward rr = ReferralReward(REFERRAL_REWARD);
        PerformanceReward pr = PerformanceReward(PERFORMANCE_REWARD);
        NodeReward nr = NodeReward(NODE_REWARD);
        BombPool bp = BombPool(BOMB_POOL);
        InteractionContract ic = InteractionContract(INTERACTION_CONTRACT);
        TimeConfig tc = TimeConfig(TIME_CONFIG);
        LCVToken lcv = LCVToken(LCV_TOKEN);
        AccountManager am = AccountManager(ACCOUNT_MANAGER);
        NodeManager nm = NodeManager(NODE_MANAGER);
        
        uint256 currentDay = tc.getCurrentDay();
        address testUser = 0xeEa3025188f5C037eba2A2F21c87B0eb2DcA0F28;
        
        console.log("=== Comprehensive Reward System Test ===");
        console.log("Current Day:", currentDay);
        console.log("Current Time:", block.timestamp);
        console.log("Test User:", testUser);
        
        // 1. RewardDistributor Status Check
        console.log("\n=== 1. RewardDistributor Status ===");
        testRewardDistributor(rd, currentDay);
        
        // 2. ReferralReward Test
        console.log("\n=== 2. ReferralReward Test ===");
        testReferralReward(rr, am, testUser, currentDay);
        
        // 3. PerformanceReward Test
        console.log("\n=== 3. PerformanceReward Test ===");
        testPerformanceReward(pr, testUser, currentDay);
        
        // 4. NodeReward Test
        console.log("\n=== 4. NodeReward Test ===");
        testNodeReward(nr, nm, testUser, currentDay);
        
        // 5. BombPool Test
        console.log("\n=== 5. BombPool Test ===");
        testBombPool(bp, testUser, currentDay);
        
        // 6. Overall Reward Flow Test
        console.log("\n=== 6. Overall Reward Flow Status ===");
        testOverallRewardFlow(rd, ic, currentDay);
    }
    
    function testRewardDistributor(RewardDistributor rd, uint256 currentDay) internal view {
        console.log("RewardDistributor Address:", address(rd));
        
        // Check configuration
        console.log("LP Receiver:", rd.lpReceiver());
        console.log("Dynamic Tax Receiver:", rd.dynamicTaxReceiver());
        console.log("Referral Reward Contract:", rd.referralReward());
        console.log("Performance Reward Contract:", rd.performanceReward());
        console.log("Node Reward Contract:", rd.nodeReward());
        console.log("Bomb Pool Contract:", rd.bombPool());
        
        // Check current day status
        console.log("Current Day Price U:", rd.dayPriceU(currentDay));
        console.log("Current Day Available:", rd.dayAvailable(currentDay));
        console.log("Current Day Finalized:", rd.finalized(currentDay));
        
        // 检查历史几天的状态
        for (uint256 i = 1; i <= 3; i++) {
            if (currentDay >= i) {
                uint256 day = currentDay - i;
                uint256 priceU = rd.dayPriceU(day);
                uint256 available = rd.dayAvailable(day);
                bool finalized = rd.finalized(day);
                console.log("Day:", day);
                console.log("  Price U:", priceU);
                console.log("  Available:", available);
                console.log("  Finalized:", finalized);
            }
        }
    }
    
    function testReferralReward(ReferralReward rr, AccountManager am, address user, uint256 currentDay) internal view {
        console.log(unicode"ReferralReward 地址:", address(rr));
        
        // 检查用户推荐关系
        bool isRegistered = am.isRegistered(user);
        console.log(unicode"用户是否注册:", isRegistered);
        
        if (isRegistered) {
            address referrer = am.getReferrer(user);
            console.log(unicode"推荐人:", referrer);
            address wallet = am.getWallet(user);
            uint8 kindDirect = rr.KIND_REF_DIRECT();
            uint8 kindIndirect = rr.KIND_REF_INDIRECT();
            
            // 检查推荐奖励
            uint256 directReward = rr.pending(currentDay, kindDirect, wallet);
            uint256 indirectReward = rr.pending(currentDay, kindIndirect, wallet);
            console.log(unicode"当日直推奖励:", directReward);
            console.log(unicode"当日间推奖励:", indirectReward);
            
            // 检查历史奖励
            for (uint256 i = 1; i <= 3; i++) {
                if (currentDay >= i) {
                    uint256 day = currentDay - i;
                    uint256 direct = rr.pending(day, kindDirect, wallet);
                    uint256 indirect = rr.pending(day, kindIndirect, wallet);
                    if (direct > 0 || indirect > 0) {
                        console.log("Day", day);
                        console.log("  Direct:", direct);
                        console.log("  Indirect:", indirect);
                    }
                }
            }
            
            // 检查可领取奖励
            uint256 claimableDirect = rr.claimableNow(currentDay, kindDirect, wallet);
            uint256 claimableIndirect = rr.claimableNow(currentDay, kindIndirect, wallet);
            console.log(unicode"可领取直推奖励:", claimableDirect);
            console.log(unicode"可领取间推奖励:", claimableIndirect);
        }
    }
    
    function testPerformanceReward(PerformanceReward pr, address user, uint256 currentDay) internal view {
        console.log(unicode"PerformanceReward 地址:", address(pr));
        
        // 检查当日总体状态
        uint256 totalWeighted = pr.dayTotalWeighted(currentDay);
        bool weightsDone = pr.weightsDone(currentDay);
        uint256 dayPool = pr.dayTotalPool(currentDay);
        uint256 dayAvailable = pr.dayAvailable(currentDay);
        
        console.log(unicode"当日总加权业绩:", totalWeighted);
        console.log(unicode"当日权重是否计算完成:", weightsDone);
        console.log(unicode"当日奖励总池子(LCV):", dayPool);
        console.log(unicode"当日剩余可领取(LCV):", dayAvailable);
        
        // 检查用户奖励情况（按钱包维度）
        AccountManager am = AccountManager(ACCOUNT_MANAGER);
        address wallet = am.getWallet(user);
        console.log(unicode"用户钱包地址:", wallet);
        
        if (wallet != address(0)) {
            uint256 entitlement = pr.pending(currentDay, wallet);
            uint256 claimed = pr.claimedAmount(currentDay, wallet);
            uint256 claimableReward = pr.claimableNow(currentDay, wallet);
            console.log(unicode"用户当日应得业绩奖励(LCV):", entitlement);
            console.log(unicode"用户当日已领取(LCV):", claimed);
            console.log(unicode"用户当日可领取业绩奖励(LCV):", claimableReward);
        }
    }
    
    function testNodeReward(NodeReward nr, NodeManager nm, address user, uint256 currentDay) internal view {
        console.log(unicode"NodeReward 地址:", address(nr));
        console.log(unicode"NodeManager 地址:", address(nm));
        
        // 检查用户节点持有情况
        (uint256 smallNodes, uint256 bigNodes) = nm.userNodes(user);
        console.log(unicode"用户小节点份额:", smallNodes);
        console.log(unicode"用户大节点份额:", bigNodes);
        
        if (smallNodes > 0 || bigNodes > 0) {
            AccountManager am = AccountManager(ACCOUNT_MANAGER);
            address wallet = am.getWallet(user);
            console.log(unicode"用户钱包地址:", wallet);

            if (wallet != address(0)) {
                uint8 kindSmall = nr.KIND_NODE_SMALL();
                uint8 kindBig = nr.KIND_NODE_BIG();

                uint256 smallRewardToday = nr.pending(currentDay, kindSmall, wallet);
                uint256 bigRewardToday = nr.pending(currentDay, kindBig, wallet);
                console.log(unicode"当日小节点锁仓奖励(LCV):", smallRewardToday);
                console.log(unicode"当日大节点锁仓奖励(LCV):", bigRewardToday);

                uint256 smallClaimedToday = nr.claimedAmount(currentDay, kindSmall, wallet);
                uint256 bigClaimedToday = nr.claimedAmount(currentDay, kindBig, wallet);
                console.log(unicode"当日已发放小节点奖励(LCV):", smallClaimedToday);
                console.log(unicode"当日已发放大节点奖励(LCV):", bigClaimedToday);

                (uint256 smallPending, uint256 bigPending, uint256 totalPending) = nm.getPendingRewards(user);
                console.log(unicode"累计可领取小节点奖励(LCV):", smallPending);
                console.log(unicode"累计可领取大节点奖励(LCV):", bigPending);
                console.log(unicode"累计可领取节点总奖励(LCV):", totalPending);
            }
        } else {
            console.log(unicode"用户未持有节点");
        }
    }
    
    function testBombPool(BombPool bp, address user, uint256 currentDay) internal view {
        console.log(unicode"BombPool 地址:", address(bp));
        
        uint256 payoutDay = currentDay + 1;
        
        uint256 dayPool = bp.dayTotalPool(payoutDay);
        uint256 dayAvailable = bp.dayAvailable(payoutDay);
        uint256 carryIn = bp.carryInLCV(payoutDay);
        uint256 priceU = bp.dayPriceU(payoutDay);
        
        console.log(unicode"发奖日:", payoutDay);
        console.log(unicode"当日总池子(LCV):", dayPool);
        console.log(unicode"当日可分配金额(LCV):", dayAvailable);
        console.log(unicode"结转进来金额(LCV):", carryIn);
        console.log(unicode"当日价格(U):", priceU);
        
        AccountManager am = AccountManager(ACCOUNT_MANAGER);
        address wallet = am.getWallet(user);
        console.log(unicode"用户钱包地址:", wallet);
        
        if (wallet != address(0)) {
            uint256 entitlement = bp.entitlementAmount(payoutDay, wallet);
            uint256 claimed = bp.claimedAmount(payoutDay, wallet);
            uint256 claimable = bp.claimableNow(payoutDay, wallet);
            
            console.log(unicode"用户当日应得炸弹池奖励(LCV):", entitlement);
            console.log(unicode"用户当日已领取(LCV):", claimed);
            console.log(unicode"用户当日可领取(LCV):", claimable);
        }
    }
    
    function testOverallRewardFlow(RewardDistributor rd, InteractionContract ic, uint256 currentDay) internal view {
        console.log(unicode"InteractionContract 地址:", address(ic));
        
        // 检查每日再投资状态
        uint256 dailyReinvest = ic.dailyReinvestU(currentDay);
        console.log(unicode"当日再投资金额:", dailyReinvest);
        
        // 检查历史再投资
        for (uint256 i = 1; i <= 3; i++) {
            if (currentDay >= i) {
                uint256 day = currentDay - i;
                uint256 reinvest = ic.dailyReinvestU(day);
                if (reinvest > 0) {
                    console.log("Day", day, "- Reinvest:", reinvest);
                }
            }
        }
        
        // 检查奖励分配比例
        console.log(unicode"\n=== 奖励分配比例 ===");
        console.log(unicode"LP 分配: 15%");
        console.log(unicode"动态税: 7%");
        console.log(unicode"节点奖励: 8%");
        console.log(unicode"推荐奖励: 15%");
        console.log(unicode"团队奖励: 50%");
        console.log(unicode"炸弹池: 5%");
        
        // 检查系统总体状态
        console.log(unicode"\n=== 系统总体状态 ===");
        console.log(unicode"奖励系统是否正常运行:", rd.dayPriceU(currentDay) > 0);
        console.log(unicode"当日是否有再投资:", dailyReinvest > 0);
        console.log(unicode"奖励是否已分配:", rd.finalized(currentDay));
    }
}
