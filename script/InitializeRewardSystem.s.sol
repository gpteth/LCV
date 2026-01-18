// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "forge-std/Script.sol";
import "../src/tokens/LCVToken.sol";
import "../src/core/TimeConfig.sol";
import "../src/reward/RewardDistributor.sol";

contract InitializeRewardSystem is Script {
    address constant LCV_TOKEN = 0xD39c39c79f2237e0CD0079E995460b52cD96E678;
    address constant TIME_CONFIG = 0x4Fc576B8BEdA5a0AAFE8cE75feF2a952955EF4B4;
    address constant REWARD_DISTRIBUTOR = 0x8cffe15d2bdD6a426d978a800d49a8217505C934;
    
    function run() external {
        vm.startBroadcast();
        
        LCVToken lcv = LCVToken(LCV_TOKEN);
        TimeConfig tc = TimeConfig(TIME_CONFIG);
        RewardDistributor rd = RewardDistributor(REWARD_DISTRIBUTOR);
        
        address user = 0xeEa3025188f5C037eba2A2F21c87B0eb2DcA0F28;
        uint256 currentDay = tc.getCurrentDay();
        
        console.log("=== Initialize Reward System ===");
        console.log("User:", user);
        console.log("Current Day:", currentDay);
        console.log("User LCV Balance:", lcv.balanceOf(user));
        
        // 检查当前奖励状态
        uint256 dayPriceU = rd.dayPriceU(currentDay);
        uint256 dayAvailable = rd.dayAvailable(currentDay);
        bool finalized = rd.finalized(currentDay);
        
        console.log("Current Reward Status:");
        console.log("  Day Price U:", dayPriceU);
        console.log("  Day Available:", dayAvailable);
        console.log("  Day Finalized:", finalized);
        
        if (dayPriceU == 0) {
            // 需要初始化奖励系统
            uint256 userLcvBalance = lcv.balanceOf(user);
            
            if (userLcvBalance >= 1000e18) {
                console.log("Initializing reward system with user's LCV...");
                
                // 步骤1：转移 LCV 到 RewardDistributor
                uint256 rewardAmount = 1000e18; // 1000 LCV
                uint256 priceU = 1e6; // 1 USDT per LCV
                
                console.log("Transferring", rewardAmount / 1e18, "LCV to RewardDistributor...");
                lcv.transfer(REWARD_DISTRIBUTOR, rewardAmount);
                
                // 步骤2：通知每日奖励
                console.log("Notifying daily rewards...");
                rd.notifyDailyRewards(currentDay, rewardAmount, priceU);
                
                // 步骤3：完成每日结算
                console.log("Finalizing day...");
                rd.finalizeDay(currentDay);
                
                console.log("Reward system initialized successfully!");
                
                // 重新检查状态
                dayPriceU = rd.dayPriceU(currentDay);
                dayAvailable = rd.dayAvailable(currentDay);
                finalized = rd.finalized(currentDay);
                
                console.log("Updated Reward Status:");
                console.log("  Day Price U:", dayPriceU);
                console.log("  Day Available:", dayAvailable);
                console.log("  Day Finalized:", finalized);
                
            } else {
                console.log("Insufficient LCV balance for initialization");
                console.log("Required: 1000 LCV, Available:", userLcvBalance / 1e18);
            }
        } else {
            console.log("Reward system already initialized for today");
        }
        
        vm.stopBroadcast();
    }
}