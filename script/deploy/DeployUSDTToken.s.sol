// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import "forge-std/console.sol";
import "../../src/tokens/USDTToken.sol";

/**
 * @title DeployUSDTToken
 * @notice 部署 USDT 代币合约并给钱包 mint 代币
 * 
 * 使用方法：
 * forge script script/deploy/DeployUSDTToken.s.sol:DeployUSDTToken \
 *     --rpc-url bsc_testnet \
 *     --broadcast \
 *     --gas-price 2000000000 \
 *     --legacy \
 *     -vv
 * 
 * 环境变量：
 * - PRIVATE_KEY: 部署者私钥（十进制）
 * - MINT_AMOUNT: 给部署者 mint 的数量（可选，默认 1000000 * 1e18）
 */
contract DeployUSDTToken is Script {
    function run() external {
        uint256 pk = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(pk);
        uint256 mintAmount = vm.envOr("MINT_AMOUNT", uint256(1000000 * 1e18)); // 默认 100 万 USDT

        vm.startBroadcast(pk);

        console.log("=== Deploy USDT Token ===");
        console.log("Deployer:", deployer);
        console.log("Mint Amount:", mintAmount / 1e18);

        // 1. 部署 USDT 代币（UUPS 实现合约形态：new + initialize）
        USDTToken usdt = new USDTToken();
        usdt.initialize(deployer);
        console.log("USDT Token deployed:", address(usdt));
        console.log("Name:", usdt.name());
        console.log("Symbol:", usdt.symbol());
        console.log("Decimals:", usdt.decimals());

        // 2. 给部署者 mint 代币
        console.log("\nMinting USDT to deployer...");
        usdt.mint(deployer, mintAmount);
        console.log("Minted:", mintAmount / 1e18, "USDT");
        console.log("Deployer balance:", usdt.balanceOf(deployer) / 1e18, "USDT");

        vm.stopBroadcast();

        // 3. 保存地址
        string memory json = "usdt";
        vm.serializeAddress(json, "USDT_TOKEN", address(usdt));
        string memory finalJson = vm.serializeUint(json, "mintAmount", mintAmount);
        vm.writeJson(finalJson, "./deployments/usdt_token.json");
        console.log("\nSaved deployment file: ./deployments/usdt_token.json");
        console.log("\nUSDT Token Address:", address(usdt));
    }
}

