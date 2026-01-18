// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Script, console} from "forge-std/Script.sol";
import {RewardDistributor} from "../../src/reward/RewardDistributor.sol";

interface IRewardDistributorAdmin {
    function upgradeToAndCall(address newImplementation, bytes memory data) external;
    function setReferralReward(address module) external;
    function setNodeReward(address module) external;
    function referralReward() external view returns (address);
    function nodeReward() external view returns (address);
    function owner() external view returns (address);
}

/**
 * @title UpgradeRewardDistributor
 * @notice 升级 RewardDistributor 合约并修复配置
 * 
 * 发现的问题：
 * - RewardDistributor.referralReward 指向 0x598039eaaa2929938B7bF02B21f0f64A19DC8f5A (实际是 NodeReward)
 * - RewardDistributor.nodeReward 指向 0x329969e8E22D5D70d0245EcF3547118ec86E4902 (实际是 ReferralReward)
 * - 两个地址搞反了！
 * 
 * 运行命令：
 * forge script script/upgrade/UpgradeRewardDistributor.s.sol --rpc-url https://bsc-testnet-rpc.publicnode.com --broadcast -vvv
 */
contract UpgradeRewardDistributor is Script {
    // BSC Testnet 部署地址
    address constant REWARD_DISTRIBUTOR = 0x8cffe15d2bdD6a426d978a800d49a8217505C934;
    
    // 正确的地址（根据 deployments.bsc_testnet.json）
    address constant REFERRAL_REWARD = 0x329969e8E22D5D70d0245EcF3547118ec86E4902;
    address constant NODE_REWARD = 0x598039eaaa2929938B7bF02B21f0f64A19DC8f5A;

    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);
        
        console.log("========== Upgrade RewardDistributor ==========");
        console.log("Deployer:", deployer);
        console.log("");

        IRewardDistributorAdmin rd = IRewardDistributorAdmin(REWARD_DISTRIBUTOR);
        
        // 检查当前配置
        console.log("Current Configuration:");
        console.log("  referralReward:", rd.referralReward());
        console.log("  nodeReward:", rd.nodeReward());
        console.log("  owner:", rd.owner());
        console.log("");

        console.log("Expected Configuration:");
        console.log("  referralReward:", REFERRAL_REWARD);
        console.log("  nodeReward:", NODE_REWARD);
        console.log("");

        vm.startBroadcast(deployerPrivateKey);

        // 1. 部署新的实现合约
        console.log("1. Deploying new RewardDistributor implementation...");
        RewardDistributor newImpl = new RewardDistributor();
        console.log("   New implementation:", address(newImpl));

        // 2. 升级代理合约
        console.log("2. Upgrading proxy to new implementation...");
        rd.upgradeToAndCall(address(newImpl), "");
        console.log("   Upgrade complete");

        // 3. 修复配置 - 设置正确的 referralReward
        console.log("3. Setting correct referralReward...");
        rd.setReferralReward(REFERRAL_REWARD);
        console.log("   referralReward set to:", REFERRAL_REWARD);

        // 4. 修复配置 - 设置正确的 nodeReward
        console.log("4. Setting correct nodeReward...");
        rd.setNodeReward(NODE_REWARD);
        console.log("   nodeReward set to:", NODE_REWARD);

        vm.stopBroadcast();

        // 验证配置
        console.log("");
        console.log("========== Verification ==========");
        console.log("  referralReward:", rd.referralReward());
        console.log("  nodeReward:", rd.nodeReward());
        
        require(rd.referralReward() == REFERRAL_REWARD, "referralReward not set correctly");
        require(rd.nodeReward() == NODE_REWARD, "nodeReward not set correctly");
        
        console.log("");
        console.log("========== Upgrade Complete ==========");
    }
}
