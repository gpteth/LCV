// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Script, console} from "forge-std/Script.sol";

interface IBondCore {
    function bonds(uint256 bondId) external view returns (
        address owner,
        uint8 packageId,
        uint256 principalU,
        uint256 startTime,
        uint256 dailyRateWad,
        uint256 claimedPrincipalU,
        uint256 claimedInterestU
    );
    function stageReinvestTime(uint256 bondId, uint256 stage) external view returns (uint256);
}

contract CheckHistory is Script {
    address constant BOND_CORE = 0x1A5Ae8b2BaEA753DDfA397e0DADd710a158D23b1;

    function run() external view {
        console.log("========== Check Bond 85 Timeline ==========");
        
        IBondCore bc = IBondCore(BOND_CORE);
        
        (,, uint256 principalU, uint256 startTime,,,) = bc.bonds(85);
        uint256 reinvestTime1 = bc.stageReinvestTime(85, 1);
        uint256 reinvestTime2 = bc.stageReinvestTime(85, 2);
        
        console.log("Bond 85:");
        console.log("  principalU:", principalU / 1e18);
        console.log("  startTime:", startTime);
        console.log("  Stage 1 reinvestTime:", reinvestTime1);
        console.log("  Stage 2 reinvestTime:", reinvestTime2);
        console.log("");
        
        // 检查最近的复投
        console.log("Recent Bonds with reinvest:");
        for (uint256 bondId = 160; bondId <= 180; bondId++) {
            uint256 rt1 = bc.stageReinvestTime(bondId, 1);
            uint256 rt2 = bc.stageReinvestTime(bondId, 2);
            if (rt1 > 0 || rt2 > 0) {
                (address owner,,,,,,) = bc.bonds(bondId);
                console.log("  Bond", bondId);
                console.log("    owner:", owner);
                console.log("    Stage 1 reinvestTime:", rt1);
                console.log("    Stage 2 reinvestTime:", rt2);
            }
        }
        
        console.log("");
        console.log("========== Check Complete ==========");
    }
}
