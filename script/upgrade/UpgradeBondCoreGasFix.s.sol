// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import "../../src/bond/BondCore.sol";

interface IProxyAdmin {
    function upgrade(address proxy, address implementation) external;
}

contract UpgradeBondCoreGasFix is Script {
    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        vm.startBroadcast(deployerPrivateKey);

        // BSC测试网地址
        address bondCoreProxy = 0x1A5Ae8b2BaEA753DDfA397e0DADd710a158D23b1;
        
        console.log("Deploying new BondCore implementation...");
        
        // 部署新的实现合约
        BondCore newImpl = new BondCore();
        console.log("New BondCore implementation:", address(newImpl));
        
        // 如果使用OpenZeppelin的代理，需要通过ProxyAdmin升级
        // 这里假设使用UUPS代理，直接调用升级函数
        console.log("Upgrading BondCore proxy...");
        
        // 调用代理的升级函数
        (bool success, ) = bondCoreProxy.call(
            abi.encodeWithSignature("upgradeTo(address)", address(newImpl))
        );
        
        require(success, "Upgrade failed");
        console.log(unicode"✅ BondCore upgraded successfully");
        
        vm.stopBroadcast();
    }
}