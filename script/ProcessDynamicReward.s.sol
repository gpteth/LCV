// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Script, console} from "forge-std/Script.sol";

interface ISmallAreaReward {
    function dayPriceU(uint256 day) external view returns (uint256);
    function dayAvailable(uint256 day) external view returns (uint256);
    function dayTotalPool(uint256 day) external view returns (uint256);
    function dayTotalWeighted(uint256 day) external view returns (uint256);
    function weightCursor(uint256 day) external view returns (uint256);
    function distributeCursor(uint256 day) external view returns (uint256);
    function weightsDone(uint256 day) external view returns (bool);
    function computeWeights(uint256 day, uint256 maxUsers) external;
    function distributePending(uint256 day, uint256 maxUsers) external;
    function dayWalletCount(uint256 day) external view returns (uint256);
}

interface IRewardDistributor {
    function dayAvailable(uint256 day) external view returns (uint256);
    function finalizeDay(uint256 day) external;
}

interface IInteractionContract {
    function dailyReinvestU(uint256 day) external view returns (uint256);
    function currentDay() external view returns (uint256);
    function triggerDailyRedemption(uint256 day) external;
}

interface IAccountManager {
    function totalUsers() external view returns (uint256);
}

/**
 * @title ProcessDynamicReward
 * @notice 执行动态奖励系统的完整流程
 * @dev 使用方法：
 *   1. 查看状态：forge script script/ProcessDynamicReward.s.sol:ProcessDynamicReward --sig "checkStatus(uint256)" <day> --fork-url $BSC_TESTNET_RPC
 *   2. 触发奖励：forge script script/ProcessDynamicReward.s.sol:ProcessDynamicReward --sig "trigger(uint256)" <day> --fork-url $BSC_TESTNET_RPC --broadcast --private-key $PRIVATE_KEY
 *   3. 完整流程：forge script script/ProcessDynamicReward.s.sol:ProcessDynamicReward --sig "fullProcess(uint256,uint256)" <day> <batchSize> --fork-url $BSC_TESTNET_RPC --broadcast --private-key $PRIVATE_KEY
 */
contract ProcessDynamicReward is Script {
    // BSC Testnet 部署地址
    ISmallAreaReward constant SAR = ISmallAreaReward(0x494e0B721711648210b036c63C0D485a66cfE018);
    IRewardDistributor constant RD = IRewardDistributor(0x8cffe15d2bdD6a426d978a800d49a8217505C934);
    IInteractionContract constant IC = IInteractionContract(0x0Bc9765c243b2693DF0FE7b9803660af3E90472a);
    IAccountManager constant AM = IAccountManager(0x800872A84d4F71A10b4e31dEb9A3872233C5a065);

    /// @notice 查看当前状态
    function checkStatus(uint256 day) public view {
        console.log("========================================");
        console.log("  Dynamic Reward Status Check");
        console.log("========================================");
        console.log("Day:", day);
        console.log("");
        
        console.log("=== RewardDistributor ===");
        console.log("Available:", RD.dayAvailable(day) / 1e18);
        console.log("");
        
        console.log("=== SmallAreaReward ===");
        console.log("Price U:", SAR.dayPriceU(day) / 1e18);
        console.log("Total Pool:", SAR.dayTotalPool(day) / 1e18);
        console.log("Available:", SAR.dayAvailable(day) / 1e18);
        console.log("Total Weighted:", SAR.dayTotalWeighted(day) / 1e18);
        console.log("Weights Done:", SAR.weightsDone(day));
        console.log("Weight Cursor:", SAR.weightCursor(day));
        console.log("Distribute Cursor:", SAR.distributeCursor(day));
        console.log("Wallet Count:", SAR.dayWalletCount(day));
        console.log("Total Users:", AM.totalUsers());
        console.log("");
        
        console.log("=== Daily Reinvest ===");
        console.log("Reinvest U:", IC.dailyReinvestU(day) / 1e18);
        console.log("");
    }

    /// @notice Step 1: 触发每日兑付
    function trigger(uint256 day) public {
        console.log("=== Step 1: Trigger Daily Redemption ===");
        console.log("Day:", day);
        
        vm.startBroadcast();
        IC.triggerDailyRedemption(day);
        vm.stopBroadcast();
        
        console.log("Success! RD Available:", RD.dayAvailable(day) / 1e18);
    }

    /// @notice Step 2: Finalize（拆分奖励）
    function finalize(uint256 day) public {
        console.log("=== Step 2: Finalize Day ===");
        console.log("Day:", day);
        
        vm.startBroadcast();
        RD.finalizeDay(day);
        vm.stopBroadcast();
        
        console.log("Success! SAR Pool:", SAR.dayTotalPool(day) / 1e18);
    }

    /// @notice Step 3: 计算权重
    function computeWeights(uint256 day, uint256 batchSize) public {
        console.log("=== Step 3: Compute Weights ===");
        console.log("Day:", day);
        console.log("Batch Size:", batchSize);
        
        uint256 totalUsers = AM.totalUsers();
        uint256 processed = 0;
        
        vm.startBroadcast();
        while (!SAR.weightsDone(day)) {
            SAR.computeWeights(day, batchSize);
            processed += batchSize;
            console.log("Processed:", SAR.weightCursor(day), "/", totalUsers);
        }
        vm.stopBroadcast();
        
        console.log("Success! Total Weighted:", SAR.dayTotalWeighted(day) / 1e18);
    }

    /// @notice Step 4: 分配奖励
    function distribute(uint256 day, uint256 batchSize) public {
        console.log("=== Step 4: Distribute Pending ===");
        console.log("Day:", day);
        console.log("Batch Size:", batchSize);
        
        uint256 totalUsers = AM.totalUsers();
        
        vm.startBroadcast();
        while (SAR.distributeCursor(day) < totalUsers) {
            SAR.distributePending(day, batchSize);
            console.log("Processed:", SAR.distributeCursor(day), "/", totalUsers);
        }
        vm.stopBroadcast();
        
        console.log("Success! Wallet Count:", SAR.dayWalletCount(day));
    }

    /// @notice 完整流程：从触发到分配
    function fullProcess(uint256 day, uint256 batchSize) public {
        console.log("========================================");
        console.log("  Full Dynamic Reward Process");
        console.log("========================================");
        console.log("Day:", day);
        console.log("Batch Size:", batchSize);
        console.log("");
        
        // Step 1: Trigger
        if (RD.dayAvailable(day) == 0) {
            trigger(day);
        } else {
            console.log("Step 1: Already triggered");
        }
        console.log("");
        
        // Step 2: Finalize
        if (SAR.dayTotalPool(day) == 0) {
            finalize(day);
        } else {
            console.log("Step 2: Already finalized");
        }
        console.log("");
        
        // Step 3: Compute Weights
        if (!SAR.weightsDone(day)) {
            computeWeights(day, batchSize);
        } else {
            console.log("Step 3: Weights already computed");
        }
        console.log("");
        
        // Step 4: Distribute
        uint256 totalUsers = AM.totalUsers();
        if (SAR.distributeCursor(day) < totalUsers) {
            distribute(day, batchSize);
        } else {
            console.log("Step 4: Already distributed");
        }
        console.log("");
        
        console.log("========================================");
        console.log("  Process Completed!");
        console.log("========================================");
        checkStatus(day);
    }

    /// @notice 默认运行：查看当前天数状态
    function run() public view {
        uint256 day = IC.currentDay();
        checkStatus(day);
    }
}
