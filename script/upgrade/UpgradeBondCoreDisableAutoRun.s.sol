// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import "forge-std/console.sol";
import "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";

/**
 * @title UpgradeBondCoreDisableAutoRun
 * @notice 升级 BondCore 合约，临时禁用 autoRun 触发
 * @dev 用于测试动态奖励流程
 */
contract UpgradeBondCoreDisableAutoRun is Script {
    // BSC Testnet 地址
    address constant BOND_CORE_PROXY = 0x1A5Ae8b2BaEA753DDfA397e0DADd710a158D23b1;
    
    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);
        
        console.log("=== Upgrade BondCore (Disable AutoRun) ===");
        console.log("Deployer:", deployer);
        console.log("BondCore Proxy:", BOND_CORE_PROXY);
        console.log("");
        
        vm.startBroadcast(deployerPrivateKey);
        
        // 1. 部署新实现
        console.log("1. Deploying new BondCore implementation...");
        address newImpl = deployCode("src/bond/BondCore.sol:BondCore");
        console.log("   New implementation:", newImpl);
        console.log("");
        
        // 2. 升级代理
        console.log("2. Upgrading proxy...");
        (bool success, ) = BOND_CORE_PROXY.call(
            abi.encodeWithSignature("upgradeToAndCall(address,bytes)", newImpl, "")
        );
        require(success, "Upgrade failed");
        console.log("   Proxy upgraded successfully");
        console.log("");
        
        // 3. 验证升级
        console.log("3. Verifying upgrade...");
        (bool ok, bytes memory data) = BOND_CORE_PROXY.call(
            abi.encodeWithSignature("proxiableUUID()")
        );
        if (ok) {
            console.log("   Upgrade verified");
        }
        console.log("");
        
        vm.stopBroadcast();
        
        console.log("=== Upgrade Complete ===");
        console.log("");
        console.log("Changes:");
        console.log("  - All _triggerAutoRun() calls are now commented out");
        console.log("  - Bond creation will not trigger auto settlement");
        console.log("  - Manual settlement required via InteractionContract.autoRunForDay()");
        console.log("");
        console.log("Next steps:");
        console.log("  1. Test bond creation: forge script script/test/CreateTestBondSimple.s.sol --broadcast");
        console.log("  2. Manual settlement: cast send $IC 'autoRunForDay(uint256,uint256)' $DAY 30");
        console.log("  3. After testing, restore autoRun and upgrade again");
    }
}
