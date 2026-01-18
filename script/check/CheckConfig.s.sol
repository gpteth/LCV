// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Script, console} from "forge-std/Script.sol";

interface IBondCore {
    function rewardsController() external view returns (address);
}

interface IOnchainRewardsController {
    function bondCore() external view returns (address);
    function accountManager() external view returns (address);
}

contract CheckConfig is Script {
    address constant BOND_CORE = 0x1A5Ae8b2BaEA753DDfA397e0DADd710a158D23b1;
    address constant ONCHAIN_REWARDS_CONTROLLER = 0x16a7fE61Ee9C65a74393dBD977F1C5c4228158BB;

    function run() external view {
        console.log("========== Check BondCore <-> OnchainRewardsController ==========");
        
        IBondCore bc = IBondCore(BOND_CORE);
        IOnchainRewardsController orc = IOnchainRewardsController(ONCHAIN_REWARDS_CONTROLLER);
        
        address bcRewardsController = bc.rewardsController();
        address orcBondCore = orc.bondCore();
        
        console.log("BondCore.rewardsController:", bcRewardsController);
        console.log("Expected:", ONCHAIN_REWARDS_CONTROLLER);
        console.log("Match:", bcRewardsController == ONCHAIN_REWARDS_CONTROLLER);
        console.log("");
        
        console.log("OnchainRewardsController.bondCore:", orcBondCore);
        console.log("Expected:", BOND_CORE);
        console.log("Match:", orcBondCore == BOND_CORE);
    }
}
