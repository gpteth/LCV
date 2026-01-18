// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "forge-std/Script.sol";
import "../src/reward/RewardDistributor.sol";
import "../src/interaction/InteractionContract.sol";
import "../src/core/TimeConfig.sol";
import "../src/account/AccountManager.sol";
import "../src/tokens/LCVToken.sol";

contract BasicRewardTest is Script {
    // BSC Testnet addresses
    address constant REWARD_DISTRIBUTOR = 0x8cffe15d2bdD6a426d978a800d49a8217505C934;
    address constant INTERACTION_CONTRACT = 0x0Bc9765c243b2693DF0FE7b9803660af3E90472a;
    address constant TIME_CONFIG = 0x4Fc576B8BEdA5a0AAFE8cE75feF2a952955EF4B4;
    address constant ACCOUNT_MANAGER = 0x800872A84d4F71A10b4e31dEb9A3872233C5a065;
    address constant LCV_TOKEN = 0xD39c39c79f2237e0CD0079E995460b52cD96E678;
    
    function run() external view {
        RewardDistributor rd = RewardDistributor(REWARD_DISTRIBUTOR);
        InteractionContract ic = InteractionContract(INTERACTION_CONTRACT);
        TimeConfig tc = TimeConfig(TIME_CONFIG);
        AccountManager am = AccountManager(ACCOUNT_MANAGER);
        LCVToken lcv = LCVToken(LCV_TOKEN);
        
        uint256 currentDay = tc.getCurrentDay();
        address testUser = 0xeEa3025188f5C037eba2A2F21c87B0eb2DcA0F28;
        
        console.log("=== Basic Reward System Test ===");
        console.log("Current Day:", currentDay);
        console.log("Current Time:", block.timestamp);
        console.log("Test User:", testUser);
        
        // 1. 系统基础状态
        console.log("\n=== System Status ===");
        console.log("RewardDistributor:", address(rd));
        console.log("InteractionContract:", address(ic));
        console.log("TimeConfig:", address(tc));
        console.log("Day Seconds:", tc.daySeconds());
        
        // 2. RewardDistributor 配置检查
        console.log("\n=== RewardDistributor Config ===");
        console.log("LP Receiver:", rd.lpReceiver());
        console.log("Dynamic Tax Receiver:", rd.dynamicTaxReceiver());
        console.log("Referral Reward:", rd.referralReward());
        console.log("Performance Reward:", rd.performanceReward());
        console.log("Node Reward:", rd.nodeReward());
        console.log("Bomb Pool:", rd.bombPool());
        
        // 3. 当前天数状态
        console.log("\n=== Current Day Status ===");
        console.log("Day Price U:", rd.dayPriceU(currentDay));
        console.log("Day Available:", rd.dayAvailable(currentDay));
        console.log("Day Finalized:", rd.finalized(currentDay));
        console.log("Daily Reinvest U:", ic.dailyReinvestU(currentDay));
        
        // 4. 历史天数状态（最近3天）
        console.log("\n=== Historical Days Status ===");
        for (uint256 i = 1; i <= 3; i++) {
            if (currentDay >= i) {
                uint256 day = currentDay - i;
                uint256 priceU = rd.dayPriceU(day);
                uint256 available = rd.dayAvailable(day);
                bool finalized = rd.finalized(day);
                uint256 reinvest = ic.dailyReinvestU(day);
                
                console.log("Day:", day);
                console.log("  Price U:", priceU);
                console.log("  Available:", available);
                console.log("  Finalized:", finalized);
                console.log("  Reinvest U:", reinvest);
            }
        }
        
        // 5. 用户基础信息
        console.log("\n=== User Basic Info ===");
        bool isRegistered = am.isRegistered(testUser);
        console.log("User Registered:", isRegistered);
        
        if (isRegistered) {
            address referrer = am.getReferrer(testUser);
            address wallet = am.getWallet(testUser);
            console.log("Referrer:", referrer);
            console.log("User Wallet:", wallet);
        }
        
        // 6. LCV 代币状态
        console.log("\n=== LCV Token Status ===");
        console.log("LCV Address:", address(lcv));
        console.log("Total Supply:", lcv.totalSupply());
        console.log("User LCV Balance:", lcv.balanceOf(testUser));
        console.log("RewardDistributor LCV Balance:", lcv.balanceOf(REWARD_DISTRIBUTOR));
        console.log("InteractionContract LCV Balance:", lcv.balanceOf(INTERACTION_CONTRACT));
        
        // 7. 系统健康检查
        console.log("\n=== System Health Check ===");
        bool rewardSystemActive = rd.dayPriceU(currentDay) > 0;
        bool hasReinvestment = ic.dailyReinvestU(currentDay) > 0;
        bool rewardsFinalized = rd.finalized(currentDay);
        
        console.log("Reward System Active:", rewardSystemActive);
        console.log("Has Daily Reinvestment:", hasReinvestment);
        console.log("Rewards Finalized:", rewardsFinalized);
        
        // 8. 奖励模块连接状态
        console.log("\n=== Reward Modules Connection ===");
        address referralReward = rd.referralReward();
        address performanceReward = rd.performanceReward();
        address nodeReward = rd.nodeReward();
        address bombPool = rd.bombPool();
        
        console.log("Referral Reward Connected:", referralReward != address(0));
        console.log("Performance Reward Connected:", performanceReward != address(0));
        console.log("Node Reward Connected:", nodeReward != address(0));
        console.log("Bomb Pool Connected:", bombPool != address(0));
        
        // 9. 总结
        console.log("\n=== Summary ===");
        if (rewardSystemActive && hasReinvestment) {
            console.log("Status: Reward system is ACTIVE and working properly!");
        } else if (rewardSystemActive && !hasReinvestment) {
            console.log("Status: Reward system is initialized but no reinvestment today");
        } else {
            console.log("Status: Reward system needs initialization");
        }
        
        console.log("Test completed successfully!");
    }
}