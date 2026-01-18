// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";

interface IBondCore {
    function createBond(uint256 packageId, uint256 amountU, bool useInternal) external returns (uint256);
    function activeTotalU(address user) external view returns (uint256);
}

interface IERC20 {
    function balanceOf(address) external view returns (uint256);
    function approve(address spender, uint256 amount) external returns (bool);
}

contract TestOrderCreation is Script {
    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);
        vm.startBroadcast(deployerPrivateKey);

        address bondCore = 0x1A5Ae8b2BaEA753DDfA397e0DADd710a158D23b1;
        address ephToken = 0x404EE9C8fBcC35b91b027E52B12DDb7Aa71a5756;
        
        IBondCore bc = IBondCore(bondCore);
        IERC20 eph = IERC20(ephToken);
        
        console.log("User:", deployer);
        console.log("EPH balance:", eph.balanceOf(deployer));
        console.log("Active total U before:", bc.activeTotalU(deployer));
        
        // 测试创建小额订单
        uint256 testAmount = 100e18; // 100 USDT
        uint256 packageId = 1; // 假设包ID为1
        
        console.log("Approving EPH...");
        eph.approve(bondCore, type(uint256).max);
        
        console.log("Creating bond with amount:", testAmount);
        
        try bc.createBond(packageId, testAmount, false) returns (uint256 bondId) {
            console.log(unicode"✅ Bond created successfully! Bond ID:", bondId);
            console.log("Active total U after:", bc.activeTotalU(deployer));
        } catch Error(string memory reason) {
            console.log(unicode"❌ Bond creation failed:", reason);
        } catch {
            console.log(unicode"❌ Bond creation failed with unknown error");
        }

        vm.stopBroadcast();
    }
}