// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Script.sol";
import "forge-std/console.sol";
import "../../src/tokens/EPHToken.sol";
import "../../src/tokens/LCVToken.sol";
import "../../src/core/Treasury.sol";

/**
 * @title DeployMilestone1Test
 * @notice 测试部署脚本 - 简化版，用于 Milestone 1 测试
 * 
 * 使用方法：
 * 
 * # 方式1：直接指定参数运行
 * forge script script/deploy/DeployMilestone1Test.s.sol:DeployMilestone1Test \
 *     --rpc-url https://data-seed-prebsc-1-s1.binance.org:8545/ \
 *     --private-key ffd5be07ab254f5a0b33360a24004a06d4bc32252d0e0dcbddd75bfefdcfb142 \
 *     --broadcast \
 *     -vvvv
 * 
 * # 方式2：使用 --verify 验证合约（需要 API Key）
 * forge script script/deploy/DeployMilestone1Test.s.sol:DeployMilestone1Test \
 *     --rpc-url https://data-seed-prebsc-1-s1.binance.org:8545/ \
 *     --private-key ffd5be07ab254f5a0b33360a24004a06d4bc32252d0e0dcbddd75bfefdcfb142 \
 *     --broadcast \
 *     --verify \
 *     --etherscan-api-key 4AZ18W5XBYFKM1HK19ZT5X5WWWKDRS626E \
 *     -vvvv
 */
contract DeployMilestone1Test is Script {
    // 测试环境配置（直接写入脚本，避免环境变量问题）
    address constant DEPLOYER = 0x64FCd6501812Eea4f161079Eb3F3De0C56C85E5E;
    
    function run() external {
        // 使用私钥广播
        uint256 deployerPrivateKey =  xxx;
        
        console.log("===================================");
        console.log("Milestone 1 Test Deployment");
        console.log("===================================");
        console.log("Deployer:", DEPLOYER);
        console.log("Network: BSC Testnet");
        console.log("");
        
        // Check balance
        uint256 balance = DEPLOYER.balance;
        console.log("Balance:", balance / 1e18, "BNB");
        require(balance > 0.1 ether, "Insufficient balance");
        
        vm.startBroadcast(deployerPrivateKey);
        
        // ===================================
        // 1. Deploy EPHToken
        // ===================================
        console.log("\n[1/3] Deploying EPHToken...");
        EPHToken eph = new EPHToken();
        eph.initialize(DEPLOYER, DEPLOYER);
        console.log("  EPHToken:", address(eph));
        console.log("  Total Supply:", eph.TOTAL_SUPPLY() / 1e18, "EPH");
        console.log("  Deployer Balance:", eph.balanceOf(DEPLOYER) / 1e18, "EPH");
        
        // ===================================
        // 2. Deploy Treasury
        // ===================================
        console.log("\n[2/3] Deploying Treasury...");
        Treasury treasury = new Treasury();
        treasury.initialize(DEPLOYER);
        console.log("  Treasury:", address(treasury));
        console.log("  Owner:", treasury.owner());
        
        // ===================================
        // 3. Deploy LCVToken
        // ===================================
        console.log("\n[3/3] Deploying LCVToken...");
        // Temporary use deployer address as interaction contract
        LCVToken lcv = new LCVToken();
        lcv.initialize(DEPLOYER, DEPLOYER);
        lcv.setInteractionContract(DEPLOYER);
        console.log("  LCVToken:", address(lcv));
        console.log("  Total Supply:", lcv.TOTAL_SUPPLY() / 1e18, "LCV");
        console.log("  Deployer Balance:", lcv.balanceOf(DEPLOYER) / 1e18, "LCV");
        
        vm.stopBroadcast();
        
        // ===================================
        // Deployment Summary
        // ===================================
        console.log("\n===================================");
        console.log("Deployment Successful!");
        console.log("===================================");
        console.log("");
        console.log("Contract Addresses:");
        console.log("  EPHToken:", address(eph));
        console.log("  LCVToken:", address(lcv));
        console.log("  Treasury:", address(treasury));
        console.log("");
        console.log("Token Balances:");
        console.log("  EPH:", eph.balanceOf(DEPLOYER) / 1e18, "EPH");
        console.log("  LCV:", lcv.balanceOf(DEPLOYER) / 1e18, "LCV");
        console.log("");
        console.log("Next Steps:");
        console.log("1. View contracts on BscScan Testnet:");
        console.log("   https://testnet.bscscan.com/address/", address(eph));
        console.log("   https://testnet.bscscan.com/address/", address(lcv));
        console.log("   https://testnet.bscscan.com/address/", address(treasury));
        console.log("");
        console.log("2. Test token transfer:");
        console.log("   cast send", address(eph), '"transfer(address,uint256)" <address> 1000000000000000000 --private-key <your-key> --rpc-url https://data-seed-prebsc-1-s1.binance.org:8545/');
        console.log("");
        console.log("3. Create Pancake pools (manual):");
        console.log("   - EPH-USDT v3 pool");
        console.log("   - LCV-EPH v2 pool");
        console.log("");
        
        // Save deployment info
        _saveDeployment(address(eph), address(lcv), address(treasury));
    }
    
    function _saveDeployment(
        address eph,
        address lcv,
        address treasury
    ) internal {
        string memory json = "deployment";
        vm.serializeAddress(json, "deployer", DEPLOYER);
        vm.serializeAddress(json, "EPHToken", eph);
        vm.serializeAddress(json, "LCVToken", lcv);
        vm.serializeAddress(json, "Treasury", treasury);
        vm.serializeUint(json, "chainId", block.chainid);
        string memory finalJson = vm.serializeUint(json, "timestamp", block.timestamp);
        
        string memory filename = string.concat(
            "./deployments/milestone1_test_",
            vm.toString(block.timestamp),
            ".json"
        );
        
        vm.writeJson(finalJson, filename);
        console.log("Deployment info saved to:", filename);
    }
}

