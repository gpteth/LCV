// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import {RewardDistributor} from "../../src/reward/RewardDistributor.sol";

interface IUUPSUpgradeable {
    function upgradeToAndCall(address newImplementation, bytes memory data) external;
}

/**
 * @title UpgradeRewardDistributorSAR
 * @notice 升级 RewardDistributor 以支持 SmallAreaReward
 */
contract UpgradeRewardDistributorSAR is Script {
    address constant REWARD_DISTRIBUTOR_PROXY = 0x8cffe15d2bdD6a426d978a800d49a8217505C934;
    address constant SMALL_AREA_REWARD = 0x494e0B721711648210b036c63C0D485a66cfE018;

    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);
        
        console.log("Deployer:", deployer);
        console.log("Chain ID:", block.chainid);
        
        vm.startBroadcast(deployerPrivateKey);
        
        // 1. 部署新的实现合约
        RewardDistributor newImpl = new RewardDistributor();
        console.log("New RewardDistributor Implementation:", address(newImpl));
        
        // 2. 升级代理合约
        IUUPSUpgradeable proxy = IUUPSUpgradeable(REWARD_DISTRIBUTOR_PROXY);
        proxy.upgradeToAndCall(address(newImpl), "");
        console.log("RewardDistributor upgraded");
        
        // 3. 设置 SmallAreaReward
        RewardDistributor rd = RewardDistributor(REWARD_DISTRIBUTOR_PROXY);
        rd.setSmallAreaReward(SMALL_AREA_REWARD);
        console.log("SmallAreaReward set to:", SMALL_AREA_REWARD);
        
        vm.stopBroadcast();
        
        // 验证配置
        address newSAR = rd.smallAreaReward();
        console.log("Verified SmallAreaReward:", newSAR);
        
        console.log("");
        console.log("=== Upgrade Complete ===");
    }
}
