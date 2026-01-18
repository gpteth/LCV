#!/bin/bash

# 测试动态奖励：先下一单，十天后再下单
# Test dynamic rewards: create first bond, wait 10 days, create second bond

set -e

# 颜色定义
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# 加载环境变量
if [ -f .env ]; then
    source .env
else
    echo -e "${RED}Error: .env file not found${NC}"
    exit 1
fi

# 检查必要的环境变量
if [ -z "$BSC_TESTNET_RPC" ] || [ -z "$PRIVATE_KEY" ]; then
    echo -e "${RED}Error: BSC_TESTNET_RPC or PRIVATE_KEY not set in .env${NC}"
    exit 1
fi

# 显示帮助信息
show_help() {
    echo -e "${BLUE}========================================${NC}"
    echo -e "${BLUE}  Dynamic Reward Two Orders Test${NC}"
    echo -e "${BLUE}========================================${NC}"
    echo ""
    echo "Usage: $0 [command]"
    echo ""
    echo "Commands:"
    echo "  first       - Create first bond (reinvest=true)"
    echo "  second      - Create second bond after 10 days"
    echo "  check       - Check rewards for past 10 days"
    echo "  complete    - Create bond and check all rewards"
    echo "  help        - Show this help message"
    echo ""
    echo "Example workflow:"
    echo "  1. ./test_two_orders.sh first"
    echo "  2. Wait 10 days (or fast forward in test env)"
    echo "  3. ./test_two_orders.sh second"
    echo "  4. ./test_two_orders.sh check"
    echo ""
}

# 创建第一个债券
create_first_bond() {
    echo -e "${GREEN}Creating first bond...${NC}"
    forge script script/test/TestDynamicRewardTwoOrders.s.sol:TestDynamicRewardTwoOrders \
        --rpc-url $BSC_TESTNET_RPC \
        --broadcast \
        -vvvv
}

# 创建第二个债券
create_second_bond() {
    echo -e "${GREEN}Creating second bond...${NC}"
    forge script script/test/TestDynamicRewardComplete.s.sol:TestDynamicRewardComplete \
        --rpc-url $BSC_TESTNET_RPC \
        --broadcast \
        -vvvv
}

# 检查奖励
check_rewards() {
    echo -e "${GREEN}Checking rewards...${NC}"
    forge script script/test/TestDynamicRewardFlow.s.sol:TestDynamicRewardFlow \
        --rpc-url $BSC_TESTNET_RPC \
        -vvvv
}

# 完整测试
complete_test() {
    echo -e "${GREEN}Running complete test...${NC}"
    forge script script/test/TestDynamicRewardComplete.s.sol:TestDynamicRewardComplete \
        --rpc-url $BSC_TESTNET_RPC \
        --broadcast \
        -vvvv
}

# 主逻辑
case "${1:-help}" in
    first)
        create_first_bond
        ;;
    second)
        create_second_bond
        ;;
    check)
        check_rewards
        ;;
    complete)
        complete_test
        ;;
    help|*)
        show_help
        ;;
esac
