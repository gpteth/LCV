// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "forge-std/Script.sol";
import "../src/reward/RewardDistributor.sol";
import "../src/reward/ReferralReward.sol";
import "../src/reward/PerformanceReward.sol";
import "../src/reward/NodeReward.sol";
import "../src/reward/BombPool.sol";
import "../src/interaction/InteractionContract.sol";
import "../src/core/TimeConfig.sol";
import "../src/account/AccountManager.sol";

contract SimpleRewardTest is Script {
    // BSC Testnet addresses
    address constant REWARD_DISTRIBUTOR = 0x8cffe15d2bdD6a426d978a800d49a8217505C934;
    address constant REFERRAL_REWARD = 0x329969e8E22D5D70d0245EcF3547118ec86E4902;
    address constant PERFORMANCE_REWARD = 0x366aD1abA2Da90348cCdC68304C89321A508f600;
    address constant NODE_REWARD = 0x598039eaaa2929938B7bF02B21f0f64A19DC8f5A;
    address constant BOMB_POOL = 0xb8C9C48b1aACc040c5Ee4c99C6B46E074203A4b4;
    address constant INTERACTION_CONTRACT = 0x0Bc9765c243b2693DF0FE7b9803660af3E90472a;
    address constant TIME_CONFIG = 0x4Fc576B8BEdA5a0AAFE8cE75feF2a952955EF4B4;
    address constant ACCOUNT_MANAGER = 0x800872A84d4F71A10b4e31dEb9A3872233C5a065;
    
    function run() external view {
        RewardDistributor rd = RewardDistributor(REWARD_DISTRIBUTOR);
        ReferralReward rr = ReferralReward(REFERRAL_REWARD);
        PerformanceReward pr = PerformanceReward(PERFORMANCE_REWARD);
        NodeReward nr = NodeReward(NODE_REWARD);
        BombPool bp = BombPool(BOMB_POOL);
        InteractionContract ic = InteractionContract(INTERACTION_CONTRACT);
        TimeConfig tc = TimeConfig(TIME_CONFIG);
        AccountManager am = AccountManager(ACCOUNT_MANAGER);
        
        uint256 currentDay = tc.getCurrentDay();
        address testUser = 0xeEa3025188f5C037eba2A2F21c87B0eb2DcA0F28;
        
        console.log("=== Reward System Test ===");
        console.log("Current Day:", currentDay);
        console.log("Test User:", testUser);
        
        // 1. RewardDistributor Status
        console.log("\n=== RewardDistributor Status ===");
        console.log("Address:", address(rd));
        console.log("LP Receiver:", rd.lpReceiver());
        console.log("Dynamic Tax Receiver:", rd.dynamicTaxReceiver());
        console.log("Current Day Price U:", rd.dayPriceU(currentDay));
        console.log("Current Day Available:", rd.dayAvailable(currentDay));
        console.log("Current Day Finalized:", rd.finalized(currentDay));
        
        // Check last few days
        for (uint256 i = 1; i <= 3; i++) {
            if (currentDay >= i) {
                uint256 day = currentDay - i;
                uint256 priceU = rd.dayPriceU(day);
                uint256 available = rd.dayAvailable(day);
                console.log("Day:", day);
                console.log("  Price U:", priceU);
                console.log("  Available:", available);
            }
        }
        
        // 2. User Registration Status
        console.log("\n=== User Registration ===");
        bool isRegistered = am.isRegistered(testUser);
        console.log("User Registered:", isRegistered);
        
        if (isRegistered) {
            address referrer = am.getReferrer(testUser);
            console.log("Referrer:", referrer);
        }
        
        // 3. ReferralReward Status
        console.log("\n=== ReferralReward Status ===");
        console.log("Address:", address(rr));
        
        if (isRegistered) {
            address wallet = am.getWallet(testUser);
            uint8 kindDirect = rr.KIND_REF_DIRECT();
            uint8 kindIndirect = rr.KIND_REF_INDIRECT();

            uint256 directReward = rr.pending(currentDay, kindDirect, wallet);
            uint256 indirectReward = rr.pending(currentDay, kindIndirect, wallet);
            console.log("Current Day Direct Entitlement (pending):", directReward);
            console.log("Current Day Indirect Entitlement (pending):", indirectReward);
            
            uint256 claimableDirect = rr.claimableNow(currentDay, kindDirect, wallet);
            uint256 claimableIndirect = rr.claimableNow(currentDay, kindIndirect, wallet);
            console.log("Claimable Direct Reward:", claimableDirect);
            console.log("Claimable Indirect Reward:", claimableIndirect);
        }
        
        // 4. PerformanceReward Status
        console.log("\n=== PerformanceReward Status ===");
        console.log("Address:", address(pr));
        
        uint8 level = am.getLevel(testUser);
        console.log("User Level (from AccountManager):", level);
        
        uint256 totalWeighted = pr.dayTotalWeighted(currentDay);
        bool weightsDone = pr.weightsDone(currentDay);
        
        console.log("Day Total Weighted Performance:", totalWeighted);
        console.log("Weights Done:", weightsDone);
        
        address wallet = am.getWallet(testUser);
        if (wallet != address(0)) {
            uint256 entitlement = pr.pending(currentDay, wallet);
            uint256 claimablePerf = pr.claimableNow(currentDay, wallet);
            console.log("User Wallet:", wallet);
            console.log("User Entitlement (LCV):", entitlement);
            console.log("Claimable Performance Reward (LCV):", claimablePerf);
        }
        
        // 5. BombPool Status
        console.log("\n=== BombPool Status ===");
        console.log("Address:", address(bp));
        console.log("Total Liability LCV:", bp.totalLiabilityLCV());
        
        // 6. InteractionContract Status
        console.log("\n=== InteractionContract Status ===");
        console.log("Address:", address(ic));
        
        uint256 dailyReinvest = ic.dailyReinvestU(currentDay);
        console.log("Current Day Reinvest U:", dailyReinvest);
        
        // Check last few days reinvest
        for (uint256 i = 1; i <= 3; i++) {
            if (currentDay >= i) {
                uint256 day = currentDay - i;
                uint256 reinvest = ic.dailyReinvestU(day);
                if (reinvest > 0) {
                    console.log("Day:", day);
                    console.log("  Reinvest U:", reinvest);
                }
            }
        }
        
        // 7. Overall System Health
        console.log("\n=== System Health Check ===");
        console.log("Reward System Active:", rd.dayPriceU(currentDay) > 0);
        console.log("Daily Reinvest Active:", dailyReinvest > 0);
        console.log("Rewards Finalized:", rd.finalized(currentDay));
        
        // Calculate total claimable rewards for user (Referral + Performance)
        uint256 totalClaimable = 0;
        if (isRegistered) {
            address wallet = am.getWallet(testUser);
            if (wallet != address(0)) {
                uint8 kindDirect = rr.KIND_REF_DIRECT();
                uint8 kindIndirect = rr.KIND_REF_INDIRECT();
                totalClaimable += rr.claimableNow(currentDay, kindDirect, wallet);
                totalClaimable += rr.claimableNow(currentDay, kindIndirect, wallet);
                totalClaimable += pr.claimableNow(currentDay, wallet);
            }
        }
        console.log("Total Claimable Rewards (LCV):", totalClaimable);
    }
}
