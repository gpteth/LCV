// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "forge-std/Script.sol";
import "../src/bond/BondCore.sol";
import "../src/tokens/USDTToken.sol";
import "../src/core/TimeConfig.sol";
import "../src/interaction/InteractionContract.sol";
import "../src/reward/RewardDistributor.sol";

contract SimpleCreateBondTest is Script {
    // BSC 测试网地址
    address constant BOND_CORE = 0x1A5Ae8b2BaEA753DDfA397e0DADd710a158D23b1;
    address constant USDT_TOKEN = 0xeF12Fd6a96cc8e46a9Fc4FCcB826808C781606A6;
    address constant TIME_CONFIG = 0x4Fc576B8BEdA5a0AAFE8cE75feF2a952955EF4B4;
    address constant INTERACTION_CONTRACT = 0x0Bc9765c243b2693DF0FE7b9803660af3E90472a;
    address constant REWARD_DISTRIBUTOR = 0x8cffe15d2bdD6a426d978a800d49a8217505C934;
    
    function run() external {
        vm.startBroadcast();
        
        BondCore bondCore = BondCore(BOND_CORE);
        USDTToken usdt = USDTToken(USDT_TOKEN);
        TimeConfig tc = TimeConfig(TIME_CONFIG);
        InteractionContract ic = InteractionContract(INTERACTION_CONTRACT);
        RewardDistributor rd = RewardDistributor(REWARD_DISTRIBUTOR);
        
        address user = msg.sender;
        uint256 currentDay = tc.getCurrentDay();
        
        console.log("=== Simple CreateBond Test ===");
        console.log("User:", user);
        console.log("Current Day:", currentDay);
        console.log("Current Time:", block.timestamp);
        
        // 步骤1：检查并准备 USDT
        uint256 usdtBalance = usdt.balanceOf(user);
        console.log("User USDT Balance:", usdtBalance);
        
        if (usdtBalance < 100e6) {
            console.log("Minting USDT for testing...");
            usdt.mint(user, 1000e6); // 铸造 1000 USDT
            usdtBalance = usdt.balanceOf(user);
            console.log("New USDT Balance:", usdtBalance);
        }
        
        // 步骤2：授权 USDT
        uint256 allowance = usdt.allowance(user, BOND_CORE);
        console.log("USDT Allowance:", allowance);
        
        if (allowance < 100e6) {
            console.log("Approving USDT...");
            usdt.approve(BOND_CORE, type(uint256).max);
        }
        
        // 步骤3：检查奖励系统状态
        uint256 dayPriceU = rd.dayPriceU(currentDay);
        uint256 dayAvailable = rd.dayAvailable(currentDay);
        console.log("Day Price U:", dayPriceU);
        console.log("Day Available:", dayAvailable);
        
        // 步骤4：如果奖励系统未初始化，手动初始化
        if (dayPriceU == 0) {
            console.log("Reward system not initialized for today, manually initializing...");
            
            // 使用 InteractionContract 的 autoRunForDay 来初始化奖励系统
            // 这个函数会自动处理每日结算流程
            try ic.autoRunForDay(currentDay, 100) {
                console.log("Auto run for day completed successfully");
            } catch Error(string memory reason) {
                console.log("Auto run failed:", reason);
                
                // 如果自动运行失败，尝试手动通知奖励
                console.log("Trying manual reward notification...");
                try rd.notifyDailyRewards(currentDay, 1000e18, 1e6) {
                    console.log("Manual reward notification successful");
                } catch Error(string memory reason2) {
                    console.log("Manual notification also failed:", reason2);
                }
            }
            
            // 重新检查状态
            dayPriceU = rd.dayPriceU(currentDay);
            dayAvailable = rd.dayAvailable(currentDay);
            console.log("Updated Day Price U:", dayPriceU);
            console.log("Updated Day Available:", dayAvailable);
        }
        
        // 步骤5：尝试创建债券
        uint256 bondAmount = 100e6; // 100 USDT
        uint8 packageId = 30; // 30天套餐
        
        console.log("Creating bond with amount:", bondAmount, "packageId:", packageId);
        
        try bondCore.createBond(packageId, bondAmount, false) {
            console.log("Bond created successfully!");
            
            // 获取用户的债券信息 - 使用 getActiveBonds 函数
            uint256[] memory userBondIds = bondCore.getActiveBonds(user);
            console.log("User bond count:", userBondIds.length);
            
            if (userBondIds.length > 0) {
                uint256 bondId = userBondIds[userBondIds.length - 1];
                console.log("Latest bond ID:", bondId);
            }
            
        } catch Error(string memory reason) {
            console.log("Bond creation failed:", reason);
            
            // 提供详细的错误诊断
            console.log("=== Error Diagnosis ===");
            console.log("Current day price U:", rd.dayPriceU(currentDay));
            console.log("Current day available:", rd.dayAvailable(currentDay));
            console.log("Current day finalized:", rd.finalized(currentDay));
            console.log("Daily reinvest U:", ic.dailyReinvestU(currentDay));
            
        } catch (bytes memory lowLevelData) {
            console.log("Bond creation failed with low-level error");
            console.logBytes(lowLevelData);
        }
        
        vm.stopBroadcast();
    }
}