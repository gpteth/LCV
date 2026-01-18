// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import "forge-std/console.sol";
import "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";

import {TimeConfig} from "../../src/core/TimeConfig.sol";

// 接口定义（用于设置 timeConfig）
interface ISetTimeConfig {
    function setTimeConfig(address tc) external;
}

/**
 * @title DeployTimeConfig
 * @notice 部署 TimeConfig 合约并连接到其他合约
 *
 * 用法：
 *   IS_TESTNET=true forge script script/deploy/DeployTimeConfig.s.sol \
 *     --rpc-url https://bsc-testnet-rpc.publicnode.com --broadcast --legacy
 */
contract DeployTimeConfig is Script {
    function run() external {
        uint256 pk = vm.envUint("PRIVATE_KEY");
        address owner = vm.addr(pk);
        
        // 是否是测试网（true = 10秒/天，false = 86400秒/天）
        bool isTestnet = vm.envOr("IS_TESTNET", true);

        // 从 deployments 读取合约地址
        address interactionContract = vm.envAddress("INTERACTION_CONTRACT");
        address bondCore = vm.envAddress("BOND_CORE");
        address bombPool = vm.envAddress("BOMB_POOL");
        address onchainRewardsController = vm.envAddress("ONCHAIN_REWARDS_CONTROLLER");
        address referralReward = vm.envAddress("REFERRAL_REWARD");
        address performanceReward = vm.envAddress("PERFORMANCE_REWARD");

        vm.startBroadcast(pk);

        console.log("=== Deploy TimeConfig ===");
        console.log("Owner:", owner);
        console.log("Is Testnet:", isTestnet);
        console.log("Day Seconds:", isTestnet ? "10" : "86400");

        // 1. 部署 TimeConfig
        TimeConfig impl = new TimeConfig();
        bytes memory initData = abi.encodeCall(TimeConfig.initialize, (owner, isTestnet));
        ERC1967Proxy proxy = new ERC1967Proxy(address(impl), initData);
        address timeConfig = address(proxy);
        
        console.log("TimeConfig deployed:", timeConfig);
        console.log("  daySeconds:", TimeConfig(timeConfig).daySeconds());

        // 2. 连接到各合约
        console.log("");
        console.log("Connecting to contracts...");

        ISetTimeConfig(interactionContract).setTimeConfig(timeConfig);
        console.log("  -> InteractionContract.setTimeConfig done");

        ISetTimeConfig(bondCore).setTimeConfig(timeConfig);
        console.log("  -> BondCore.setTimeConfig done");

        ISetTimeConfig(bombPool).setTimeConfig(timeConfig);
        console.log("  -> BombPool.setTimeConfig done");

        ISetTimeConfig(onchainRewardsController).setTimeConfig(timeConfig);
        console.log("  -> OnchainRewardsController.setTimeConfig done");

        ISetTimeConfig(referralReward).setTimeConfig(timeConfig);
        console.log("  -> ReferralReward.setTimeConfig done");

        ISetTimeConfig(performanceReward).setTimeConfig(timeConfig);
        console.log("  -> PerformanceReward.setTimeConfig done");

        vm.stopBroadcast();

        console.log("");
        console.log("=== TimeConfig Deployment Complete ===");
        console.log("TimeConfig:", timeConfig);
        console.log("");
        console.log("Update deployments.bsc_testnet.json:");
        console.log('  "TIME_CONFIG": "', timeConfig, '"');
    }
}

