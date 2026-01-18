// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import {ReferralReward} from "../../src/reward/ReferralReward.sol";
import {PerformanceReward} from "../../src/reward/PerformanceReward.sol";
import {NodeReward} from "../../src/reward/NodeReward.sol";
import {SmallAreaReward} from "../../src/reward/SmallAreaReward.sol";
import {BombPool} from "../../src/reward/BombPool.sol";

interface IUUPSUpgradeable {
    function upgradeToAndCall(address newImplementation, bytes memory data) external;
    function owner() external view returns (address);
}

/**
 * @title UpgradeStep2_RewardModules_Fixed
 * @notice 第二步：升级奖励模块合约（包含 BombPool）
 * 
 * 在核心合约升级并验证正常后，升级所有奖励模块
 * 
 * 运行命令：
 * forge script script/upgrade/UpgradeStep2_RewardModules_Fixed.s.sol --rpc-url https://bsc-testnet-rpc.publicnode.com --broadcast -vvv
 */
contract UpgradeStep2_RewardModules_Fixed is Script {
    // BSC Testnet 部署地址
    address constant REFERRAL_REWARD = 0x329969e8E22D5D70d0245EcF3547118ec86E4902;
    address constant PERFORMANCE_REWARD = 0x366aD1abA2Da90348cCdC68304C89321A508f600;
    address constant NODE_REWARD = 0x598039eaaa2929938B7bF02B21f0f64A19DC8f5A;
    address constant SMALL_AREA_REWARD = 0x494e0B721711648210b036c63C0D485a66cfE018;
    address constant BOMB_POOL = 0xb8C9C48b1aACc040c5Ee4c99C6B46E074203A4b4;

    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);
        
        console.log("========== Upgrade Step 2: Reward Modules (Fixed) ==========");
        console.log("Deployer:", deployer);
        console.log("Chain ID:", block.chainid);
        console.log("");

        // 验证权限
        _verifyOwnership(deployer);

        vm.startBroadcast(deployerPrivateKey);

        // 1. 部署新的实现合约
        console.log("========== Deploying New Implementations ==========");
        
        console.log("1. Deploying ReferralReward...");
        ReferralReward newReferralReward = new ReferralReward();
        console.log("   New ReferralReward implementation:", address(newReferralReward));

        console.log("2. Deploying PerformanceReward...");
        PerformanceReward newPerformanceReward = new PerformanceReward();
        console.log("   New PerformanceReward implementation:", address(newPerformanceReward));

        console.log("3. Deploying NodeReward...");
        NodeReward newNodeReward = new NodeReward();
        console.log("   New NodeReward implementation:", address(newNodeReward));

        console.log("4. Deploying SmallAreaReward...");
        SmallAreaReward newSmallAreaReward = new SmallAreaReward();
        console.log("   New SmallAreaReward implementation:", address(newSmallAreaReward));

        console.log("5. Deploying BombPool...");
        BombPool newBombPool = new BombPool();
        console.log("   New BombPool implementation:", address(newBombPool));

        console.log("");
        console.log("========== Upgrading Proxy Contracts ==========");
        
        // 2. 升级所有奖励模块
        console.log("Upgrading ReferralReward...");
        IUUPSUpgradeable(REFERRAL_REWARD).upgradeToAndCall(address(newReferralReward), "");
        console.log("   ReferralReward upgraded successfully");

        console.log("Upgrading PerformanceReward...");
        IUUPSUpgradeable(PERFORMANCE_REWARD).upgradeToAndCall(address(newPerformanceReward), "");
        console.log("   PerformanceReward upgraded successfully");

        console.log("Upgrading NodeReward...");
        IUUPSUpgradeable(NODE_REWARD).upgradeToAndCall(address(newNodeReward), "");
        console.log("   NodeReward upgraded successfully");

        console.log("Upgrading SmallAreaReward...");
        IUUPSUpgradeable(SMALL_AREA_REWARD).upgradeToAndCall(address(newSmallAreaReward), "");
        console.log("   SmallAreaReward upgraded successfully");

        console.log("Upgrading BombPool...");
        IUUPSUpgradeable(BOMB_POOL).upgradeToAndCall(address(newBombPool), "");
        console.log("   BombPool upgraded successfully");

        vm.stopBroadcast();

        console.log("");
        console.log("========== Post-Upgrade Verification ==========");
        
        // 验证升级后的配置
        require(IUUPSUpgradeable(REFERRAL_REWARD).owner() == deployer, "ReferralReward owner verification failed");
        require(IUUPSUpgradeable(PERFORMANCE_REWARD).owner() == deployer, "PerformanceReward owner verification failed");
        require(IUUPSUpgradeable(NODE_REWARD).owner() == deployer, "NodeReward owner verification failed");
        require(IUUPSUpgradeable(SMALL_AREA_REWARD).owner() == deployer, "SmallAreaReward owner verification failed");
        require(IUUPSUpgradeable(BOMB_POOL).owner() == deployer, "BombPool owner verification failed");
        
        console.log("All reward modules upgraded successfully:");
        console.log("- ReferralReward:", address(newReferralReward));
        console.log("- PerformanceReward:", address(newPerformanceReward));
        console.log("- NodeReward:", address(newNodeReward));
        console.log("- SmallAreaReward:", address(newSmallAreaReward));
        console.log("- BombPool:", address(newBombPool));
        
        console.log("");
        console.log("========== Next Steps ==========");
        console.log("1. Test reward distribution functionality");
        console.log("2. Verify batch release operations work properly");
        console.log("3. Note: LCVToken has different owner and needs separate upgrade");
        console.log("   LCVToken owner: 0x64FCd6501812Eea4f161079Eb3F3De0C56C85E5E");
        console.log("");
        console.log("========== Step 2 Complete ==========");
    }

    function _verifyOwnership(address deployer) internal view {
        console.log("Verifying contract ownership...");
        
        require(IUUPSUpgradeable(REFERRAL_REWARD).owner() == deployer, "Not owner of ReferralReward");
        require(IUUPSUpgradeable(PERFORMANCE_REWARD).owner() == deployer, "Not owner of PerformanceReward");
        require(IUUPSUpgradeable(NODE_REWARD).owner() == deployer, "Not owner of NodeReward");
        require(IUUPSUpgradeable(SMALL_AREA_REWARD).owner() == deployer, "Not owner of SmallAreaReward");
        require(IUUPSUpgradeable(BOMB_POOL).owner() == deployer, "Not owner of BombPool");
        
        console.log("All ownership verifications passed");
        console.log("");
    }
}