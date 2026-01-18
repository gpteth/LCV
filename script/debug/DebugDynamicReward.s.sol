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
    function pending(uint256 day, address wallet) external view returns (uint256);
    function claimableNow(uint256 day, address wallet) external view returns (uint256);
    function computeWeights(uint256 day, uint256 maxUsers) external;
    function distributePending(uint256 day, uint256 maxUsers) external;
    function release(uint256 day, address wallet) external;
    function releaseDay(uint256 day, uint256 offset, uint256 limit) external;
    function dayWalletCount(uint256 day) external view returns (uint256);
    function getLockOrderExplain(uint256 day, address userEOA) external view returns (
        address userWallet,
        uint256 smallAreaU,
        uint256 bonusBps,
        uint256 personalBoostedSmallAreaU,
        uint256 dayTotalWeightedU,
        uint256 rewardU,
        uint256 entitlementLCV,
        uint256 claimedLCV,
        uint256 claimableNowLCV,
        uint256 vestingStartTs,
        uint256 priceU,
        uint256 dayPoolLCV
    );
}

interface IReferralReward {
    function kindAvailable(uint256 day, uint8 kind) external view returns (uint256);
    function pending(uint256 day, uint8 kind, address wallet) external view returns (uint256);
    function computeDay(uint256 day, uint256 maxUsers) external;
    function computeCursor(uint256 day) external view returns (uint256);
    function claimableNow(uint256 day, uint8 kind, address wallet) external view returns (uint256);
    function release(uint256 day, uint8 kind, address wallet) external;
    function releaseDay(uint256 day, uint8 kind, uint256 offset, uint256 limit) external;
    function dayWalletCount(uint256 day, uint8 kind) external view returns (uint256);
}

interface IRewardDistributor {
    function dayAvailable(uint256 day) external view returns (uint256);
    function finalizeDay(uint256 day) external;
    function dayFinalized(uint256 day) external view returns (bool);
}

interface IInteractionContract {
    function dailyReinvestU(uint256 day) external view returns (uint256);
    function currentDay() external view returns (uint256);
    function triggerDailyRedemption(uint256 day) external;
}

interface IOnchainRewardsController {
    function dayActivityU(uint256 day, address user) external view returns (uint256);
    function dayTotalActivityU(uint256 day) external view returns (uint256);
    function dayUserCount(uint256 day) external view returns (uint256);
    function smallAreaU(address user) external view returns (uint256);
    function smallAreaBonusU(address user) external view returns (uint256);
}

interface IAccountManager {
    function getReferrer(address user) external view returns (address);
    function getWallet(address user) external view returns (address);
    function totalUsers() external view returns (uint256);
    function getLevelBonusBps(address user) external view returns (uint256);
}

interface ITimeConfig {
    function daySeconds() external view returns (uint256);
}

interface IERC20 {
    function balanceOf(address) external view returns (uint256);
}

contract DebugDynamicReward is Script {
    // BSC Testnet 部署地址
    ISmallAreaReward constant SAR = ISmallAreaReward(0x494e0B721711648210b036c63C0D485a66cfE018);
    IReferralReward constant RR = IReferralReward(0x329969e8E22D5D70d0245EcF3547118ec86E4902);
    IRewardDistributor constant RD = IRewardDistributor(0x8cffe15d2bdD6a426d978a800d49a8217505C934);
    IInteractionContract constant IC = IInteractionContract(0x0Bc9765c243b2693DF0FE7b9803660af3E90472a);
    IOnchainRewardsController constant ORC = IOnchainRewardsController(0x16a7fE61Ee9C65a74393dBD977F1C5c4228158BB);
    IAccountManager constant AM = IAccountManager(0x800872A84d4F71A10b4e31dEb9A3872233C5a065);
    ITimeConfig constant TC = ITimeConfig(0x4Fc576B8BEdA5a0AAFE8cE75feF2a952955EF4B4);
    IERC20 constant LCV = IERC20(0xD39c39c79f2237e0CD0079E995460b52cD96E678);

    uint8 constant KIND_DIRECT = 2;
    uint8 constant KIND_INDIRECT = 3;

    // ==================== 状态查询 ====================

    /// @notice 查看当前系统状态
    function checkSystem() public view {
        uint256 day = IC.currentDay();
        console.log("=== System Status ===");
        console.log("Current Day:", day);
        console.log("Day Seconds:", TC.daySeconds());
        console.log("Total Users:", AM.totalUsers());
        console.log("");
        
        console.log("=== Day", day, "Activity ===");
        console.log("Total Activity U:", ORC.dayTotalActivityU(day) / 1e18);
        console.log("User Count:", ORC.dayUserCount(day));
        console.log("Daily Reinvest U:", IC.dailyReinvestU(day) / 1e18);
        console.log("");
        
        console.log("=== RewardDistributor ===");
        console.log("Day Available:", RD.dayAvailable(day) / 1e18);
        console.log("Day Finalized:", RD.dayFinalized(day));
    }

    /// @notice 查看某天的小区奖励状态
    function checkSAR(uint256 day) public view {
        console.log("=== SmallAreaReward Day", day, "===");
        console.log("Price U:", SAR.dayPriceU(day) / 1e18);
        console.log("Total Pool:", SAR.dayTotalPool(day) / 1e18);
        console.log("Available:", SAR.dayAvailable(day) / 1e18);
        console.log("Total Weighted:", SAR.dayTotalWeighted(day) / 1e18);
        console.log("Weights Done:", SAR.weightsDone(day));
        console.log("Weight Cursor:", SAR.weightCursor(day));
        console.log("Distribute Cursor:", SAR.distributeCursor(day));
        console.log("Wallet Count:", SAR.dayWalletCount(day));
    }

    /// @notice 查看某天的推荐奖励状态
    function checkRR(uint256 day) public view {
        console.log("=== ReferralReward Day", day, "===");
        console.log("Direct Available:", RR.kindAvailable(day, KIND_DIRECT) / 1e18);
        console.log("Indirect Available:", RR.kindAvailable(day, KIND_INDIRECT) / 1e18);
        console.log("Compute Cursor:", RR.computeCursor(day));
        console.log("Direct Wallet Count:", RR.dayWalletCount(day, KIND_DIRECT));
        console.log("Indirect Wallet Count:", RR.dayWalletCount(day, KIND_INDIRECT));
    }

    /// @notice 查看用户的小区奖励详情
    function checkUserSAR(uint256 day, address user) public view {
        console.log("=== User SAR Day", day, "===");
        console.log("User:", user);
        
        (
            address wallet,
            uint256 smallAreaU,
            uint256 bonusBps,
            uint256 boosted,
            uint256 totalWeighted,
            uint256 rewardU,
            uint256 entitlement,
            uint256 claimed,
            uint256 claimable,
            uint256 vestingStart,
            uint256 priceU,
            uint256 pool
        ) = SAR.getLockOrderExplain(day, user);
        
        console.log("Wallet:", wallet);
        console.log("Small Area U:", smallAreaU / 1e18);
        console.log("Bonus Bps:", bonusBps);
        console.log("Boosted Small Area:", boosted / 1e18);
        console.log("Total Weighted:", totalWeighted / 1e18);
        console.log("Reward U:", rewardU / 1e18);
        console.log("Entitlement LCV:", entitlement / 1e18);
        console.log("Claimed LCV:", claimed / 1e18);
        console.log("Claimable Now:", claimable / 1e18);
        console.log("Vesting Start:", vestingStart);
        console.log("Price U:", priceU / 1e18);
        console.log("Day Pool:", pool / 1e18);
    }

    /// @notice 查看用户的推荐奖励详情
    function checkUserRR(uint256 day, address user) public view {
        console.log("=== User RR Day", day, "===");
        console.log("User:", user);
        
        address wallet = AM.getWallet(user);
        console.log("Wallet:", wallet);
        
        if (wallet != address(0)) {
            console.log("Direct Pending:", RR.pending(day, KIND_DIRECT, wallet) / 1e18);
            console.log("Direct Claimable:", RR.claimableNow(day, KIND_DIRECT, wallet) / 1e18);
            console.log("Indirect Pending:", RR.pending(day, KIND_INDIRECT, wallet) / 1e18);
            console.log("Indirect Claimable:", RR.claimableNow(day, KIND_INDIRECT, wallet) / 1e18);
        }
    }

    // ==================== 执行操作 ====================

    /// @notice Step 1: 触发每日兑付（生成奖励池）
    function step1_trigger(uint256 day) public {
        console.log("=== Step 1: Trigger Daily Redemption ===");
        console.log("Day:", day);
        
        vm.startBroadcast();
        IC.triggerDailyRedemption(day);
        vm.stopBroadcast();
        
        console.log("RD Available:", RD.dayAvailable(day) / 1e18);
    }

    /// @notice Step 2: Finalize（拆分奖励到各模块）
    function step2_finalize(uint256 day) public {
        console.log("=== Step 2: Finalize Day ===");
        console.log("Day:", day);
        
        uint256 gasBefore = gasleft();
        vm.startBroadcast();
        RD.finalizeDay(day);
        vm.stopBroadcast();
        uint256 gasUsed = gasBefore - gasleft();
        
        console.log("Gas Used:", gasUsed);
        console.log("SAR Pool:", SAR.dayTotalPool(day) / 1e18);
        console.log("RR Direct:", RR.kindAvailable(day, KIND_DIRECT) / 1e18);
        console.log("RR Indirect:", RR.kindAvailable(day, KIND_INDIRECT) / 1e18);
    }

    /// @notice Step 3a: 计算小区权重
    function step3a_computeWeights(uint256 day, uint256 maxUsers) public {
        console.log("=== Step 3a: Compute SAR Weights ===");
        console.log("Day:", day);
        console.log("Max Users:", maxUsers);
        
        uint256 gasBefore = gasleft();
        vm.startBroadcast();
        SAR.computeWeights(day, maxUsers);
        vm.stopBroadcast();
        uint256 gasUsed = gasBefore - gasleft();
        
        console.log("Gas Used:", gasUsed);
        console.log("Weights Done:", SAR.weightsDone(day));
        console.log("Total Weighted:", SAR.dayTotalWeighted(day) / 1e18);
    }

    /// @notice Step 3b: 分配小区奖励
    function step3b_distributePending(uint256 day, uint256 maxUsers) public {
        console.log("=== Step 3b: Distribute SAR Pending ===");
        console.log("Day:", day);
        console.log("Max Users:", maxUsers);
        
        uint256 gasBefore = gasleft();
        vm.startBroadcast();
        SAR.distributePending(day, maxUsers);
        vm.stopBroadcast();
        uint256 gasUsed = gasBefore - gasleft();
        
        console.log("Gas Used:", gasUsed);
        console.log("Distribute Cursor:", SAR.distributeCursor(day));
        console.log("Wallet Count:", SAR.dayWalletCount(day));
    }

    /// @notice Step 3c: 计算推荐奖励
    function step3c_computeRR(uint256 day, uint256 maxUsers) public {
        console.log("=== Step 3c: Compute RR ===");
        console.log("Day:", day);
        console.log("Max Users:", maxUsers);
        
        uint256 gasBefore = gasleft();
        vm.startBroadcast();
        RR.computeDay(day, maxUsers);
        vm.stopBroadcast();
        uint256 gasUsed = gasBefore - gasleft();
        
        console.log("Gas Used:", gasUsed);
        console.log("Compute Cursor:", RR.computeCursor(day));
    }

    /// @notice Step 4: 批量释放小区奖励
    function step4_releaseSAR(uint256 day, uint256 offset, uint256 limit) public {
        console.log("=== Step 4: Release SAR ===");
        console.log("Day:", day);
        console.log("Offset:", offset);
        console.log("Limit:", limit);
        
        uint256 gasBefore = gasleft();
        vm.startBroadcast();
        SAR.releaseDay(day, offset, limit);
        vm.stopBroadcast();
        uint256 gasUsed = gasBefore - gasleft();
        
        console.log("Gas Used:", gasUsed);
        console.log("Available After:", SAR.dayAvailable(day) / 1e18);
    }

    /// @notice Step 5: 批量释放推荐奖励
    function step5_releaseRR(uint256 day, uint8 kind, uint256 offset, uint256 limit) public {
        console.log("=== Step 5: Release RR ===");
        console.log("Day:", day);
        console.log("Kind:", kind);
        console.log("Offset:", offset);
        console.log("Limit:", limit);
        
        uint256 gasBefore = gasleft();
        vm.startBroadcast();
        RR.releaseDay(day, kind, offset, limit);
        vm.stopBroadcast();
        uint256 gasUsed = gasBefore - gasleft();
        
        console.log("Gas Used:", gasUsed);
    }

    // ==================== 完整流程 ====================

    /// @notice 执行完整的每日奖励流程
    function fullDayProcess(uint256 day, uint256 batchSize) public {
        console.log("=== Full Day Process ===");
        console.log("Day:", day);
        console.log("Batch Size:", batchSize);
        
        // Step 1: Trigger
        if (RD.dayAvailable(day) == 0) {
            step1_trigger(day);
        }
        
        // Step 2: Finalize
        if (!RD.dayFinalized(day)) {
            step2_finalize(day);
        }
        
        // Step 3a: Compute SAR Weights
        while (!SAR.weightsDone(day)) {
            step3a_computeWeights(day, batchSize);
        }
        
        // Step 3b: Distribute SAR Pending
        uint256 totalUsers = AM.totalUsers();
        while (SAR.distributeCursor(day) < totalUsers) {
            step3b_distributePending(day, batchSize);
        }
        
        // Step 3c: Compute RR
        uint256 dayUserCount = ORC.dayUserCount(day);
        while (RR.computeCursor(day) < dayUserCount) {
            step3c_computeRR(day, batchSize);
        }
        
        console.log("=== Day Process Complete ===");
    }

    // ==================== Gas 测试 ====================

    /// @notice 测试 computeWeights 的 gas 消耗
    function gasTest_computeWeights(uint256 day, uint256 maxUsers) public view {
        console.log("=== Gas Test: computeWeights ===");
        console.log("Day:", day);
        console.log("Max Users:", maxUsers);
        console.log("Current Cursor:", SAR.weightCursor(day));
        console.log("Total Users:", AM.totalUsers());
        console.log("Weights Done:", SAR.weightsDone(day));
        
        // 估算 gas：每个用户约 ~5000 gas（读取 smallAreaU + levelBonusBps + 写入）
        uint256 estimatedGas = maxUsers * 5000 + 30000; // 基础开销
        console.log("Estimated Gas:", estimatedGas);
    }

    /// @notice 测试 distributePending 的 gas 消耗
    function gasTest_distributePending(uint256 day, uint256 maxUsers) public view {
        console.log("=== Gas Test: distributePending ===");
        console.log("Day:", day);
        console.log("Max Users:", maxUsers);
        console.log("Current Cursor:", SAR.distributeCursor(day));
        console.log("Total Users:", AM.totalUsers());
        
        // 估算 gas：每个用户约 ~50000 gas（读取 + 计算 + 写入 pending + 记录 wallet）
        uint256 estimatedGas = maxUsers * 50000 + 30000;
        console.log("Estimated Gas:", estimatedGas);
    }
}
