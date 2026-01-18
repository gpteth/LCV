// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Script, console} from "forge-std/Script.sol";

interface ITimeConfig {
    function daySeconds() external view returns (uint256);
}

interface IOnchainRewardsController {
    function dayActivityU(uint256 day, address user) external view returns (uint256);
    function dayTotalActivityU(uint256 day) external view returns (uint256);
}

contract CheckRecent is Script {
    address constant TIME_CONFIG = 0x4Fc576B8BEdA5a0AAFE8cE75feF2a952955EF4B4;
    address constant ONCHAIN_REWARDS_CONTROLLER = 0x16a7fE61Ee9C65a74393dBD977F1C5c4228158BB;
    address constant USER = 0x7c135d4D9851cD7b15A546a6ea9A2927a209E958;

    function run() external view {
        console.log("========== Check Recent Reinvest Activity ==========");
        
        ITimeConfig tc = ITimeConfig(TIME_CONFIG);
        IOnchainRewardsController orc = IOnchainRewardsController(ONCHAIN_REWARDS_CONTROLLER);
        
        uint256 daySeconds = tc.daySeconds();
        console.log("daySeconds:", daySeconds);
        console.log("");
        
        // Bond 169 Stage 1 reinvestTime: 1768458496
        uint256 reinvestTime = 1768458496;
        uint256 day = reinvestTime / daySeconds;
        
        console.log("Bond 169 Stage 1:");
        console.log("  reinvestTime:", reinvestTime);
        console.log("  day (timestamp/daySeconds):", day);
        console.log("  dayActivityU:", orc.dayActivityU(day, USER) / 1e18);
        console.log("  dayTotalActivityU:", orc.dayTotalActivityU(day) / 1e18);
        console.log("");
        
        // 检查附近几天的活动
        console.log("Activity around that day:");
        for (uint256 d = day - 5; d <= day + 5; d++) {
            uint256 userActivity = orc.dayActivityU(d, USER);
            uint256 totalActivity = orc.dayTotalActivityU(d);
            if (userActivity > 0 || totalActivity > 0) {
                console.log("  Day", d);
                console.log("    userActivityU:", userActivity / 1e18);
                console.log("    totalActivityU:", totalActivity / 1e18);
            }
        }
        
        console.log("");
        console.log("========== Check Complete ==========");
    }
}
