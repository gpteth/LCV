// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "forge-std/Script.sol";
import "../src/reward/RewardDistributor.sol";
import "../src/interaction/InteractionContract.sol";
import "../src/core/TimeConfig.sol";
import "../src/tokens/LCVToken.sol";

contract TriggerRewardSystem is Script {
    // BSC Testnet addresses
    address constant REWARD_DISTRIBUTOR = 0x8cffe15d2bdD6a426d978a800d49a8217505C934;
    address constant INTERACTION_CONTRACT = 0x0Bc9765c243b2693DF0FE7b9803660af3E90472a;
    address constant TIME_CONFIG = 0x4Fc576B8BEdA5a0AAFE8cE75feF2a952955EF4B4;
    address constant LCV_TOKEN = 0xD39c39c79f2237e0CD0079E995460b52cD96E678;
    
    function run() external {
        vm.startBroadcast();
        
        RewardDistributor rd = RewardDistributor(REWARD_DISTRIBUTOR);
        InteractionContract ic = InteractionContract(INTERACTION_CONTRACT);
        TimeConfig tc = TimeConfig(TIME_CONFIG);
        LCVToken lcv = LCVToken(LCV_TOKEN);
        
        uint256 currentDay = tc.getCurrentDay();
        address user = msg.sender;
        
        console.log("=== Triggering Reward System ===");
        console.log("Current Day:", currentDay);
        console.log("User:", user);
        console.log("User LCV Balance:", lcv.balanceOf(user));
        
        // 检查当前状态
        uint256 currentPriceU = rd.dayPriceU(currentDay);
        uint256 currentAvailable = rd.dayAvailable(currentDay);
        bool currentFinalized = rd.finalized(currentDay);
        
        console.log("Current Day Price U:", currentPriceU);
        console.log("Current Day Available:", currentAvailable);
        console.log("Current Day Finalized:", currentFinalized);
        
        // 如果当前天没有初始化，手动初始化
        if (currentPriceU == 0) {
            console.log("\n=== Initializing Current Day Rewards ===");
            
            // 使用用户的 LCV 来初始化奖励系统
            uint256 rewardAmount = 1000e18; // 1000 LCV
            uint256 priceU = 1e6; // 1 USDT per LCV
            
            uint256 userBalance = lcv.balanceOf(user);
            if (userBalance >= rewardAmount) {
                console.log("Transferring LCV to RewardDistributor...");
                console.log("Amount:", rewardAmount / 1e18, "LCV");
                lcv.transfer(REWARD_DISTRIBUTOR, rewardAmount);
                
                console.log("Notifying daily rewards...");
                rd.notifyDailyRewards(currentDay, rewardAmount, priceU);
                
                console.log("Finalizing day...");
                rd.finalizeDay(currentDay);
                
                console.log("Current day rewards initialized successfully!");
            } else {
                console.log("Insufficient LCV balance. Need:", rewardAmount / 1e18, "LCV");
                console.log("Current balance:", userBalance / 1e18, "LCV");
            }
        }
        
        // 处理历史天数（如果有再投资但没有奖励）
        console.log("\n=== Processing Historical Days ===");
        for (uint256 i = 1; i <= 3; i++) {
            if (currentDay >= i) {
                uint256 day = currentDay - i;
                uint256 reinvest = ic.dailyReinvestU(day);
                uint256 priceU = rd.dayPriceU(day);
                
                if (reinvest > 0 && priceU == 0) {
                    console.log("Processing day:", day);
                    console.log("  Reinvest amount:", reinvest / 1e18, "LCV");
                    
                    // 使用 InteractionContract 的 LCV 来处理历史奖励
                    uint256 icBalance = lcv.balanceOf(INTERACTION_CONTRACT);
                    if (icBalance >= reinvest) {
                        console.log("Using InteractionContract LCV for historical rewards");
                        console.log("Note: This requires InteractionContract owner to execute:");
                        console.log("1. Transfer LCV from IC to RD");
                        console.log("2. Call notifyDailyRewards");
                        console.log("3. Call finalizeDay");
                    }
                }
            }
        }
        
        // 最终状态检查
        console.log("\n=== Final Status Check ===");
        uint256 finalPriceU = rd.dayPriceU(currentDay);
        uint256 finalAvailable = rd.dayAvailable(currentDay);
        bool finalFinalized = rd.finalized(currentDay);
        
        console.log("Final Day Price U:", finalPriceU);
        console.log("Final Day Available:", finalAvailable);
        console.log("Final Day Finalized:", finalFinalized);
        
        if (finalPriceU > 0) {
            console.log("SUCCESS: Reward system is now active!");
        } else {
            console.log("INFO: Reward system still needs manual initialization");
        }
        
        vm.stopBroadcast();
    }
}