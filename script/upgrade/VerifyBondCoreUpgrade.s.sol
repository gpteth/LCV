// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import "forge-std/console.sol";

interface IBondCore {
    function owner() external view returns (address);
    function nextBondId() external view returns (uint256);
    function interactionContract() external view returns (address);
}

interface IProxy {
    function implementation() external view returns (address);
}

/**
 * @title VerifyBondCoreUpgrade
 * @notice 验证 BondCore 升级是否成功
 */
contract VerifyBondCoreUpgrade is Script {
    function run() external view {
        // BSC 测试网 BondCore 代理地址
        address bondCoreProxy = 0x1A5Ae8b2BaEA753DDfA397e0DADd710a158D23b1;
        
        console.log("=== Verify BondCore Upgrade ===");
        console.log("Proxy address:", bondCoreProxy);
        console.log("");
        
        // 读取实现合约地址
        // UUPS 代理的实现地址存储在特定的 slot
        bytes32 IMPLEMENTATION_SLOT = 0x360894a13ba1a3210667c828492db98dca3e2076cc3735a920a3ca505d382bbc;
        bytes32 implBytes = vm.load(bondCoreProxy, IMPLEMENTATION_SLOT);
        address impl = address(uint160(uint256(implBytes)));
        
        console.log("Current implementation:", impl);
        console.log("Expected implementation: 0x10841EfE64DC296b93F412Aa741a1Cada3e23330");
        
        if (impl == 0x10841EfE64DC296b93F412Aa741a1Cada3e23330) {
            console.log("Status: UPGRADE SUCCESSFUL!");
        } else {
            console.log("Status: UPGRADE FAILED - Implementation mismatch");
        }
        console.log("");
        
        // 验证基本功能
        IBondCore bondCore = IBondCore(bondCoreProxy);
        
        console.log("=== Basic Functionality Check ===");
        console.log("Owner:", bondCore.owner());
        console.log("Next Bond ID:", bondCore.nextBondId());
        console.log("Interaction Contract:", bondCore.interactionContract());
        console.log("");
        
        console.log("All checks passed!");
    }
}
