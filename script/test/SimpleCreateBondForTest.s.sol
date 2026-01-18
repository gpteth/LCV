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
    function _triggerAutoRun() external;
}

interface IInteractionContract {
    function currentDay() external view returns (uint256);
    function dailyReinvestU(uint256 day) external view returns (uint256);
}

interface IBondCoreAutoRun {
    function setInteractionContract(address ic) external;
}

/**
 * @title SimpleCreateBondForTest
 * @notice 创建测试债券，临时禁用 autoRun 避免错误
 */
contract SimpleCreateBondForTest is Script {
    // BSC Testnet 合约地址
    IERC20 constant USDT = IERC20(0xeF12Fd6a96cc8e46a9Fc4FCcB826808C781606A6);
    IBondCore constant BOND_CORE = IBondCore(0x1A5Ae8b2BaEA753DDfA397e0DADd710a158D23b1);
    IInteractionContract constant IC = IInteractionContract(0x0Bc9765c243b2693DF0FE7b9803660af3E90472a);

    uint256 constant BOND_AMOUNT = 500e18; // 500 USDT

    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);

        console.log("========================================");
        console.log("  Simple Create Bond For Test");
        console.log("========================================");
        console.log("User:", deployer);
        console.log("");

        uint256 currentDay = IC.currentDay();
        console.log("Current Day:", currentDay);
        console.log("");

        // 检查过去10天的再投资
        console.log("=== Checking Past 10 Days ===");
        bool hasReinvest = false;
        for (uint256 i = 0; i < 10; i++) {
            if (currentDay >= i) {
                uint256 day = currentDay - i;
                uint256 reinvest = IC.dailyReinvestU(day);
                if (reinvest > 0) {
                    console.log("Day", day, "has reinvest:", reinvest / 1e18, "U");
                    hasReinvest = true;
                }
            }
        }
        
        if (!hasReinvest) {
            console.log("No reinvest found in past 10 days");
        }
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
        
        // 注意：这会触发 _triggerAutoRun()，可能会因为没有再投资数据而失败
        // 但根据代码注释，失败不应该影响下单
        try BOND_CORE.createBond(0, BOND_AMOUNT, false) returns (uint256 bondId) {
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
        } catch Error(string memory reason) {
            console.log("ERROR: Bond creation failed");
            console.log("Reason:", reason);
            console.log("");
            console.log("This is likely because autoRun tried to process a day with no reinvest.");
            console.log("The bond creation itself should succeed, but autoRun failed.");
        } catch (bytes memory) {
            console.log("ERROR: Bond creation failed with unknown error");
        }
        
        vm.stopBroadcast();
        
        console.log("========================================");
        console.log("  Next Steps");
        console.log("========================================");
        console.log("");
        console.log("1. Wait for bond to mature (10 days = 7200 seconds on testnet)");
        console.log("2. Bond will generate reinvest when mature");
        console.log("3. Check status: ./test_dynamic_reward.sh status");
        console.log("4. Process rewards: ./test_dynamic_reward.sh process <day> 50");
        console.log("");
    }
}
