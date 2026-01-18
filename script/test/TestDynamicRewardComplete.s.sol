// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Script, console} from "forge-std/Script.sol";

interface IERC20 {
    function balanceOf(address account) external view returns (uint256);
    function approve(address spender, uint256 amount) external returns (bool);
}

interface IBondCore {
    function createBond(uint8 packageId, uint256 amountU, bool useInternal) external returns (uint256);
    function bonds(uint256 bondId) external view returns (
        address owner,
        uint8 packageId,
        uint256 principalU,
        uint256 startTime,
        uint256 dailyRateWad,
        uint256 claimedPrincipalU,
        uint256 claimedInterestU
    );
}

interface IInteractionContract {
    function currentDay() external view returns (uint256);
    function dailyReinvestU(uint256 day) external view returns (uint256);
}

interface ISmallAreaReward {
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

/**
 * @title TestDynamicRewardComplete
 * @notice 完整测试动态奖励：创建债券并检查奖励
 */
contract TestDynamicRewardComplete is Script {
    // BSC Testnet 合约地址
    IERC20 constant USDT = IERC20(0xeF12Fd6a96cc8e46a9Fc4FCcB826808C781606A6);
    IBondCore constant BOND_CORE = IBondCore(0x1A5Ae8b2BaEA753DDfA397e0DADd710a158D23b1);
    IInteractionContract constant IC = IInteractionContract(0x0Bc9765c243b2693DF0FE7b9803660af3E90472a);
    ISmallAreaReward constant SAR = ISmallAreaReward(0x494e0B721711648210b036c63C0D485a66cfE018);

    uint256 constant BOND_AMOUNT = 500e18; // 500 USDT (Package 1 requires min 300 USDT)

    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);

        console.logString("========================================");
        console.logString("  Dynamic Reward Complete Test");
        console.logString("========================================");
        console.logString("User:");
        console.logAddress(deployer);
        console.logString("");

        uint256 currentDay = IC.currentDay();
        console.logString("Current Day:");
        console.logUint(currentDay);
        console.logString("");

        // 检查过去10天的再投资情况
        console.logString("=== Checking Past 10 Days Reinvest ===");
        uint256 totalReinvest = 0;
        uint256 daysWithReinvest = 0;
        
        for (uint256 i = 0; i < 10; i++) {
            if (currentDay >= i) {
                uint256 day = currentDay - i;
                uint256 reinvest = IC.dailyReinvestU(day);
                if (reinvest > 0) {
                    console.logString("Day");
                    console.logUint(day);
                    console.logString("Reinvest:");
                    console.logUint(reinvest / 1e18);
                    console.logString("U");
                    totalReinvest += reinvest;
                    daysWithReinvest++;
                    
                    // 检查用户在该天的奖励
                    checkUserReward(day, deployer);
                }
            }
        }
        
        console.logString("");
        console.logString("Summary:");
        console.logString("- Days with reinvest:");
        console.logUint(daysWithReinvest);
        console.logString("- Total reinvest:");
        console.logUint(totalReinvest / 1e18);
        console.logString("U");
        console.logString("");

        // 检查 USDT 余额
        uint256 usdtBalance = USDT.balanceOf(deployer);
        console.logString("=== Create New Bond ===");
        console.logString("USDT Balance:");
        console.logUint(usdtBalance / 1e18);
        console.logString("USDT");
        
        if (usdtBalance < BOND_AMOUNT) {
            console.logString("ERROR: Insufficient USDT balance");
            console.logString("Need:");
            console.logUint(BOND_AMOUNT / 1e18);
            console.logString("USDT");
            return;
        }

        // 创建新债券 (使用 Package 1: 30天套餐)
        vm.startBroadcast(deployerPrivateKey);
        
        USDT.approve(address(BOND_CORE), BOND_AMOUNT);
        uint256 bondId = BOND_CORE.createBond(1, BOND_AMOUNT, false);
        
        vm.stopBroadcast();
        
        console.logString("New Bond Created!");
        console.logString("- Bond ID:");
        console.logUint(bondId);
        console.logString("- Amount:");
        console.logUint(BOND_AMOUNT / 1e18);
        console.logString("USDT");
        console.logString("- Package: 30 Days (Package 1)");
        console.logString("- Day:");
        console.logUint(currentDay);
        console.logString("");

        // 显示债券信息
        (
            address owner,
            uint8 packageId,
            uint256 principalU,
            uint256 startTime,
            uint256 dailyRateWad,
            uint256 claimedPrincipalU,
            uint256 claimedInterestU
        ) = BOND_CORE.bonds(bondId);
        
        console.logString("Bond Details:");
        console.logString("- Owner:");
        console.logAddress(owner);
        console.logString("- PackageId:");
        console.logUint(packageId);
        console.logString("- Principal:");
        console.logUint(principalU / 1e18);
        console.logString("USDT");
        console.logString("- Start:");
        console.logUint(startTime);
        console.logString("- Daily Rate:");
        console.logUint(dailyRateWad);
        console.logString("- Claimed Principal:");
        console.logUint(claimedPrincipalU);
        console.logString("");
        
        console.logString("========================================");
        console.logString("  Next: Process Dynamic Rewards");
        console.logString("========================================");
        console.logString("");
        
        if (daysWithReinvest > 0) {
            console.logString("Process rewards for days with reinvest:");
            for (uint256 i = 0; i < 10; i++) {
                if (currentDay >= i) {
                    uint256 day = currentDay - i;
                    uint256 reinvest = IC.dailyReinvestU(day);
                    if (reinvest > 0) {
                        console.logString("");
                        console.logString("Day");
                        console.logUint(day);
                        console.logString(":");
                        console.logString("  ./test_dynamic_reward.sh trigger");
                        console.logUint(day);
                        console.logString("  ./test_dynamic_reward.sh finalize");
                        console.logUint(day);
                        console.logString("  ./test_dynamic_reward.sh weights");
                        console.logUint(day);
                        console.logUint(50);
                        console.logString("  ./test_dynamic_reward.sh distribute");
                        console.logUint(day);
                        console.logUint(50);
                    }
                }
            }
        } else {
            console.logString("No days with reinvest found.");
            console.logString("Wait for bonds to mature and generate reinvest.");
        }
    }

    function checkUserReward(uint256 day, address user) internal view {
        (
            ,
            uint256 smallAreaU,
            uint256 bonusBps,
            uint256 boosted,
            ,
            uint256 rewardU,
            uint256 entitlement,
            ,
            uint256 claimable,
            ,
            ,
        ) = SAR.getLockOrderExplain(day, user);

        if (smallAreaU > 0 || entitlement > 0) {
            console.logString("  User reward:");
            console.logString("  - Small Area:");
            console.logUint(smallAreaU / 1e18);
            console.logString("U");
            console.logString("  - Bonus:");
            console.logUint(bonusBps);
            console.logString("bps");
            console.logString("  - Boosted:");
            console.logUint(boosted / 1e18);
            console.logString("U");
            console.logString("  - Reward:");
            console.logUint(rewardU / 1e18);
            console.logString("U");
            console.logString("  - Entitlement:");
            console.logUint(entitlement / 1e18);
            console.logString("LCV");
            console.logString("  - Claimable:");
            console.logUint(claimable / 1e18);
            console.logString("LCV");
        }
    }
}
