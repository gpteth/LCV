#!/usr/bin/env bash
set -euo pipefail

# 作用：
# - 读取 Foundry 部署脚本输出：
#   - testdata/deploy_local_deps.json
#   - testdata/deploy_full_bond_b2.json
# - 合并并“映射 key”生成 Vue 前端使用的：
#   - lcv-vue-frontend/public/deployments.json
#
# 说明：
# - deploy_local_deps.json 里的 key 是 EPH_TOKEN/LCV_TOKEN/PRICE_ORACLE...
# - Vue 前端（lcv-vue-frontend）里我们约定 key 为 EPHToken/LCVToken/PriceOracle...
#   所以需要做一次映射合并，避免前端连错地址导致 eth_call 返回 0x（BAD_DATA）
#
# 用法：
#   bash script/frontend/SyncVueFrontendDeployments.sh
#
# 可选：
#   FRONTEND_PUBLIC_DIR="/abs/path/to/lcv-vue-frontend/public" bash script/frontend/SyncVueFrontendDeployments.sh

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

SRC_LOCAL="$ROOT_DIR/testdata/deploy_local_deps.json"
SRC_FULL="$ROOT_DIR/testdata/deploy_full_bond_b2.json"

DEST_DIR="${FRONTEND_PUBLIC_DIR:-$ROOT_DIR/lcv-vue-frontend/public}"
DEST_FILE="$DEST_DIR/deployments.json"

mkdir -p "$DEST_DIR"

if [[ ! -f "$SRC_LOCAL" ]]; then
  echo "ERROR: missing $SRC_LOCAL"
  echo "你需要先跑：forge script script/deploy/00_DeployLocalDeps_Anvil.s.sol ..."
  exit 1
fi

if [[ ! -f "$SRC_FULL" ]]; then
  echo "ERROR: missing $SRC_FULL"
  echo "你需要先跑：forge script script/deploy/05_DeployFull_Bond_B2.s.sol ..."
  exit 1
fi

python3 - "$SRC_LOCAL" "$SRC_FULL" "$DEST_FILE" <<'PY'
import json, sys

src_local, src_full, dest = sys.argv[1], sys.argv[2], sys.argv[3]

with open(src_local, "r", encoding="utf-8") as f:
    local = json.load(f)
with open(src_full, "r", encoding="utf-8") as f:
    full = json.load(f)

out = {}

# 1) 原样合并（保留原 key，便于脚本/排查）
out.update(local)
out.update(full)

# 2) key 映射：把 deploy_local_deps 的下划线 key 映射成 Vue 前端习惯的 key
mapping = {
    "EPH_TOKEN": "EPHToken",
    "LCV_TOKEN": "LCVToken",
    "PRICE_ORACLE": "PriceOracle",
    "LCV_EPH_PAIR": "LCV_EPH_PAIR",
    "PANCAKE_V2_ROUTER": "PANCAKE_V2_ROUTER",
}
for k_src, k_dst in mapping.items():
    v = local.get(k_src)
    if v:
        out[k_dst] = v

with open(dest, "w", encoding="utf-8") as f:
    json.dump(out, f, indent=2, ensure_ascii=False)
    f.write("\n")

print(f"OK: wrote {dest}")
PY

echo "OK: synced Vue deployments to:"
echo " - $DEST_FILE"


