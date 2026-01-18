#!/bin/bash
# 快速升级合约脚本
# 用法: ./quick_upgrade.sh <合约名> <代理地址>
# 示例: ./quick_upgrade.sh BombPool 0x20c3B3e0a85C540db4AF347eB7C2fE0efF83Dc2D

set -e

cd "/Users/xbl/Desktop/xbl-work/LCV- project"
source setup_env.sh

CONTRACT_NAME=${1:-"BombPool"}
PROXY_ADDRESS=${2:-"0x20c3B3e0a85C540db4AF347eB7C2fE0efF83Dc2D"}

# 根据合约名确定路径
case $CONTRACT_NAME in
  BondCore)
    CONTRACT_PATH="src/bond/BondCore.sol:BondCore"
    ;;
  BombPool)
    CONTRACT_PATH="src/reward/BombPool.sol:BombPool"
    ;;
  PerformanceReward)
    CONTRACT_PATH="src/reward/PerformanceReward.sol:PerformanceReward"
    ;;
  ReferralReward)
    CONTRACT_PATH="src/reward/ReferralReward.sol:ReferralReward"
    ;;
  InteractionContract)
    CONTRACT_PATH="src/interaction/InteractionContract.sol:InteractionContract"
    ;;
  Treasury)
    CONTRACT_PATH="src/core/Treasury.sol:Treasury"
    ;;
  *)
    echo "未知合约: $CONTRACT_NAME"
    exit 1
    ;;
esac

echo "======================================"
echo "  快速升级: $CONTRACT_NAME"
echo "  代理地址: $PROXY_ADDRESS"
echo "======================================"

# Step 1: 快速编译
echo ""
echo "Step 1: 快速编译..."
time forge build --skip test --skip script

# Step 2: 部署新实现
echo ""
echo "Step 2: 部署新实现..."
DEPLOY_OUTPUT=$(forge create $CONTRACT_PATH \
  --rpc-url $BSC_TESTNET_RPC \
  --private-key 0x$PRIVATE_KEY \
  --legacy \
  --gas-price 10000000000 \
  2>&1)

NEW_IMPL=$(echo "$DEPLOY_OUTPUT" | grep "Deployed to:" | awk '{print $3}')
echo "新实现地址: $NEW_IMPL"

# Step 3: 升级代理
echo ""
echo "Step 3: 升级代理..."
cast send $PROXY_ADDRESS \
  "upgradeToAndCall(address,bytes)" $NEW_IMPL 0x \
  --rpc-url $BSC_TESTNET_RPC \
  --private-key 0x$PRIVATE_KEY \
  --legacy \
  --gas-price 10000000000 \
  > /dev/null

echo ""
echo "======================================"
echo "  ✅ 升级成功!"
echo "  新实现: $NEW_IMPL"
echo "======================================"

