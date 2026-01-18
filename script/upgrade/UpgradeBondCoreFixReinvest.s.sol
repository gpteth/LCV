// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import "forge-std/console.sol";
import {BondCore} from "../../src/bond/BondCore.sol";

interface IUpgradeable {
    function upgradeToAndCall(address newImpl, bytes memory data) external;
}

/**
 * @title UpgradeBondCoreFixReinvest
 * @notice 升级 BondCore 合约 - 修复 createBond 不应该记录复投的问题
 * @dev 修复内容：从 createBond 函数中移除 _recordDailyReinvestU 调用
 */
contract UpgradeBondCoreFixReinvest is Script {
    function run() external {
        uint256 pk = vm.envUint("PRIVATE_KEY");
        
        // BSC 测试网 BondCore 代理地址
        address bondCoreProxy = 0x1A5Ae8b2BaEA753DDfA397e0DADd710a158D23b1;
        
        vm.startBroadcast(pk);
        
        console.log("=== Upgrade BondCore (Fix Reinvest Recording) ===");
        console.log("Proxy:", bondCoreProxy);
        
        // 部署新实现
        BondCore bondCoreImpl = new BondCore();
        console.log("New implementation:", address(bondCoreImpl));
        
        // 升级代理
        IUpgradeable(bondCoreProxy).upgradeToAndCall(address(bondCoreImpl), "");
        console.log("BondCore upgraded successfully!");
        console.log("");
        console.log("Fix applied:");
        console.log("- createBond() no longer records to dailyReinvestU");
        console.log("- Only reinvest() and batchReinvest() record to dailyReinvestU");
        
        vm.stopBroadcast();
    }
}
