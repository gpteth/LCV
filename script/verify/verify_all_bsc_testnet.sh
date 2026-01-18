#!/bin/bash
# 批量验证 BSC 测试网合约
# 使用前需要设置环境变量：
#   export BSCSCAN_API_KEY=your_api_key
#   export PRIVATE_KEY=your_private_key
#
# 获取 API Key: https://testnet.bscscan.com/myapikey

set -e

# 检查 API Key
if [ -z "$BSCSCAN_API_KEY" ]; then
    echo "❌ 请先设置 BSCSCAN_API_KEY 环境变量"
    echo "   获取地址: https://testnet.bscscan.com/myapikey"
    exit 1
fi

RPC_URL="https://bsc-testnet-rpc.publicnode.com"
CHAIN_ID=97
VERIFIER_URL="https://api-testnet.bscscan.com/api"

echo "=== BSC Testnet 合约验证 ==="
echo "Chain ID: $CHAIN_ID"
echo ""

# 验证函数
verify_contract() {
    local name=$1
    local address=$2
    local contract_path=$3
    local constructor_args=$4
    
    echo "📝 验证 $name ($address)..."
    
    if [ -z "$constructor_args" ]; then
        forge verify-contract \
            --chain-id $CHAIN_ID \
            --verifier-url $VERIFIER_URL \
            --etherscan-api-key $BSCSCAN_API_KEY \
            --watch \
            $address \
            $contract_path \
            || echo "⚠️ $name 验证失败或已验证"
    else
        forge verify-contract \
            --chain-id $CHAIN_ID \
            --verifier-url $VERIFIER_URL \
            --etherscan-api-key $BSCSCAN_API_KEY \
            --watch \
            --constructor-args $constructor_args \
            $address \
            $contract_path \
            || echo "⚠️ $name 验证失败或已验证"
    fi
    
    echo ""
}

# ============================================
# Token 合约（实现）
# ============================================
echo "=== 1. Token 合约 ==="

verify_contract "USDTToken" \
    "0x68eE48DC603c67a9f10598f513fF3A5696Eb51A1" \
    "src/tokens/USDTToken.sol:USDTToken"

verify_contract "EPHToken" \
    "0xAa3ec111264769D9D03e4d57E6c14Dd6ed3A7890" \
    "src/tokens/EPHToken.sol:EPHToken"

verify_contract "LCVToken" \
    "0x36d4bD9b79fA9F4f337EB11a6879c4A8621A377a" \
    "src/tokens/LCVToken.sol:LCVToken"

# ============================================
# 核心合约
# ============================================
echo "=== 2. 核心合约 ==="

verify_contract "Treasury" \
    "0x6cb7f364E822ef81276aCb83fd6D1D235b8d47EB" \
    "src/core/Treasury.sol:Treasury"

verify_contract "MockOracleLCVUSDT (PriceOracle)" \
    "0x991810cdC43B7521715ce9E3A6fE1B7F62870b95" \
    "test/mocks/MockOracleLCVUSDT.sol:MockOracleLCVUSDT"

verify_contract "TimeConfig" \
    "0x5B4CbE2aa2EAb6E9fA7eA2324F9E5A87f4468fc5" \
    "src/core/TimeConfig.sol:TimeConfig"

# ============================================
# Account 合约
# ============================================
echo "=== 3. Account 合约 ==="

verify_contract "UserWallet (Impl)" \
    "0xBf684874c604cf54dD817e27B15d61B748c05A3a" \
    "src/account/UserWallet.sol:UserWallet"

verify_contract "UserWalletFactory" \
    "0x3D81ccD290FB1E99dA4a19dEa75a9C17d0e7E623" \
    "src/account/UserWalletFactory.sol:UserWalletFactory"

verify_contract "AccountManager" \
    "0xE031103E02644757B7b1215Ab7e92f2eB06CAD83" \
    "src/account/AccountManager.sol:AccountManager"

# ============================================
# Node 合约
# ============================================
echo "=== 4. Node 合约 ==="

verify_contract "NodeManager" \
    "0x58fF3eA63ce0543c2fc16FEa64ee2f6266c52EdA" \
    "src/node/NodeManager.sol:NodeManager"

verify_contract "BuyNode" \
    "0xD045812F3C5c0A6D7d4482D31c94887EF8124e5F" \
    "src/node/BuyNode.sol:BuyNode"

verify_contract "ThreeBuyNode" \
    "0x6F4818B8F7Fa43fA838645c7cbB7083a67a4187C" \
    "src/node/ThreeBuyNode.sol:ThreeBuyNode"

# ============================================
# Bond 合约
# ============================================
echo "=== 5. Bond 合约 ==="

verify_contract "BondPackages" \
    "0xE408D9DFc1fe466Bd1e9627380224373b232f852" \
    "src/bond/BondPackages.sol:BondPackages"

verify_contract "BondCore" \
    "0x21a2956ef20e86aaC12FE2258ED3f6fa8c8872D1" \
    "src/bond/BondCore.sol:BondCore"

# ============================================
# Interaction 合约
# ============================================
echo "=== 6. Interaction 合约 ==="

verify_contract "InteractionContract" \
    "0x30210D3bA1eDb3F09D853bFA41dFc4fefcd118cD" \
    "src/interaction/InteractionContract.sol:InteractionContract"

verify_contract "LiquidityManager" \
    "0xEAB448872768D78d3851c24CA714cC953E6Fbc6c" \
    "src/liquidity/LiquidityManager.sol:LiquidityManager"

# ============================================
# Reward 合约
# ============================================
echo "=== 7. Reward 合约 ==="

verify_contract "RewardDistributor" \
    "0x26e2e9076E0d149dc680C2b996B383058A934bC0" \
    "src/reward/RewardDistributor.sol:RewardDistributor"

verify_contract "OnchainRewardsController" \
    "0xddFd8b4d2562e7574c106b551367efe8D5426206" \
    "src/reward/OnchainRewardsController.sol:OnchainRewardsController"

verify_contract "ReferralReward" \
    "0x9666BbAeA74142403900A06390d95f8E85F75bf9" \
    "src/reward/ReferralReward.sol:ReferralReward"

verify_contract "PerformanceReward" \
    "0x3D4716687a3D41409830D7F04BD5960957CdB8c2" \
    "src/reward/PerformanceReward.sol:PerformanceReward"

verify_contract "NodeReward" \
    "0x1dd4E7d28e83d84819e7291cd5E76a166F237098" \
    "src/reward/NodeReward.sol:NodeReward"

verify_contract "BombPool" \
    "0x20c3B3e0a85C540db4AF347eB7C2fE0efF83Dc2D" \
    "src/reward/BombPool.sol:BombPool"

echo ""
echo "=== 验证完成 ==="
echo "查看结果: https://testnet.bscscan.com"

