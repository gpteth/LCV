// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Script, console} from "forge-std/Script.sol";

interface IBondCore {
    function rewardsController() external view returns (address);
    function stageReinvestTime(uint256 bondId, uint256 stage) external view returns (uint256);
    function bondExtraActiveU(uint256 bondId) external view returns (uint256);
}

interface IOnchainRewardsController {
    function bondCore() external view returns (address);
    function dayActivityU(uint256 day, address user) external view returns (uint256);
    function dayTotalActivityU(uint256 day) external view returns (uint256);
}

interface ITimeConfig {
    function daySeconds() external view returns (uint256);
}

contract DebugReinvest is Script {
    address constant BOND_CORE = 0x1A5Ae8b2BaEA753DDfA397e0DADd710a158D23b1;
    address constant ORC = 0x16a7fE61Ee9C65a74393dBD977F1C5c4228158BB;
    address constant TIME_CONFIG = 0x4Fc576B8BEdA5a0AAFE8cE75feF2a952955EF4B4;
    address constant USER = 0x7c135d4D9851cD7b15A546a6ea9A2927a209E958;

    function run() external view {
        console.log("========== Debug Reinvest ==========");
        
        IBondCore bc = IBondCore(BOND_CORE);
        IOnchainRewardsController orc = IOnchainRewardsController(ORC);
        ITimeConfig tc = ITimeConfig(TIME_CONFIG);
        
        // 1. 检查配置
        console.log("1. Configuration:");
        console.log("   BondCore.rewardsController:", bc.rewardsController());
        console.log("   Expected ORC:", ORC);
        console.log("   Match:", bc.rewardsController() == ORC);
        console.log("");
        
        console.log("   ORC.bondCore:", orc.bondCore());
        console.log("   Expected BondCore:", BOND_CORE);
        console.log("   Match:", orc.bondCore() == BOND_CORE);
        console.log("");
        
        // 2. 检查最新复投
        uint256 daySeconds = tc.daySeconds();
        console.log("2. Time Config:");
        console.log("   daySeconds:", daySeconds);
        console.log("   block.timestamp:", block.timestamp);
        console.log("   current day:", block.timestamp / daySeconds);
        console.log("");
        
        // 3. 检查 Bond 169 的复投
        console.log("3. Bond 169 Reinvest:");
        uint256 rt1 = bc.stageReinvestTime(169, 1);
        uint256 extraU = bc.bondExtraActiveU(169);
        console.log("   Stage 1 reinvestTime:", rt1);
        console.log("   bondExtraActiveU:", extraU / 1e18);
        
        if (rt1 > 0) {
            uint256 day = rt1 / daySeconds;
            console.log("   reinvest day:", day);
            console.log("   dayActivityU:", orc.dayActivityU(day, USER) / 1e18);
            console.log("   dayTotalActivityU:", orc.dayTotalActivityU(day) / 1e18);
        }
        console.log("");
        
        // 4. 检查最近几天的全网活动
        console.log("4. Recent Global Activity:");
        uint256 currentDay = block.timestamp / daySeconds;
        for (uint256 d = currentDay > 10 ? currentDay - 10 : 0; d <= currentDay; d++) {
            uint256 total = orc.dayTotalActivityU(d);
            if (total > 0) {
                console.log("   Day", d, "totalActivityU:", total / 1e18);
            }
        }
        
        console.log("");
        console.log("========== Debug Complete ==========");
    }
}
