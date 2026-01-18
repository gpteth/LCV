// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Script, console} from "forge-std/Script.sol";

interface IReferralReward {
    function dayPriceU(uint256 day) external view returns (uint256);
    function dayAvailable(uint256 day) external view returns (uint256);
    function kindAvailable(uint256 day, uint8 kind) external view returns (uint256);
    function computeCursor(uint256 day) external view returns (uint256);
    function controller() external view returns (address);
}

interface IOnchainRewardsController {
    function dayTotalActivityU(uint256 day) external view returns (uint256);
    function dayUserCount(uint256 day) external view returns (uint256);
}

interface ITimeConfig {
    function daySeconds() external view returns (uint256);
}

contract CheckFinalize is Script {
    address constant REFERRAL_REWARD = 0x329969e8E22D5D70d0245EcF3547118ec86E4902;
    address constant ORC = 0x16a7fE61Ee9C65a74393dBD977F1C5c4228158BB;
    address constant TIME_CONFIG = 0x4Fc576B8BEdA5a0AAFE8cE75feF2a952955EF4B4;

    function run() external view {
        console.log("========== Check Finalize Status ==========");
        
        IReferralReward rr = IReferralReward(REFERRAL_REWARD);
        IOnchainRewardsController orc = IOnchainRewardsController(ORC);
        ITimeConfig tc = ITimeConfig(TIME_CONFIG);
        
        uint256 daySeconds = tc.daySeconds();
        uint256 currentDay = block.timestamp / daySeconds;
        
        console.log("Current day:", currentDay);
        console.log("ReferralReward.controller:", rr.controller());
        console.log("Expected ORC:", ORC);
        console.log("");
        
        // 检查最近有活动的天数
        console.log("Recent Days Status:");
        for (uint256 d = currentDay > 20 ? currentDay - 20 : 0; d <= currentDay; d++) {
            uint256 totalActivity = orc.dayTotalActivityU(d);
            if (totalActivity > 0) {
                uint256 userCount = orc.dayUserCount(d);
                uint256 priceU = rr.dayPriceU(d);
                uint256 available = rr.dayAvailable(d);
                uint256 cursor = rr.computeCursor(d);
                uint256 directAvail = rr.kindAvailable(d, 2);
                uint256 indirectAvail = rr.kindAvailable(d, 3);
                
                console.log("Day", d);
                console.log("  totalActivityU:", totalActivity / 1e18);
                console.log("  userCount:", userCount);
                console.log("  dayPriceU:", priceU);
                console.log("  dayAvailable:", available / 1e18);
                console.log("  directAvailable:", directAvail / 1e18);
                console.log("  indirectAvailable:", indirectAvail / 1e18);
                console.log("  computeCursor:", cursor);
                console.log("");
            }
        }
        
        console.log("========== Check Complete ==========");
    }
}
