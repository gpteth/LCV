// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import "forge-std/console.sol";
import {InteractionContract} from "../../src/interaction/InteractionContract.sol";

interface IUpgradeable {
    function upgradeToAndCall(address newImpl, bytes memory data) external;
}

/**
 * @title UpgradeInteractionContract
 * @notice 升级 InteractionContract 合约
 * @dev 修复 autoRunForDay 中 gas 耗尽问题：移除历史天数循环，新增 releaseForDay 函数
 */
contract UpgradeInteractionContract is Script {
    function run() external {
        uint256 pk = vm.envUint("PRIVATE_KEY");
        
        // InteractionContract 代理地址
        address icProxy = 0x0Bc9765c243b2693DF0FE7b9803660af3E90472a;
        
        vm.startBroadcast(pk);
        
        console.log("=== Upgrade InteractionContract ===");
        console.log("Proxy:", icProxy);
        
        // 部署新实现
        InteractionContract icImpl = new InteractionContract();
        console.log("New implementation:", address(icImpl));
        
        // 升级代理
        IUpgradeable(icProxy).upgradeToAndCall(address(icImpl), "");
        console.log("InteractionContract upgraded successfully!");
        
        vm.stopBroadcast();
    }
}
