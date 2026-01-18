// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "forge-std/Script.sol";
import "../src/reward/RewardDistributor.sol";
import "../src/interaction/InteractionContract.sol";
import "../src/core/TimeConfig.sol";
import "../src/tokens/LCVToken.sol";
import "../src/account/AccountManager.sol";

contract RewardSystemInstructions is Script {
    // BSC Testnet addresses
    address constant REWARD_DISTRIBUTOR = 0x8cffe15d2bdD6a426d978a800d49a8217505C934;
    address constant INTERACTION_CONTRACT = 0x0Bc9765c243b2693DF0FE7b9803660af3E90472a;
    address constant TIME_CONFIG = 0x4Fc576B8BEdA5a0AAFE8cE75feF2a952955EF4B4;
    address constant LCV_TOKEN = 0xD39c39c79f2237e0CD0079E995460b52cD96E678;
    address constant ACCOUNT_MANAGER = 0x800872A84d4F71A10b4e31dEb9A3872233C5a065;
    
    // 有 LCV 的用户地址
    address constant LCV_HOLDER = 0xeEa3025188f5C037eba2A2F21c87B0eb2DcA0F28;
    address constant LCV_OWNER = 0x64FCd6501812Eea4f161079Eb3F3De0C56C85E5E;
    
    function run() external view {
        RewardDistributor rd = RewardDistributor(REWARD_DISTRIBUTOR);
        InteractionContract ic = InteractionContract(INTERACTION_CONTRACT);
        TimeConfig tc = TimeConfig(TIME_CONFIG);
        LCVToken lcv = LCVToken(LCV_TOKEN);
        AccountManager am = AccountManager(ACCOUNT_MANAGER);
        
        uint256 currentDay = tc.getCurrentDay();
        address currentUser = 0xeEa3025188f5C037eba2A2F21c87B0eb2DcA0F28;
        
        console.log("=== Reward System Initialization Instructions ===");
        console.log("Current Day:", currentDay);
        console.log("Current User:", currentUser);
        
        // 检查各个账户的 LCV 余额
        console.log("\n=== LCV Balance Check ===");
        console.log("Current User LCV:", lcv.balanceOf(currentUser));
        console.log("LCV Holder LCV:", lcv.balanceOf(LCV_HOLDER));
        console.log("LCV Owner LCV:", lcv.balanceOf(LCV_OWNER));
        console.log("InteractionContract LCV:", lcv.balanceOf(INTERACTION_CONTRACT));
        console.log("RewardDistributor LCV:", lcv.balanceOf(REWARD_DISTRIBUTOR));
        
        // 检查历史再投资情况
        console.log("\n=== Historical Reinvestment ===");
        uint256 totalReinvest = 0;
        for (uint256 i = 1; i <= 5; i++) {
            if (currentDay >= i) {
                uint256 day = currentDay - i;
                uint256 reinvest = ic.dailyReinvestU(day);
                if (reinvest > 0) {
                    console.log("Day:", day);
                    console.log("  Reinvest:", reinvest / 1e18, "LCV");
                    totalReinvest += reinvest;
                }
            }
        }
        console.log("Total Historical Reinvest LCV:", totalReinvest / 1e18);
        
        // 检查当前奖励系统状态
        console.log("\n=== Current Reward System Status ===");
        console.log("Current Day Price U:", rd.dayPriceU(currentDay));
        console.log("Current Day Available:", rd.dayAvailable(currentDay));
        console.log("Current Day Finalized:", rd.finalized(currentDay));
        
        // 提供具体的操作指令
        console.log("\n=== Action Instructions ===");
        
        if (lcv.balanceOf(currentUser) >= 1000e18) {
            console.log("OPTION 1: Use your LCV to initialize rewards");
            console.log("Command:");
            console.log("forge script script/TriggerRewardSystem.s.sol --rpc-url $BSC_TESTNET_RPC --broadcast");
        } else {
            console.log("OPTION 1: Get LCV from LCV Holder");
            console.log("Need LCV Holder to transfer LCV to you:");
            console.log("cast send --rpc-url $BSC_TESTNET_RPC --private-key <LCV_HOLDER_KEY>");
            console.log("  ", address(lcv), " 'transfer(address,uint256)'");
            console.log("  ", currentUser, " 1000000000000000000000");
        }
        
        console.log("\nOPTION 2: Use InteractionContract LCV (requires owner)");
        console.log("Need InteractionContract owner to execute:");
        console.log("1. Transfer LCV from IC to RD:");
        console.log("cast send --rpc-url $BSC_TESTNET_RPC --private-key <IC_OWNER_KEY>");
        console.log("  ", address(lcv), " 'transfer(address,uint256)'");
        console.log("  ", REWARD_DISTRIBUTOR, " 1000000000000000000000");
        
        console.log("\n2. Notify daily rewards:");
        console.log("cast send --rpc-url $BSC_TESTNET_RPC --private-key <IC_OWNER_KEY>");
        console.log("  ", REWARD_DISTRIBUTOR, " 'notifyDailyRewards(uint256,uint256,uint256)'");
        console.log("  ", currentDay, " 1000000000000000000000 1000000");
        
        console.log("\n3. Finalize day:");
        console.log("cast send --rpc-url $BSC_TESTNET_RPC --private-key <IC_OWNER_KEY>");
        console.log("  ", REWARD_DISTRIBUTOR, " 'finalizeDay(uint256)'");
        console.log("  ", currentDay);
        
        // 检查用户注册状态
        console.log("\n=== User Registration Status ===");
        bool currentUserRegistered = am.isRegistered(currentUser);
        bool lcvHolderRegistered = am.isRegistered(LCV_HOLDER);
        
        console.log("Current User Registered:", currentUserRegistered);
        console.log("LCV Holder Registered:", lcvHolderRegistered);
        
        if (!currentUserRegistered) {
            console.log("\nRegister current user:");
            console.log("cast send --rpc-url $BSC_TESTNET_RPC --private-key <YOUR_KEY>");
            console.log("  ", ACCOUNT_MANAGER, " 'register(address)'");
            console.log("  ", "0x0000000000000000000000000000000000000000");
        }
        
        // 总结
        console.log("\n=== Summary ===");
        console.log("To activate the reward system, you need to:");
        console.log("1. Have LCV tokens (get from LCV Holder or use IC LCV)");
        console.log("2. Transfer LCV to RewardDistributor");
        console.log("3. Call notifyDailyRewards");
        console.log("4. Call finalizeDay");
        console.log("5. Then createBond will work properly!");
    }
}