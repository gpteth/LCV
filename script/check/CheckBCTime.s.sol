// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Script, console} from "forge-std/Script.sol";

interface IBondCore {
    function timeConfig() external view returns (address);
}

interface IOnchainRewardsController {
    function timeConfig() external view returns (address);
}

contract CheckBCTime is Script {
    address constant BOND_CORE = 0x1A5Ae8b2BaEA753DDfA397e0DADd710a158D23b1;
    address constant ONCHAIN_REWARDS_CONTROLLER = 0x16a7fE61Ee9C65a74393dBD977F1C5c4228158BB;
    address constant TIME_CONFIG = 0x4Fc576B8BEdA5a0AAFE8cE75feF2a952955EF4B4;

    function run() external view {
        console.log("========== Check TimeConfig Settings ==========");
        
        IBondCore bc = IBondCore(BOND_CORE);
        IOnchainRewardsController orc = IOnchainRewardsController(ONCHAIN_REWARDS_CONTROLLER);
        
        address bcTimeConfig = bc.timeConfig();
        address orcTimeConfig = orc.timeConfig();
        
        console.log("BondCore.timeConfig:", bcTimeConfig);
        console.log("OnchainRewardsController.timeConfig:", orcTimeConfig);
        console.log("Expected TIME_CONFIG:", TIME_CONFIG);
        console.log("");
        
        console.log("BondCore.timeConfig == TIME_CONFIG:", bcTimeConfig == TIME_CONFIG);
        console.log("ORC.timeConfig == TIME_CONFIG:", orcTimeConfig == TIME_CONFIG);
        console.log("BondCore.timeConfig == ORC.timeConfig:", bcTimeConfig == orcTimeConfig);
        
        console.log("");
        console.log("========== Check Complete ==========");
    }
}
