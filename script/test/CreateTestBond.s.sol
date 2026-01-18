// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Script, console} from "forge-std/Script.sol";

interface IERC20 {
    function balanceOf(address account) external view returns (uint256);
    function approve(address spender, uint256 amount) external returns (bool);
}

interface IBondCore {
    function createBond(uint8 packageId, uint256 amountU, bool useInternal) external returns (uint256);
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

interface IInteractionContract {
    function currentDay() external view returns (uint256);
}

/**
 * @title CreateTestBond
 * @notice 创建测试债券用于动态奖励测试
 */
contract CreateTestBond is Script {
    // BSC Testnet 合约地址
    IERC20 constant USDT = IERC20(0xeF12Fd6a96cc8e46a9Fc4FCcB826808C781606A6);
    IBondCore constant BOND_CORE = IBondCore(0x1A5Ae8b2BaEA753DDfA397e0DADd710a158D23b1);
    IInteractionContract constant IC = IInteractionContract(0x0Bc9765c243b2693DF0FE7b9803660af3E90472a);

    uint256 constant BOND_AMOUNT = 500e18; // 500 USDT

    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);

        console.log("========================================");
        console.log("  Create Test Bond");
        console.log("========================================");
        console.log("User:", deployer);
        console.log("");

        uint256 currentDay = IC.currentDay();
        console.log("Current Day:", currentDay);
        console.log("");

        // 检查 USDT 余额
        uint256 usdtBalance = USDT.balanceOf(deployer);
        console.log("USDT Balance:", usdtBalance / 1e18, "USDT");
        
        if (usdtBalance < BOND_AMOUNT) {
            console.log("ERROR: Insufficient USDT balance");
            console.log("Need:", BOND_AMOUNT / 1e18, "USDT");
            return;
        }

        // 创建债券
        console.log("=== Creating Bond ===");
        console.log("Amount:", BOND_AMOUNT / 1e18, "USDT");
        console.log("Package: 0 (10 Days)");
        console.log("");

        vm.startBroadcast(deployerPrivateKey);
        
        USDT.approve(address(BOND_CORE), BOND_AMOUNT);
        uint256 bondId = BOND_CORE.createBond(0, BOND_AMOUNT, false);
        
        vm.stopBroadcast();
        
        console.log("Bond Created Successfully!");
        console.log("Bond ID:", bondId);
        console.log("Day:", currentDay);
        console.log("");

        // 显示债券信息
        (
            address owner,
            uint8 packageId,
            uint256 principalU,
            uint256 startTime,
            uint256 dailyRateWad,
            ,
        ) = BOND_CORE.bonds(bondId);
        
        console.log("Bond Details:");
        console.log("- Owner:", owner);
        console.log("- PackageId:", packageId);
        console.log("- Principal:", principalU / 1e18, "USDT");
        console.log("- Start Time:", startTime);
        console.log("- Daily Rate (WAD):", dailyRateWad);
        console.log("");
        
        console.log("========================================");
        console.log("  Next Steps");
        console.log("========================================");
        console.log("");
        console.log("1. Wait for bond to mature (10 days)");
        console.log("2. Bond will auto-reinvest when mature");
        console.log("3. Check reinvest with: ./test_dynamic_reward.sh status");
        console.log("4. Process rewards with: ./test_dynamic_reward.sh process <day> 50");
        console.log("");
    }
}
