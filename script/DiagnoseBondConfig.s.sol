// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "forge-std/Script.sol";
import "../src/bond/BondCore.sol";
import "../src/bond/BondPackages.sol";

contract DiagnoseBondConfig is Script {
    address constant BOND_CORE = 0x1A5Ae8b2BaEA753DDfA397e0DADd710a158D23b1;
    
    function run() external view {
        BondCore bondCore = BondCore(BOND_CORE);
        
        console.log("=== Bond Configuration Diagnosis ===");
        
        // 检查 BondCore 的配置
        console.log("BondCore Configuration:");
        console.log("  Max Active Bonds:", bondCore.maxActiveBonds());
        console.log("  Min Bond Amount U:", bondCore.minBondAmountU());
        console.log("  Max Bond Amount U:", bondCore.maxBondAmountU());
        console.log("  Bond Cooldown:", bondCore.bondCooldown());
        
        // 检查 BondPackages
        address packagesAddr = address(bondCore.packages());
        console.log("  Packages Address:", packagesAddr);
        
        if (packagesAddr != address(0)) {
            BondPackages packages = BondPackages(packagesAddr);
            
            console.log("Package Configurations:");
            for (uint8 i = 0; i < 3; i++) {
                (
                    uint8 durationDays,
                    uint256 dailyRateWad,
                    bool isCompound,
                    uint256 minAmountU
                ) = packages.packages(i);
                
                console.log("  Package", i, ":");
                console.log("    Duration:", durationDays, "days");
                console.log("    Daily Rate (WAD):", dailyRateWad);
                console.log("    Is Compound:", isCompound);
                console.log("    Min Amount U:", minAmountU);
            }
        }
        
        // 测试用户
        address testUser = 0xeEa3025188f5C037eba2A2F21c87B0eb2DcA0F28;
        console.log("Test User:", testUser);
        
        // 检查用户状态
        uint256 activeBonds = bondCore.activeBondCount(testUser);
        uint256 lastBondTime = bondCore.lastBondTime(testUser);
        
        console.log("User Status:");
        console.log("  Active Bond Count:", activeBonds);
        console.log("  Last Bond Time:", lastBondTime);
        console.log("  Current Time:", block.timestamp);
        
        // 测试不同金额的可行性
        uint256[] memory testAmounts = new uint256[](4);
        testAmounts[0] = 100e18;
        testAmounts[1] = 300e18;
        testAmounts[2] = 500e18;
        testAmounts[3] = 1000e18;
        
        console.log("Bond Feasibility Tests:");
        for (uint256 i = 0; i < testAmounts.length; i++) {
            (bool canBond, string memory reason) = bondCore.canCreateBond(testUser, testAmounts[i]);
            console.log("  Amount", testAmounts[i] / 1e18, "U:", canBond ? "OK" : reason);
        }
    }
}