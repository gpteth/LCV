// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import "forge-std/console.sol";

interface IInteractionContract {
    function currentDay() external view returns (uint256);
    function dailyReinvestU(uint256 day) external view returns (uint256);
    function redeemed(uint256 day) external view returns (bool);
    function autoRRMaxUsers() external view returns (uint256);
    function autoPRMaxUsers() external view returns (uint256);
    function autoNRMaxHolders() external view returns (uint256);
    function autoReleaseLimit() external view returns (uint256);
    function autoBackDays() external view returns (uint256);
}

interface IRewardDistributor {
    function finalized(uint256 day) external view returns (bool);
    function dayPriceU(uint256 day) external view returns (uint256);
    function dayAvailable(uint256 day) external view returns (uint256);
}

interface IReferralReward {
    function dayWalletCount(uint256 day, uint8 kind) external view returns (uint256);
}

interface IPerformanceReward {
    function dayWalletCount(uint256 day) external view returns (uint256);
}

interface INodeReward {
    function dayWalletCount(uint256 day, uint8 kind) external view returns (uint256);
}

interface IBombPool {
    function dayWalletCount(uint256 payoutDay) external view returns (uint256);
}

/**
 * @title MonitorAutoRun
 * @notice 监控奖励系统的自动结算状态
 * 
 * 使用方法：
 * forge script script/MonitorAutoRun.s.sol:MonitorAutoRun \
 *   --sig "run()" --rpc-url $RPC_URL
 */
contract MonitorAutoRun is Script {
    IInteractionContract public interactionContract;
    IRewardDistributor public rewardDistributor;
    IReferralReward public referralReward;
    IPerformanceReward public performanceReward;
    INodeReward public nodeReward;
    IBombPool public bombPool;

    function setUp() public {
        interactionContract = IInteractionContract(vm.envAddress("INTERACTION_CONTRACT"));
        rewardDistributor = IRewardDistributor(vm.envAddress("REWARD_DISTRIBUTOR"));
        
        // 可选模块（如果未设置则跳过）
        try vm.envAddress("REFERRAL_REWARD") returns (address addr) {
            referralReward = IReferralReward(addr);
        } catch {}
        
        try vm.envAddress("PERFORMANCE_REWARD") returns (address addr) {
            performanceReward = IPerformanceReward(addr);
        } catch {}
        
        try vm.envAddress("NODE_REWARD") returns (address addr) {
            nodeReward = INodeReward(addr);
        } catch {}
        
        try vm.envAddress("BOMB_POOL") returns (address addr) {
            bombPool = IBombPool(addr);
        } catch {}
    }

    function run() public view {
        console.log("=== Auto Run Monitoring Dashboard ===");
        console.log("");
        
        uint256 currentDay = interactionContract.currentDay();
        console.log("Current Day:", currentDay);
        console.log("Current Time:", block.timestamp);
        console.log("");
        
        // 显示配置
        _showConfig();
        
        // 显示最近几天的状态
        console.log("=== Recent Days Status ===");
        console.log("");
        
        uint256 backDays = interactionContract.autoBackDays();
        uint256 startDay = currentDay > backDays ? currentDay - backDays : 0;
        
        for (uint256 day = startDay; day < currentDay; day++) {
            _showDayStatus(day);
        }
        
        // 显示待处理的天数
        _showPendingDays(startDay, currentDay);
    }

    function _showConfig() internal view {
        console.log("=== Configuration ===");
        console.log("");
        console.log("autoRRMaxUsers:", interactionContract.autoRRMaxUsers());
        console.log("autoPRMaxUsers:", interactionContract.autoPRMaxUsers());
        console.log("autoNRMaxHolders:", interactionContract.autoNRMaxHolders());
        console.log("autoReleaseLimit:", interactionContract.autoReleaseLimit());
        console.log("autoBackDays:", interactionContract.autoBackDays());
        console.log("");
    }

    function _showDayStatus(uint256 day) internal view {
        console.log("Day %d:", day);
        
        // 基础状态
        uint256 reinvestU = interactionContract.dailyReinvestU(day);
        bool redeemed = interactionContract.redeemed(day);
        bool finalized = rewardDistributor.finalized(day);
        
        console.log("  Reinvest U: %d U", reinvestU / 1e18);
        console.log("  Redeemed: %s", redeemed ? "Yes" : "No");
        console.log("  Finalized: %s", finalized ? "Yes" : "No");
        
        if (finalized) {
            uint256 priceU = rewardDistributor.dayPriceU(day);
            uint256 available = rewardDistributor.dayAvailable(day);
            console.log("  Price U: %d U/LCV", priceU / 1e18);
            console.log("  Available: %d LCV", available / 1e18);
            
            // 显示各模块的钱包数量
            if (address(referralReward) != address(0)) {
                uint256 rrDirect = referralReward.dayWalletCount(day, 2);
                uint256 rrIndirect = referralReward.dayWalletCount(day, 3);
                console.log("  RR Wallets: %d (direct) + %d (indirect)", rrDirect, rrIndirect);
            }
            
            if (address(performanceReward) != address(0)) {
                uint256 prWallets = performanceReward.dayWalletCount(day);
                console.log("  PR Wallets: %d", prWallets);
            }
            
            if (address(nodeReward) != address(0)) {
                uint256 nrSmall = nodeReward.dayWalletCount(day, 0);
                uint256 nrBig = nodeReward.dayWalletCount(day, 1);
                console.log("  NR Wallets: %d (small) + %d (big)", nrSmall, nrBig);
            }
            
            if (address(bombPool) != address(0)) {
                uint256 bpWallets = bombPool.dayWalletCount(day + 1);
                console.log("  BP Wallets: %d (payout day %d)", bpWallets, day + 1);
            }
        }
        
        console.log("");
    }

    function _showPendingDays(uint256 startDay, uint256 currentDay) internal view {
        console.log("=== Pending Actions ===");
        console.log("");
        
        bool hasPending = false;
        
        for (uint256 day = startDay; day < currentDay; day++) {
            uint256 reinvestU = interactionContract.dailyReinvestU(day);
            bool redeemed = interactionContract.redeemed(day);
            bool finalized = rewardDistributor.finalized(day);
            
            if (reinvestU > 0 && !redeemed) {
                console.log("Day %d: Needs redemption (reinvest: %d U)", day, reinvestU / 1e18);
                hasPending = true;
            }
            
            if (redeemed && !finalized) {
                console.log("Day %d: Needs finalization", day);
                hasPending = true;
            }
        }
        
        if (!hasPending) {
            console.log("No pending actions. All days are up to date!");
        }
        
        console.log("");
        console.log("=== Trigger Commands ===");
        console.log("");
        
        if (currentDay > 0) {
            console.log("Trigger settlement for yesterday (day %d):", currentDay - 1);
            console.log("  cast send $INTERACTION_CONTRACT \"autoRunForDay(uint256,uint256)\" %d 30 \\", currentDay - 1);
            console.log("    --rpc-url $RPC_URL --private-key $PRIVATE_KEY");
            console.log("");
            
            console.log("Trigger settlement for all pending days:");
            console.log("  cast send $INTERACTION_CONTRACT \"autoRun(uint256)\" 100 \\");
            console.log("    --rpc-url $RPC_URL --private-key $PRIVATE_KEY");
            console.log("");
        }
    }

    /**
     * @notice 检查特定天数的详细状态
     */
    function checkDay(uint256 day) public view {
        console.log("=== Detailed Status for Day %d ===", day);
        console.log("");
        
        _showDayStatus(day);
        
        // 显示更多细节
        uint256 reinvestU = interactionContract.dailyReinvestU(day);
        bool redeemed = interactionContract.redeemed(day);
        bool finalized = rewardDistributor.finalized(day);
        
        console.log("=== Next Steps ===");
        console.log("");
        
        if (reinvestU == 0) {
            console.log("No reinvestment recorded for this day.");
            console.log("Settlement cannot proceed without reinvestment data.");
        } else if (!redeemed) {
            console.log("1. Call triggerDailyRedemption(%d)", day);
            console.log("   This will buy LCV and send to RewardDistributor");
        } else if (!finalized) {
            console.log("1. Call finalizeDay(%d)", day);
            console.log("   This will split rewards to modules");
        } else {
            console.log("Day is fully processed!");
            console.log("Rewards are being released to users.");
        }
        
        console.log("");
    }
}
