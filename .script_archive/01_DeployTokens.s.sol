// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import "../../src/tokens/EPHToken.sol";
import "../../src/tokens/LCVToken.sol";

/**
 * @title DeployTokens
 * @notice Milestone 1 部署脚本 - 部署基础代币和核心合约
 * 
 * 使用方法：
 * forge script script/deploy/01_DeployTokens.s.sol:DeployTokens \
 *     --rpc-url bsc_testnet \
 *     --broadcast \
 *     --verify
 */
contract DeployTokens is Script {
    function run() external {
        // 从环境变量读取配置
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        // ✅ 国库使用固定地址（EOA/多签），不再部署 Treasury 合约
        address treasuryAddress = vm.envAddress("TREASURY_ADDRESS");
        address liquidityReceiver = vm.envAddress("LIQUIDITY_RECEIVER");
        address tempInteraction = vm.envAddress("INTERACTION_CONTRACT");
        
        vm.startBroadcast(deployerPrivateKey);
        
        console.log("===================================");
        console.log("Milestone 1: Deploy base tokens");
        console.log("===================================");
        
        // 1. 部署 EPHToken（10亿供应）
        console.log("\n1. Deploy EPHToken...");
        EPHToken eph = new EPHToken();
        // owner 使用 deployer（升级权限）；management 使用 liquidityReceiver（接收10亿初始供应）
        eph.initialize(msg.sender, liquidityReceiver);
        console.log("EPHToken deployed:", address(eph));
        console.log("Total supply:", eph.TOTAL_SUPPLY() / 1e18, "EPH");
        console.log("Initial recipient (management):", liquidityReceiver);
        
        // 2. 部署 LCVToken（2100万供应，UUPS：new + initialize）
        console.log("\n2. Deploy LCVToken...");
        LCVToken lcv = new LCVToken();
        lcv.initialize(msg.sender, liquidityReceiver);
        // 可选：如果此时已有 InteractionContract 地址，则设置它（并加入免税白名单）
        if (tempInteraction != address(0)) {
            lcv.setInteractionContract(tempInteraction);
        }
        console.log("LCVToken deployed:", address(lcv));
        console.log("Total supply:", lcv.TOTAL_SUPPLY() / 1e18, "LCV");
        console.log("Liquidity allocation:", lcv.INITIAL_LIQUIDITY() / 1e18, "LCV");
        console.log("Interaction allocation:", lcv.INITIAL_INTERACTION() / 1e18, "LCV");
        console.log("Treasury address (EOA/multisig):", treasuryAddress);
        
        console.log("\n===================================");
        console.log("Next steps");
        console.log("===================================");
        console.log("1. Create EPH-USDT v3 pool (manual on Pancake UI)");
        console.log("2. Create LCV-EPH v2 pair (manual on Pancake UI)");
        console.log("3. Record pool addresses for deploying PriceOracle");
        console.log("4. Run: forge script script/deploy/02_DeployOracle.s.sol");
        
        vm.stopBroadcast();
        
        // 保存地址到文件
        _saveDeployment(address(eph), address(lcv), treasuryAddress);
    }
    
    function _saveDeployment(
        address eph,
        address lcv,
        address treasuryAddress
    ) internal {
        string memory json = "deployment";
        vm.serializeAddress(json, "EPHToken", eph);
        vm.serializeAddress(json, "LCVToken", lcv);
        string memory finalJson = vm.serializeAddress(json, "TreasuryAddress", treasuryAddress);
        
        vm.writeJson(finalJson, "./deployments/milestone1.json");
        console.log("\nSaved deployment file: ./deployments/milestone1.json");
    }
}

