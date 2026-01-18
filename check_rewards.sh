#!/bin/bash
# 检查奖励状态的脚本

cd "/Users/xbl/Desktop/xbl-work/LCV- project"
source setup_env.sh

# 合约地址
IC="0x30210D3bA1eDb3F09D853bFA41dFc4fefcd118cD"
RD="0x26e2e9076E0d149dc680C2b996B383058A934bC0"
RR="0x9666BbAeA74142403900A06390d95f8E85F75bf9"
PR="0x3D4716687a3D41409830D7F04BD5960957CdB8c2"
TC="0x5B4CbE2aa2EAb6E9fA7eA2324F9E5A87f4468fc5"

echo "======================================"
echo "       奖励状态检查"
echo "======================================"
echo ""

# 当前 day
CURRENT_DAY=$(cast call $IC "currentDay()(uint256)" --rpc-url $BSC_TESTNET_RPC 2>/dev/null)
echo "📅 当前 day: $CURRENT_DAY"

# 昨天的 day
YESTERDAY=$((CURRENT_DAY - 1))
echo "📅 昨天 day: $YESTERDAY"
echo ""

echo "=== 昨天 (day=$YESTERDAY) 的状态 ==="
echo ""

# InteractionContract
echo "InteractionContract:"
REINVEST=$(cast call $IC "dailyReinvestU(uint256)(uint256)" $YESTERDAY --rpc-url $BSC_TESTNET_RPC 2>/dev/null)
REDEEMED=$(cast call $IC "redeemed(uint256)(bool)" $YESTERDAY --rpc-url $BSC_TESTNET_RPC 2>/dev/null)
echo "  dailyReinvestU: $REINVEST"
echo "  redeemed: $REDEEMED"
echo ""

# RewardDistributor
echo "RewardDistributor:"
FINALIZED=$(cast call $RD "finalized(uint256)(bool)" $YESTERDAY --rpc-url $BSC_TESTNET_RPC 2>/dev/null)
DAY_AVAILABLE=$(cast call $RD "dayAvailable(uint256)(uint256)" $YESTERDAY --rpc-url $BSC_TESTNET_RPC 2>/dev/null)
echo "  finalized: $FINALIZED"
echo "  dayAvailable: $DAY_AVAILABLE"
echo ""

# PerformanceReward (小区)
echo "PerformanceReward (小区收益):"
PR_PRICE=$(cast call $PR "dayPriceU(uint256)(uint256)" $YESTERDAY --rpc-url $BSC_TESTNET_RPC 2>/dev/null)
PR_POOL=$(cast call $PR "dayTotalPool(uint256)(uint256)" $YESTERDAY --rpc-url $BSC_TESTNET_RPC 2>/dev/null)
PR_VESTING=$(cast call $PR "dayVestingStart(uint256)(uint256)" $YESTERDAY --rpc-url $BSC_TESTNET_RPC 2>/dev/null)
PR_WEIGHTED=$(cast call $PR "dayTotalWeighted(uint256)(uint256)" $YESTERDAY --rpc-url $BSC_TESTNET_RPC 2>/dev/null)
echo "  dayPriceU: $PR_PRICE"
echo "  dayTotalPool: $PR_POOL"
echo "  dayVestingStart: $PR_VESTING"
echo "  dayTotalWeighted: $PR_WEIGHTED"
echo ""

# ReferralReward (推广)
echo "ReferralReward (推广收益):"
RR_PRICE=$(cast call $RR "dayPriceU(uint256)(uint256)" $YESTERDAY --rpc-url $BSC_TESTNET_RPC 2>/dev/null)
RR_VESTING=$(cast call $RR "dayVestingStart(uint256)(uint256)" $YESTERDAY --rpc-url $BSC_TESTNET_RPC 2>/dev/null)
echo "  dayPriceU: $RR_PRICE"
echo "  dayVestingStart: $RR_VESTING"
echo ""

echo "======================================"
echo "如果 dayVestingStart > 0，说明 notifyDay 已执行 ✅"
echo "如果 dayVestingStart = 0，说明流程未完成 ❌"
echo "======================================"

