// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import "forge-std/console.sol";

/**
 * @title UpgradeInteractionContractFix
 * @notice 升级 InteractionContract，修复 triggerDailyRedemption 零金额问题
 */
contract UpgradeInteractionContractFix is Script {
    // BSC Testnet 地址
    address constant INTERACTION_CONTRACT_PROXY = 0x0Bc9765c243b2693DF0FE7b9803660af3E90472a;
    
    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);
        
        console.log("=== Upgrade InteractionContract (Fix Zero Amount) ===");
        console.log("Deployer:", deployer);
        console.log("InteractionContract Proxy:", INTERACTION_CONTRACT_PROXY);
        console.log("");
        
        vm.startBroadcast(deployerPrivateKey);
        
        // 1. 部署新实现
        console.log("1. Deploying new InteractionContract implementation...");
        address newImpl = deployCode("src/interaction/InteractionContract.sol:InteractionContract");
        console.log("   New implementation:", newImpl);
        console.log("");
        
        // 2. 升级代理
        console.log("2. Upgrading proxy...");
        (bool success, ) = INTERACTION_CONTRACT_PROXY.call(
            abi.encodeWithSignature("upgradeToAndCall(address,bytes)", newImpl, "")
        );
        require(success, "Upgrade failed");
        console.log("   Proxy upgraded successfully");
        console.log("");
        
        vm.stopBroadcast();
        
        console.log("=== Upgrade Complete ===");
        console.log("");
        console.log("Changes:");
        console.log("  - triggerDailyRedemption now checks requiredLCV > 0 before calling notifyDailyRewards");
        console.log("  - Prevents 'RD: zero amount' error when no reinvestment");
        console.log("");
        console.log("Next steps:");
        console.log("  1. Test bond creation: forge script script/test/CreateTestBondSimple.s.sol --broadcast");
    }
}
