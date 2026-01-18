// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import "../../src/core/PriceOracle.sol";

/**
 * @title DeployOracle
 * @notice 部署 PriceOracle - 必须在创建池子后执行
 * 
 * 前提：
 * 1. 已部署 EPHToken 和 LCVToken
 * 2. 已创建 EPH-USDT v3 池
 * 3. 已创建 LCV-EPH v2 池
 * 
 * 使用方法：
 * forge script script/deploy/02_DeployOracle.s.sol:DeployOracle \
 *     --rpc-url bsc_testnet \
 *     --broadcast \
 *     --verify
 */
contract DeployOracle is Script {
    function run() external {
        // 从环境变量读取配置
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address ephToken = vm.envAddress("EPH_TOKEN");
        address usdtToken = vm.envAddress("USDT_TOKEN");
        address lcvToken = vm.envAddress("LCV_TOKEN");
        address ephUsdtPool = vm.envAddress("EPH_USDT_POOL");
        address lcvEphPair = vm.envAddress("LCV_EPH_PAIR");
        
        vm.startBroadcast(deployerPrivateKey);
        
        console.log("===================================");
        console.log("Deploy PriceOracle");
        console.log("===================================");
        
        // 部署 PriceOracle
        console.log("\nConfig:");
        console.log("EPH Token:", ephToken);
        console.log("USDT Token:", usdtToken);
        console.log("LCV Token:", lcvToken);
        console.log("EPH-USDT Pool (v3):", ephUsdtPool);
        console.log("LCV-EPH Pair (v2):", lcvEphPair);
        
        PriceOracle oracle = new PriceOracle(
            ephToken,
            usdtToken,
            lcvToken,
            ephUsdtPool,
            lcvEphPair
        );
        
        console.log("\nPriceOracle deployed:", address(oracle));
        
        // 测试价格查询
        console.log("\n===================================");
        console.log("Price read smoke test");
        console.log("===================================");
        
        try oracle.getEPHPriceUSDT() returns (uint256 price) {
            console.log("EPH price:", price, "USDT per EPH (1e18)");
        } catch {
            console.log("Warning: failed to read EPH price (pool may have no liquidity)");
        }
        
        try oracle.getLCVPriceEPH() returns (uint256 price) {
            console.log("LCV price:", price, "EPH per LCV (1e18)");
        } catch {
            console.log("Warning: failed to read LCV price (pair may have no liquidity)");
        }
        
        vm.stopBroadcast();
        
        // 保存地址
        _saveDeployment(address(oracle));
    }
    
    function _saveDeployment(address oracle) internal {
        string memory json = "deployment";
        string memory finalJson = vm.serializeAddress(json, "PriceOracle", oracle);
        
        vm.writeJson(finalJson, "./deployments/oracle.json");
        console.log("\nSaved deployment file: ./deployments/oracle.json");
    }
}

