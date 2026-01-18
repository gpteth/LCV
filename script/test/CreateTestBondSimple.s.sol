// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import "forge-std/console.sol";

interface IERC20 {
    function approve(address spender, uint256 amount) external returns (bool);
    function balanceOf(address account) external view returns (uint256);
}

interface IBondCore {
    function createBond(uint8 packageId, uint256 amountU, bool useInternal) external returns (uint256 bondId);
    function bonds(uint256 bondId) external view returns (
        address owner,
        uint8 packageId,
        uint256 principalU,
        uint256 startTime,
        uint256 dailyRateWad,
        uint256 claimedPrincipalU,
        uint256 claimedInterestU
    );
}

interface IAccountManager {
    function isRegistered(address user) external view returns (bool);
    function getWallet(address user) external view returns (address);
}

/**
 * @title CreateTestBondSimple
 * @notice 简单创建测试债券（临时禁用 autoRun 后使用）
 * @dev 用于测试动态奖励流程，不触发自动结算
 */
contract CreateTestBondSimple is Script {
    // BSC Testnet 部署地址
    address constant BOND_CORE = 0x1A5Ae8b2BaEA753DDfA397e0DADd710a158D23b1;
    address constant ACCOUNT_MANAGER = 0x800872A84d4F71A10b4e31dEb9A3872233C5a065;
    address constant EPH = 0x404EE9C8fBcC35b91b027E52B12DDb7Aa71a5756;
    
    // 测试参数
    uint256 constant BOND_AMOUNT = 500e18; // 500 U (最小金额)
    uint8 constant PACKAGE_ID = 0; // 10天套餐
    
    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);
        
        console.log("=== Create Test Bond (Simple) ===");
        console.log("Deployer:", deployer);
        console.log("BondCore:", BOND_CORE);
        console.log("Amount:", BOND_AMOUNT / 1e18, "U");
        console.log("Package:", PACKAGE_ID, "(10 days)");
        console.log("");
        
        vm.startBroadcast(deployerPrivateKey);
        
        // 1. 检查注册状态
        bool isRegistered = IAccountManager(ACCOUNT_MANAGER).isRegistered(deployer);
        console.log("1. Check registration:", isRegistered ? "YES" : "NO");
        require(isRegistered, "User not registered");
        
        address wallet = IAccountManager(ACCOUNT_MANAGER).getWallet(deployer);
        console.log("   User wallet:", wallet);
        console.log("");
        
        // 2. 检查 EPH 余额
        uint256 ephBalance = IERC20(EPH).balanceOf(deployer);
        console.log("2. EPH balance:", ephBalance / 1e18);
        require(ephBalance >= BOND_AMOUNT, "Insufficient EPH balance");
        console.log("");
        
        // 3. 授权 EPH
        console.log("3. Approving EPH...");
        IERC20(EPH).approve(BOND_CORE, BOND_AMOUNT);
        console.log("   Approved:", BOND_AMOUNT / 1e18, "EPH");
        console.log("");
        
        // 4. 创建债券（useInternal=false，从 EOA 支付）
        console.log("4. Creating bond...");
        console.log("   Note: autoRun is temporarily disabled");
        
        try IBondCore(BOND_CORE).createBond(PACKAGE_ID, BOND_AMOUNT, false) returns (uint256 bondId) {
            console.log("   Bond created successfully!");
            console.log("   Bond ID:", bondId);
            console.log("");
            
            // 5. 验证债券信息
            (
                address owner,
                uint8 pkgId,
                uint256 principalU,
                uint256 startTime,
                uint256 dailyRateWad,
                ,
            ) = IBondCore(BOND_CORE).bonds(bondId);
            
            console.log("5. Bond details:");
            console.log("   Owner:", owner);
            console.log("   Package ID:", pkgId);
            console.log("   Principal:", principalU / 1e18, "U");
            console.log("   Start time:", startTime);
            console.log("   Daily rate:", dailyRateWad);
            console.log("");
            
            console.log("=== Test Bond Created Successfully ===");
        } catch Error(string memory reason) {
            console.log("   ERROR: Bond creation failed");
            console.log("   Reason:", reason);
            revert(reason);
        } catch (bytes memory lowLevelData) {
            console.log("   ERROR: Bond creation failed with low-level error");
            console.logBytes(lowLevelData);
            revert("Bond creation failed");
        }
        
        vm.stopBroadcast();
        
        console.log("");
        console.log("Next steps:");
        console.log("1. Wait for bond to mature (10 days)");
        console.log("2. Test reinvestment flow");
        console.log("3. Test dynamic reward distribution");
    }
}
