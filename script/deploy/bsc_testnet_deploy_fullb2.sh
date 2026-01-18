#!/usr/bin/env bash
set -euo pipefail

# ============================================================
# BSC 测试网：一键部署 Full B2（核心交互 + Bond + B2 奖励 + 撤LP兜底）
#
# 目标：
# - 新增一个“独立部署入口脚本文件”，专门用于 BSC Testnet（chainId=97）
# - 不影响/不修改你现有的 Anvil 启动脚本（script/dev/up-anvil-dual.sh）
#
# 用法（推荐）：
# 1) 复制环境变量模板（文件会被 .gitignore 忽略，避免泄露私钥）
#    cp .env.bsc_testnet.example .env.bsc_testnet.local
# 2) 编辑 .env.bsc_testnet.local 填好参数
# 3) 运行
#    bash script/deploy/bsc_testnet_deploy_fullb2.sh
#
# 可选：
# - ENV_FILE=/path/to/file   指定环境变量文件（默认自动找 .env.bsc_testnet.local）
# - RPC_URL=...             指定 RPC（默认用 foundry.toml 里的 bsc_testnet）
# - VERIFY=1                开启 verify（需要 BSCSCAN_API_KEY）
# - DRY_RUN=1               仅打印将要执行的命令，不广播交易
# ============================================================

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT_DIR"

ENV_FILE="${ENV_FILE:-}"
if [[ -z "$ENV_FILE" ]]; then
  if [[ -f "$ROOT_DIR/.env.bsc_testnet.local" ]]; then
    ENV_FILE="$ROOT_DIR/.env.bsc_testnet.local"
  elif [[ -f "$ROOT_DIR/.env" ]]; then
    # 兼容你自己已有的 .env（如果你喜欢用 .env）
    ENV_FILE="$ROOT_DIR/.env"
  else
    ENV_FILE=""
  fi
fi

if [[ -n "$ENV_FILE" ]]; then
  echo "== load env =="
  echo "ENV_FILE=$ENV_FILE"
  # shellcheck disable=SC1090
  source "$ENV_FILE"
fi

need() {
  local k="$1"
  if [[ -z "${!k:-}" ]]; then
    echo "ERROR: missing env: $k"
    exit 1
  fi
}

echo ""
echo "== validate required env =="
# 说明：05_DeployFull_Bond_B2.s.sol 需要这些变量
need PRIVATE_KEY_HEX
need OWNER
need TREASURY_ADDRESS
need EPH_TOKEN
need LCV_TOKEN
need PRICE_ORACLE
need LCV_EPH_PAIR

RPC_URL="${RPC_URL:-bsc_testnet}" # foundry.toml 里已配置了 rpc_endpoints.bsc_testnet
VERIFY="${VERIFY:-0}"
DRY_RUN="${DRY_RUN:-0}"

# Foundry 的 vm.envUint("PRIVATE_KEY") 最稳妥是传“十进制 uint256”
# 所以我们把 PRIVATE_KEY_HEX（0x...）转换成十进制并 export PRIVATE_KEY
if [[ "${PRIVATE_KEY_HEX}" != 0x* ]]; then
  echo "ERROR: PRIVATE_KEY_HEX 必须以 0x 开头（例如 0xabc...）"
  exit 1
fi
export PRIVATE_KEY
PRIVATE_KEY="$(cast to-dec "$PRIVATE_KEY_HEX")"

DEPLOYER_ADDR="$(cast wallet address --private-key "$PRIVATE_KEY_HEX")"
echo "OK: deployer=$DEPLOYER_ADDR"
echo "OK: rpc=$RPC_URL"
echo "OK: owner=$OWNER"
echo "OK: treasury=$TREASURY_ADDRESS"
echo "OK: EPH_TOKEN=$EPH_TOKEN"
echo "OK: LCV_TOKEN=$LCV_TOKEN"
echo "OK: PRICE_ORACLE=$PRICE_ORACLE"
echo "OK: LCV_EPH_PAIR=$LCV_EPH_PAIR"

echo ""
echo "== sanity: chain-id should be 97 (BSC testnet) =="
if command -v cast >/dev/null 2>&1; then
  cast chain-id --rpc-url "$RPC_URL" | sed 's/^/chainId -> /'
fi

COMMON_ARGS=(--rpc-url "$RPC_URL" -vv)
VERIFY_ARGS=()
if [[ "$VERIFY" == "1" ]]; then
  if [[ -z "${BSCSCAN_API_KEY:-}" ]]; then
    echo "ERROR: VERIFY=1 需要 BSCSCAN_API_KEY"
    exit 1
  fi
  VERIFY_ARGS=(--verify --etherscan-api-key "$BSCSCAN_API_KEY")
fi

CMD=(forge script script/deploy/05_DeployFull_Bond_B2.s.sol:DeployFullBondB2 "${COMMON_ARGS[@]}" --broadcast "${VERIFY_ARGS[@]}")

echo ""
echo "== deploy full b2 =="
echo "Will run:"
printf ' %q' "${CMD[@]}"
echo ""

if [[ "$DRY_RUN" == "1" ]]; then
  echo "DRY_RUN=1 -> skip broadcasting transactions."
  exit 0
fi

"${CMD[@]}"

echo ""
echo "== outputs =="
echo "05 脚本会写入：$ROOT_DIR/testdata/deploy_full_bond_b2.json"
if [[ -f "$ROOT_DIR/testdata/deploy_full_bond_b2.json" ]]; then
  ts="$(date +%Y%m%d-%H%M%S)"
  mkdir -p "$ROOT_DIR/deployments"
  cp -f "$ROOT_DIR/testdata/deploy_full_bond_b2.json" "$ROOT_DIR/deployments/bsc_testnet_fullb2_${ts}.json"
  echo "OK: archived -> deployments/bsc_testnet_fullb2_${ts}.json"
else
  echo "WARN: deploy_full_bond_b2.json not found (deploy may have failed)."
fi

echo ""
echo "== done =="


