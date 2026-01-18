// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import "forge-std/console.sol";
import {BondCore} from "../../src/bond/BondCore.sol";

interface IUpgradeable {
    function upgradeToAndCall(address newImpl, bytes memory data) external;
}

/**
 * @title UpgradeBondCoreOnly
 * @notice 仅升级 BondCore 合约
 */
contract UpgradeBondCoreOnly is Script {
    function run() external {
        uint256 pk = vm.envUint("PRIVATE_KEY");
        
        // 当前 BondCore 代理地址
        address bondCoreProxy = 0x1A5Ae8b2BaEA753DDfA397e0DADd710a158D23b1;
        
        vm.startBroadcast(pk);
        
        console.log("=== Upgrade BondCore ===");
        console.log("Proxy:", bondCoreProxy);
        
        // 部署新实现
        BondCore bondCoreImpl = new BondCore();
        console.log("New implementation:", address(bondCoreImpl));
        
        // 升级代理
        IUpgradeable(bondCoreProxy).upgradeToAndCall(address(bondCoreImpl), "");
        console.log("BondCore upgraded successfully!");
        
        vm.stopBroadcast();
    }
}

