// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import "forge-std/console.sol";

import {BuyNode} from "../../src/node/BuyNode.sol";
import {ThreeBuyNode} from "../../src/node/ThreeBuyNode.sol";

interface IUpgradeable {
    function upgradeToAndCall(address newImpl, bytes memory data) external;
}

/**
 * @title UpgradeBuyNodeEvents
 * @notice 仅升级 BuyNode / ThreeBuyNode（用于新增事件字段 nodeType + totalPrice）
 *
 * 运行示例（BSC Testnet）：
 *   PRIVATE_KEY=0x... forge script script/upgrade/UpgradeBuyNodeEvents.s.sol --rpc-url <RPC> --broadcast
 */
contract UpgradeBuyNodeEvents is Script {
    function run() external {
        uint256 pk = vm.envUint("PRIVATE_KEY");

        // 代理地址（来自 deployments.json）
        address buyNodeProxy = 0xD045812F3C5c0A6D7d4482D31c94887EF8124e5F;
        address threeBuyNodeProxy = 0x6F4818B8F7Fa43fA838645c7cbB7083a67a4187C;

        vm.startBroadcast(pk);

        console.log("=== Upgrade BuyNode / ThreeBuyNode ===");
        console.log("BuyNode proxy:", buyNodeProxy);
        console.log("ThreeBuyNode proxy:", threeBuyNodeProxy);

        // 1) 部署新实现
        BuyNode buyNodeImpl = new BuyNode();
        console.log("BuyNode new impl:", address(buyNodeImpl));

        ThreeBuyNode threeBuyNodeImpl = new ThreeBuyNode();
        console.log("ThreeBuyNode new impl:", address(threeBuyNodeImpl));

        // 2) 升级（UUPS）
        IUpgradeable(buyNodeProxy).upgradeToAndCall(address(buyNodeImpl), "");
        console.log("BuyNode upgraded");

        IUpgradeable(threeBuyNodeProxy).upgradeToAndCall(address(threeBuyNodeImpl), "");
        console.log("ThreeBuyNode upgraded");

        vm.stopBroadcast();
        console.log("=== Done ===");
    }
}


