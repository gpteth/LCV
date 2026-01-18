// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import {RewardDistributor} from "../../src/reward/RewardDistributor.sol";

interface IUUPSUpgradeable {
    function upgradeToAndCall(address newImplementation, bytes memory data) external;
    function owner() external view returns (address);
}

interface IRewardDistributorView {
    function LCV() external view returns (address);
    function interactionContract() external view returns (address);
    function lpReceiver() external view returns (address);
    function dynamicTaxReceiver() external view returns (address);
    function referralReward() external view returns (address);
    function performanceReward() external view returns (address);
    function bombPool() external view returns (address);
    function nodeReward() external view returns (address);
    function smallAreaReward() external view returns (address);
}

/**
 * @title UpgradeRewardDistributorLatest
 * @notice 升级 RewardDistributor 合约到最新版本
 * 
 * 功能：
 * - 部署新的 RewardDistributor 实现合约
 * - 升级代理合约到新实现
 * - 验证升级后的配置
 * 
 * 运行命令：
 * forge script script/upgrade/UpgradeRewardDistributorLatest.s.sol --rpc-url https://bsc-testnet-rpc.publicnode.com --broadcast -vvv
 */
contract UpgradeRewardDistributorLatest is Script {
    // BSC Testnet 部署地址（从 deployments.bsc_testnet.json）
    address constant REWARD_DISTRIBUTOR_PROXY = 0x8cffe15d2bdD6a426d978a800d49a8217505C934;

    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);
        
        console.log("========== Upgrade RewardDistributor to Latest ==========");
        console.log("Deployer:", deployer);
        console.log("Chain ID:", block.chainid);
        console.log("RewardDistributor Proxy:", REWARD_DISTRIBUTOR_PROXY);
        console.log("");

        // 检查当前配置
        IRewardDistributorView currentRD = IRewardDistributorView(REWARD_DISTRIBUTOR_PROXY);
        IUUPSUpgradeable proxy = IUUPSUpgradeable(REWARD_DISTRIBUTOR_PROXY);
        
        console.log("Current Configuration:");
        console.log("  Owner:", proxy.owner());
        console.log("  LCV Token:", currentRD.LCV());
        console.log("  Interaction Contract:", currentRD.interactionContract());
        console.log("  LP Receiver:", currentRD.lpReceiver());
        console.log("  Dynamic Tax Receiver:", currentRD.dynamicTaxReceiver());
        console.log("  Referral Reward:", currentRD.referralReward());
        console.log("  Performance Reward:", currentRD.performanceReward());
        console.log("  Small Area Reward:", currentRD.smallAreaReward());
        console.log("  Node Reward:", currentRD.nodeReward());
        console.log("  Bomb Pool:", currentRD.bombPool());
        console.log("");

        vm.startBroadcast(deployerPrivateKey);

        // 1. 部署新的实现合约
        console.log("1. Deploying new RewardDistributor implementation...");
        RewardDistributor newImpl = new RewardDistributor();
        console.log("   New implementation deployed at:", address(newImpl));

        // 2. 升级代理合约
        console.log("2. Upgrading proxy to new implementation...");
        proxy.upgradeToAndCall(address(newImpl), "");
        console.log("   Proxy upgraded successfully");

        vm.stopBroadcast();

        // 3. 验证升级后的配置
        console.log("");
        console.log("========== Post-Upgrade Verification ==========");
        IRewardDistributorView upgradedRD = IRewardDistributorView(REWARD_DISTRIBUTOR_PROXY);
        
        console.log("Verified Configuration:");
        console.log("  Owner:", proxy.owner());
        console.log("  LCV Token:", upgradedRD.LCV());
        console.log("  Interaction Contract:", upgradedRD.interactionContract());
        console.log("  LP Receiver:", upgradedRD.lpReceiver());
        console.log("  Dynamic Tax Receiver:", upgradedRD.dynamicTaxReceiver());
        console.log("  Referral Reward:", upgradedRD.referralReward());
        console.log("  Performance Reward:", upgradedRD.performanceReward());
        console.log("  Small Area Reward:", upgradedRD.smallAreaReward());
        console.log("  Node Reward:", upgradedRD.nodeReward());
        console.log("  Bomb Pool:", upgradedRD.bombPool());

        // 验证关键配置未丢失
        require(upgradedRD.LCV() != address(0), "LCV token lost");
        require(upgradedRD.interactionContract() != address(0), "Interaction contract lost");
        require(proxy.owner() == deployer, "Owner changed unexpectedly");
        
        console.log("");
        console.log("========== Upgrade Complete ==========");
        console.log("RewardDistributor successfully upgraded to latest version");
        console.log("New implementation:", address(newImpl));
    }
}