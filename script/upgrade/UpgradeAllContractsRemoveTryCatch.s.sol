// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import {BondCore} from "../../src/bond/BondCore.sol";
import {InteractionContract} from "../../src/interaction/InteractionContract.sol";
import {RewardDistributor} from "../../src/reward/RewardDistributor.sol";
import {ReferralReward} from "../../src/reward/ReferralReward.sol";
import {PerformanceReward} from "../../src/reward/PerformanceReward.sol";
import {NodeReward} from "../../src/reward/NodeReward.sol";
import {SmallAreaReward} from "../../src/reward/SmallAreaReward.sol";
import {BombPool} from "../../src/reward/BombPool.sol";
import {LCVToken} from "../../src/tokens/LCVToken.sol";

interface IUUPSUpgradeable {
    function upgradeToAndCall(address newImplementation, bytes memory data) external;
    function owner() external view returns (address);
}

/**
 * @title UpgradeAllContractsRemoveTryCatch
 * @notice 升级所有受到 try/catch 移除影响的合约
 * 
 * 升级的合约：
 * - BondCore: 移除了 try/catch，直接调用外部合约
 * - InteractionContract: 移除了奖励系统的 try/catch
 * - RewardDistributor: 移除了委托模块的 try/catch
 * - ReferralReward: 移除了批量释放的 try/catch
 * - PerformanceReward: 移除了批量释放的 try/catch
 * - NodeReward: 移除了批量释放的 try/catch
 * - SmallAreaReward: 移除了批量释放的 try/catch
 * - BombPool: 移除了批量释放的 try/catch
 * - LCVToken: 移除了价格获取和记录的 try/catch
 * 
 * 运行命令：
 * forge script script/upgrade/UpgradeAllContractsRemoveTryCatch.s.sol --rpc-url https://bsc-testnet-rpc.publicnode.com --broadcast -vvv
 */
contract UpgradeAllContractsRemoveTryCatch is Script {
    // BSC Testnet 部署地址（从 deployments.bsc_testnet.json）
    address constant BOND_CORE = 0x1A5Ae8b2BaEA753DDfA397e0DADd710a158D23b1;
    address constant INTERACTION_CONTRACT = 0x0Bc9765c243b2693DF0FE7b9803660af3E90472a;
    address constant REWARD_DISTRIBUTOR = 0x8cffe15d2bdD6a426d978a800d49a8217505C934;
    address constant REFERRAL_REWARD = 0x329969e8E22D5D70d0245EcF3547118ec86E4902;
    address constant PERFORMANCE_REWARD = 0x366aD1abA2Da90348cCdC68304C89321A508f600;
    address constant NODE_REWARD = 0x598039eaaa2929938B7bF02B21f0f64A19DC8f5A;
    address constant SMALL_AREA_REWARD = 0x494e0B721711648210b036c63C0D485a66cfE018;
    address constant BOMB_POOL = 0xb8C9C48b1aACc040c5Ee4c99C6B46E074203A4b4;
    address constant LCV_TOKEN = 0xD39c39c79f2237e0CD0079E995460b52cD96E678;

    struct ContractInfo {
        string name;
        address proxy;
        address newImpl;
    }

    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);
        
        console.log("========== Upgrade All Contracts (Remove Try/Catch) ==========");
        console.log("Deployer:", deployer);
        console.log("Chain ID:", block.chainid);
        console.log("");

        // 验证部署者是所有合约的 owner
        _verifyOwnership(deployer);

        vm.startBroadcast(deployerPrivateKey);

        ContractInfo[] memory contracts = new ContractInfo[](9);
        
        // 1. 部署所有新的实现合约
        console.log("========== Deploying New Implementations ==========");
        
        console.log("1. Deploying BondCore...");
        BondCore newBondCore = new BondCore();
        contracts[0] = ContractInfo("BondCore", BOND_CORE, address(newBondCore));
        console.log("   New BondCore implementation:", address(newBondCore));

        console.log("2. Deploying InteractionContract...");
        InteractionContract newInteractionContract = new InteractionContract();
        contracts[1] = ContractInfo("InteractionContract", INTERACTION_CONTRACT, address(newInteractionContract));
        console.log("   New InteractionContract implementation:", address(newInteractionContract));

        console.log("3. Deploying RewardDistributor...");
        RewardDistributor newRewardDistributor = new RewardDistributor();
        contracts[2] = ContractInfo("RewardDistributor", REWARD_DISTRIBUTOR, address(newRewardDistributor));
        console.log("   New RewardDistributor implementation:", address(newRewardDistributor));

        console.log("4. Deploying ReferralReward...");
        ReferralReward newReferralReward = new ReferralReward();
        contracts[3] = ContractInfo("ReferralReward", REFERRAL_REWARD, address(newReferralReward));
        console.log("   New ReferralReward implementation:", address(newReferralReward));

        console.log("5. Deploying PerformanceReward...");
        PerformanceReward newPerformanceReward = new PerformanceReward();
        contracts[4] = ContractInfo("PerformanceReward", PERFORMANCE_REWARD, address(newPerformanceReward));
        console.log("   New PerformanceReward implementation:", address(newPerformanceReward));

        console.log("6. Deploying NodeReward...");
        NodeReward newNodeReward = new NodeReward();
        contracts[5] = ContractInfo("NodeReward", NODE_REWARD, address(newNodeReward));
        console.log("   New NodeReward implementation:", address(newNodeReward));

        console.log("7. Deploying SmallAreaReward...");
        SmallAreaReward newSmallAreaReward = new SmallAreaReward();
        contracts[6] = ContractInfo("SmallAreaReward", SMALL_AREA_REWARD, address(newSmallAreaReward));
        console.log("   New SmallAreaReward implementation:", address(newSmallAreaReward));

        console.log("8. Deploying BombPool...");
        BombPool newBombPool = new BombPool();
        contracts[7] = ContractInfo("BombPool", BOMB_POOL, address(newBombPool));
        console.log("   New BombPool implementation:", address(newBombPool));

        console.log("9. Deploying LCVToken...");
        LCVToken newLCVToken = new LCVToken();
        contracts[8] = ContractInfo("LCVToken", LCV_TOKEN, address(newLCVToken));
        console.log("   New LCVToken implementation:", address(newLCVToken));

        console.log("");
        console.log("========== Upgrading Proxy Contracts ==========");
        
        // 2. 升级所有代理合约
        for (uint256 i = 0; i < contracts.length; i++) {
            console.log(string.concat("Upgrading ", contracts[i].name, "..."));
            IUUPSUpgradeable proxy = IUUPSUpgradeable(contracts[i].proxy);
            proxy.upgradeToAndCall(contracts[i].newImpl, "");
            console.log(string.concat("   ", contracts[i].name, " upgraded successfully"));
        }

        vm.stopBroadcast();

        console.log("");
        console.log("========== Post-Upgrade Verification ==========");
        
        // 3. 验证升级后的配置
        for (uint256 i = 0; i < contracts.length; i++) {
            IUUPSUpgradeable proxy = IUUPSUpgradeable(contracts[i].proxy);
            address owner = proxy.owner();
            console.log(string.concat(contracts[i].name, " - Owner: "), owner);
            require(owner == deployer, string.concat(contracts[i].name, " owner verification failed"));
        }

        console.log("");
        console.log("========== Upgrade Summary ==========");
        console.log("All contracts successfully upgraded with try/catch removed:");
        for (uint256 i = 0; i < contracts.length; i++) {
            console.log(string.concat("- ", contracts[i].name, ": "), contracts[i].newImpl);
        }
        
        console.log("");
        console.log("Key Changes:");
        console.log("- Removed all try/catch statements for direct error handling");
        console.log("- External contract calls now revert directly on failure");
        console.log("- Improved error visibility and debugging capability");
        console.log("- More predictable contract behavior");
        
        console.log("");
        console.log("========== Upgrade Complete ==========");
    }

    function _verifyOwnership(address deployer) internal view {
        console.log("Verifying contract ownership...");
        
        address[] memory contracts = new address[](9);
        string[] memory names = new string[](9);
        
        contracts[0] = BOND_CORE;
        names[0] = "BondCore";
        contracts[1] = INTERACTION_CONTRACT;
        names[1] = "InteractionContract";
        contracts[2] = REWARD_DISTRIBUTOR;
        names[2] = "RewardDistributor";
        contracts[3] = REFERRAL_REWARD;
        names[3] = "ReferralReward";
        contracts[4] = PERFORMANCE_REWARD;
        names[4] = "PerformanceReward";
        contracts[5] = NODE_REWARD;
        names[5] = "NodeReward";
        contracts[6] = SMALL_AREA_REWARD;
        names[6] = "SmallAreaReward";
        contracts[7] = BOMB_POOL;
        names[7] = "BombPool";
        contracts[8] = LCV_TOKEN;
        names[8] = "LCVToken";
        
        for (uint256 i = 0; i < contracts.length; i++) {
            IUUPSUpgradeable proxy = IUUPSUpgradeable(contracts[i]);
            address owner = proxy.owner();
            console.log(string.concat("  ", names[i], " owner: "), owner);
            require(owner == deployer, string.concat("Not owner of ", names[i]));
        }
        
        console.log("All ownership verifications passed");
        console.log("");
    }
}