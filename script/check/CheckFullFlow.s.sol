// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Script, console} from "forge-std/Script.sol";

interface IOnchainRewardsController {
    function dayActivityU(uint256 day, address user) external view returns (uint256);
    function dayTotalActivityU(uint256 day) external view returns (uint256);
    function referralReward() external view returns (address);
}

interface IReferralReward {
    function pendingReward(address user) external view returns (uint256);
    function claimedReward(address user) external view returns (uint256);
    function controller() external view returns (address);
    function rewardDistributor() external view returns (address);
}

interface IRewardDistributor {
    function referralReward() external view returns (address);
    function interactionContract() external view returns (address);
}

interface ITimeConfig {
    function daySeconds() external view returns (uint256);
}

contract CheckFullFlow is Script {
    address constant ORC = 0x16a7fE61Ee9C65a74393dBD977F1C5c4228158BB;
    address constant REFERRAL_REWARD = 0x329969e8E22D5D70d0245EcF3547118ec86E4902;
    address constant REWARD_DISTRIBUTOR = 0x8cffe15d2bdD6a426d978a800d49a8217505C934;
    address constant TIME_CONFIG = 0x4Fc576B8BEdA5a0AAFE8cE75feF2a952955EF4B4;
    
    // 测试用户
    address constant USER = 0x7c135d4D9851cD7b15A546a6ea9A2927a209E958;
    address constant L1 = 0xC35739d0Ca7D504CeB7aE402738Eb8787A09378d;
    address constant L2 = 0x1928A2D6b3ceb4AB0A5Bfc15d2773B43973D03B2;
    address constant L3 = 0x88fed4B98330f9FBBD15032a0449e4eeD3cF55c2;

    function run() external view {
        console.log("========== Check Full Referral Reward Flow ==========");
        
        IOnchainRewardsController orc = IOnchainRewardsController(ORC);
        IReferralReward rr = IReferralReward(REFERRAL_REWARD);
        IRewardDistributor rd = IRewardDistributor(REWARD_DISTRIBUTOR);
        ITimeConfig tc = ITimeConfig(TIME_CONFIG);
        
        uint256 daySeconds = tc.daySeconds();
        uint256 currentDay = block.timestamp / daySeconds;
        
        console.log("Current day:", currentDay);
        console.log("");
        
        // 1. 检查 ORC 的 referralReward 配置
        console.log("1. ORC Configuration:");
        address orcRR = orc.referralReward();
        console.log("   ORC.referralReward:", orcRR);
        console.log("   Expected:", REFERRAL_REWARD);
        console.log("   Match:", orcRR == REFERRAL_REWARD);
        console.log("");
        
        // 2. 检查 ReferralReward 配置
        console.log("2. ReferralReward Configuration:");
        console.log("   controller:", rr.controller());
        console.log("   Expected ORC:", ORC);
        console.log("   Match:", rr.controller() == ORC);
        console.log("   rewardDistributor:", rr.rewardDistributor());
        console.log("");
        
        // 3. 检查 RewardDistributor 配置
        console.log("3. RewardDistributor Configuration:");
        console.log("   referralReward:", rd.referralReward());
        console.log("   Expected:", REFERRAL_REWARD);
        console.log("   Match:", rd.referralReward() == REFERRAL_REWARD);
        console.log("");
        
        // 4. 检查最近有活动的天数
        console.log("4. Recent Activity Days:");
        for (uint256 d = currentDay > 20 ? currentDay - 20 : 0; d <= currentDay; d++) {
            uint256 total = orc.dayTotalActivityU(d);
            if (total > 0) {
                console.log("   Day", d, "totalActivityU:", total / 1e18);
                
                // 检查用户在这天的活动
                uint256 userActivity = orc.dayActivityU(d, USER);
                if (userActivity > 0) {
                    console.log("     USER activity:", userActivity / 1e18);
                }
            }
        }
        console.log("");
        
        // 5. 检查推荐人的奖励
        console.log("5. Referrer Rewards:");
        console.log("   L1 (0xC357...) pending:", rr.pendingReward(L1) / 1e18);
        console.log("   L1 claimed:", rr.claimedReward(L1) / 1e18);
        console.log("   L2 (0x1928...) pending:", rr.pendingReward(L2) / 1e18);
        console.log("   L2 claimed:", rr.claimedReward(L2) / 1e18);
        console.log("   L3 (0x88fe...) pending:", rr.pendingReward(L3) / 1e18);
        console.log("   L3 claimed:", rr.claimedReward(L3) / 1e18);
        
        console.log("");
        console.log("========== Check Complete ==========");
    }
}
