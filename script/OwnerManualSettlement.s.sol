// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "forge-std/Script.sol";
import "../src/interaction/InteractionContract.sol";
import "../src/reward/RewardDistributor.sol";
import "../src/core/TimeConfig.sol";
import "../src/tokens/LCVToken.sol";

contract OwnerManualSettlement is Script {
    // BSC 测试网地址
    address constant INTERACTION_CONTRACT = 0x0Bc9765c243b2693DF0FE7b9803660af3E90472a;
    address constant REWARD_DISTRIBUTOR = 0x8cffe15d2bdD6a426d978a800d49a8217505C934;
    address constant TIME_CONFIG = 0x4Fc576B8BEdA5a0AAFE8cE75feF2a952955EF4B4;
    address constant LCV_TOKEN = 0xD39c39c79f2237e0CD0079E995460b52cD96E678;
    
    // 需要使用 LCV owner 的私钥
    // 从部署文件看，owner 是 0x64FCd6501812Eea4f161079Eb3F3De0C56C85E5E
    
    function run() external {
        // 使用环境变量中的私钥（应该是 owner 的私钥）
        vm.startBroadcast();
        
        InteractionContract ic = InteractionContract(INTERACTION_CONTRACT);
        RewardDistributor rd = RewardDistributor(REWARD_DISTRIBUTOR);
        TimeConfig tc = TimeConfig(TIME_CONFIG);
        LCVToken lcv = LCVToken(LCV_TOKEN);
        
        uint256 currentDay = tc.getCurrentDay();
        
        console.log("=== Owner Manual Daily Settlement ===");
        console.log("Current Day:", currentDay);
        console.log("Current Time:", block.timestamp);
        console.log("Sender (should be owner):", msg.sender);
        
        // 检查发送者是否是 LCV owner
        address lcvOwner = lcv.owner();
        console.log("LCV Owner:", lcvOwner);
        require(msg.sender == lcvOwner, "Must be LCV owner");
        
        // 检查当前奖励状态
        uint256 dayPriceU = rd.dayPriceU(currentDay);
        uint256 dayAvailable = rd.dayAvailable(currentDay);
        bool finalized = rd.finalized(currentDay);
        
        console.log("Day Price U:", dayPriceU);
        console.log("Day Available:", dayAvailable);
        console.log("Day Finalized:", finalized);
        
        if (dayPriceU == 0) {
            // 手动向 RewardDistributor 发送一些 LCV 作为奖励
            uint256 mockRewardAmount = 1000e18; // 1000 LCV
            uint256 mockPriceU = 1e6; // 1 USDT per LCV
            
            // 检查 LCV 余额
            uint256 lcvBalance = lcv.balanceOf(msg.sender);
            console.log("Owner LCV Balance:", lcvBalance);
            
            if (lcvBalance >= mockRewardAmount) {
                console.log("Transferring LCV to RewardDistributor...");
                lcv.transfer(REWARD_DISTRIBUTOR, mockRewardAmount);
                
                console.log("Notifying daily rewards...");
                rd.notifyDailyRewards(currentDay, mockRewardAmount, mockPriceU);
                
                console.log("Reward notification completed");
                
                // 更新状态
                dayPriceU = rd.dayPriceU(currentDay);
                dayAvailable = rd.dayAvailable(currentDay);
                console.log("Updated Day Price U:", dayPriceU);
                console.log("Updated Day Available:", dayAvailable);
            } else {
                console.log("Insufficient LCV balance");
                return;
            }
        }
        
        // 如果有奖励但未完成，尝试完成结算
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