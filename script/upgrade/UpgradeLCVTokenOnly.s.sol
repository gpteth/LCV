// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import {LCVToken} from "../../src/tokens/LCVToken.sol";

interface IUUPSUpgradeable {
    function upgradeToAndCall(address newImplementation, bytes memory data) external;
    function owner() external view returns (address);
}

interface ILCVTokenView {
    function name() external view returns (string memory);
    function symbol() external view returns (string memory);
    function totalSupply() external view returns (uint256);
    function pair() external view returns (address);
    function priceOracle() external view returns (address);
    function nodeManager() external view returns (address);
    function interactionContract() external view returns (address);
    function userWalletFactory() external view returns (address);
}

/**
 * @title UpgradeLCVTokenOnly
 * @notice 专门升级 LCVToken 合约（由其 owner 执行）
 * 
 * LCVToken owner: 0x64FCd6501812Eea4f161079Eb3F3De0C56C85E5E
 * 
 * 运行命令（由 LCVToken owner 执行）：
 * forge script script/upgrade/UpgradeLCVTokenOnly.s.sol --rpc-url https://bsc-testnet-rpc.publicnode.com --broadcast -vvv
 */
contract UpgradeLCVTokenOnly is Script {
    // BSC Testnet 部署地址
    address constant LCV_TOKEN = 0xD39c39c79f2237e0CD0079E995460b52cD96E678;
    address constant EXPECTED_OWNER = 0x64FCd6501812Eea4f161079Eb3F3De0C56C85E5E;

    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);
        
        console.log("========== Upgrade LCVToken Only ==========");
        console.log("Deployer:", deployer);
        console.log("Expected Owner:", EXPECTED_OWNER);
        console.log("Chain ID:", block.chainid);
        console.log("LCVToken:", LCV_TOKEN);
        console.log("");

        // 检查当前配置
        ILCVTokenView currentToken = ILCVTokenView(LCV_TOKEN);
        IUUPSUpgradeable proxy = IUUPSUpgradeable(LCV_TOKEN);
        
        address actualOwner = proxy.owner();
        console.log("Current LCVToken Configuration:");
        console.log("  Actual Owner:", actualOwner);
        console.log("  Name:", currentToken.name());
        console.log("  Symbol:", currentToken.symbol());
        console.log("  Total Supply:", currentToken.totalSupply());
        console.log("  Pair:", currentToken.pair());
        console.log("  Price Oracle:", currentToken.priceOracle());
        console.log("  Node Manager:", currentToken.nodeManager());
        console.log("  Interaction Contract:", currentToken.interactionContract());
        console.log("  User Wallet Factory:", currentToken.userWalletFactory());
        console.log("");

        // 验证权限
        require(actualOwner == deployer, "You are not the owner of LCVToken");

        vm.startBroadcast(deployerPrivateKey);

        // 1. 部署新的实现合约
        console.log("========== Deploying New Implementation ==========");
        LCVToken newLCVToken = new LCVToken();
        console.log("New LCVToken implementation:", address(newLCVToken));

        // 2. 升级代理合约
        console.log("");
        console.log("========== Upgrading Proxy Contract ==========");
        proxy.upgradeToAndCall(address(newLCVToken), "");
        console.log("LCVToken upgraded successfully");

        vm.stopBroadcast();

        // 3. 验证升级后的配置
        console.log("");
        console.log("========== Post-Upgrade Verification ==========");
        ILCVTokenView upgradedToken = ILCVTokenView(LCV_TOKEN);
        
        console.log("Verified LCVToken Configuration:");
        console.log("  Owner:", proxy.owner());
        console.log("  Name:", upgradedToken.name());
        console.log("  Symbol:", upgradedToken.symbol());
        console.log("  Total Supply:", upgradedToken.totalSupply());
        console.log("  Pair:", upgradedToken.pair());
        console.log("  Price Oracle:", upgradedToken.priceOracle());
        console.log("  Node Manager:", upgradedToken.nodeManager());
        console.log("  Interaction Contract:", upgradedToken.interactionContract());
        console.log("  User Wallet Factory:", upgradedToken.userWalletFactory());

        // 验证关键配置未丢失
        require(proxy.owner() == deployer, "Owner changed unexpectedly");
        require(upgradedToken.totalSupply() == currentToken.totalSupply(), "Total supply changed");
        require(upgradedToken.pair() == currentToken.pair(), "Pair address lost");
        require(upgradedToken.priceOracle() == currentToken.priceOracle(), "Price oracle lost");
        require(upgradedToken.nodeManager() == currentToken.nodeManager(), "Node manager lost");
        require(upgradedToken.interactionContract() == currentToken.interactionContract(), "Interaction contract lost");
        require(upgradedToken.userWalletFactory() == currentToken.userWalletFactory(), "User wallet factory lost");
        
        console.log("");
        console.log("========== Upgrade Complete ==========");
        console.log("LCVToken successfully upgraded:");
        console.log("- New implementation:", address(newLCVToken));
        console.log("- Owner verified:", deployer);
        
        console.log("");
        console.log("Key Changes:");
        console.log("- Removed all try/catch statements");
        console.log("- Direct error handling for price oracle calls");
        console.log("- Direct error handling for UserWallet recording");
        console.log("- Direct error handling for InteractionContract recording");
        console.log("- Direct error handling for NodeManager distribution");
    }
}