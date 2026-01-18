// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import "../src/reward/ReferralReward.sol";
import "../src/reward/PerformanceReward.sol";
import "../src/reward/BombPool.sol";

interface IUUPS {
    function upgradeToAndCall(address newImplementation, bytes memory data) external;
}

contract UpgradeRewardModules is Script {
    function run() external {
        address rrProxy = 0x329969e8E22D5D70d0245EcF3547118ec86E4902;
        address prProxy = 0x366aD1abA2Da90348cCdC68304C89321A508f600;
        address bpProxy = 0xb8C9C48b1aACc040c5Ee4c99C6B46E074203A4b4;
        address newRD = 0x7F969fE33F96f334b46571529167C15516de4bb5;

        vm.startBroadcast();

        // Deploy new implementations
        ReferralReward rrImpl = new ReferralReward();
        console.log("ReferralReward impl:", address(rrImpl));

        PerformanceReward prImpl = new PerformanceReward();
        console.log("PerformanceReward impl:", address(prImpl));

        BombPool bpImpl = new BombPool();
        console.log("BombPool impl:", address(bpImpl));

        // Upgrade proxies
        IUUPS(rrProxy).upgradeToAndCall(address(rrImpl), "");
        console.log("ReferralReward upgraded");

        IUUPS(prProxy).upgradeToAndCall(address(prImpl), "");
        console.log("PerformanceReward upgraded");

        IUUPS(bpProxy).upgradeToAndCall(address(bpImpl), "");
        console.log("BombPool upgraded");

        // Set new reward distributor
        ReferralReward(rrProxy).setRewardDistributor(newRD);
        console.log("ReferralReward.rewardDistributor set");

        PerformanceReward(prProxy).setRewardDistributor(newRD);
        console.log("PerformanceReward.rewardDistributor set");

        BombPool(bpProxy).setRewardDistributor(newRD);
        console.log("BombPool.rewardDistributor set");

        vm.stopBroadcast();

        console.log("All modules upgraded and configured!");
    }
}

