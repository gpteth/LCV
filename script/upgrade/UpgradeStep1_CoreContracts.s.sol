// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import {BondCore} from "../../src/bond/BondCore.sol";
import {InteractionContract} from "../../src/interaction/InteractionContract.sol";
import {RewardDistributor} from "../../src/reward/RewardDistributor.sol";

interface IUUPSUpgradeable {
    function upgradeToAndCall(address newImplementation, bytes memory data) external;
    function owner() external view returns (address);
}

/**
 * @title UpgradeStep1_CoreContracts
 * @notice 第一步：升级核心合约（BondCore, InteractionContract, RewardDistributor）
 * 
 * 这些是最关键的合约，需要先升级并验证功能正常
 * 
 * 运行命令：
 * forge script script/upgrade/UpgradeStep1_CoreContracts.s.sol --rpc-url https://bsc-testnet-rpc.publicnode.com --broadcast -vvv
 */
contract UpgradeStep1_CoreContracts is Script {
    // BSC Testnet 部署地址
    address constant BOND_CORE = 0x1A5Ae8b2BaEA753DDfA397e0DADd710a158D23b1;
    address constant INTERACTION_CONTRACT = 0x0Bc9765c243b2693DF0FE7b9803660af3E90472a;
    address constant REWARD_DISTRIBUTOR = 0x8cffe15d2bdD6a426d978a800d49a8217505C934;

    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);
        
        console.log("========== Upgrade Step 1: Core Contracts ==========");
        console.log("Deployer:", deployer);
        console.log("Chain ID:", block.chainid);
        console.log("");

        // 验证权限
        _verifyOwnership(deployer);

        vm.startBroadcast(deployerPrivateKey);

        // 1. 部署新的实现合约
        console.log("========== Deploying New Implementations ==========");
        
        console.log("1. Deploying BondCore...");
        BondCore newBondCore = new BondCore();
        console.log("   New BondCore implementation:", address(newBondCore));

        console.log("2. Deploying InteractionContract...");
        InteractionContract newInteractionContract = new InteractionContract();
        console.log("   New InteractionContract implementation:", address(newInteractionContract));

        console.log("3. Deploying RewardDistributor...");
        RewardDistributor newRewardDistributor = new RewardDistributor();
        console.log("   New RewardDistributor implementation:", address(newRewardDistributor));

        console.log("");
        console.log("========== Upgrading Proxy Contracts ==========");
        
        // 2. 升级 BondCore
        console.log("Upgrading BondCore...");
        IUUPSUpgradeable(BOND_CORE).upgradeToAndCall(address(newBondCore), "");
        console.log("   BondCore upgraded successfully");

        // 3. 升级 InteractionContract
        console.log("Upgrading InteractionContract...");
        IUUPSUpgradeable(INTERACTION_CONTRACT).upgradeToAndCall(address(newInteractionContract), "");
        console.log("   InteractionContract upgraded successfully");

        // 4. 升级 RewardDistributor
        console.log("Upgrading RewardDistributor...");
        IUUPSUpgradeable(REWARD_DISTRIBUTOR).upgradeToAndCall(address(newRewardDistributor), "");
        console.log("   RewardDistributor upgraded successfully");

        vm.stopBroadcast();

        console.log("");
        console.log("========== Post-Upgrade Verification ==========");
        
        // 验证升级后的配置
        require(IUUPSUpgradeable(BOND_CORE).owner() == deployer, "BondCore owner verification failed");
        require(IUUPSUpgradeable(INTERACTION_CONTRACT).owner() == deployer, "InteractionContract owner verification failed");
        require(IUUPSUpgradeable(REWARD_DISTRIBUTOR).owner() == deployer, "RewardDistributor owner verification failed");
        
        console.log("All core contracts upgraded successfully:");
        console.log("- BondCore:", address(newBondCore));
        console.log("- InteractionContract:", address(newInteractionContract));
        console.log("- RewardDistributor:", address(newRewardDistributor));
        
        console.log("");
        console.log("========== Next Steps ==========");
        console.log("1. Test core functionality (create bond, reinvest, claim)");
        console.log("2. Verify reward system triggers properly");
        console.log("3. Run Step 2 to upgrade reward modules");
        console.log("");
        console.log("========== Step 1 Complete ==========");
    }

    function _verifyOwnership(address deployer) internal view {
        console.log("Verifying contract ownership...");
        
        require(IUUPSUpgradeable(BOND_CORE).owner() == deployer, "Not owner of BondCore");
        require(IUUPSUpgradeable(INTERACTION_CONTRACT).owner() == deployer, "Not owner of InteractionContract");
        require(IUUPSUpgradeable(REWARD_DISTRIBUTOR).owner() == deployer, "Not owner of RewardDistributor");
        
        console.log("All ownership verifications passed");
        console.log("");
    }
}