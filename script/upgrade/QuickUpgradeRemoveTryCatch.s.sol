// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import {BondCore} from "../../src/bond/BondCore.sol";
import {InteractionContract} from "../../src/interaction/InteractionContract.sol";

interface IUUPSUpgradeable {
    function upgradeToAndCall(address newImplementation, bytes memory data) external;
    function owner() external view returns (address);
}

/**
 * @title QuickUpgradeRemoveTryCatch
 * @notice 快速升级最关键的合约（BondCore 和 InteractionContract）
 * 
 * 用于紧急情况下快速部署核心功能修复
 * 
 * 运行命令：
 * forge script script/upgrade/QuickUpgradeRemoveTryCatch.s.sol --rpc-url https://bsc-testnet-rpc.publicnode.com --broadcast -vvv
 */
contract QuickUpgradeRemoveTryCatch is Script {
    // BSC Testnet 部署地址
    address constant BOND_CORE = 0x1A5Ae8b2BaEA753DDfA397e0DADd710a158D23b1;
    address constant INTERACTION_CONTRACT = 0x0Bc9765c243b2693DF0FE7b9803660af3E90472a;

    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);
        
        console.log("========== Quick Upgrade: Remove Try/Catch ==========");
        console.log("Deployer:", deployer);
        console.log("Chain ID:", block.chainid);
        console.log("");
        console.log("WARNING: This is a quick upgrade for emergency use only!");
        console.log("Only upgrading BondCore and InteractionContract");
        console.log("");

        // 验证权限
        require(IUUPSUpgradeable(BOND_CORE).owner() == deployer, "Not owner of BondCore");
        require(IUUPSUpgradeable(INTERACTION_CONTRACT).owner() == deployer, "Not owner of InteractionContract");

        vm.startBroadcast(deployerPrivateKey);

        // 1. 部署新的实现合约
        console.log("Deploying BondCore...");
        BondCore newBondCore = new BondCore();
        console.log("   New BondCore:", address(newBondCore));

        console.log("Deploying InteractionContract...");
        InteractionContract newInteractionContract = new InteractionContract();
        console.log("   New InteractionContract:", address(newInteractionContract));

        // 2. 升级合约
        console.log("");
        console.log("Upgrading BondCore...");
        IUUPSUpgradeable(BOND_CORE).upgradeToAndCall(address(newBondCore), "");
        console.log("   BondCore upgraded");

        console.log("Upgrading InteractionContract...");
        IUUPSUpgradeable(INTERACTION_CONTRACT).upgradeToAndCall(address(newInteractionContract), "");
        console.log("   InteractionContract upgraded");

        vm.stopBroadcast();

        console.log("");
        console.log("========== Quick Upgrade Complete ==========");
        console.log("Core contracts upgraded successfully");
        console.log("");
        console.log("NEXT STEPS:");
        console.log("1. Test bond creation and reward system");
        console.log("2. Run full upgrade for remaining contracts");
        console.log("3. Monitor system stability");
    }
}