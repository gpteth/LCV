// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";

interface IInteractionContract {
    function setAuthorizedRecorder(address recorder, bool enabled) external;
    function authorizedRecorders(address) external view returns (bool);
}

contract FixAuthorizeBondCore is Script {
    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        vm.startBroadcast(deployerPrivateKey);

        // BSC测试网地址
        address interactionContract = 0x0Bc9765c243b2693DF0FE7b9803660af3E90472a;
        address bondCore = 0x1A5Ae8b2BaEA753DDfA397e0DADd710a158D23b1;

        IInteractionContract ic = IInteractionContract(interactionContract);
        
        // 检查当前状态
        bool isAuthorized = ic.authorizedRecorders(bondCore);
        console.log("BondCore authorized before:", isAuthorized);
        
        if (!isAuthorized) {
            // 授权BondCore为记录器
            ic.setAuthorizedRecorder(bondCore, true);
            console.log(unicode"✅ BondCore has been authorized as recorder");
        } else {
            console.log(unicode"✅ BondCore is already authorized");
        }
        
        // 验证授权结果
        bool isAuthorizedAfter = ic.authorizedRecorders(bondCore);
        console.log("BondCore authorized after:", isAuthorizedAfter);

        vm.stopBroadcast();
    }
}