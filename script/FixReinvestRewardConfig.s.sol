// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Script, console} from "forge-std/Script.sol";

interface IBondCore {
    function rewardsController() external view returns (address);
    function setRewardsController(address rc) external;
    function owner() external view returns (address);
}

interface IRewardDistributor {
    function referralReward() external view returns (address);
    function nodeReward() external view returns (address);
    function setReferralReward(address module) external;
    function setNodeReward(address module) external;
    function owner() external view returns (address);
}

/**
 * @title FixReinvestRewardConfig
 * @notice 修复复投动态奖励相关的配置问题
 * 
 * 问题：
 * 1. BondCore.rewardsController 指向了错误的地址
 * 2. RewardDistributor 中 referralReward 和 nodeReward 地址被交换了
 * 
 * 运行命令（dry-run）：
 * forge script script/FixReinvestRewardConfig.s.sol --rpc-url bsc_testnet -vvvv
 * 
 * 运行命令（实际执行）：
 * forge script script/FixReinvestRewardConfig.s.sol --rpc-url bsc_testnet --broadcast -vvvv
 */
contract FixReinvestRewardConfig is Script {
    // BSC Testnet 部署地址（来自 deployments.bsc_testnet.json）
    address constant BOND_CORE = 0x1A5Ae8b2BaEA753DDfA397e0DADd710a158D23b1;
    address constant REWARD_DISTRIBUTOR = 0x8cffe15d2bdD6a426d978a800d49a8217505C934;
    
    // 正确的地址
    address constant CORRECT_ONCHAIN_REWARDS_CONTROLLER = 0x16a7fE61Ee9C65a74393dBD977F1C5c4228158BB;
    address constant CORRECT_REFERRAL_REWARD = 0x329969e8E22D5D70d0245EcF3547118ec86E4902;
    address constant CORRECT_NODE_REWARD = 0x598039eaaa2929938B7bF02B21f0f64A19DC8f5A;

    function run() external {
        console.log("========== Fix Reinvest Reward Configuration ==========");
        console.log("");

        // 读取当前配置
        IBondCore bondCore = IBondCore(BOND_CORE);
        IRewardDistributor rd = IRewardDistributor(REWARD_DISTRIBUTOR);

        console.log("Current Configuration:");
        console.log("  BondCore.rewardsController:", bondCore.rewardsController());
        console.log("  RewardDistributor.referralReward:", rd.referralReward());
        console.log("  RewardDistributor.nodeReward:", rd.nodeReward());
        console.log("");

        console.log("Expected Configuration:");
        console.log("  BondCore.rewardsController:", CORRECT_ONCHAIN_REWARDS_CONTROLLER);
        console.log("  RewardDistributor.referralReward:", CORRECT_REFERRAL_REWARD);
        console.log("  RewardDistributor.nodeReward:", CORRECT_NODE_REWARD);
        console.log("");

        // 检查 owner
        console.log("Contract Owners:");
        console.log("  BondCore owner:", bondCore.owner());
        console.log("  RewardDistributor owner:", rd.owner());
        console.log("");

        // 开始修复
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        vm.startBroadcast(deployerPrivateKey);

        // 1. 修复 BondCore.rewardsController
        if (bondCore.rewardsController() != CORRECT_ONCHAIN_REWARDS_CONTROLLER) {
            console.log("Fixing BondCore.rewardsController...");
            bondCore.setRewardsController(CORRECT_ONCHAIN_REWARDS_CONTROLLER);
            console.log("  [DONE] BondCore.rewardsController set to:", CORRECT_ONCHAIN_REWARDS_CONTROLLER);
        } else {
            console.log("  [SKIP] BondCore.rewardsController already correct");
        }

        // 2. 修复 RewardDistributor.referralReward
        if (rd.referralReward() != CORRECT_REFERRAL_REWARD) {
            console.log("Fixing RewardDistributor.referralReward...");
            rd.setReferralReward(CORRECT_REFERRAL_REWARD);
            console.log("  [DONE] RewardDistributor.referralReward set to:", CORRECT_REFERRAL_REWARD);
        } else {
            console.log("  [SKIP] RewardDistributor.referralReward already correct");
        }

        // 3. 修复 RewardDistributor.nodeReward
        if (rd.nodeReward() != CORRECT_NODE_REWARD) {
            console.log("Fixing RewardDistributor.nodeReward...");
            rd.setNodeReward(CORRECT_NODE_REWARD);
            console.log("  [DONE] RewardDistributor.nodeReward set to:", CORRECT_NODE_REWARD);
        } else {
            console.log("  [SKIP] RewardDistributor.nodeReward already correct");
        }

        vm.stopBroadcast();

        console.log("");
        console.log("========== Fix Complete ==========");
        console.log("");
        console.log("Please run CheckReinvestRewardConfig.s.sol to verify the fix:");
        console.log("  forge script script/CheckReinvestRewardConfig.s.sol --rpc-url bsc_testnet -vvv");
    }
}
