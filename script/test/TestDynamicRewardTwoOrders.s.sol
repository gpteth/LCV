// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Script, console} from "forge-std/Script.sol";

interface IERC20 {
    function balanceOf(address account) external view returns (uint256);
    function approve(address spender, uint256 amount) external returns (bool);
    function transfer(address to, uint256 amount) external returns (bool);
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
    function dailyReinvestU(uint256 day) external view returns (uint256);
    function triggerDailyRedemption(uint256 day) external;
}

interface IRewardDistributor {
    function dayAvailable(uint256 day) external view returns (uint256);
    function finalizeDay(uint256 day) external;
    function dayFinalized(uint256 day) external view returns (bool);
}

interface ISmallAreaReward {
    function dayTotalPool(uint256 day) external view returns (uint256);
    function dayAvailable(uint256 day) external view returns (uint256);
    function weightsDone(uint256 day) external view returns (bool);
    function computeWeights(uint256 day, uint256 maxUsers) external;
    function distributePending(uint256 day, uint256 maxUsers) external;
    function getLockOrderExplain(uint256 day, address userEOA) external view returns (
        address userWallet,
        uint256 smallAreaU,
        uint256 bonusBps,
        uint256 personalBoostedSmallAreaU,
        uint256 dayTotalWeightedU,
        uint256 rewardU,
        uint256 entitlementLCV,
        uint256 claimedLCV,
        uint256 claimableNowLCV,
        uint256 vestingStartTs,
        uint256 priceU,
        uint256 dayPoolLCV
    );
}

/**
 * @title TestDynamicRewardTwoOrders
 * @notice 测试动态奖励：先下一单，十天后再下单
 * @dev 测试场景：
 *      1. 第一天：用户A创建一个债券（reinvest=true）
 *      2. 等待10天
 *      3. 第11天：用户A再创建一个债券
 *      4. 验证第1-10天的动态奖励分配
 */
contract TestDynamicRewardTwoOrders is Script {
    // BSC Testnet 合约地址
    IERC20 constant USDT = IERC20(0xeF12Fd6a96cc8e46a9Fc4FCcB826808C781606A6);
    IBondCore constant BOND_CORE = IBondCore(0x1A5Ae8b2BaEA753DDfA397e0DADd710a158D23b1);
    IInteractionContract constant IC = IInteractionContract(0x0Bc9765c243b2693DF0FE7b9803660af3E90472a);
    IRewardDistributor constant RD = IRewardDistributor(0x8cffe15d2bdD6a426d978a800d49a8217505C934);
    ISmallAreaReward constant SAR = ISmallAreaReward(0x494e0B721711648210b036c63C0D485a66cfE018);

    address constant REFERRER = address(0);
    uint256 constant BOND_AMOUNT = 500e18; // 500 USDT (min 300 USDT required)

    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);

        console.log("========================================");
        console.log("  Dynamic Reward Two Orders Test");
        console.log("========================================");
        console.log("Tester:", deployer);
        console.log("");

        uint256 currentDay = IC.currentDay();
        console.log("Current Day:", currentDay);
        console.log("");

        // 检查 USDT 余额
        uint256 usdtBalance = USDT.balanceOf(deployer);
        console.log("USDT Balance:", usdtBalance / 1e18, "USDT");
        
        if (usdtBalance < BOND_AMOUNT * 2) {
            console.log("ERROR: Insufficient USDT balance");
            console.log("Need:", (BOND_AMOUNT * 2) / 1e18, "USDT");
            return;
        }

        vm.startBroadcast(deployerPrivateKey);

        // 步骤1：创建第一个债券（packageId=0, useInternal=false）
        console.log("=== Step 1: Create First Bond ===");
        USDT.approve(address(BOND_CORE), BOND_AMOUNT);
        uint256 bondId1 = BOND_CORE.createBond(0, BOND_AMOUNT, false);
        console.log("First Bond Created!");
        console.log("Bond ID:", bondId1);
        console.log("Amount:", BOND_AMOUNT / 1e18, "USDT");
        console.log("Package: 10 Days");
        console.log("Day:", currentDay);
        console.log("");

        vm.stopBroadcast();

        // 显示债券信息
        (
            address owner1,
            uint8 packageId1,
            uint256 principalU1,
            uint256 startTime1,
            uint256 dailyRateWad1,
            uint256 claimedPrincipalU1,
            uint256 claimedInterestU1
        ) = BOND_CORE.bonds(bondId1);

        console.log("Bond Info:");
        console.log("- Owner:", owner1);
        console.log("- PackageId:", packageId1);
        console.log("- Principal:", principalU1 / 1e18, "USDT");
        console.log("- Start Time:", startTime1);
        console.log("- Daily Rate:", dailyRateWad1);
        console.log("- Claimed Principal:", claimedPrincipalU1);
        console.log("");

        console.log("========================================");
        console.log("  Next Steps");
        console.log("========================================");
        console.log("");
        console.log("1. Wait 10 days (or fast forward time in test environment)");
        console.log("");
        console.log("2. Run this script again to create second bond:");
        console.log("   forge script script/test/TestDynamicRewardTwoOrders.s.sol:TestDynamicRewardTwoOrders \\");
        console.log("     --rpc-url $BSC_TESTNET_RPC \\");
        console.log("     --broadcast \\");
        console.log("     -vvvv");
        console.log("");
        console.log("3. Check dynamic rewards for days", currentDay, "to", currentDay + 9);
        console.log("   Use: forge script script/test/TestDynamicRewardFlow.s.sol:TestDynamicRewardFlow \\");
        console.log("     --rpc-url $BSC_TESTNET_RPC");
        console.log("");
        console.log("4. Process rewards for each day:");
        console.log("   ./test_dynamic_reward.sh trigger <day>");
        console.log("   ./test_dynamic_reward.sh finalize <day>");
        console.log("   ./test_dynamic_reward.sh weights <day> 50");
        console.log("   ./test_dynamic_reward.sh distribute <day> 50");
    }
}
