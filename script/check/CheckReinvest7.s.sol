// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Script, console} from "forge-std/Script.sol";

interface IBondCore {
    function getActiveBonds(address user) external view returns (uint256[] memory);
    function bonds(uint256 bondId) external view returns (
        address owner,
        uint256 principalU,
        uint256 startDay,
        uint256 releasedU,
        uint256 lastClaimDay,
        bool isActive,
        uint256 claimedPrincipalU,
        uint256 claimedInterestU
    );
}

interface IInteractionContract {
    function currentDay() external view returns (uint256);
}

interface IOnchainRewardsController {
    function dayActivityU(uint256 day, address user) external view returns (uint256);
    function dayTotalActivityU(uint256 day) external view returns (uint256);
}

interface IReferralReward {
    function pendingReward(address user) external view returns (uint256);
    function claimedReward(address user) external view returns (uint256);
}

contract CheckReinvest7 is Script {
    address constant USER = 0x7c135d4D9851cD7b15A546a6ea9A2927a209E958;
    address constant L1 = 0xC35739d0Ca7D504CeB7aE402738Eb8787A09378d;
    address constant L2 = 0x1928A2D6b3ceb4AB0A5Bfc15d2773B43973D03B2;
    address constant L3 = 0x88fed4B98330f9FBBD15032a0449e4eeD3cF55c2;
    
    address constant BOND_CORE = 0x1A5Ae8b2BaEA753DDfA397e0DADd710a158D23b1;
    address constant INTERACTION_CONTRACT = 0x0Bc9765c243b2693DF0FE7b9803660af3E90472a;
    address constant ONCHAIN_REWARDS_CONTROLLER = 0x16a7fE61Ee9C65a74393dBD977F1C5c4228158BB;
    address constant REFERRAL_REWARD = 0x329969e8E22D5D70d0245EcF3547118ec86E4902;

    function run() external view {
        console.log("========== Check Reinvest & Referral Rewards ==========");
        console.log("");

        IBondCore bc = IBondCore(BOND_CORE);
        IInteractionContract ic = IInteractionContract(INTERACTION_CONTRACT);
        IOnchainRewardsController orc = IOnchainRewardsController(ONCHAIN_REWARDS_CONTROLLER);
        IReferralReward rr = IReferralReward(REFERRAL_REWARD);

        uint256 currentDay = ic.currentDay();
        console.log("Current day:", currentDay);
        console.log("");

        // 1. 检查用户的活动记录 (在 OnchainRewardsController)
        console.log("1. User Activity Records (0x7c13...):");
        for (uint256 d = currentDay > 20 ? currentDay - 20 : 0; d <= currentDay; d++) {
            uint256 activityU = orc.dayActivityU(d, USER);
            if (activityU > 0) {
                console.log("   Day", d);
                console.log("     dayActivityU:", activityU / 1e18);
            }
        }
        console.log("");

        // 2. 检查 L1 推荐人的奖励
        console.log("2. L1 Referrer (0xC357...) Rewards:");
        console.log("   pendingReward:", rr.pendingReward(L1) / 1e18);
        console.log("   claimedReward:", rr.claimedReward(L1) / 1e18);
        
        // 检查 L1 是否有活跃债券
        uint256[] memory l1Bonds = bc.getActiveBonds(L1);
        bool l1HasActive = false;
        for (uint i = 0; i < l1Bonds.length; i++) {
            (,,,,, bool isActive,,) = bc.bonds(l1Bonds[i]);
            if (isActive) { l1HasActive = true; break; }
        }
        console.log("   hasActiveBond:", l1HasActive);
        console.log("   totalBonds:", l1Bonds.length);
        console.log("");

        // 3. 检查 L2 推荐人的奖励
        console.log("3. L2 Referrer (0x1928...) Rewards:");
        console.log("   pendingReward:", rr.pendingReward(L2) / 1e18);
        console.log("   claimedReward:", rr.claimedReward(L2) / 1e18);
        
        uint256[] memory l2Bonds = bc.getActiveBonds(L2);
        bool l2HasActive = false;
        for (uint i = 0; i < l2Bonds.length; i++) {
            (,,,,, bool isActive,,) = bc.bonds(l2Bonds[i]);
            if (isActive) { l2HasActive = true; break; }
        }
        console.log("   hasActiveBond:", l2HasActive);
        console.log("   totalBonds:", l2Bonds.length);
        console.log("");

        // 4. 检查 L3 推荐人的奖励
        console.log("4. L3 Referrer (0x88fe...) Rewards:");
        console.log("   pendingReward:", rr.pendingReward(L3) / 1e18);
        console.log("   claimedReward:", rr.claimedReward(L3) / 1e18);
        
        uint256[] memory l3Bonds = bc.getActiveBonds(L3);
        bool l3HasActive = false;
        for (uint i = 0; i < l3Bonds.length; i++) {
            (,,,,, bool isActive,,) = bc.bonds(l3Bonds[i]);
            if (isActive) { l3HasActive = true; break; }
        }
        console.log("   hasActiveBond:", l3HasActive);
        console.log("   totalBonds:", l3Bonds.length);
        console.log("");

        console.log("========== Check Complete ==========");
    }
}
