// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "forge-std/Script.sol";
import "../../src/tokens/USDTToken.sol";

contract CheckUSDTOwner is Script {
    address constant USDT_TOKEN = 0xeF12Fd6a96cc8e46a9Fc4FCcB826808C781606A6;
    
    function run() external view {
        USDTToken usdt = USDTToken(USDT_TOKEN);
        
        console.log("=== USDT Token Info ===");
        console.log("USDT Owner:", usdt.owner());
        console.log("Current Sender:", msg.sender);
        console.log("Total Supply:", usdt.totalSupply());
        
        // Check balances of key addresses
        address treasury = 0xA943eEcC6B2C6499c8D68596964dA2a601Fb0402;
        address deployer = 0xeEa3025188f5C037eba2A2F21c87B0eb2DcA0F28;
        address lcvOwner = 0x64FCd6501812Eea4f161079Eb3F3De0C56C85E5E;
        
        console.log("Treasury USDT Balance:", usdt.balanceOf(treasury));
        console.log("Deployer USDT Balance:", usdt.balanceOf(deployer));
        console.log("LCV Owner USDT Balance:", usdt.balanceOf(lcvOwner));
    }
}
