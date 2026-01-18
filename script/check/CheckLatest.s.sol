// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Script, console} from "forge-std/Script.sol";

interface IBondCore {
    function stageReinvestTime(uint256 bondId, uint256 stage) external view returns (uint256);
    function bondExtraActiveU(uint256 bondId) external view returns (uint256);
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

interface IOnchainRewardsController {
    function dayActivityU(uint256 day, address user) external view returns (uint256);
    function dayTotalActivityU(uint256 day) external view returns (uint256);
}

interface ITimeConfig {
    function daySeconds() external view returns (uint256);
}

contract CheckLatest is Script {
    address constant BOND_CORE = 0x1A5Ae8b2BaEA753DDfA397e0DADd710a158D23b1;
    address constant ORC = 0x16a7fE61Ee9C65a74393dBD977F1C5c4228158BB;
    address constant TIME_CONFIG = 0x4Fc576B8BEdA5a0AAFE8cE75feF2a952955EF4B4;

    function run() external view {
        console.log("========== Check Latest Reinvests ==========");
        
        IBondCore bc = IBondCore(BOND_CORE);
        IOnchainRewardsController orc = IOnchainRewardsController(ORC);
        ITimeConfig tc = ITimeConfig(TIME_CONFIG);
        
        uint256 daySeconds = tc.daySeconds();
        console.log("daySeconds:", daySeconds);
        console.log("");
        
        // 检查最近的 bonds 的复投
        console.log("Recent Bonds with Reinvest:");
        for (uint256 bondId = 170; bondId <= 200; bondId++) {
            uint256 rt1 = bc.stageReinvestTime(bondId, 1);
            uint256 rt2 = bc.stageReinvestTime(bondId, 2);
            
            if (rt1 > 0 || rt2 > 0) {
                (address owner,,,,,,) = bc.bonds(bondId);
                uint256 extraU = bc.bondExtraActiveU(bondId);
                
                console.log("Bond", bondId);
                console.log("  owner:", owner);
                console.log("  bondExtraActiveU:", extraU / 1e18);
                
                if (rt1 > 0) {
                    uint256 day1 = rt1 / daySeconds;
                    console.log("  Stage 1: day", day1, "time", rt1);
                    console.log("    dayActivityU:", orc.dayActivityU(day1, owner) / 1e18);
                }
                if (rt2 > 0) {
                    uint256 day2 = rt2 / daySeconds;
                    console.log("  Stage 2: day", day2, "time", rt2);
                    console.log("    dayActivityU:", orc.dayActivityU(day2, owner) / 1e18);
                }
                console.log("");
            }
        }
        
        console.log("========== Check Complete ==========");
    }
}
