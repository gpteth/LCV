// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "forge-std/Script.sol";
import "../../src/tokens/LCVToken.sol";

contract CheckLCVBalance is Script {
    address constant LCV_TOKEN = 0xD39c39c79f2237e0CD0079E995460b52cD96E678;
    address constant TREASURY = 0xA943eEcC6B2C6499c8D68596964dA2a601Fb0402;
    address constant INTERACTION_CONTRACT = 0x0Bc9765c243b2693DF0FE7b9803660af3E90472a;
    
    function run() external view {
        LCVToken lcv = LCVToken(LCV_TOKEN);
        
        console.log("=== LCV Token Balance Check ===");
        console.log("Total Supply:", lcv.totalSupply());
        console.log("Deployer Balance:", lcv.balanceOf(msg.sender));
        console.log("Treasury Balance:", lcv.balanceOf(TREASURY));
        console.log("InteractionContract Balance:", lcv.balanceOf(INTERACTION_CONTRACT));
        
        // Check owner
        address owner = lcv.owner();
        console.log("LCV Owner:", owner);
        console.log("Owner Balance:", lcv.balanceOf(owner));
        
        // Check if we can transfer from treasury or interaction contract
        console.log("Buy Enabled:", lcv.buyEnabled());
        console.log("Sell Enabled:", lcv.sellEnabled());
    }
}
