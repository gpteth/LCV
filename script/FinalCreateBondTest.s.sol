// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "forge-std/Script.sol";
import "../src/bond/BondCore.sol";
import "../src/tokens/EphyraToken.sol";
import "../src/tokens/LCVToken.sol";
import "../src/core/TimeConfig.sol";
import "../src/reward/RewardDistributor.sol";
import "../src/account/AccountManager.sol";
import "../src/interaction/InteractionContract.sol";

contract FinalCreateBondTest is Script {
    address constant BOND_CORE = 0x1A5Ae8b2BaEA753DDfA397e0DADd710a158D23b1;
    address constant EPH_TOKEN = 0x404EE9C8fBcC35b91b027E52B12DDb7Aa71a5756;
    address constant LCV_TOKEN = 0xD39c39c79f2237e0CD0079E995460b52cD96E678;
    address constant TIME_CONFIG = 0x4Fc576B8BEdA5a0AAFE8cE75feF2a952955EF4B4;
    address constant REWARD_DISTRIBUTOR = 0x8cffe15d2bdD6a426d978a800d49a8217505C934;
    address constant ACCOUNT_MANAGER = 0x800872A84d4F71A10b4e31dEb9A3872233C5a065;
    address constant INTERACTION_CONTRACT = 0x0Bc9765c243b2693DF0FE7b9803660af3E90472a;
    
    function run() external {
        uint256 privateKey = vm.envUint("PRIVATE_KEY");
        vm.startBroadcast(privateKey);
        
        BondCore bondCore = BondCore(BOND_CORE);
        EphyraToken eph = EphyraToken(EPH_TOKEN);
        LCVToken lcv = LCVToken(LCV_TOKEN);
        TimeConfig tc = TimeConfig(TIME_CONFIG);
        RewardDistributor rd = RewardDistributor(REWARD_DISTRIBUTOR);
        AccountManager am = AccountManager(ACCOUNT_MANAGER);
        InteractionContract ic = InteractionContract(INTERACTION_CONTRACT);
        
        address user = vm.addr(privateKey);
        uint256 currentDay = tc.getCurrentDay();
        
        console.log("=== Final CreateBond Test ===");
        console.log("User:", user);
        console.log("Current Day:", currentDay);
        
        // 检查余额
        uint256 lcvBalance = lcv.balanceOf(user);
        uint256 ephBalance = eph.balanceOf(user);
        
        console.log("Token Balances:");
        console.log("  LCV:", lcvBalance / 1e18);
        console.log("  EPH:", ephBalance / 1e18);
        
        // 确保用户已注册
        if (!am.isRegistered(user)) {
            console.log("Registering user...");
            am.register(address(0));
            console.log("User registered successfully");
        }
        
        // 检查奖励系统状态
        uint256 dayPriceU = rd.dayPriceU(currentDay);
        console.log("Day Price U:", dayPriceU);
        
        // 如果奖励系统未初始化，转移一些 LCV 到 InteractionContract
        if (dayPriceU == 0) {
            console.log("=== Initializing Reward System ===");
            
            // 检查 InteractionContract 的 LCV 余额
            uint256 icLcvBalance = lcv.balanceOf(INTERACTION_CONTRACT);
            console.log("InteractionContract LCV Balance:", icLcvBalance / 1e18);
            
            if (icLcvBalance < 1000e18) {
                console.log("Transferring LCV to InteractionContract...");
                uint256 transferAmount = 2000e18; // 转移 2000 LCV
                lcv.transfer(INTERACTION_CONTRACT, transferAmount);
                console.log("Transferred", transferAmount / 1e18, "LCV to InteractionContract");
            }
            
            // 尝试使用 autoRunForDay 来初始化奖励系统
            console.log("Running autoRunForDay to initialize rewards...");
            try ic.autoRunForDay(currentDay, 100) {
                console.log("autoRunForDay completed successfully");
            } catch Error(string memory reason) {
                console.log("autoRunForDay failed:", reason);
            }
            
            // 重新检查状态
            dayPriceU = rd.dayPriceU(currentDay);
            console.log("Updated Day Price U:", dayPriceU);
        }
        
        // 现在尝试创建债券
        if (ephBalance >= 500e18) { // 需要 500 EPH 来支付 500 USDT 的债券
            console.log("=== Creating Bond ===");
            
            // 授权 EPH
            uint256 ephAllowance = eph.allowance(user, BOND_CORE);
            if (ephAllowance < 1000e18) {
                console.log("Approving EPH...");
                eph.approve(BOND_CORE, type(uint256).max);
            }
            
            // 创建债券参数
            uint8 packageId = 1; // 30天套餐 (索引1)
            uint256 bondAmount = 500e18; // 500 USDT 等值（BondCore 最小金额）
            
            console.log("Creating bond:");
            console.log("  Package ID:", packageId, "(30 days)");
            console.log("  Amount (U):", bondAmount / 1e18);
            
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
                console.log("  Principal (U):", principalU / 1e18);
                console.log("  Start Time:", startTime);
                console.log("  Daily Rate (WAD):", dailyRateWad);
                
                // 获取用户所有债券
                uint256[] memory userBondIds = bondCore.getActiveBonds(user);
                console.log("Total user bonds:", userBondIds.length);
                
                console.log("=== Bond Creation Successful! ===");
                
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
                console.log("Daily reinvest U:", ic.dailyReinvestU(currentDay));
                
            } catch (bytes memory lowLevelData) {
                console.log("FAILED! Low-level error occurred");
                console.logBytes(lowLevelData);
            }
        } else {
            console.log("Insufficient EPH for bond creation");
            console.log("Required: 500 EPH, Available:", ephBalance / 1e18);
        }
        
        vm.stopBroadcast();
    }
}