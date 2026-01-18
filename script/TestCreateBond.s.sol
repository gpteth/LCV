// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "forge-std/Script.sol";
import "../src/bond/BondCore.sol";
import "../src/tokens/USDTToken.sol";
import "../src/core/TimeConfig.sol";

contract TestCreateBond is Script {
    // BSC Testnet addresses
    address constant BOND_CORE = 0x1A5Ae8b2BaEA753DDfA397e0DADd710a158D23b1;
    address constant USDT_TOKEN = 0xeF12Fd6a96cc8e46a9Fc4FCcB826808C781606A6;
    address constant TIME_CONFIG = 0x4Fc576B8BEdA5a0AAFE8cE75feF2a952955EF4B4;
    
    function run() external {
        vm.startBroadcast();
        
        BondCore bondCore = BondCore(BOND_CORE);
        USDTToken usdt = USDTToken(USDT_TOKEN);
        TimeConfig tc = TimeConfig(TIME_CONFIG);
        
        address user = msg.sender;
        uint256 currentDay = tc.getCurrentDay();
        
        console.log("=== Testing createBond ===");
        console.log("User:", user);
        console.log("Current Day:", currentDay);
        console.log("Current Time:", block.timestamp);
        
        // Check user USDT balance
        uint256 usdtBalance = usdt.balanceOf(user);
        console.log("User USDT Balance:", usdtBalance);
        
        if (usdtBalance < 100e6) {
            console.log("Minting USDT for testing...");
            usdt.mint(user, 1000e6); // Mint 1000 USDT
            usdtBalance = usdt.balanceOf(user);
            console.log("New USDT Balance:", usdtBalance);
        }
        
        // Check USDT allowance
        uint256 allowance = usdt.allowance(user, BOND_CORE);
        console.log("USDT Allowance:", allowance);
        
        if (allowance < 100e6) {
            console.log("Approving USDT...");
            usdt.approve(BOND_CORE, type(uint256).max);
        }
        
        // Try to create a bond with minimal amount
        uint256 bondAmount = 100e6; // 100 USDT
        uint8 packageId = 30; // 30-day package
        
        console.log("Creating bond with amount:", bondAmount, "packageId:", packageId);
        
        try bondCore.createBond(packageId, bondAmount, false) {
            console.log("Bond created successfully!");
        } catch Error(string memory reason) {
            console.log("Bond creation failed:", reason);
        } catch (bytes memory lowLevelData) {
            console.log("Bond creation failed with low-level error");
            console.logBytes(lowLevelData);
        }
        
        vm.stopBroadcast();
    }
}
