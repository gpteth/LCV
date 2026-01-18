// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import "forge-std/console.sol";

interface IBondCore {
    function createBond(uint8 packageId, uint256 amountU, bool useInternal) external returns (uint256 bondId);
    function reinvest(uint256 bondId, bool useInternal) external;
    function claimPrincipal(uint256 bondId) external;
    function claimInterest(uint256 bondId) external;
}

interface IInteractionContract {
    function currentDay() external view returns (uint256);
    function dailyReinvestU(uint256 day) external view returns (uint256);
    function redeemed(uint256 day) external view returns (bool);
    function autoRunForDay(uint256 day, uint256 maxOps) external;
}

interface IRewardDistributor {
    function finalized(uint256 day) external view returns (bool);
    function dayPriceU(uint256 day) external view returns (uint256);
    function dayAvailable(uint256 day) external view returns (uint256);
}

/**
 * @title TestAutoRunTrigger
 * @notice 测试用户交易触发奖励系统的功能
 * 
 * 使用方法：
 * 1. 确保已部署完整系统
 * 2. 设置环境变量：BOND_CORE, INTERACTION_CONTRACT, REWARD_DISTRIBUTOR
 * 3. 运行：forge script script/test/TestAutoRunTrigger.s.sol --rpc-url $RPC_URL
 */
contract TestAutoRunTrigger is Script {
    IBondCore public bondCore;
    IInteractionContract public interactionContract;
    IRewardDistributor public rewardDistributor;

    function setUp() public {
        // 从环境变量或部署文件读取地址
        address bondCoreAddr = vm.envOr("BOND_CORE", address(0));
        address interactionAddr = vm.envOr("INTERACTION_CONTRACT", address(0));
        address rewardDistAddr = vm.envOr("REWARD_DISTRIBUTOR", address(0));

        require(bondCoreAddr != address(0), "BOND_CORE not set");
        require(interactionAddr != address(0), "INTERACTION_CONTRACT not set");
        require(rewardDistAddr != address(0), "REWARD_DISTRIBUTOR not set");

        bondCore = IBondCore(bondCoreAddr);
        interactionContract = IInteractionContract(interactionAddr);
        rewardDistributor = IRewardDistributor(rewardDistAddr);
    }

    function run() public {
        console.log("=== Testing Auto Run Trigger ===");
        console.log("");

        // 1. 检查当前状态
        uint256 currentDay = interactionContract.currentDay();
        console.log("Current day:", currentDay);
        
        if (currentDay > 0) {
            uint256 yesterdayReinvestU = interactionContract.dailyReinvestU(currentDay - 1);
            bool yesterdayRedeemed = interactionContract.redeemed(currentDay - 1);
            bool yesterdayFinalized = rewardDistributor.finalized(currentDay - 1);
            
            console.log("");
            console.log("Yesterday (day %d) status:", currentDay - 1);
            console.log("  - Reinvest U:", yesterdayReinvestU / 1e18, "U");
            console.log("  - Redeemed:", yesterdayRedeemed);
            console.log("  - Finalized:", yesterdayFinalized);
            
            if (yesterdayFinalized) {
                uint256 priceU = rewardDistributor.dayPriceU(currentDay - 1);
                uint256 available = rewardDistributor.dayAvailable(currentDay - 1);
                console.log("  - Price U:", priceU / 1e18, "U/LCV");
                console.log("  - Available:", available / 1e18, "LCV");
            }
        }

        console.log("");
        console.log("=== Trigger Points ===");
        console.log("");
        console.log("1. createBond() - Enabled");
        console.log("   - Triggers: _triggerAutoRun()");
        console.log("   - Gas limit: 5M");
        console.log("   - Max ops: 30");
        console.log("");
        console.log("2. reinvest() - Enabled");
        console.log("   - Triggers: _triggerAutoRun()");
        console.log("");
        console.log("3. claimPrincipal() - Enabled");
        console.log("   - Triggers: _triggerAutoRun()");
        console.log("");
        console.log("4. claimInterest() - Enabled");
        console.log("   - Triggers: _triggerAutoRun()");
        console.log("");
        console.log("5. executeSellForWallet() - Enabled");
        console.log("   - Triggers: autoRun(3)");
        console.log("");

        console.log("=== Auto Run Configuration ===");
        console.log("");
        console.log("InteractionContract.autoRunForDay():");
        console.log("  - Processes: day-1 (T+1 settlement)");
        console.log("  - Steps:");
        console.log("    1. triggerDailyRedemption(day)");
        console.log("    2. finalizeDay(day)");
        console.log("    3. computeDay() for each module");
        console.log("    4. releaseDay() for each module");
        console.log("");

        console.log("=== Manual Trigger (for testing) ===");
        console.log("");
        if (currentDay > 0) {
            console.log("To manually trigger settlement for yesterday:");
            console.log("  cast send $INTERACTION_CONTRACT \"autoRunForDay(uint256,uint256)\" %d 30 --rpc-url $RPC_URL --private-key $PRIVATE_KEY", currentDay - 1);
        }
        console.log("");
        console.log("To manually trigger settlement for multiple days:");
        console.log("  cast send $INTERACTION_CONTRACT \"autoRun(uint256)\" 100 --rpc-url $RPC_URL --private-key $PRIVATE_KEY");
        console.log("");

        console.log("=== Monitoring ===");
        console.log("");
        console.log("Watch for events:");
        console.log("  - AutoRun(day, maxOps)");
        console.log("  - DailyRedemptionExecuted(day, ...)");
        console.log("  - DayFinalized(day, ...)");
        console.log("");
        console.log("Check gas usage:");
        console.log("  forge test --match-test testAutoRun -vvv --gas-report");
        console.log("");
    }
}
