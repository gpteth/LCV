// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import "forge-std/console.sol";
import "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";

import {TimeConfig} from "../../src/core/TimeConfig.sol";
import {InteractionContract} from "../../src/interaction/InteractionContract.sol";
import {BondCore} from "../../src/bond/BondCore.sol";
import {BombPool} from "../../src/reward/BombPool.sol";
import {OnchainRewardsController} from "../../src/reward/OnchainRewardsController.sol";
import {ReferralReward} from "../../src/reward/ReferralReward.sol";
import {PerformanceReward} from "../../src/reward/PerformanceReward.sol";

// UUPS 升级接口
interface IUUPSUpgradeable {
    function upgradeToAndCall(address newImplementation, bytes memory data) external;
}

// 设置 TimeConfig 接口
interface ISetTimeConfig {
    function setTimeConfig(address tc) external;
}

/**
 * @title UpgradeAndSetTimeConfig
 * @notice 升级合约实现并部署/连接 TimeConfig
 *
 * 用法：
 *   IS_TESTNET=true forge script script/deploy/UpgradeAndSetTimeConfig.s.sol \
 *     --rpc-url https://bsc-testnet-rpc.publicnode.com --broadcast --legacy --via-ir
 */
contract UpgradeAndSetTimeConfig is Script {
    function run() external {
        uint256 pk = vm.envUint("PRIVATE_KEY");
        address owner = vm.addr(pk);
        bool isTestnet = vm.envOr("IS_TESTNET", true);

        // 读取代理地址
        address interactionProxy = 0x30210D3bA1eDb3F09D853bFA41dFc4fefcd118cD;
        address bondCoreProxy = 0x21a2956ef20e86aaC12FE2258ED3f6fa8c8872D1;
        address bombPoolProxy = 0x20c3B3e0a85C540db4AF347eB7C2fE0efF83Dc2D;
        address orcProxy = 0xddFd8b4d2562e7574c106b551367efe8D5426206;
        address referralProxy = 0x9666BbAeA74142403900A06390d95f8E85F75bf9;
        address perfProxy = 0x3D4716687a3D41409830D7F04BD5960957CdB8c2;

        vm.startBroadcast(pk);

        console.log("=== Upgrade Contracts & Deploy TimeConfig ===");
        console.log("Owner:", owner);
        console.log("Is Testnet:", isTestnet);

        // 1. 部署新的实现合约
        console.log("");
        console.log("Step 1: Deploying new implementations...");

        InteractionContract interactionImpl = new InteractionContract();
        console.log("  InteractionContract impl:", address(interactionImpl));

        BondCore bondCoreImpl = new BondCore();
        console.log("  BondCore impl:", address(bondCoreImpl));

        BombPool bombPoolImpl = new BombPool();
        console.log("  BombPool impl:", address(bombPoolImpl));

        OnchainRewardsController orcImpl = new OnchainRewardsController();
        console.log("  OnchainRewardsController impl:", address(orcImpl));

        ReferralReward referralImpl = new ReferralReward();
        console.log("  ReferralReward impl:", address(referralImpl));

        PerformanceReward perfImpl = new PerformanceReward();
        console.log("  PerformanceReward impl:", address(perfImpl));

        // 2. 升级代理到新实现
        console.log("");
        console.log("Step 2: Upgrading proxies to new implementations...");

        IUUPSUpgradeable(interactionProxy).upgradeToAndCall(address(interactionImpl), "");
        console.log("  -> InteractionContract upgraded");

        IUUPSUpgradeable(bondCoreProxy).upgradeToAndCall(address(bondCoreImpl), "");
        console.log("  -> BondCore upgraded");

        IUUPSUpgradeable(bombPoolProxy).upgradeToAndCall(address(bombPoolImpl), "");
        console.log("  -> BombPool upgraded");

        IUUPSUpgradeable(orcProxy).upgradeToAndCall(address(orcImpl), "");
        console.log("  -> OnchainRewardsController upgraded");

        IUUPSUpgradeable(referralProxy).upgradeToAndCall(address(referralImpl), "");
        console.log("  -> ReferralReward upgraded");

        IUUPSUpgradeable(perfProxy).upgradeToAndCall(address(perfImpl), "");
        console.log("  -> PerformanceReward upgraded");

        // 3. 部署 TimeConfig
        console.log("");
        console.log("Step 3: Deploying TimeConfig...");

        TimeConfig tcImpl = new TimeConfig();
        bytes memory initData = abi.encodeCall(TimeConfig.initialize, (owner, isTestnet));
        ERC1967Proxy tcProxy = new ERC1967Proxy(address(tcImpl), initData);
        address timeConfig = address(tcProxy);
        
        console.log("  TimeConfig:", timeConfig);
        console.log("  daySeconds:", TimeConfig(timeConfig).daySeconds());

        // 4. 连接 TimeConfig 到各合约
        console.log("");
        console.log("Step 4: Connecting TimeConfig to contracts...");

        ISetTimeConfig(interactionProxy).setTimeConfig(timeConfig);
        console.log("  -> InteractionContract.setTimeConfig done");

        ISetTimeConfig(bondCoreProxy).setTimeConfig(timeConfig);
        console.log("  -> BondCore.setTimeConfig done");

        ISetTimeConfig(bombPoolProxy).setTimeConfig(timeConfig);
        console.log("  -> BombPool.setTimeConfig done");

        ISetTimeConfig(orcProxy).setTimeConfig(timeConfig);
        console.log("  -> OnchainRewardsController.setTimeConfig done");

        ISetTimeConfig(referralProxy).setTimeConfig(timeConfig);
        console.log("  -> ReferralReward.setTimeConfig done");

        ISetTimeConfig(perfProxy).setTimeConfig(timeConfig);
        console.log("  -> PerformanceReward.setTimeConfig done");

        vm.stopBroadcast();

        console.log("");
        console.log("=== Upgrade & TimeConfig Deployment Complete ===");
        console.log("");
        console.log("Add to deployments.bsc_testnet.json:");
        console.log('  "TIME_CONFIG": "', timeConfig, '"');
    }
}

