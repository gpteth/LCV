// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "forge-std/Script.sol";
import "../src/tokens/LCVToken.sol";

contract QuickTest is Script {
    address constant LCV_TOKEN = 0xD39c39c79f2237e0CD0079E995460b52cD96E678;
    
    function run() external {
        uint256 privateKey = vm.envUint("PRIVATE_KEY");
        vm.startBroadcast(privateKey);
        
        LCVToken lcv = LCVToken(LCV_TOKEN);
        address user = vm.addr(privateKey);
        
        console.log("=== Quick Test ===");
        console.log("User Address:", user);
        console.log("LCV Balance:", lcv.balanceOf(user));
        
        vm.stopBroadcast();
    }
}