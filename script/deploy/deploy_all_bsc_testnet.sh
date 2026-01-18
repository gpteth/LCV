#!/usr/bin/env bash
set -euo pipefail

# ============================================================
# BSC 测试网：完整部署所有合约
#
# 部署顺序：
# 1. Token (EPH, LCV)
# 2. Oracle (需要先创建池子)
# 3. Full B2 (Bond + Rewards + Interaction)
# 4. NodeManager + NodeReward
# 5. Node Shop (BuyNode, ThreeBuyNode) - 可选
#
# 用法：
# 1) 创建环境变量文件
#    cp env.bsc_testnet.example .env.bsc_testnet.local
#    或
#    cp .env.bsc_testnet.example .env.bsc_testnet.local
# 2) 编辑 .env.bsc_testnet.local 填好参数
# 3) 运行
#    bash script/deploy/deploy_all_bsc_testnet.sh
#
# 可选参数：
# - ENV_FILE=/path/to/file   指定环境变量文件
# - SKIP_TOKEN=1             跳过 Token 部署（如果已部署）
# - SKIP_ORACLE=1            跳过 Oracle 部署（如果已部署）
# - SKIP_FULLB2=1            跳过 FullB2 部署（如果已部署）
# - SKIP_NODE=1              跳过 Node 相关部署
# - SKIP_NODE_SHOP=1         跳过 Node Shop 部署
# - VERIFY=1                 开启合约验证（需要 BSCSCAN_API_KEY）
# - DRY_RUN=1                仅打印命令，不执行
# ============================================================

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT_DIR"

ENV_FILE="${ENV_FILE:-}"
if [[ -z "$ENV_FILE" ]]; then
  if [[ -f "$ROOT_DIR/.env.bsc_testnet.local" ]]; then
    ENV_FILE="$ROOT_DIR/.env.bsc_testnet.local"
  elif [[ -f "$ROOT_DIR/.env" ]]; then
    ENV_FILE="$ROOT_DIR/.env"
  else
    echo "ERROR: 找不到环境变量文件"
    echo "请创建 .env.bsc_testnet.local 或设置 ENV_FILE 环境变量"
    exit 1
  fi
fi

if [[ -n "$ENV_FILE" ]]; then
  echo "== 加载环境变量 =="
  echo "ENV_FILE=$ENV_FILE"
  # shellcheck disable=SC1090
  source "$ENV_FILE"
  # 导出所有需要的环境变量给 forge script
  export PRIVATE_KEY
  export OWNER
  export TREASURY_ADDRESS
  export LIQUIDITY_RECEIVER
  export INTERACTION_CONTRACT
  export EPH_TOKEN
  export LCV_TOKEN
  export USDT_TOKEN
  export EPH_USDT_POOL
  export LCV_EPH_PAIR
  export PRICE_ORACLE
  export PANCAKE_V2_ROUTER
  export SLIPPAGE_BPS
  export BIG_NODE_RECEIVER
  export SMALL_NODE_RECEIVER
fi

need() {
  local k="$1"
  if [[ -z "${!k:-}" ]]; then
    echo "ERROR: 缺少环境变量: $k"
    exit 1
  fi
}

RPC_URL="${RPC_URL:-bsc_testnet}"
VERIFY="${VERIFY:-0}"
DRY_RUN="${DRY_RUN:-0}"
SKIP_TOKEN="${SKIP_TOKEN:-0}"
SKIP_ORACLE="${SKIP_ORACLE:-0}"
SKIP_FULLB2="${SKIP_FULLB2:-0}"
SKIP_NODE="${SKIP_NODE:-0}"
SKIP_NODE_SHOP="${SKIP_NODE_SHOP:-0}"

# 转换私钥格式
if [[ -n "${PRIVATE_KEY_HEX:-}" ]]; then
  if [[ "${PRIVATE_KEY_HEX}" != 0x* ]]; then
    echo "ERROR: PRIVATE_KEY_HEX 必须以 0x 开头"
    exit 1
  fi
  PRIVATE_KEY="$(cast to-dec "$PRIVATE_KEY_HEX")"
  export PRIVATE_KEY
fi

DEPLOYER_ADDR="$(cast wallet address --private-key "$PRIVATE_KEY_HEX")"
echo "== 部署配置 =="
echo "部署者地址: $DEPLOYER_ADDR"
echo "RPC: $RPC_URL"
echo "Chain ID: $(cast chain-id --rpc-url "$RPC_URL")"
echo ""

# 检查余额
BALANCE=$(cast balance "$DEPLOYER_ADDR" --rpc-url "$RPC_URL")
BALANCE_BNB=$(echo "scale=4; $BALANCE / 1000000000000000000" | bc)
echo "部署者余额: $BALANCE_BNB BNB"
if (( $(echo "$BALANCE_BNB < 0.1" | bc -l) )); then
  echo "WARNING: 余额可能不足，建议至少 0.1 BNB"
fi
echo ""

COMMON_ARGS=(--rpc-url "$RPC_URL" -vv)
VERIFY_ARGS=()
if [[ "${VERIFY:-0}" == "1" ]]; then
  if [[ -z "${BSCSCAN_API_KEY:-}" ]]; then
    echo "ERROR: VERIFY=1 需要设置 BSCSCAN_API_KEY"
    exit 1
  fi
  VERIFY_ARGS=(--verify --etherscan-api-key "$BSCSCAN_API_KEY")
fi

DEPLOYMENTS_JSON="${DEPLOYMENTS_JSON:-$ROOT_DIR/deployments.bsc_testnet.json}"

# 辅助函数：从 JSON 读取地址
py_get() {
  python3 - "$DEPLOYMENTS_JSON" "$1" <<'PY'
import json,sys
try:
  obj=json.load(open(sys.argv[1]))
  print(obj.get(sys.argv[2],"") or "0x0000000000000000000000000000000000000000")
except:
  print("0x0000000000000000000000000000000000000000")
PY
}

# 辅助函数：更新 JSON
py_set() {
  python3 - "$DEPLOYMENTS_JSON" "$@" <<'PY'
import json,sys
path=sys.argv[1]
try:
  obj=json.load(open(path))
except:
  obj={}
for i in range(2, len(sys.argv), 2):
  key=sys.argv[i]
  val=sys.argv[i+1]
  obj[key]=val
with open(path,"w") as f:
  json.dump(obj,f,indent=2,ensure_ascii=False)
  f.write("\n")
PY
}

# 创建 deployments JSON 文件（如果不存在）
if [[ ! -f "$DEPLOYMENTS_JSON" ]]; then
  echo "{}" > "$DEPLOYMENTS_JSON"
fi

# ============================================================
# 步骤 1: 部署 Token (EPH, LCV)
# ============================================================
if [[ "$SKIP_TOKEN" != "1" ]]; then
  echo "== 步骤 1: 部署 Token =="
  need PRIVATE_KEY
  need TREASURY_ADDRESS
  need LIQUIDITY_RECEIVER
  need INTERACTION_CONTRACT
  
  CMD=(forge script script/deploy/01_DeployTokens.s.sol:DeployTokens "${COMMON_ARGS[@]}" --broadcast)
  if [[ ${#VERIFY_ARGS[@]} -gt 0 ]]; then
    CMD+=("${VERIFY_ARGS[@]}")
  fi
  
  if [[ "$DRY_RUN" == "1" ]]; then
    echo "DRY_RUN: 将执行:"
    printf ' %q' "${CMD[@]}"
    echo ""
  else
    "${CMD[@]}"
    
    # 从输出或部署文件读取地址
    if [[ -f "$ROOT_DIR/deployments/milestone1.json" ]]; then
      EPH_TOKEN=$(py_get "$ROOT_DIR/deployments/milestone1.json" "EPHToken")
      LCV_TOKEN=$(py_get "$ROOT_DIR/deployments/milestone1.json" "LCVToken")
      py_set "$DEPLOYMENTS_JSON" "EPH_TOKEN" "$EPH_TOKEN" "LCV_TOKEN" "$LCV_TOKEN"
      echo "已保存 Token 地址到 $DEPLOYMENTS_JSON"
    fi
  fi
  echo ""
else
  echo "== 跳过 Token 部署 =="
  EPH_TOKEN=$(py_get "EPH_TOKEN")
  LCV_TOKEN=$(py_get "LCV_TOKEN")
  if [[ "$EPH_TOKEN" == "0x0000000000000000000000000000000000000000" ]]; then
    need EPH_TOKEN
    EPH_TOKEN="$EPH_TOKEN"
  fi
  if [[ "$LCV_TOKEN" == "0x0000000000000000000000000000000000000000" ]]; then
    need LCV_TOKEN
    LCV_TOKEN="$LCV_TOKEN"
  fi
  echo "使用已有 Token: EPH=$EPH_TOKEN, LCV=$LCV_TOKEN"
  echo ""
fi

# ============================================================
# 步骤 2: 部署 Oracle
# ============================================================
if [[ "$SKIP_ORACLE" != "1" ]]; then
  echo "== 步骤 2: 部署 Oracle =="
  echo "注意: 部署 Oracle 前，请确保已创建以下池子："
  echo "  - EPH-USDT v3 池"
  echo "  - LCV-EPH v2 Pair"
  echo ""
  read -p "是否已创建池子？(y/n) " -n 1 -r
  echo ""
  if [[ ! $REPLY =~ ^[Yy]$ ]]; then
    echo "请先创建池子，然后重新运行此脚本（使用 SKIP_TOKEN=1 SKIP_ORACLE=0）"
    exit 1
  fi
  
  need PRIVATE_KEY
  need EPH_TOKEN
  need USDT_TOKEN
  need LCV_TOKEN
  need EPH_USDT_POOL
  need LCV_EPH_PAIR
  
  CMD=(forge script script/deploy/02_DeployOracle.s.sol:DeployOracle "${COMMON_ARGS[@]}" --broadcast)
  if [[ ${#VERIFY_ARGS[@]} -gt 0 ]]; then
    CMD+=("${VERIFY_ARGS[@]}")
  fi
  
  if [[ "$DRY_RUN" == "1" ]]; then
    echo "DRY_RUN: 将执行:"
    printf ' %q' "${CMD[@]}"
    echo ""
  else
    "${CMD[@]}"
    
    if [[ -f "$ROOT_DIR/deployments/oracle.json" ]]; then
      PRICE_ORACLE=$(py_get "$ROOT_DIR/deployments/oracle.json" "PriceOracle")
      py_set "$DEPLOYMENTS_JSON" "PRICE_ORACLE" "$PRICE_ORACLE"
      echo "已保存 Oracle 地址到 $DEPLOYMENTS_JSON"
    fi
  fi
  echo ""
else
  echo "== 跳过 Oracle 部署 =="
  PRICE_ORACLE=$(py_get "PRICE_ORACLE")
  if [[ "$PRICE_ORACLE" == "0x0000000000000000000000000000000000000000" ]]; then
    need PRICE_ORACLE
    PRICE_ORACLE="$PRICE_ORACLE"
  fi
  echo "使用已有 Oracle: $PRICE_ORACLE"
  echo ""
fi

# ============================================================
# 步骤 3: 部署 Full B2
# ============================================================
if [[ "$SKIP_FULLB2" != "1" ]]; then
  echo "== 步骤 3: 部署 Full B2 (Bond + Rewards + Interaction) =="
  need PRIVATE_KEY
  need OWNER
  need TREASURY_ADDRESS
  need EPH_TOKEN
  need LCV_TOKEN
  need PRICE_ORACLE
  need LCV_EPH_PAIR
  
  CMD=(forge script script/deploy/05_DeployFull_Bond_B2.s.sol:DeployFullBondB2 "${COMMON_ARGS[@]}" --broadcast)
  if [[ ${#VERIFY_ARGS[@]} -gt 0 ]]; then
    CMD+=("${VERIFY_ARGS[@]}")
  fi
  
  if [[ "$DRY_RUN" == "1" ]]; then
    echo "DRY_RUN: 将执行:"
    printf ' %q' "${CMD[@]}"
    echo ""
  else
    "${CMD[@]}"
    
    # 从输出文件读取地址
    if [[ -f "$ROOT_DIR/testdata/deploy_full_bond_b2.json" ]]; then
      # 读取所有地址并更新到 deployments.json
      python3 - "$ROOT_DIR/testdata/deploy_full_bond_b2.json" "$DEPLOYMENTS_JSON" <<'PY'
import json,sys
with open(sys.argv[1]) as f:
  fullb2=json.load(f)
with open(sys.argv[2]) as f:
  deployments=json.load(f)
deployments.update(fullb2)
with open(sys.argv[2],"w") as f:
  json.dump(deployments,f,indent=2,ensure_ascii=False)
  f.write("\n")
print("已合并 FullB2 地址到", sys.argv[2])
PY
    fi
  fi
  echo ""
else
  echo "== 跳过 FullB2 部署 =="
  echo ""
fi

# ============================================================
# 步骤 4: 部署 NodeManager + NodeReward
# ============================================================
if [[ "$SKIP_NODE" != "1" ]]; then
  echo "== 步骤 4: 部署 NodeManager + NodeReward =="
  need PRIVATE_KEY
  
  # 从 deployments.json 读取依赖地址
  AM=$(py_get "AccountManager")
  IC=$(py_get "InteractionContract")
  RD=$(py_get "RewardDistributor")
  LCV=$(py_get "LCV_TOKEN")
  
  if [[ "$AM" == "0x0000000000000000000000000000000000000000" ]] || \
     [[ "$IC" == "0x0000000000000000000000000000000000000000" ]] || \
     [[ "$RD" == "0x0000000000000000000000000000000000000000" ]]; then
    echo "ERROR: 缺少必要的合约地址，请先完成 FullB2 部署"
    exit 1
  fi
  
  # 使用现有的部署脚本
  export RPC_URL
  export PRIVATE_KEY
  export DEPLOYMENTS_JSON
  
  if [[ "$DRY_RUN" == "1" ]]; then
    echo "DRY_RUN: 将执行 keeper/deploy_node_reward.sh"
  else
    bash "$ROOT_DIR/keeper/deploy_node_reward.sh"
  fi
  echo ""
else
  echo "== 跳过 Node 部署 =="
  echo ""
fi

# ============================================================
# 步骤 5: 部署 Node Shop (可选)
# ============================================================
if [[ "$SKIP_NODE_SHOP" != "1" ]]; then
  echo "== 步骤 5: 部署 Node Shop (BuyNode, ThreeBuyNode) =="
  echo "注意: 在 BSC 测试网上，你可能需要使用真实的 USDT 地址"
  echo "      而不是部署 Mock USDT"
  echo ""
  read -p "是否部署 Node Shop？(y/n) " -n 1 -r
  echo ""
  if [[ $REPLY =~ ^[Yy]$ ]]; then
    need PRIVATE_KEY
    
    # 检查是否需要使用真实 USDT
    USDT=$(py_get "USDT")
    if [[ "$USDT" == "0x0000000000000000000000000000000000000000" ]]; then
      echo "提示: BSC 测试网 USDT 地址: 0x337610d27c682E347C9cD60BD4b3b107C9d34dDd"
      read -p "使用测试网 USDT？(y/n，n 将部署 Mock) " -n 1 -r
      echo ""
      if [[ $REPLY =~ ^[Yy]$ ]]; then
        USDT="0x337610d27c682E347C9cD60BD4b3b107C9d34dDd"
        py_set "$DEPLOYMENTS_JSON" "USDT" "$USDT"
      fi
    fi
    
    export RPC_URL
    export PRIVATE_KEY
    export DEPLOYMENTS_JSON
    
    if [[ "$DRY_RUN" == "1" ]]; then
      echo "DRY_RUN: 将执行 keeper/deploy_node_shop.sh"
    else
      bash "$ROOT_DIR/keeper/deploy_node_shop.sh"
    fi
  fi
  echo ""
else
  echo "== 跳过 Node Shop 部署 =="
  echo ""
fi

# ============================================================
# 完成
# ============================================================
echo "== 部署完成 =="
echo "所有合约地址已保存到: $DEPLOYMENTS_JSON"
echo ""
echo "下一步："
echo "1. 检查部署的合约地址"
echo "2. 配置前端使用新的 deployments.json"
echo "3. 在 BSCScan 上验证合约（如果启用了 VERIFY=1）"
echo ""

