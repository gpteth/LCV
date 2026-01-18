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

interface IAccountManager {
    function totalUsers() external view returns (uint256);
}

/**
 * @title TestDynamicRewardFlow
 * @notice 测试动态奖励系统完整流程
 */
contract TestDynamicRewardFlow is Script {
    // BSC Testnet 部署地址
    ISmallAreaReward constant SAR = ISmallAreaReward(0x494e0B721711648210b036c63C0D485a66cfE018);
    IRewardDistributor constant RD = IRewardDistributor(0x8cffe15d2bdD6a426d978a800d49a8217505C934);
    IInteractionContract constant IC = IInteractionContract(0x0Bc9765c243b2693DF0FE7b9803660af3E90472a);
    IAccountManager constant AM = IAccountManager(0x800872A84d4F71A10b4e31dEb9A3872233C5a065);

    address constant TEST_USER = 0xeEa3025188f5C037eba2A2F21c87B0eb2DcA0F28;

    function run() external view {
        uint256 currentDay = IC.currentDay();
        
        console.log("========================================");
        console.log("  Dynamic Reward Flow Test");
        console.log("========================================");
        console.log("");
        
        // 查找有再投资的历史天数
        console.log("=== Searching for days with reinvest ===");
        uint256 foundDay = 0;
        for (uint256 i = 1; i <= 10; i++) {
            if (currentDay >= i) {
                uint256 day = currentDay - i;
                uint256 reinvest = IC.dailyReinvestU(day);
                if (reinvest > 0) {
                    console.log("Day:", day);
                    console.log("Reinvest:", reinvest / 1e18, "U");
                    if (foundDay == 0) {
                        foundDay = day;
                    }
                }
            }
        }
        console.log("");
        
        if (foundDay == 0) {
            console.log("No days with reinvest found in last 10 days");
            console.log("Current system status:");
            console.log("- Current Day:", currentDay);
            console.log("- Total Users:", AM.totalUsers());
            console.log("");
            console.log("To test dynamic rewards:");
            console.log("1. Wait for existing bonds to generate reinvest");
            console.log("2. Or create multiple bonds over several days");
            return;
        }
        
        // 测试找到的天数
        console.log("=== Testing Day ===");
        console.log("Day:", foundDay);
        testDay(foundDay);
    }

    function testDay(uint256 day) internal view {
        console.log("");
        console.log("--- Day Status ---");
        console.log("Day:", day);
        
        // 1. 基础信息
        uint256 reinvest = IC.dailyReinvestU(day);
        uint256 rdAvailable = RD.dayAvailable(day);
        bool rdFinalized = RD.dayFinalized(day);
        
        console.log("Daily Reinvest U:", reinvest / 1e18);
        console.log("RD Available LCV:", rdAvailable / 1e18);
        console.log("RD Finalized:", rdFinalized);
        console.log("");
        
        // 2. 小区奖励状态
        uint256 sarPool = SAR.dayTotalPool(day);
        uint256 sarAvailable = SAR.dayAvailable(day);
        uint256 totalWeighted = SAR.dayTotalWeighted(day);
        bool weightsDone = SAR.weightsDone(day);
        uint256 weightCursor = SAR.weightCursor(day);
        uint256 distributeCursor = SAR.distributeCursor(day);
        uint256 walletCount = SAR.dayWalletCount(day);
        
        console.log("SAR Pool LCV:", sarPool / 1e18);
        console.log("SAR Available LCV:", sarAvailable / 1e18);
        console.log("Total Weighted U:", totalWeighted / 1e18);
        console.log("Weights Done:", weightsDone);
        console.log("Weight Cursor:", weightCursor);
        console.log("Distribute Cursor:", distributeCursor);
        console.log("Wallet Count:", walletCount);
        console.log("");
        
        // 3. 测试用户奖励
        console.log("--- Test User Reward ---");
        (
            address wallet,
            uint256 smallAreaU,
            uint256 bonusBps,
            uint256 boosted,
            ,
            uint256 rewardU,
            uint256 entitlement,
            uint256 claimed,
            uint256 claimable,
            uint256 vestingStart,
            ,
        ) = SAR.getLockOrderExplain(day, TEST_USER);
        
        console.log("User:", TEST_USER);
        console.log("Wallet:", wallet);
        console.log("Small Area U:", smallAreaU / 1e18);
        console.log("Bonus Bps:", bonusBps);
        console.log("Boosted U:", boosted / 1e18);
        console.log("Reward U:", rewardU / 1e18);
        console.log("Entitlement LCV:", entitlement / 1e18);
        console.log("Claimed LCV:", claimed / 1e18);
        console.log("Claimable Now LCV:", claimable / 1e18);
        console.log("Vesting Start:", vestingStart);
        console.log("");
        
        // 4. 下一步操作建议
        console.log("--- Next Steps ---");
        if (rdAvailable == 0) {
            console.log("1. Run: ./test_dynamic_reward.sh trigger <day>");
        } else if (!rdFinalized) {
            console.log("1. Run: ./test_dynamic_reward.sh finalize <day>");
        } else if (!weightsDone) {
            console.log("1. Run: ./test_dynamic_reward.sh weights <day> 50");
        } else if (distributeCursor < AM.totalUsers()) {
            console.log("1. Run: ./test_dynamic_reward.sh distribute <day> 50");
        } else {
            console.log("All steps completed!");
            if (entitlement > 0) {
                console.log("User entitled LCV:", entitlement / 1e18);
                console.log("Claimable now LCV:", claimable / 1e18);
            }
        }
    }
}
