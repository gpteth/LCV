#!/bin/bash

# 动态奖励系统测试脚本
# 使用方法：
#   ./test_dynamic_reward.sh status          # 查看状态
#   ./test_dynamic_reward.sh rules           # 验证所有规则
#   ./test_dynamic_reward.sh check <day>     # 查看指定天数状态
#   ./test_dynamic_reward.sh process <day>   # 执行完整流程

source .env

RPC_URL="$BSC_TESTNET_RPC"
PRIVATE_KEY="$PRIVATE_KEY"

case "$1" in
    status)
        echo "=== 查看当前状态 ==="
        forge script script/test/TestDynamicRewardFlow.s.sol:TestDynamicRewardFlow \
            --fork-url "$RPC_URL" \
            -vv
        ;;
    
    rules)
        echo "=== 验证所有动态奖励规则 ==="
        forge script script/test/TestDynamicRewardRules.s.sol:TestDynamicRewardRules \
            --fork-url "$RPC_URL" \
            -vv
        ;;
    
    check)
        if [ -z "$2" ]; then
            echo "用法: $0 check <day>"
            exit 1
        fi
        echo "=== 查看 Day $2 状态 ==="
        forge script script/ProcessDynamicReward.s.sol:ProcessDynamicReward \
            --sig "checkStatus(uint256)" "$2" \
            --fork-url "$RPC_URL" \
            -vv
        ;;
    
    trigger)
        if [ -z "$2" ]; then
            echo "用法: $0 trigger <day>"
            exit 1
        fi
        echo "=== 触发 Day $2 奖励 ==="
        forge script script/ProcessDynamicReward.s.sol:ProcessDynamicReward \
            --sig "trigger(uint256)" "$2" \
            --fork-url "$RPC_URL" \
            --broadcast \
            --private-key "$PRIVATE_KEY" \
            -vv
        ;;
    
    finalize)
        if [ -z "$2" ]; then
            echo "用法: $0 finalize <day>"
            exit 1
        fi
        echo "=== Finalize Day $2 ==="
        forge script script/ProcessDynamicReward.s.sol:ProcessDynamicReward \
            --sig "finalize(uint256)" "$2" \
            --fork-url "$RPC_URL" \
            --broadcast \
            --private-key "$PRIVATE_KEY" \
            -vv
        ;;
    
    weights)
        if [ -z "$2" ] || [ -z "$3" ]; then
            echo "用法: $0 weights <day> <batchSize>"
            exit 1
        fi
        echo "=== 计算 Day $2 权重 (batch=$3) ==="
        forge script script/ProcessDynamicReward.s.sol:ProcessDynamicReward \
            --sig "computeWeights(uint256,uint256)" "$2" "$3" \
            --fork-url "$RPC_URL" \
            --broadcast \
            --private-key "$PRIVATE_KEY" \
            -vv
        ;;
    
    distribute)
        if [ -z "$2" ] || [ -z "$3" ]; then
            echo "用法: $0 distribute <day> <batchSize>"
            exit 1
        fi
        echo "=== 分配 Day $2 奖励 (batch=$3) ==="
        forge script script/ProcessDynamicReward.s.sol:ProcessDynamicReward \
            --sig "distribute(uint256,uint256)" "$2" "$3" \
            --fork-url "$RPC_URL" \
            --broadcast \
            --private-key "$PRIVATE_KEY" \
            -vv
        ;;
    
    process)
        if [ -z "$2" ]; then
            echo "用法: $0 process <day> [batchSize]"
            exit 1
        fi
        BATCH_SIZE=${3:-50}
        echo "=== 执行 Day $2 完整流程 (batch=$BATCH_SIZE) ==="
        forge script script/ProcessDynamicReward.s.sol:ProcessDynamicReward \
            --sig "fullProcess(uint256,uint256)" "$2" "$BATCH_SIZE" \
            --fork-url "$RPC_URL" \
            --broadcast \
            --private-key "$PRIVATE_KEY" \
            -vv
        ;;
    
    *)
        echo "动态奖励系统测试脚本"
        echo ""
        echo "用法:"
        echo "  $0 status                    # 查看当前状态"
        echo "  $0 rules                     # 验证所有动态奖励规则"
        echo "  $0 check <day>               # 查看指定天数状态"
        echo "  $0 trigger <day>             # 触发每日兑付"
        echo "  $0 finalize <day>            # Finalize（拆分奖励）"
        echo "  $0 weights <day> <batch>     # 计算权重"
        echo "  $0 distribute <day> <batch>  # 分配奖励"
        echo "  $0 process <day> [batch]     # 执行完整流程（默认batch=50）"
        echo ""
        echo "示例:"
        echo "  $0 status                    # 查看当前状态"
        echo "  $0 rules                     # 验证所有规则"
        echo "  $0 check 2456448             # 查看 day 2456448 状态"
        echo "  $0 process 2456448 50        # 执行 day 2456448 完整流程"
        exit 1
        ;;
esac
