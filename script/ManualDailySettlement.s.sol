// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "forge-std/Script.sol";
import "../src/interaction/InteractionContract.sol";
import "../src/reward/RewardDistributor.sol";
import "../src/core/TimeConfig.sol";
import "../src/tokens/LCVToken.sol";

contract ManualDailySettlement is Script {
    // BSC 测试网地址
    address constant INTERACTION_CONTRACT = 0x0Bc9765c243b2693DF0FE7b9803660af3E90472a;
    address constant REWARD_DISTRIBUTOR = 0x8cffe15d2bdD6a426d978a800d49a8217505C934;
    address constant TIME_CONFIG = 0x4Fc576B8BEdA5a0AAFE8cE75feF2a952955EF4B4;
    address constant LCV_TOKEN = 0xD39c39c79f2237e0CD0079E995460b52cD96E678;
    
    function run() external {
        vm.startBroadcast();
        
        InteractionContract ic = InteractionContract(INTERACTION_CONTRACT);
        RewardDistributor rd = RewardDistributor(REWARD_DISTRIBUTOR);
        TimeConfig tc = TimeConfig(TIME_CONFIG);
        LCVToken lcv = LCVToken(LCV_TOKEN);
        
        uint256 currentDay = tc.getCurrentDay();
        
        console.log("=== Manual Daily Settlement ===");
        console.log("Current Day:", currentDay);
        console.log("Current Time:", block.timestamp);
        
        // Check pending reinvestment
        uint256 reinvestAmount = ic.dailyReinvestU(currentDay);
        console.log("Daily Reinvest Amount:", reinvestAmount);
        
        if (reinvestAmount == 0) {
            console.log("No reinvestment today, manually adding LCV to reward pool...");
            
            // Manually send some LCV to RewardDistributor as rewards
            uint256 mockRewardAmount = 1000e18; // 1000 LCV
            uint256 mockPriceU = 1e6; // 1 USDT per LCV
            
            // Check LCV balance
            uint256 lcvBalance = lcv.balanceOf(msg.sender);
            console.log("Sender LCV Balance:", lcvBalance);
            
            if (lcvBalance < mockRewardAmount) {
                console.log("Insufficient LCV balance, using available amount...");
                mockRewardAmount = lcvBalance / 2; // Use half of available balance
            }
            
            if (mockRewardAmount > 0) {
                // Transfer LCV to RewardDistributor
                lcv.transfer(REWARD_DISTRIBUTOR, mockRewardAmount);
                
                // Manually notify daily rewards
                console.log("Manually notifying daily rewards...");
                rd.notifyDailyRewards(currentDay, mockRewardAmount, mockPriceU);
                
                console.log("Reward notification completed");
            } else {
                console.log("No LCV available for rewards");
            }
        }
        
        // Check reward status
        uint256 dayPriceU = rd.dayPriceU(currentDay);
        uint256 dayAvailable = rd.dayAvailable(currentDay);
        bool finalized = rd.finalized(currentDay);
        
        console.log("Day Price U:", dayPriceU);
        console.log("Day Available:", dayAvailable);
        console.log("Day Finalized:", finalized);
        
        // If rewards available but not finalized, try to finalize
        if (dayAvailable > 0 && !finalized) {
            console.log("Finalizing day...");
            try rd.finalizeDay(currentDay) {
                console.log("Day finalized successfully");
            } catch Error(string memory reason) {
                console.log("Finalization failed:", reason);
            }
        }
        
        console.log("Manual settlement process completed");
        
        vm.stopBroadcast();
    }
}