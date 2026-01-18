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
    function dayTotalActivityU(uint256 day) external view returns (uint256);
    function dayUserCount(uint256 day) external view returns (uint256);
    function smallAreaU(address user) external view returns (uint256);
}

interface IAccountManager {
    function getWallet(address user) external view returns (address);
    function totalUsers() external view returns (uint256);
}

/**
 * @title TestDynamicReward
 * @notice 测试动态奖励系统（小区奖励）
 */
contract TestDynamicReward is Script {
    // BSC Testnet 部署地址
    ISmallAreaReward constant SAR = ISmallAreaReward(0x494e0B721711648210b036c63C0D485a66cfE018);
    IRewardDistributor constant RD = IRewardDistributor(0x8cffe15d2bdD6a426d978a800d49a8217505C934);
    IInteractionContract constant IC = IInteractionContract(0x0Bc9765c243b2693DF0FE7b9803660af3E90472a);
    IOnchainRewardsController constant ORC = IOnchainRewardsController(0x16a7fE61Ee9C65a74393dBD977F1C5c4228158BB);
    IAccountManager constant AM = IAccountManager(0x800872A84d4F71A10b4e31dEb9A3872233C5a065);

    address constant TEST_USER = 0xeEa3025188f5C037eba2A2F21c87B0eb2DcA0F28;

    function run() external view {
        uint256 day = IC.currentDay();
        
        console.log("========================================");
        console.log("  Dynamic Reward System Test");
        console.log("========================================");
        console.log("");
        
        // 1. 系统状态
        checkSystemStatus(day);
        
        // 2. 小区奖励状态
        checkSARStatus(day);
        
        // 3. 用户奖励详情
        checkUserReward(day, TEST_USER);
        
        console.log("========================================");
        console.log("Test completed!");
        console.log("========================================");
    }

    function checkSystemStatus(uint256 day) internal view {
        console.log("=== 1. System Status ===");
        console.log("Current Day:", day);
        console.log("Total Users:", AM.totalUsers());
        console.log("Day Activity U:", ORC.dayTotalActivityU(day) / 1e18);
        console.log("Day User Count:", ORC.dayUserCount(day));
        console.log("Daily Reinvest U:", IC.dailyReinvestU(day) / 1e18);
        console.log("RD Available:", RD.dayAvailable(day) / 1e18);
        
        // Check previous days
        console.log("");
        console.log("=== Previous Days ===");
        for (uint256 i = 1; i <= 5; i++) {
            if (day >= i) {
                uint256 prevDay = day - i;
                uint256 reinvest = IC.dailyReinvestU(prevDay);
                if (reinvest > 0) {
                    console.log("Day", prevDay, "- Reinvest:", reinvest / 1e18);
                }
            }
        }
        console.log("");
    }

    function checkSARStatus(uint256 day) internal view {
        console.log("=== 2. SmallAreaReward Status ===");
        console.log("Day:", day);
        console.log("Price U:", SAR.dayPriceU(day) / 1e18);
        console.log("Total Pool:", SAR.dayTotalPool(day) / 1e18);
        console.log("Available:", SAR.dayAvailable(day) / 1e18);
        console.log("Total Weighted:", SAR.dayTotalWeighted(day) / 1e18);
        console.log("Weights Done:", SAR.weightsDone(day));
        console.log("Weight Cursor:", SAR.weightCursor(day));
        console.log("Distribute Cursor:", SAR.distributeCursor(day));
        console.log("Wallet Count:", SAR.dayWalletCount(day));
        console.log("");
    }

    function checkUserReward(uint256 day, address user) internal view {
        console.log("=== 3. User Reward Details ===");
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
        console.log("");
    }

    function processRewards(uint256 day) internal {
        console.log("=== 4. Processing Rewards ===");
        
        vm.startBroadcast();
        
        // Step 1: Trigger if needed
        if (RD.dayAvailable(day) == 0) {
            console.log("Step 1: Triggering daily redemption...");
            IC.triggerDailyRedemption(day);
            console.log("  RD Available:", RD.dayAvailable(day) / 1e18);
        }
        
        // Step 2: Finalize if needed
        if (!RD.dayFinalized(day)) {
            console.log("Step 2: Finalizing day...");
            RD.finalizeDay(day);
            console.log("  SAR Pool:", SAR.dayTotalPool(day) / 1e18);
        }
        
        // Step 3: Compute weights if needed
        if (!SAR.weightsDone(day)) {
            console.log("Step 3: Computing weights...");
            uint256 batchSize = 50;
            uint256 total = AM.totalUsers();
            while (!SAR.weightsDone(day)) {
                SAR.computeWeights(day, batchSize);
                console.log("  Weight Cursor:", SAR.weightCursor(day));
            }
            console.log("  Total Weighted:", SAR.dayTotalWeighted(day) / 1e18);
        }
        
        // Step 4: Distribute pending if needed
        uint256 totalUsers = AM.totalUsers();
        if (SAR.distributeCursor(day) < totalUsers) {
            console.log("Step 4: Distributing pending...");
            uint256 batchSize = 50;
            while (SAR.distributeCursor(day) < totalUsers) {
                SAR.distributePending(day, batchSize);
                console.log("  Distribute Cursor:", SAR.distributeCursor(day));
            }
            console.log("  Wallet Count:", SAR.dayWalletCount(day));
        }
        
        vm.stopBroadcast();
        
        console.log("Process completed!");
        console.log("");
    }
}
