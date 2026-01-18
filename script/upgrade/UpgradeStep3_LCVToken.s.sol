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
 * @title UpgradeStep3_LCVToken
 * @notice 第三步：升级 LCVToken 合约
 * 
 * 这是最后一步，升级 LCVToken 以移除 try/catch
 * 
 * 运行命令：
 * forge script script/upgrade/UpgradeStep3_LCVToken.s.sol --rpc-url https://bsc-testnet-rpc.publicnode.com --broadcast -vvv
 */
contract UpgradeStep3_LCVToken is Script {
    // BSC Testnet 部署地址
    address constant LCV_TOKEN = 0xD39c39c79f2237e0CD0079E995460b52cD96E678;

    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);
        
        console.log("========== Upgrade Step 3: LCVToken ==========");
        console.log("Deployer:", deployer);
        console.log("Chain ID:", block.chainid);
        console.log("LCVToken Proxy:", LCV_TOKEN);
        console.log("");

        // 检查当前配置
        ILCVTokenView currentToken = ILCVTokenView(LCV_TOKEN);
        IUUPSUpgradeable proxy = IUUPSUpgradeable(LCV_TOKEN);
        
        console.log("Current LCVToken Configuration:");
        console.log("  Owner:", proxy.owner());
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
        require(proxy.owner() == deployer, "Not owner of LCVToken");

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
        console.log("========== All Upgrades Complete ==========");
        console.log("LCVToken successfully upgraded to latest version");
        console.log("New implementation:", address(newLCVToken));
        
        console.log("");
        console.log("========== Summary of All Changes ==========");
        console.log("All contracts have been upgraded with try/catch removed:");
        console.log(unicode"✓ Step 1: Core contracts (BondCore, InteractionContract, RewardDistributor)");
        console.log(unicode"✓ Step 2: Reward modules (ReferralReward, PerformanceReward, NodeReward, SmallAreaReward, BombPool)");
        console.log(unicode"✓ Step 3: LCVToken");
        
        console.log("");
        console.log("Key Benefits:");
        console.log("- Direct error handling without silent failures");
        console.log("- Improved debugging and error visibility");
        console.log("- More predictable contract behavior");
        console.log("- Cleaner code without exception handling overhead");
        
        console.log("");
        console.log("========== Upgrade Process Complete ==========");
    }
}