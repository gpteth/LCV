// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "forge-std/Script.sol";
import "../src/bond/BondCore.sol";
import "../src/tokens/EphyraToken.sol";

contract SimpleCreateBondOnly is Script {
    address constant BOND_CORE = 0x1A5Ae8b2BaEA753DDfA397e0DADd710a158D23b1;
    address constant EPH_TOKEN = 0x404EE9C8fBcC35b91b027E52B12DDb7Aa71a5756;
    
    function run() external {
        uint256 privateKey = vm.envUint("PRIVATE_KEY");
        vm.startBroadcast(privateKey);
        
        BondCore bondCore = BondCore(BOND_CORE);
        EphyraToken eph = EphyraToken(EPH_TOKEN);
        
        address user = vm.addr(privateKey);
        
        console.log("=== Simple CreateBond Test ===");
        console.log("User:", user);
        
        // 检查 EPH 余额
        uint256 ephBalance = eph.balanceOf(user);
        console.log("EPH Balance:", ephBalance / 1e18);
        
        if (ephBalance >= 500e18) {
            // 授权 EPH
            uint256 ephAllowance = eph.allowance(user, BOND_CORE);
            if (ephAllowance < 1000e18) {
                console.log("Approving EPH...");
                eph.approve(BOND_CORE, type(uint256).max);
            }
            
            // 尝试创建债券
            uint8 packageId = 1; // 30天套餐
            uint256 bondAmount = 500e18; // 500 USDT
            
            console.log("Attempting to create bond...");
            console.log("Package ID:", packageId);
            console.log("Amount:", bondAmount / 1e18, "U");
            
            try bondCore.createBond(packageId, bondAmount, false) returns (uint256 bondId) {
                console.log("SUCCESS! Bond ID:", bondId);
            } catch Error(string memory reason) {
                console.log("FAILED:", reason);
            } catch (bytes memory lowLevelData) {
                console.log("FAILED with low-level error:");
                console.logBytes(lowLevelData);
            }
        } else {
            console.log("Insufficient EPH. Need 500, have:", ephBalance / 1e18);
        }
        
        vm.stopBroadcast();
    }
}