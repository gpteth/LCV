#!/usr/bin/env bash
set -euo pipefail

# 作用：
# - 把 Foundry deploy scripts 输出的地址文件：
#   - testdata/deploy_local_deps.json
#   - testdata/deploy_full_bond_b2.json
#   同步到前端的 public/ 目录
#
# 这样前端启动后会自动加载：
# - /deploy_local_deps.json
# - /deploy_full_bond_b2.json
#
# 用法：
#   bash script/frontend/SyncFrontendDeployments.sh

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

SRC1="$ROOT_DIR/testdata/deploy_local_deps.json"
SRC2="$ROOT_DIR/testdata/deploy_full_bond_b2.json"
# 目标前端 public 目录：
# - 默认：同仓库下的 ./lcv-frontend/public（本仓库里也能跑）
# - 如果你把前端放到“另一个仓库/目录”，可以在运行脚本时指定：
#   FRONTEND_PUBLIC_DIR="/abs/path/to/lcv-frontend/public" bash script/frontend/SyncFrontendDeployments.sh
DEST_DIR="${FRONTEND_PUBLIC_DIR:-$ROOT_DIR/lcv-frontend/public}"

mkdir -p "$DEST_DIR"

if [[ ! -f "$SRC1" ]]; then
  echo "ERROR: missing $SRC1"
  echo "你需要先跑：forge script script/deploy/00_DeployLocalDeps_Anvil.s.sol ..."
  exit 1
fi

if [[ ! -f "$SRC2" ]]; then
  echo "ERROR: missing $SRC2"
  echo "你需要先跑：forge script script/deploy/05_DeployFull_Bond_B2.s.sol ..."
  exit 1
fi

cp -f "$SRC1" "$DEST_DIR/deploy_local_deps.json"
cp -f "$SRC2" "$DEST_DIR/deploy_full_bond_b2.json"

echo "OK: synced to:"
echo " - $DEST_DIR/deploy_local_deps.json"
echo " - $DEST_DIR/deploy_full_bond_b2.json"


