// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import {BondCore} from "../src/bond/BondCore.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";

interface IUpgradeable {
    function upgradeToAndCall(address newImplementation, bytes memory data) external;
}

contract UpgradeBondCore is Script {
    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address bondCoreProxy = 0x1A5Ae8b2BaEA753DDfA397e0DADd710a158D23b1;
        
        vm.startBroadcast(deployerPrivateKey);
        
        // 1. 部署新的 BondCore 实现
        BondCore newImpl = new BondCore();
        console.log("New BondCore implementation:", address(newImpl));
        
        // 2. 升级代理
        IUpgradeable(bondCoreProxy).upgradeToAndCall(address(newImpl), "");
        console.log("BondCore upgraded successfully!");
        
        vm.stopBroadcast();
    }
}

