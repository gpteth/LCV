// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Script, console} from "forge-std/Script.sol";
import "../../src/bond/BondCore.sol";
import "../../src/core/TimeConfig.sol";

contract CheckBondDetails is Script {
    address constant BOND_CORE = 0x1A5Ae8b2BaEA753DDfA397e0DADd710a158D23b1;
    address constant TIME_CONFIG = 0x4Fc576B8BEdA5a0AAFE8cE75feF2a952955EF4B4;
    
    function run() external view {
        BondCore bondCore = BondCore(BOND_CORE);
        TimeConfig tc = TimeConfig(TIME_CONFIG);
        
        address user = 0xeEa3025188f5C037eba2A2F21c87B0eb2DcA0F28;
        uint256 bondId = 201;
        
        console.log("=== Bond Details Check ===");
        console.log("User:", user);
        console.log("Bond ID:", bondId);
        console.log("Current Day:", tc.getCurrentDay());
        console.log("Current Time:", block.timestamp);
        
        // 获取债券详情
        (
            address owner,
            uint8 packageId,
            uint256 principalU,
            uint256 startTime,
            uint256 dailyRateWad,
            uint256 claimedPrincipalU,
            uint256 claimedInterestU
        ) = bondCore.bonds(bondId);
        
        console.log("\n=== Bond Information ===");
        console.log("Owner:", owner);
        console.log("Package ID:", packageId);
        console.log("Principal U:", principalU);
        console.log("Create Time:", startTime);
        console.log("Daily Rate Wad:", dailyRateWad);
        console.log("Claimed Principal U:", claimedPrincipalU);
        console.log("Claimed Interest U:", claimedInterestU);
        
        // 获取用户所有债券
        uint256[] memory userBonds = bondCore.getActiveBonds(user);
        console.log("Total User Bonds:", userBonds.length);
        
        // 获取可领取金额
        (uint256 claimablePrincipal, uint256 claimableInterest) = bondCore.getClaimable(bondId);
        console.log("\n=== Claimable Amounts ===");
        console.log("Claimable Principal U:", claimablePrincipal);
        console.log("Claimable Interest U:", claimableInterest);
        
        // 获取用户总投资
        uint256 totalInvested = bondCore.getTotalInvestedU(user);
        uint256 activePerformance = bondCore.getActivePerformanceU(user);
        
        console.log("\n=== User Statistics ===");
        console.log("Total Invested U:", totalInvested);
        console.log("Active Performance U:", activePerformance);
    }
}
