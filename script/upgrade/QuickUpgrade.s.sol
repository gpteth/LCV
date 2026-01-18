// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import "forge-std/console.sol";

// 要升级的合约 - 按需修改
import {Treasury} from "../../src/core/Treasury.sol";
import {BondCore} from "../../src/bond/BondCore.sol";
import {BombPool} from "../../src/reward/BombPool.sol";
import {LCVToken} from "../../src/tokens/LCVToken.sol";

interface IUpgradeable {
    function upgradeToAndCall(address newImpl, bytes memory data) external;
}

/**
 * @title QuickUpgrade
 * @notice 快速升级指定合约
 * 
 * 用法：
 *   forge script script/upgrade/QuickUpgrade.s.sol --rpc-url https://bsc-testnet-rpc.publicnode.com --broadcast --legacy
 */
contract QuickUpgrade is Script {
    function run() external {
        uint256 pk = vm.envUint("PRIVATE_KEY");
        
        vm.startBroadcast(pk);
        
        console.log("=== Quick Upgrade ===");
        
        // 部署新实现
        Treasury treasuryImpl = new Treasury();
        console.log("Treasury new impl:", address(treasuryImpl));
        
        BondCore bondCoreImpl = new BondCore();
        console.log("BondCore new impl:", address(bondCoreImpl));
        
        BombPool bombPoolImpl = new BombPool();
        console.log("BombPool new impl:", address(bombPoolImpl));

        LCVToken lcvTokenImpl = new LCVToken();
        console.log("LCVToken new impl:", address(lcvTokenImpl));
        
        // 升级代理（代理地址从 deployments.bsc_testnet.json 获取）
        address treasuryProxy = 0xA943eEcC6B2C6499c8D68596964dA2a601Fb0402;
        address bondCoreProxy = 0x1A5Ae8b2BaEA753DDfA397e0DADd710a158D23b1;
        address bombPoolProxy = 0xb8C9C48b1aACc040c5Ee4c99C6B46E074203A4b4;
        address lcvTokenProxy = 0xD39c39c79f2237e0CD0079E995460b52cD96E678;
        
        IUpgradeable(treasuryProxy).upgradeToAndCall(address(treasuryImpl), "");
        console.log("Treasury upgraded");
        
        IUpgradeable(bondCoreProxy).upgradeToAndCall(address(bondCoreImpl), "");
        console.log("BondCore upgraded");
        
        IUpgradeable(bombPoolProxy).upgradeToAndCall(address(bombPoolImpl), "");
        console.log("BombPool upgraded");

        IUpgradeable(lcvTokenProxy).upgradeToAndCall(address(lcvTokenImpl), "");
        console.log("LCVToken upgraded");
        
        vm.stopBroadcast();
        
        console.log("=== Done ===");
    }
}

