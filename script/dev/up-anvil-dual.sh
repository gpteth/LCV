#!/usr/bin/env bash
set -euo pipefail

# 一键启动双 Anvil + 双链部署 + 同步 Vue deployments
#
# 目标：
# - 8558 / chainId=31337  -> lcv-vue-frontend/public/deployments.json
# - 8559 / chainId=31338  -> lcv-vue-frontend/public/deployments-8559.json
#
# 用法：
#   bash script/dev/up-anvil-dual.sh
#
# 可选环境变量：
# - ANVIL_HOST: 默认 0.0.0.0
# - ANVIL_PORT_31337: 默认 8558
# - ANVIL_PORT_31338: 默认 8559
# - CHAIN_ID_31337: 默认 31337
# - CHAIN_ID_31338: 默认 31338
# - PRIVATE_KEY_HEX: 部署者私钥（hex，0x 开头）。默认使用 anvil 第一个账户私钥。
# - TREASURY_ADDRESS: 国库地址（默认=OWNER）
#
# 说明：
# - 本仓库的 Foundry 部署脚本会写死输出到：
#   testdata/deploy_local_deps.json / testdata/deploy_full_bond_b2.json
#   所以我们会在两条链之间“复制并重命名”来避免互相覆盖。

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT_DIR"

export FOUNDRY_DISABLE_NIGHTLY_WARNING=1

ANVIL_HOST="${ANVIL_HOST:-0.0.0.0}"
ANVIL_PORT_31337="${ANVIL_PORT_31337:-8558}"
ANVIL_PORT_31338="${ANVIL_PORT_31338:-8559}"
CHAIN_ID_31337="${CHAIN_ID_31337:-31337}"
CHAIN_ID_31338="${CHAIN_ID_31338:-31338}"

RPC_31337="http://127.0.0.1:${ANVIL_PORT_31337}"
RPC_31338="http://127.0.0.1:${ANVIL_PORT_31338}"

# genesis timestamp 设置：
# - now：使用“当前真实时间”（更接近公链，startTime 会是 10 位 Unix 秒）
# - 0：从 1970 开始（方便某些测试）
# - 也可以直接填数字秒（例如 1766214414）
GENESIS_TS="${GENESIS_TS:-now}"
TS_ARGS=()
if [[ "$GENESIS_TS" != "now" ]]; then
  TS_ARGS=(--timestamp "$GENESIS_TS")
fi

# 是否持久化链状态（默认开启：重启后交易/合约都还在）
PERSIST="${PERSIST:-1}"
# state 文件目录（默认放在仓库下，便于你拷贝/备份）
STATE_DIR="${STATE_DIR:-$ROOT_DIR/.anvil-state}"
# 定时落盘间隔秒（避免异常退出导致丢 state；数字越小写盘越频繁）
STATE_INTERVAL="${STATE_INTERVAL:-5}"
# 如果 state 已存在，是否跳过“重新部署”（默认跳过，保证历史交易/地址都还在）
SKIP_DEPLOY_IF_STATE="${SKIP_DEPLOY_IF_STATE:-1}"

# anvil 默认第一个账户私钥
DEFAULT_PK_HEX="0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80"
PRIVATE_KEY_HEX="${PRIVATE_KEY_HEX:-$DEFAULT_PK_HEX}"

OWNER="$(cast wallet address --private-key "$PRIVATE_KEY_HEX")"
TREASURY_ADDRESS="${TREASURY_ADDRESS:-$OWNER}"

# Foundry env: PRIVATE_KEY 需要 uint256（十进制）
PRIVATE_KEY_DEC="$(cast to-dec "$PRIVATE_KEY_HEX")"

echo "== config =="
echo "ROOT_DIR=$ROOT_DIR"
echo "RPC_31337=$RPC_31337 (chainId=$CHAIN_ID_31337)"
echo "RPC_31338=$RPC_31338 (chainId=$CHAIN_ID_31338)"
echo "OWNER=$OWNER"
echo "TREASURY_ADDRESS=$TREASURY_ADDRESS"
echo "GENESIS_TS=$GENESIS_TS"
echo "PERSIST=$PERSIST"
if [[ "$PERSIST" == "1" ]]; then
  echo "STATE_DIR=$STATE_DIR"
  echo "STATE_INTERVAL=$STATE_INTERVAL"
fi

echo ""
echo "== stop old anvil (by port) =="
if command -v lsof >/dev/null 2>&1; then
  # 先 TERM 给 anvil 写 state 的机会（如果开启了 PERSIST）
  P1="$(lsof -ti tcp:"$ANVIL_PORT_31337" || true)"
  P2="$(lsof -ti tcp:"$ANVIL_PORT_31338" || true)"
  if [[ -n "$P1" ]]; then kill -TERM $P1 || true; fi
  if [[ -n "$P2" ]]; then kill -TERM $P2 || true; fi
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    sleep 0.2
    L1="$(lsof -ti tcp:"$ANVIL_PORT_31337" || true)"
    L2="$(lsof -ti tcp:"$ANVIL_PORT_31338" || true)"
    [[ -z "$L1" && -z "$L2" ]] && break
  done
  # 仍未退出再强杀（避免端口占用导致启动失败）
  (lsof -ti tcp:"$ANVIL_PORT_31337" | xargs -r kill -9) || true
  (lsof -ti tcp:"$ANVIL_PORT_31338" | xargs -r kill -9) || true
else
  echo "WARN: lsof not found, skip killing old processes."
fi

echo ""
echo "== start anvil nodes =="
if [[ "$PERSIST" == "1" ]]; then
  mkdir -p "$STATE_DIR"
  # 用“目录 dump”方式，配合 --state-interval 才会持续生成/刷新 state.json
  S1_DIR="$STATE_DIR/anvil-${ANVIL_PORT_31337}"
  S2_DIR="$STATE_DIR/anvil-${ANVIL_PORT_31338}"
  mkdir -p "$S1_DIR" "$S2_DIR"

  LOAD1=()
  LOAD2=()
  [[ -f "$S1_DIR/state.json" ]] && LOAD1=(--load-state "$S1_DIR/state.json")
  [[ -f "$S2_DIR/state.json" ]] && LOAD2=(--load-state "$S2_DIR/state.json")

  nohup anvil --host "$ANVIL_HOST" --port "$ANVIL_PORT_31337" --chain-id "$CHAIN_ID_31337" \
    ${TS_ARGS[@]+"${TS_ARGS[@]}"} ${LOAD1[@]+"${LOAD1[@]}"} --dump-state "$S1_DIR" --state-interval "$STATE_INTERVAL" \
    > "/tmp/anvil-${ANVIL_PORT_31337}.log" 2>&1 &
  nohup anvil --host "$ANVIL_HOST" --port "$ANVIL_PORT_31338" --chain-id "$CHAIN_ID_31338" \
    ${TS_ARGS[@]+"${TS_ARGS[@]}"} ${LOAD2[@]+"${LOAD2[@]}"} --dump-state "$S2_DIR" --state-interval "$STATE_INTERVAL" \
    > "/tmp/anvil-${ANVIL_PORT_31338}.log" 2>&1 &
else
  nohup anvil --host "$ANVIL_HOST" --port "$ANVIL_PORT_31337" --chain-id "$CHAIN_ID_31337" \
    ${TS_ARGS[@]+"${TS_ARGS[@]}"} > "/tmp/anvil-${ANVIL_PORT_31337}.log" 2>&1 &
  nohup anvil --host "$ANVIL_HOST" --port "$ANVIL_PORT_31338" --chain-id "$CHAIN_ID_31338" \
    ${TS_ARGS[@]+"${TS_ARGS[@]}"} > "/tmp/anvil-${ANVIL_PORT_31338}.log" 2>&1 &
fi
sleep 0.4

echo ""
echo "== sanity: chain-id =="
cast chain-id --rpc-url "$RPC_31337" | sed "s/^/31337 rpc -> /"
cast chain-id --rpc-url "$RPC_31338" | sed "s/^/31338 rpc -> /"

deploy_chain() {
  local rpc="$1"
  local cid="$2"
  local suffix="$3" # e.g. 8558 / 8559

  echo ""
  echo "== deploy local deps (chainId=${cid}) =="
  rm -f testdata/deploy_local_deps.json testdata/deploy_full_bond_b2.json

  PRIVATE_KEY="$PRIVATE_KEY_DEC" forge script script/deploy/00_DeployLocalDeps_Anvil.s.sol:DeployLocalDepsAnvil \
    --rpc-url "$rpc" --broadcast -vv

  cp -f testdata/deploy_local_deps.json "testdata/deploy_local_deps_${suffix}.json"

  # 读取 local deps 并导出给 05 脚本
  # shellcheck disable=SC2046
  export $(python3 - <<'PY'
import json
j=json.load(open('testdata/deploy_local_deps.json'))
for k in ['EPH_TOKEN','LCV_TOKEN','PRICE_ORACLE','LCV_EPH_PAIR','PANCAKE_V2_ROUTER']:
    print(f"{k}={j[k]}")
PY
)

  echo ""
  echo "== deploy full b2 (chainId=${cid}) =="
  PRIVATE_KEY="$PRIVATE_KEY_DEC" OWNER="$OWNER" TREASURY_ADDRESS="$TREASURY_ADDRESS" \
  forge script script/deploy/05_DeployFull_Bond_B2.s.sol:DeployFullBondB2 \
    --rpc-url "$rpc" --broadcast -vv

  cp -f testdata/deploy_full_bond_b2.json "testdata/deploy_full_bond_b2_${suffix}.json"
}

# 若已有持久化 state，且你希望保留历史交易/合约地址，则跳过重新部署
maybe_skip_deploy() {
  local port="$1"
  local cid="$2"
  if [[ "$PERSIST" == "1" && "$SKIP_DEPLOY_IF_STATE" == "1" ]]; then
    local sdir="$STATE_DIR/anvil-${port}"
    if [[ -f "$sdir/state.json" ]]; then
      echo ""
      echo "== state exists for port ${port} (chainId=${cid}), skip deploy =="
      # 如果你之前生成过 deployments，就从 state 目录拷回前端（避免误用旧文件）
      if [[ "$cid" == "$CHAIN_ID_31337" && -f "$STATE_DIR/deployments-31337.json" ]]; then
        cp -f "$STATE_DIR/deployments-31337.json" "$ROOT_DIR/lcv-vue-frontend/public/deployments.json"
        echo "OK: restored Vue deployments.json from $STATE_DIR/deployments-31337.json"
      fi
      if [[ "$cid" == "$CHAIN_ID_31338" && -f "$STATE_DIR/deployments-31338.json" ]]; then
        cp -f "$STATE_DIR/deployments-31338.json" "$ROOT_DIR/lcv-vue-frontend/public/deployments-8559.json"
        echo "OK: restored Vue deployments-8559.json from $STATE_DIR/deployments-31338.json"
      fi
      return 0
    fi
  fi
  return 1
}

# 1) 部署 31337，并同步到 deployments.json
if ! maybe_skip_deploy "$ANVIL_PORT_31337" "$CHAIN_ID_31337"; then
  deploy_chain "$RPC_31337" "$CHAIN_ID_31337" "8558"
  echo ""
  echo "== sync vue deployments.json (31337) =="
  bash script/frontend/SyncVueFrontendDeployments.sh
  # 备份一份到 state 目录，方便下次“只重启不部署”也能恢复 deployments
  if [[ "$PERSIST" == "1" ]]; then
    cp -f "$ROOT_DIR/lcv-vue-frontend/public/deployments.json" "$STATE_DIR/deployments-31337.json"
    echo "OK: saved $STATE_DIR/deployments-31337.json"
  fi
fi

# 2) 部署 31338，并生成 deployments-8559.json
if ! maybe_skip_deploy "$ANVIL_PORT_31338" "$CHAIN_ID_31338"; then
  deploy_chain "$RPC_31338" "$CHAIN_ID_31338" "8559"

  echo ""
  echo "== build deployments-8559.json (31338) =="
  python3 - <<'PY'
import json, os
root = os.getcwd()
src_local = os.path.join(root,'testdata/deploy_local_deps_8559.json')
src_full  = os.path.join(root,'testdata/deploy_full_bond_b2_8559.json')
dest      = os.path.join(root,'lcv-vue-frontend/public/deployments-8559.json')
local = json.load(open(src_local))
full  = json.load(open(src_full))
out = {}
out.update(local); out.update(full)
mapping = {
  'EPH_TOKEN':'EPHToken',
  'LCV_TOKEN':'LCVToken',
  'PRICE_ORACLE':'PriceOracle',
  'LCV_EPH_PAIR':'LCV_EPH_PAIR',
  'PANCAKE_V2_ROUTER':'PANCAKE_V2_ROUTER'
}
for ks,kd in mapping.items():
  v = local.get(ks)
  if v: out[kd]=v
os.makedirs(os.path.dirname(dest), exist_ok=True)
json.dump(out, open(dest,'w'), indent=2, ensure_ascii=False)
open(dest,'a').write('\n')
print('OK: wrote', dest)
PY
  if [[ "$PERSIST" == "1" ]]; then
    cp -f "$ROOT_DIR/lcv-vue-frontend/public/deployments-8559.json" "$STATE_DIR/deployments-31338.json"
    echo "OK: saved $STATE_DIR/deployments-31338.json"
  fi
fi

# 3) 还原默认 testdata/*.json 为 31337（方便你手动 SyncVueFrontendDeployments.sh）
echo ""
echo "== restore testdata/*.json as 31337 outputs =="
cp -f testdata/deploy_local_deps_8558.json testdata/deploy_local_deps.json
cp -f testdata/deploy_full_bond_b2_8558.json testdata/deploy_full_bond_b2.json

echo ""
echo "== done =="
echo "31337 frontend deployments: $ROOT_DIR/lcv-vue-frontend/public/deployments.json"
echo "31338 frontend deployments: $ROOT_DIR/lcv-vue-frontend/public/deployments-8559.json"
echo "anvil logs:"
echo " - /tmp/anvil-${ANVIL_PORT_31337}.log"
echo " - /tmp/anvil-${ANVIL_PORT_31338}.log"


