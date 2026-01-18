// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Script, console} from "forge-std/Script.sol";

interface IAccountManager {
    function getReferrer(address user) external view returns (address);
}

interface IBondCore {
    struct Bond {
        address owner;
        uint256 principalU;
        uint256 startDay;
        uint256 releasedU;
        uint256 lastClaimDay;
        bool isActive;
        uint256 claimedPrincipalU;
        uint256 claimedInterestU;
    }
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
    function dayActivityU(uint256 day, address user) external view returns (uint256);
    function dailyReinvestU(uint256 day, address user) external view returns (uint256);
}

contract CheckReinvest4 is Script {
    address constant USER = 0x88fed4B98330f9FBBD15032a0449e4eeD3cF55c2;
    address constant ACCOUNT_MANAGER = 0x800872A84d4F71A10b4e31dEb9A3872233C5a065;
    address constant BOND_CORE = 0x1A5Ae8b2BaEA753DDfA397e0DADd710a158D23b1;
    address constant INTERACTION_CONTRACT = 0x0Bc9765c243b2693DF0FE7b9803660af3E90472a;

    function run() external view {
        console.log("========== Check Reinvest for User ==========");
        console.log("User:", USER);
        console.log("");

        IAccountManager am = IAccountManager(ACCOUNT_MANAGER);
        IBondCore bc = IBondCore(BOND_CORE);
        IInteractionContract ic = IInteractionContract(INTERACTION_CONTRACT);

        // 1. 检查用户信息
        console.log("1. User Info:");
        address referrer = am.getReferrer(USER);
        console.log("   Referrer:", referrer);
        if (referrer == address(0)) {
            console.log("   [WARNING] User has NO referrer - no referral rewards will be distributed!");
        }
        console.log("");

        // 2. 检查用户的债券
        console.log("2. User's Bonds:");
        uint256[] memory bondIds = bc.getActiveBonds(USER);
        console.log("   Total bonds:", bondIds.length);
        
        for (uint i = 0; i < bondIds.length && i < 5; i++) {
            (,uint256 principalU, uint256 startDay,,, bool isActive,,) = bc.bonds(bondIds[i]);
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
        bool foundActivity = false;
        for (uint256 d = currentDay > 20 ? currentDay - 20 : 0; d <= currentDay; d++) {
            uint256 activityU = ic.dayActivityU(d, USER);
            uint256 reinvestU = ic.dailyReinvestU(d, USER);
            if (activityU > 0 || reinvestU > 0) {
                foundActivity = true;
                console.log("   Day", d);
                console.log("     dayActivityU:", activityU / 1e18);
                console.log("     dailyReinvestU:", reinvestU / 1e18);
            }
        }
        if (!foundActivity) {
            console.log("   [WARNING] No activity found in recent days!");
        }
        console.log("");

        console.log("========== Check Complete ==========");
    }
}
