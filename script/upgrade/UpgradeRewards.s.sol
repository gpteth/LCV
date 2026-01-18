// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import "forge-std/console.sol";
import {ReferralReward} from "../../src/reward/ReferralReward.sol";
import {NodeReward} from "../../src/reward/NodeReward.sol";
import {PerformanceReward} from "../../src/reward/PerformanceReward.sol";
import {InteractionContract} from "../../src/interaction/InteractionContract.sol";

interface IUpgradeable {
    function upgradeToAndCall(address newImpl, bytes memory data) external;
}

/**
 * @title UpgradeRewards
 * @notice 升级奖励合约
 */
contract UpgradeRewards is Script {
    function run() external {
        uint256 pk = vm.envUint("PRIVATE_KEY");
        
        // 当前代理地址 (from deployments.bsc_testnet.json)
        address referralProxy = 0x329969e8E22D5D70d0245EcF3547118ec86E4902;
        address nodeProxy = 0x598039eaaa2929938B7bF02B21f0f64A19DC8f5A;
        address performanceProxy = 0x366aD1abA2Da90348cCdC68304C89321A508f600;
        address icProxy = 0x0Bc9765c243b2693DF0FE7b9803660af3E90472a;
        
        vm.startBroadcast(pk);
        
        console.log("=== Upgrade Reward Contracts ===");
        
        // 升级 ReferralReward
        ReferralReward referralImpl = new ReferralReward();
        console.log("ReferralReward new impl:", address(referralImpl));
        IUpgradeable(referralProxy).upgradeToAndCall(address(referralImpl), "");
        console.log("ReferralReward upgraded");
        
        // 升级 NodeReward
        NodeReward nodeImpl = new NodeReward();
        console.log("NodeReward new impl:", address(nodeImpl));
        IUpgradeable(nodeProxy).upgradeToAndCall(address(nodeImpl), "");
        console.log("NodeReward upgraded");
        
        // 升级 PerformanceReward
        PerformanceReward performanceImpl = new PerformanceReward();
        console.log("PerformanceReward new impl:", address(performanceImpl));
        IUpgradeable(performanceProxy).upgradeToAndCall(address(performanceImpl), "");
        console.log("PerformanceReward upgraded");
        
        // 升级 InteractionContract
        InteractionContract icImpl = new InteractionContract();
        console.log("InteractionContract new impl:", address(icImpl));
        IUpgradeable(icProxy).upgradeToAndCall(address(icImpl), "");
        console.log("InteractionContract upgraded");
        
        vm.stopBroadcast();
        
        console.log("=== Done ===");
    }
}

