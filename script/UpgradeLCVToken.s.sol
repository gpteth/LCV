// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import {LCVToken} from "../src/tokens/LCVToken.sol";

interface IUpgradeable {
    function upgradeToAndCall(address newImplementation, bytes memory data) external;
}

contract UpgradeLCVToken is Script {
    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address lcvTokenProxy = 0xD39c39c79f2237e0CD0079E995460b52cD96E678;
        
        vm.startBroadcast(deployerPrivateKey);
        
        // 1. 部署新的 LCVToken 实现
        LCVToken newImpl = new LCVToken();
        console.log("New LCVToken implementation:", address(newImpl));
        
        // 2. 升级代理
        IUpgradeable(lcvTokenProxy).upgradeToAndCall(address(newImpl), "");
        console.log("LCVToken upgraded successfully!");
        
        vm.stopBroadcast();
    }
}

