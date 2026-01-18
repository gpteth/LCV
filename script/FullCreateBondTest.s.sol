// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "forge-std/Script.sol";
import "../src/bond/BondCore.sol";
import "../src/tokens/USDTToken.sol";
import "../src/tokens/EphyraToken.sol";
import "../src/tokens/LCVToken.sol";
import "../src/core/TimeConfig.sol";
import "../src/reward/RewardDistributor.sol";
import "../src/account/AccountManager.sol";

contract FullCreateBondTest is Script {
    address constant BOND_CORE = 0x1A5Ae8b2BaEA753DDfA397e0DADd710a158D23b1;
    address constant USDT_TOKEN = 0xeF12Fd6a96cc8e46a9Fc4FCcB826808C781606A6;
    address constant EPH_TOKEN = 0x404EE9C8fBcC35b91b027E52B12DDb7Aa71a5756;
    address constant LCV_TOKEN = 0xD39c39c79f2237e0CD0079E995460b52cD96E678;
    address constant TIME_CONFIG = 0x4Fc576B8BEdA5a0AAFE8cE75feF2a952955EF4B4;
    address constant REWARD_DISTRIBUTOR = 0x8cffe15d2bdD6a426d978a800d49a8217505C934;
    address constant ACCOUNT_MANAGER = 0x800872A84d4F71A10b4e31dEb9A3872233C5a065;
    
    function run() external {
        uint256 privateKey = vm.envUint("PRIVATE_KEY");
        vm.startBroadcast(privateKey);
        
        BondCore bondCore = BondCore(BOND_CORE);
        USDTToken usdt = USDTToken(USDT_TOKEN);
        EphyraToken eph = EphyraToken(EPH_TOKEN);
        LCVToken lcv = LCVToken(LCV_TOKEN);
        TimeConfig tc = TimeConfig(TIME_CONFIG);
        RewardDistributor rd = RewardDistributor(REWARD_DISTRIBUTOR);
        AccountManager am = AccountManager(ACCOUNT_MANAGER);
        
        address user = vm.addr(privateKey);
        uint256 currentDay = tc.getCurrentDay();
        
        console.log("=== Full CreateBond Test ===");
        console.log("User:", user);
        console.log("Current Day:", currentDay);
        
        // 检查余额
        uint256 lcvBalance = lcv.balanceOf(user);
        uint256 usdtBalance = usdt.balanceOf(user);
        uint256 ephBalance = eph.balanceOf(user);
        
        console.log("Token Balances:");
        console.log("  LCV:", lcvBalance / 1e18);
        console.log("  USDT:", usdtBalance / 1e6);
        console.log("  EPH:", ephBalance / 1e18);
        
        // 步骤1：注册用户
        bool isRegistered = am.isRegistered(user);
        console.log("User Registered:", isRegistered);
        
        if (!isRegistered) {
            console.log("Registering user...");
            am.register(address(0));
            console.log("User registered successfully");
        }
        
        // 步骤2：检查并初始化奖励系统
        uint256 dayPriceU = rd.dayPriceU(currentDay);
        uint256 dayAvailable = rd.dayAvailable(currentDay);
        bool finalized = rd.finalized(currentDay);
        
        console.log("Reward System Status:");
        console.log("  Day Price U:", dayPriceU);
        console.log("  Day Available:", dayAvailable);
        console.log("  Day Finalized:", finalized);
        
        if (dayPriceU == 0 && lcvBalance >= 1000e18) {
            console.log("=== Initializing Reward System ===");
            
            uint256 rewardAmount = 1000e18; // 1000 LCV
            uint256 priceU = 1e6; // 1 USDT per LCV
            
            console.log("Transferring 1000 LCV to RewardDistributor...");
            lcv.transfer(REWARD_DISTRIBUTOR, rewardAmount);
            
            console.log("Notifying daily rewards...");
            rd.notifyDailyRewards(currentDay, rewardAmount, priceU);
            
            console.log("Finalizing day...");
            rd.finalizeDay(currentDay);
            
            console.log("Reward system initialized successfully!");
            
            // 更新状态
            dayPriceU = rd.dayPriceU(currentDay);
            dayAvailable = rd.dayAvailable(currentDay);
            finalized = rd.finalized(currentDay);
            
            console.log("Updated Status:");
            console.log("  Day Price U:", dayPriceU);
            console.log("  Day Available:", dayAvailable);
            console.log("  Day Finalized:", finalized);
        }
        
        // 步骤3：获取 EPH（如果需要的话）
        if (ephBalance < 100e18) {
            console.log("=== Need EPH for Bond Creation ===");
            console.log("Current EPH balance is insufficient for bond creation");
            console.log("You need at least 100 EPH to create a 100 USDT bond");
            console.log("Please get some EPH from:");
            console.log("1. PancakeSwap (swap LCV -> EPH)");
            console.log("2. Or ask the project team for test EPH");
            return;
        }
        
        // 步骤4：创建债券
        if (dayPriceU > 0 && ephBalance >= 100e18) {
            console.log("=== Creating Bond ===");
            
            // 授权 EPH
            uint256 ephAllowance = eph.allowance(user, BOND_CORE);
            if (ephAllowance < 1000e18) {
                console.log("Approving EPH...");
                eph.approve(BOND_CORE, type(uint256).max);
            }
            
            // 创建债券参数
            uint8 packageId = 30; // 30天套餐
            uint256 bondAmount = 100e6; // 100 USDT 等值
            
            console.log("Creating bond:");
            console.log("  Package ID:", packageId, "days");
            console.log("  Amount (U):", bondAmount / 1e6);
            
            try bondCore.createBond(packageId, bondAmount, false) returns (uint256 bondId) {
                console.log("SUCCESS! Bond created with ID:", bondId);
                
                // 获取债券详情
                (
                    address owner,
                    uint8 pkg,
                    uint256 principalU,
                    uint256 startTime,
                    uint256 dailyRateWad,
                    uint256 claimedPrincipalU,
                    uint256 claimedInterestU
                ) = bondCore.bonds(bondId);
                
                console.log("Bond Details:");
                console.log("  Bond ID:", bondId);
                console.log("  Owner:", owner);
                console.log("  Package:", pkg, "days");
                console.log("  Principal (U):", principalU / 1e6);
                console.log("  Start Time:", startTime);
                console.log("  Daily Rate (WAD):", dailyRateWad);
                
                // 获取用户所有债券
                uint256[] memory userBondIds = bondCore.getActiveBonds(user);
                console.log("Total user bonds:", userBondIds.length);
                
            } catch Error(string memory reason) {
                console.log("FAILED! Bond creation error:", reason);
                
                // 详细诊断
                console.log("=== Diagnostic Information ===");
                console.log("User registered:", am.isRegistered(user));
                console.log("EPH balance:", ephBalance / 1e18);
                console.log("EPH allowance:", eph.allowance(user, BOND_CORE) / 1e18);
                console.log("Day price U:", rd.dayPriceU(currentDay));
                console.log("Day available:", rd.dayAvailable(currentDay));
                console.log("Day finalized:", rd.finalized(currentDay));
                
                // 检查 BondCore 的配置
                console.log("BondCore bomb pool:", bondCore.bombPool());
                
            } catch (bytes memory lowLevelData) {
                console.log("FAILED! Low-level error occurred");
                console.logBytes(lowLevelData);
            }
        }
        
        vm.stopBroadcast();
    }
}