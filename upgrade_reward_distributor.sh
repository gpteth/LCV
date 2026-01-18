#!/bin/bash

# RewardDistributor 合约升级脚本
# 用法: ./upgrade_reward_distributor.sh [verify]

set -e

echo "========== RewardDistributor 合约升级 =========="
echo ""

# 检查环境变量
if [ -z "$PRIVATE_KEY" ]; then
    echo "错误: 请设置 PRIVATE_KEY 环境变量"
    exit 1
fi

# BSC Testnet RPC URL
RPC_URL="https://bsc-testnet-rpc.publicnode.com"

echo "1. 编译合约..."
forge build

echo ""
echo "2. 运行升级脚本..."
forge script script/upgrade/UpgradeRewardDistributorLatest.s.sol \
    --rpc-url $RPC_URL \
    --broadcast \
    --verify \
    -vvv

echo ""
echo "3. 升级完成！"

# 如果传入 verify 参数，显示验证指南
if [ "$1" = "verify" ]; then
    echo ""
    echo "========== 源代码验证指南 =========="
    echo ""
    echo "如需手动验证合约源代码，请："
    echo "1. 从上面的输出中找到新部署的实现合约地址"
    echo "2. 获取 BSCScan API Key: https://bscscan.com/apis"
    echo "3. 运行验证命令:"
    echo ""
    echo "forge verify-contract <IMPLEMENTATION_ADDRESS> \\"
    echo "  src/reward/RewardDistributor.sol:RewardDistributor \\"
    echo "  --chain-id 97 \\"
    echo "  --etherscan-api-key <YOUR_API_KEY>"
    echo ""
fi

echo ""
echo "========== 升级完成 =========="
echo "代理合约地址: 0x8cffe15d2bdD6a426d978a800d49a8217505C934"
echo "网络: BSC Testnet (Chain ID: 97)"
echo ""