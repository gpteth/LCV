// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Script, console} from "forge-std/Script.sol";

interface IAccountManager {
    function getReferrer(address user) external view returns (address);
    function getDirectReferrals(address user) external view returns (address[] memory);
}

interface IBondCore {
    function getUserBonds(address user) external view returns (uint256[] memory);
    function bonds(uint256 bondId) external view returns (
        address owner,
        uint256 principalU,
        uint256 startDay,
        uint256 releasedU,
        uint256 lastClaimDay,
        bool isActive
    );
    function rewardsController() external view returns (address);
}

interface IInteractionContract {
    function currentDay() external view returns (uint256);
    function dayActivityU(uint256 day, address user) external view returns (uint256);
    function dailyReinvestU(uint256 day, address user) external view returns (uint256);
}

interface IReferralReward {
    function pendingReward(address user) external view returns (uint256);
    function claimedReward(address user) external view returns (uint256);
}

interface IOnchainRewardsController {
    function referralReward() external view returns (address);
}

contract CheckReinvest is Script {
    address constant USER = 0x88fed4B98330f9FBBD15032a0449e4eeD3cF55c2;
    address constant ACCOUNT_MANAGER = 0x800872A84d4F71A10b4e31dEb9A3872233C5a065;
    address constant BOND_CORE = 0x1A5Ae8b2BaEA753DDfA397e0DADd710a158D23b1;
    address constant INTERACTION_CONTRACT = 0x0Bc9765c243b2693DF0FE7b9803660af3E90472a;
    address constant ONCHAIN_REWARDS_CONTROLLER = 0x16a7fE61Ee9C65a74393dBD977F1C5c4228158BB;

    function run() external view {
        console.log("========== Check Reinvest for User ==========");
        console.log("User:", USER);
        console.log("");

        IAccountManager am = IAccountManager(ACCOUNT_MANAGER);
        IBondCore bc = IBondCore(BOND_CORE);
        IInteractionContract ic = IInteractionContract(INTERACTION_CONTRACT);
        IOnchainRewardsController orc = IOnchainRewardsController(ONCHAIN_REWARDS_CONTROLLER);

        // 1. 检查推荐关系
        address referrer = am.getReferrer(USER);
        console.log("1. Referral Relationship:");
        console.log("   User's referrer:", referrer);
        
        if (referrer != address(0)) {
            address referrerOfReferrer = am.getReferrer(referrer);
            console.log("   Referrer's referrer:", referrerOfReferrer);
        }
        console.log("");

        // 2. 检查用户的债券
        console.log("2. User's Bonds:");
        uint256[] memory bondIds = bc.getUserBonds(USER);
        console.log("   Total bonds:", bondIds.length);
        
        for (uint i = 0; i < bondIds.length && i < 5; i++) {
            (address owner, uint256 principalU, uint256 startDay, uint256 releasedU, uint256 lastClaimDay, bool isActive) = bc.bonds(bondIds[i]);
            console.log("   Bond ID:", bondIds[i]);
            console.log("     principalU:", principalU / 1e18);
            console.log("     startDay:", startDay);
            console.log("     isActive:", isActive);
        }
        console.log("");

        // 3. 检查当前天数和活动记录
        uint256 currentDay = ic.currentDay();
        console.log("3. Activity Records:");
        console.log("   Current day:", currentDay);
        
        // 检查最近几天的活动
        for (uint256 d = currentDay > 5 ? currentDay - 5 : 0; d <= currentDay; d++) {
            uint256 activityU = ic.dayActivityU(d, USER);
            uint256 reinvestU = ic.dailyReinvestU(d, USER);
            if (activityU > 0 || reinvestU > 0) {
                console.log("   Day", d);
                console.log("     dayActivityU:", activityU / 1e18);
                console.log("     dailyReinvestU:", reinvestU / 1e18);
            }
        }
        console.log("");

        // 4. 检查推荐人的奖励
        if (referrer != address(0)) {
            console.log("4. Referrer's Reward Status:");
            address referralRewardAddr = orc.referralReward();
            console.log("   ReferralReward contract:", referralRewardAddr);
            
            IReferralReward rr = IReferralReward(referralRewardAddr);
            uint256 pending = rr.pendingReward(referrer);
            uint256 claimed = rr.claimedReward(referrer);
            console.log("   Referrer pending reward:", pending / 1e18);
            console.log("   Referrer claimed reward:", claimed / 1e18);
            
            // 检查推荐人是否有活跃债券
            uint256[] memory referrerBonds = bc.getUserBonds(referrer);
            console.log("   Referrer total bonds:", referrerBonds.length);
            
            bool hasActiveBond = false;
            for (uint i = 0; i < referrerBonds.length; i++) {
                (, , , , , bool isActive) = bc.bonds(referrerBonds[i]);
                if (isActive) {
                    hasActiveBond = true;
                    break;
                }
            }
            console.log("   Referrer has active bond:", hasActiveBond);
        }
        console.log("");

        console.log("========== Check Complete ==========");
    }
}
