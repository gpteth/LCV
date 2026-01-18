// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Script, console} from "forge-std/Script.sol";

interface ITimeConfig {
    function daySeconds() external view returns (uint256);
    function getCurrentDay() external view returns (uint256);
}

interface IBondCore {
    function stageReinvestTime(uint256 bondId, uint256 stage) external view returns (uint256);
}

interface IOnchainRewardsController {
    function dayActivityU(uint256 day, address user) external view returns (uint256);
    function dayTotalActivityU(uint256 day) external view returns (uint256);
}

contract CheckTime2 is Script {
    address constant TIME_CONFIG = 0x4Fc576B8BEdA5a0AAFE8cE75feF2a952955EF4B4;
    address constant BOND_CORE = 0x1A5Ae8b2BaEA753DDfA397e0DADd710a158D23b1;
    address constant ONCHAIN_REWARDS_CONTROLLER = 0x16a7fE61Ee9C65a74393dBD977F1C5c4228158BB;
    address constant USER = 0x7c135d4D9851cD7b15A546a6ea9A2927a209E958;

    function run() external view {
        console.log("========== Check Time Config ==========");
        
        ITimeConfig tc = ITimeConfig(TIME_CONFIG);
        IBondCore bc = IBondCore(BOND_CORE);
        IOnchainRewardsController orc = IOnchainRewardsController(ONCHAIN_REWARDS_CONTROLLER);
        
        uint256 daySeconds = tc.daySeconds();
        uint256 currentDay = tc.getCurrentDay();
        
        console.log("daySeconds:", daySeconds);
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
            console.log("  dayActivityU for that day:", orc.dayActivityU(day1, USER) / 1e18);
            console.log("  dayTotalActivityU for that day:", orc.dayTotalActivityU(day1) / 1e18);
        }
        
        console.log("  Stage 2 reinvestTime:", reinvestTime2);
        if (reinvestTime2 > 0) {
            uint256 day2 = reinvestTime2 / daySeconds;
            console.log("  Stage 2 day (timestamp/daySeconds):", day2);
            console.log("  dayActivityU for that day:", orc.dayActivityU(day2, USER) / 1e18);
            console.log("  dayTotalActivityU for that day:", orc.dayTotalActivityU(day2) / 1e18);
        }
        
        console.log("");
        console.log("========== Check Complete ==========");
    }
}
