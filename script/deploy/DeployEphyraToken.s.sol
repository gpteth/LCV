// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Script.sol";
import "../../src/tokens/EphyraToken.sol";

/**
 * @title DeployEphyraToken
 * @notice 部署客户的 EphyraToken (EPH) 合约到测试网
 * 
 * 使用方法:
 *   source setup_env.sh
 *   forge script script/deploy/DeployEphyraToken.s.sol:DeployEphyraToken \
 *     --rpc-url $RPC_URL \
 *     --broadcast \
 *     --legacy
 */
contract DeployEphyraToken is Script {
    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        
        vm.startBroadcast(deployerPrivateKey);
        
        // 部署 EphyraToken，与客户公网合约完全一致
        EphyraToken eph = new EphyraToken("Ephyra", "EPH");
        
        vm.stopBroadcast();
        
        console.log("=== EphyraToken Deployed ===");
        console.log("Address:", address(eph));
        console.log("Name:", eph.name());
        console.log("Symbol:", eph.symbol());
        console.log("Total Supply:", eph.totalSupply() / 1e18, "EPH");
        console.log("");
        console.log("Please update deployments.bsc_testnet.json:");
        console.log('  "EPH_TOKEN": "%s"', address(eph));
    }
}

