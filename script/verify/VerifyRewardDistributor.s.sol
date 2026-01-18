// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";

/**
 * @title VerifyRewardDistributor
 * @notice 在 BSC Testnet 上验证 RewardDistributor 合约源代码
 * 
 * 使用方法：
 * 1. 先运行升级脚本部署新实现
 * 2. 然后运行此脚本验证源代码
 * 
 * 运行命令：
 * forge verify-contract <IMPLEMENTATION_ADDRESS> src/reward/RewardDistributor.sol:RewardDistributor --chain-id 97 --etherscan-api-key <API_KEY>
 */
contract VerifyRewardDistributor is Script {
    function run() external view {
        console.log("========== RewardDistributor Verification Guide ==========");
        console.log("");
        console.log("To verify the RewardDistributor implementation contract:");
        console.log("");
        console.log("1. Get the implementation address from the upgrade transaction");
        console.log("2. Run the following command:");
        console.log("");
        console.log("forge verify-contract <IMPLEMENTATION_ADDRESS> \\");
        console.log("  src/reward/RewardDistributor.sol:RewardDistributor \\");
        console.log("  --chain-id 97 \\");
        console.log("  --etherscan-api-key <YOUR_BSCSCAN_API_KEY>");
        console.log("");
        console.log("Example:");
        console.log("forge verify-contract 0x1234567890123456789012345678901234567890 \\");
        console.log("  src/reward/RewardDistributor.sol:RewardDistributor \\");
        console.log("  --chain-id 97 \\");
        console.log("  --etherscan-api-key ABC123");
        console.log("");
        console.log("Note: You need to get a free API key from https://bscscan.com/apis");
        console.log("");
        console.log("Proxy contract (no need to verify, already verified):");
        console.log("0x8cffe15d2bdD6a426d978a800d49a8217505C934");
    }
}