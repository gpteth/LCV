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

contract TestCreateBondWithLCV is Script {
    address constant BOND_CORE = 0x1A5Ae8b2BaEA753DDfA397e0DADd710a158D23b1;
    address constant USDT_TOKEN = 0xeF12Fd6a96cc8e46a9Fc4FCcB826808C781606A6;
    address constant EPH_TOKEN = 0x404EE9C8fBcC35b91b027E52B12DDb7Aa71a5756;
    address constant LCV_TOKEN = 0xD39c39c79f2237e0CD0079E995460b52cD96E678;
    address constant TIME_CONFIG = 0x4Fc576B8BEdA5a0AAFE8cE75feF2a952955EF4B4;
    address constant REWARD_DISTRIBUTOR = 0x8cffe15d2bdD6a426d978a800d49a8217505C934;
    address constant ACCOUNT_MANAGER = 0x800872A84d4F71A10b4e31dEb9A3872233C5a065;
    
    function run() external {
        vm.startBroadcast();
        
        BondCore bondCore = BondCore(BOND_CORE);
        USDTToken usdt = USDTToken(USDT_TOKEN);
        EphyraToken eph = EphyraToken(EPH_TOKEN);
        LCVToken lcv = LCVToken(LCV_TOKEN);
        TimeConfig tc = TimeConfig(TIME_CONFIG);
        RewardDistributor rd = RewardDistributor(REWARD_DISTRIBUTOR);
        AccountManager am = AccountManager(ACCOUNT_MANAGER);
        
        address user = msg.sender;
        uint256 currentDay = tc.getCurrentDay();
        
        console.log("=== Test CreateBond with LCV ===");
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
        
        // 检查用户注册状态
        bool isRegistered = am.isRegistered(user);
        console.log("User Registered:", isRegistered);
        
        if (!isRegistered) {
            console.log("Registering user...");
            am.register(address(0)); // 无推荐人注册
            console.log("User registered successfully");
        }
        
        // 检查奖励系统状态
        uint256 dayPriceU = rd.dayPriceU(currentDay);
        uint256 dayAvailable = rd.dayAvailable(currentDay);
        bool finalized = rd.finalized(currentDay);
        
        console.log("Reward System Status:");
        console.log("  Day Price U:", dayPriceU);
        console.log("  Day Available:", dayAvailable);
        console.log("  Day Finalized:", finalized);
        
        // 如果奖励系统未初始化，使用 LCV 初始化
        if (dayPriceU == 0 && lcvBalance >= 1000e18) {
            console.log("Initializing reward system with LCV...");
            
            uint256 rewardAmount = 1000e18; // 1000 LCV
            uint256 priceU = 1e6; // 1 USDT per LCV
            
            lcv.transfer(REWARD_DISTRIBUTOR, rewardAmount);
            rd.notifyDailyRewards(currentDay, rewardAmount, priceU);
            rd.finalizeDay(currentDay);
            
            console.log("Reward system initialized!");
            
            // 更新状态
            dayPriceU = rd.dayPriceU(currentDay);
            dayAvailable = rd.dayAvailable(currentDay);
            finalized = rd.finalized(currentDay);
            
            console.log("Updated Status:");
            console.log("  Day Price U:", dayPriceU);
            console.log("  Day Available:", dayAvailable);
            console.log("  Day Finalized:", finalized);
        }
        
        // 如果有足够的 EPH，尝试创建债券
        if (ephBalance >= 100e18 && dayPriceU > 0) {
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
            console.log("  Package ID:", packageId);
            console.log("  Amount (U):", bondAmount / 1e6);
            
            try bondCore.createBond(packageId, bondAmount, false) returns (uint256 bondId) {
                console.log("SUCCESS! Bond created with ID:", bondId);
                
                // 获取用户的所有债券
                uint256[] memory userBondIds = bondCore.getActiveBonds(user);
                console.log("Total user bonds:", userBondIds.length);
                
                // 显示最新债券的详情
                if (userBondIds.length > 0) {
                    uint256 latestBondId = userBondIds[userBondIds.length - 1];
                    (
                        address owner,
                        uint8 pkg,
                        uint256 principalU,
                        uint256 startTime,
                        uint256 dailyRateWad,
                        uint256 claimedPrincipalU,
                        uint256 claimedInterestU
                    ) = bondCore.bonds(latestBondId);
                    
                    console.log("Latest Bond Details:");
                    console.log("  Bond ID:", latestBondId);
                    console.log("  Owner:", owner);
                    console.log("  Package:", pkg, "days");
                    console.log("  Principal (U):", principalU / 1e6);
                    console.log("  Start Time:", startTime);
                    console.log("  Daily Rate (WAD):", dailyRateWad);
                    console.log("  Claimed Principal:", claimedPrincipalU / 1e6);
                    console.log("  Claimed Interest:", claimedInterestU / 1e6);
                }
                
            } catch Error(string memory reason) {
                console.log("FAILED! Bond creation error:", reason);
                
                // 提供诊断信息
                console.log("=== Diagnostic Info ===");
                console.log("EPH Balance:", ephBalance / 1e18);
                console.log("EPH Allowance:", eph.allowance(user, BOND_CORE) / 1e18);
                console.log("User Registered:", am.isRegistered(user));
                console.log("Day Price U:", rd.dayPriceU(currentDay));
                console.log("Day Available:", rd.dayAvailable(currentDay));
                console.log("Day Finalized:", rd.finalized(currentDay));
                
            } catch (bytes memory lowLevelData) {
                console.log("FAILED! Low-level error occurred");
                console.logBytes(lowLevelData);
            }
            
        } else {
            console.log("Cannot create bond:");
            if (ephBalance < 100e18) {
                console.log("  Insufficient EPH (need 100, have", ephBalance / 1e18, ")");
            }
            if (dayPriceU == 0) {
                console.log("  Reward system not initialized");
                if (lcvBalance < 1000e18) {
                    console.log("  Need 1000 LCV to initialize (have", lcvBalance / 1e18, ")");
                }
            }
        }
        
        vm.stopBroadcast();
    }
}