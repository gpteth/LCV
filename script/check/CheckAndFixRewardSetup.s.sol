// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "forge-std/Script.sol";
import "../../src/interaction/InteractionContract.sol";
import "../../src/reward/RewardDistributor.sol";
import "../../src/reward/ReferralReward.sol";
import "../../src/reward/PerformanceReward.sol";
import "../../src/reward/BombPool.sol";
import "../../src/reward/NodeReward.sol";
import "../../src/bond/BondCore.sol";
import "../../src/core/TimeConfig.sol";

contract CheckAndFixRewardSetup is Script {
    // BSC Testnet addresses from deployments.bsc_testnet.json
    address constant BOND_CORE = 0x1A5Ae8b2BaEA753DDfA397e0DADd710a158D23b1;
    address constant INTERACTION_CONTRACT = 0x0Bc9765c243b2693DF0FE7b9803660af3E90472a;
    address constant REWARD_DISTRIBUTOR = 0x8cffe15d2bdD6a426d978a800d49a8217505C934;
    address constant REFERRAL_REWARD = 0x329969e8E22D5D70d0245EcF3547118ec86E4902;
    address constant PERFORMANCE_REWARD = 0x366aD1abA2Da90348cCdC68304C89321A508f600;
    address constant BOMB_POOL = 0xb8C9C48b1aACc040c5Ee4c99C6B46E074203A4b4;
    address constant NODE_REWARD = 0x598039eaaa2929938B7bF02B21f0f64A19DC8f5A;
    address constant TIME_CONFIG = 0x4Fc576B8BEdA5a0AAFE8cE75feF2a952955EF4B4;
    address constant TREASURY = 0xA943eEcC6B2C6499c8D68596964dA2a601Fb0402;
    
    function run() external {
        vm.startBroadcast();
        
        console.log("=== Checking Current Configuration ===");
        checkCurrentConfig();
        
        console.log("\n=== Fixing Missing Configuration ===");
        fixConfiguration();
        
        console.log("\n=== Running Daily Settlement for Current Day ===");
        runDailySettlement();
        
        vm.stopBroadcast();
    }
    
    function checkCurrentConfig() internal view {
        InteractionContract ic = InteractionContract(INTERACTION_CONTRACT);
        RewardDistributor rd = RewardDistributor(REWARD_DISTRIBUTOR);
        BondCore bc = BondCore(BOND_CORE);
        TimeConfig tc = TimeConfig(TIME_CONFIG);
        
        uint256 currentDay = tc.getCurrentDay();
        console.log("Current Day:", currentDay);
        console.log("Current Time:", block.timestamp);
        
        // Check InteractionContract config
        console.log("\n--- InteractionContract Config ---");
        console.log("RewardReceiver:", ic.rewardReceiver());
        console.log("BondCore:", ic.bondCore());
        console.log("TimeConfig:", ic.timeConfig());
        
        // Check RewardDistributor config
        console.log("\n--- RewardDistributor Config ---");
        console.log("LPReceiver:", rd.lpReceiver());
        console.log("DynamicTaxReceiver:", rd.dynamicTaxReceiver());
        console.log("ReferralReward:", rd.referralReward());
        console.log("PerformanceReward:", rd.performanceReward());
        console.log("BombPool:", rd.bombPool());
        console.log("NodeReward:", rd.nodeReward());
        
        // Check BondCore config
        console.log("\n--- BondCore Config ---");
        console.log("BombPool:", bc.bombPool());
        
        // Check daily status
        console.log("\n--- Daily Status ---");
        console.log("DailyReinvestU[", currentDay, "]:", ic.dailyReinvestU(currentDay));
        console.log("DayPriceU[", currentDay, "]:", rd.dayPriceU(currentDay));
        console.log("DayAvailable[", currentDay, "]:", rd.dayAvailable(currentDay));
    }
    
    function fixConfiguration() internal {
        InteractionContract ic = InteractionContract(INTERACTION_CONTRACT);
        RewardDistributor rd = RewardDistributor(REWARD_DISTRIBUTOR);
        BondCore bc = BondCore(BOND_CORE);
        
        // Fix InteractionContract configuration
        if (ic.rewardReceiver() != REWARD_DISTRIBUTOR) {
            console.log("Setting RewardReceiver...");
            ic.setRewardReceiver(REWARD_DISTRIBUTOR);
        }
        
        if (ic.timeConfig() != TIME_CONFIG) {
            console.log("Setting TimeConfig...");
            ic.setTimeConfig(TIME_CONFIG);
        }
        
        // Fix RewardDistributor configuration
        if (rd.lpReceiver() == address(0)) {
            console.log("Setting LPReceiver to Treasury...");
            rd.setLPReceiver(TREASURY);
        }
        
        if (rd.dynamicTaxReceiver() == address(0)) {
            console.log("Setting DynamicTaxReceiver to Treasury...");
            rd.setDynamicTaxReceiver(TREASURY);
        }
        
        if (rd.referralReward() != REFERRAL_REWARD) {
            console.log("Setting ReferralReward...");
            rd.setReferralReward(REFERRAL_REWARD);
        }
        
        if (rd.performanceReward() != PERFORMANCE_REWARD) {
            console.log("Setting PerformanceReward...");
            rd.setPerformanceReward(PERFORMANCE_REWARD);
        }
        
        if (rd.bombPool() != BOMB_POOL) {
            console.log("Setting BombPool...");
            rd.setBombPool(BOMB_POOL);
        }
        
        if (rd.nodeReward() != NODE_REWARD) {
            console.log("Setting NodeReward...");
            rd.setNodeReward(NODE_REWARD);
        }
        
        // Fix BondCore configuration
        if (bc.bombPool() != BOMB_POOL) {
            console.log("Setting BondCore BombPool...");
            bc.setBombPool(BOMB_POOL);
        }
    }
    
    function runDailySettlement() internal {
        InteractionContract ic = InteractionContract(INTERACTION_CONTRACT);
        RewardDistributor rd = RewardDistributor(REWARD_DISTRIBUTOR);
        ReferralReward rr = ReferralReward(REFERRAL_REWARD);
        PerformanceReward pr = PerformanceReward(PERFORMANCE_REWARD);
        TimeConfig tc = TimeConfig(TIME_CONFIG);
        
        uint256 currentDay = tc.getCurrentDay();
        
        // Check if we need to settle previous day
        if (currentDay > 0) {
            uint256 prevDay = currentDay - 1;
            
            console.log("Checking settlement for day:", prevDay);
            
            // Check if daily redemption was triggered
            if (ic.dailyReinvestU(prevDay) > 0 && rd.dayPriceU(prevDay) == 0) {
                console.log("Triggering daily redemption for day:", prevDay);
                try ic.triggerDailyRedemption(prevDay) {
                    console.log("Daily redemption triggered successfully");
                } catch Error(string memory reason) {
                    console.log("Daily redemption failed:", reason);
                }
            }
            
            // Check if RewardDistributor finalization is needed
            if (rd.dayAvailable(prevDay) > 0 && !rd.finalized(prevDay)) {
                console.log("Finalizing day in RewardDistributor:", prevDay);
                try rd.finalizeDay(prevDay) {
                    console.log("Day finalized successfully");
                } catch Error(string memory reason) {
                    console.log("Day finalization failed:", reason);
                }
            }
            
            // Check if ReferralReward computation is needed
            if (rd.dayPriceU(prevDay) > 0) {
                console.log("Computing ReferralReward for day:", prevDay);
                try rr.computeDay(prevDay, 100) {
                    console.log("ReferralReward computed successfully");
                } catch Error(string memory reason) {
                    console.log("ReferralReward computation failed:", reason);
                }
            }
            
            // Check if PerformanceReward weights computation is needed
            if (rd.dayPriceU(prevDay) > 0) {
                console.log("Computing PerformanceReward weights for day:", prevDay);
                try pr.computeWeights(prevDay, 100) {
                    console.log("PerformanceReward weights computed successfully");
                } catch Error(string memory reason) {
                    console.log("PerformanceReward weights computation failed:", reason);
                }
                
                // Try to distribute pending rewards
                console.log("Distributing PerformanceReward for day:", prevDay);
                try pr.distributePending(prevDay, 100) {
                    console.log("PerformanceReward distributed successfully");
                } catch Error(string memory reason) {
                    console.log("PerformanceReward distribution failed:", reason);
                }
            }
        }
        
        console.log("Daily settlement process completed");
    }
}
