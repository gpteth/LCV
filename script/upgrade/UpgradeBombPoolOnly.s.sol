// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import {BombPool} from "../../src/reward/BombPool.sol";

interface IUUPSUpgradeable {
    function upgradeToAndCall(address newImplementation, bytes memory data) external;
    function owner() external view returns (address);
}

/**
 * @title UpgradeBombPoolOnly
 * @notice 专门升级 BombPool 合约（由其 owner 执行）
 * 
 * BombPool owner: 0x64FCd6501812Eea4f161079Eb3F3De0C56C85E5E
 * 
 * 运行命令（由 BombPool owner 执行）：
 * forge script script/upgrade/UpgradeBombPoolOnly.s.sol --rpc-url https://bsc-testnet-rpc.publicnode.com --broadcast -vvv
 */
contract UpgradeBombPoolOnly is Script {
    // BSC Testnet 部署地址
    address constant BOMB_POOL = 0xb8C9C48b1aACc040c5Ee4c99C6B46E074203A4b4;
    address constant EXPECTED_OWNER = 0x64FCd6501812Eea4f161079Eb3F3De0C56C85E5E;

    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);
        
        console.log("========== Upgrade BombPool Only ==========");
        console.log("Deployer:", deployer);
        console.log("Expected Owner:", EXPECTED_OWNER);
        console.log("Chain ID:", block.chainid);
        console.log("BombPool:", BOMB_POOL);
        console.log("");

        // 验证权限
        IUUPSUpgradeable bombPool = IUUPSUpgradeable(BOMB_POOL);
        address actualOwner = bombPool.owner();
        console.log("Actual BombPool owner:", actualOwner);
        
        require(actualOwner == deployer, "You are not the owner of BombPool");

        vm.startBroadcast(deployerPrivateKey);

        // 1. 部署新的实现合约
        console.log("========== Deploying New Implementation ==========");
        BombPool newBombPool = new BombPool();
        console.log("New BombPool implementation:", address(newBombPool));

        // 2. 升级代理合约
        console.log("");
        console.log("========== Upgrading Proxy Contract ==========");
        bombPool.upgradeToAndCall(address(newBombPool), "");
        console.log("BombPool upgraded successfully");

        vm.stopBroadcast();

        // 3. 验证升级后的配置
        console.log("");
        console.log("========== Post-Upgrade Verification ==========");
        require(bombPool.owner() == deployer, "Owner verification failed");
        
        console.log("BombPool successfully upgraded:");
        console.log("- New implementation:", address(newBombPool));
        console.log("- Owner verified:", deployer);
        
        console.log("");
        console.log("========== Upgrade Complete ==========");
        console.log("BombPool has been upgraded with try/catch removed");
        console.log("The contract now uses direct error handling");
    }
}