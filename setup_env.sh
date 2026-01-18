#!/bin/bash

# BSC 测试网环境变量配置
# 使用方法：source setup_env.sh

export PRIVATE_KEY=xxx
export BSC_TESTNET_RPC="https://data-seed-prebsc-1-s1.binance.org:8545/"
export BSCSCAN_API_KEY=xxx

# 临时地址配置（测试环境，使用部署者地址）
# 正式环境请替换为 Gnosis Safe 多签地址
export TREASURY_ADDRESS="0x5B38Da6a701c568545dCfcB03FcB875f56beddC4"
export LIQUIDITY_RECEIVER="0x5B38Da6a701c568545dCfcB03FcB875f56beddC4"
export INTERACTION_CONTRACT="0x5B38Da6a701c568545dCfcB03FcB875f56beddC4"

# BSC 测试网 USDT 地址
export USDT_TOKEN="0x337610d27c682E347C9cD60BD4b3b107C9d34dDd"

echo "✅ 环境变量已设置"
echo "部署者地址: 0x5B38Da6a701c568545dCfcB03FcB875f56beddC4"
echo "网络: BSC 测试网"

