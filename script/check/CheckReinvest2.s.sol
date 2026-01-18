// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Script, console} from "forge-std/Script.sol";

interface IAccountManager {
    function getReferrer(address user) external view returns (address);
    function userInfo(address user) external view returns (address referrer, uint256 registrationTime, bool isRegistered);
}

interface IBondCore {
    function userBondCount(address user) external view returns (uint256);
    function userBondIds(address user, uint256 index) external view returns (uint256);
    function bonds(uint256 bondId) external view returns (
        address owner,
        uint256 principalU,
        uint256 startDay,
        uint256 releasedU,
        uint256 lastClaimDay,
        bool isActive
    );
}

interface IInteractionContract {
    function currentDay() external view returns (uint256);
    function dayActivityU(uint256 day, address user) external view returns (uint256);
    function dailyReinvestU(uint256 day, address user) external view returns (uint256);
}

contract CheckReinvest2 is Script {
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
        (address referrer, uint256 regTime, bool isReg) = am.userInfo(USER);
        console.log("   Referrer:", referrer);
        console.log("   Registration time:", regTime);
        console.log("   Is registered:", isReg);
        console.log("");

        // 2. 检查用户的债券
        console.log("2. User's Bonds:");
        uint256 bondCount = bc.userBondCount(USER);
        console.log("   Total bonds:", bondCount);
        
        for (uint i = 0; i < bondCount && i < 5; i++) {
            uint256 bondId = bc.userBondIds(USER, i);
            (address owner, uint256 principalU, uint256 startDay, uint256 releasedU, uint256 lastClaimDay, bool isActive) = bc.bonds(bondId);
            console.log("   Bond ID:", bondId);
            console.log("     principalU:", principalU / 1e18);
            console.log("     startDay:", startDay);
            console.log("     releasedU:", releasedU / 1e18);
            console.log("     isActive:", isActive);
        }
        console.log("");

        // 3. 检查当前天数和活动记录
        uint256 currentDay = ic.currentDay();
        console.log("3. Activity Records:");
        console.log("   Current day:", currentDay);
        
        // 检查最近几天的活动
        for (uint256 d = currentDay > 10 ? currentDay - 10 : 0; d <= currentDay; d++) {
            uint256 activityU = ic.dayActivityU(d, USER);
            uint256 reinvestU = ic.dailyReinvestU(d, USER);
            if (activityU > 0 || reinvestU > 0) {
                console.log("   Day", d);
                console.log("     dayActivityU:", activityU / 1e18);
                console.log("     dailyReinvestU:", reinvestU / 1e18);
            }
        }
        console.log("");

        console.log("========== Check Complete ==========");
    }
}
