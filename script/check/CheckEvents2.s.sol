// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Script, console} from "forge-std/Script.sol";

interface IBondCore {
    struct Bond {
        address owner;
        uint8 packageId;
        uint256 principalU;
        uint256 startTime;
        uint256 dailyRateWad;
        uint256 claimedPrincipalU;
        uint256 claimedInterestU;
    }
    function getActiveBonds(address user) external view returns (uint256[] memory);
    function bonds(uint256 bondId) external view returns (
        address owner,
        uint8 packageId,
        uint256 principalU,
        uint256 startTime,
        uint256 dailyRateWad,
        uint256 claimedPrincipalU,
        uint256 claimedInterestU
    );
    function stageDecisions(uint256 bondId, uint256 stage) external view returns (uint8);
    function reinvestDay(uint256 bondId, uint256 stage) external view returns (uint256);
    function bondExtraActiveU(uint256 bondId) external view returns (uint256);
}

contract CheckEvents2 is Script {
    address constant USER = 0x7c135d4D9851cD7b15A546a6ea9A2927a209E958;
    address constant BOND_CORE = 0x1A5Ae8b2BaEA753DDfA397e0DADd710a158D23b1;

    function run() external view {
        console.log("========== Check User's Reinvest Status ==========");
        console.log("User:", USER);
        console.log("");

        IBondCore bc = IBondCore(BOND_CORE);

        uint256[] memory bondIds = bc.getActiveBonds(USER);
        console.log("Total bonds:", bondIds.length);
        console.log("");

        for (uint i = 0; i < bondIds.length && i < 5; i++) {
            uint256 bondId = bondIds[i];
            (,uint8 packageId, uint256 principalU, uint256 startTime,,,) = bc.bonds(bondId);
            
            console.log("Bond ID:", bondId);
            console.log("  packageId:", packageId);
            console.log("  principalU:", principalU / 1e18);
            console.log("  startTime:", startTime);
            
            // 检查复投状态
            uint256 extraActiveU = bc.bondExtraActiveU(bondId);
            console.log("  bondExtraActiveU:", extraActiveU / 1e18);
            
            // 检查各阶段复投决策
            for (uint8 s = 1; s <= 6; s++) {
                uint8 decision = bc.stageDecisions(bondId, s);
                uint256 rDay = bc.reinvestDay(bondId, s);
                if (decision > 0 || rDay > 0) {
                    console.log("  Stage", s);
                    console.log("    decision:", decision);
                    console.log("    reinvestDay:", rDay);
                }
            }
            console.log("");
        }

        console.log("========== Check Complete ==========");
    }
}
