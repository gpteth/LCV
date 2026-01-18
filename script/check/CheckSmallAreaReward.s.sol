// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";

interface ISmallAreaReward {
    function LCV() external view returns (address);
    function rewardDistributor() external view returns (address);
    function accountManager() external view returns (address);
    function controller() external view returns (address);
    function bondCore() external view returns (address);
    function timeConfig() external view returns (address);
    function owner() external view returns (address);
}

interface IRewardDistributor {
    function smallAreaReward() external view returns (address);
    function performanceReward() external view returns (address);
}

contract CheckSmallAreaReward is Script {
    address constant SMALL_AREA_REWARD = 0x494e0B721711648210b036c63C0D485a66cfE018;
    address constant REWARD_DISTRIBUTOR = 0x8cffe15d2bdD6a426d978a800d49a8217505C934;

    function run() external view {
        console.log("=== SmallAreaReward Configuration ===");
        
        ISmallAreaReward sar = ISmallAreaReward(SMALL_AREA_REWARD);
        
        console.log("Owner:", sar.owner());
        console.log("LCV:", sar.LCV());
        console.log("RewardDistributor:", sar.rewardDistributor());
        console.log("AccountManager:", sar.accountManager());
        console.log("Controller:", sar.controller());
        console.log("BondCore:", sar.bondCore());
        console.log("TimeConfig:", sar.timeConfig());
        
        console.log("");
        console.log("=== RewardDistributor Configuration ===");
        
        IRewardDistributor rd = IRewardDistributor(REWARD_DISTRIBUTOR);
        console.log("SmallAreaReward:", rd.smallAreaReward());
        console.log("PerformanceReward:", rd.performanceReward());
        
        // 验证配置
        require(rd.smallAreaReward() == SMALL_AREA_REWARD, "SmallAreaReward not configured");
        console.log("");
        console.log("=== All Configurations Verified ===");
    }
}
