// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Script, console} from "forge-std/Script.sol";

interface ITimeConfig {
    function daySeconds() external view returns (uint256);
    function startTimestamp() external view returns (uint256);
    function getCurrentDay() external view returns (uint256);
}

interface IBondCore {
    function stageReinvestTime(uint256 bondId, uint256 stage) external view returns (uint256);
}

contract CheckTime is Script {
    address constant TIME_CONFIG = 0x4Fc576B8BEdA5a0AAFE8cE75feF2a952955EF4B4;
    address constant BOND_CORE = 0x1A5Ae8b2BaEA753DDfA397e0DADd710a158D23b1;

    function run() external view {
        console.log("========== Check Time Config ==========");
        
        ITimeConfig tc = ITimeConfig(TIME_CONFIG);
        IBondCore bc = IBondCore(BOND_CORE);
        
        uint256 daySeconds = tc.daySeconds();
        uint256 startTimestamp = tc.startTimestamp();
        uint256 currentDay = tc.getCurrentDay();
        
        console.log("daySeconds:", daySeconds);
        console.log("startTimestamp:", startTimestamp);
        console.log("currentDay:", currentDay);
        console.log("block.timestamp:", block.timestamp);
        console.log("");
        
        // 检查 Bond 85 的复投时间
        console.log("Bond 85 Reinvest Times:");
        uint256 reinvestTime1 = bc.stageReinvestTime(85, 1);
        uint256 reinvestTime2 = bc.stageReinvestTime(85, 2);
        
        console.log("  Stage 1 reinvestTime:", reinvestTime1);
        if (reinvestTime1 > 0) {
            uint256 day1 = reinvestTime1 / daySeconds;
            console.log("  Stage 1 day (timestamp/daySeconds):", day1);
        }
        
        console.log("  Stage 2 reinvestTime:", reinvestTime2);
        if (reinvestTime2 > 0) {
            uint256 day2 = reinvestTime2 / daySeconds;
            console.log("  Stage 2 day (timestamp/daySeconds):", day2);
        }
        
        console.log("");
        console.log("========== Check Complete ==========");
    }
}
