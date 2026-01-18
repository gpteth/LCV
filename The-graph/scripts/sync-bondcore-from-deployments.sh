#!/usr/bin/env bash
set -euo pipefail

# 从 Vue 前端 deployments 文件中读取 BondCore / AccountManager 地址，并写入 The Graph 子图的 subgraph.yaml
#
# 用法：
#   bash The-graph/scripts/sync-bondcore-from-deployments.sh 8558
#   bash The-graph/scripts/sync-bondcore-from-deployments.sh 8559
#
# 说明：
# - 8558 => lcv-vue-frontend/public/deployments.json（chainId=31337）
# - 8559 => lcv-vue-frontend/public/deployments-8559.json（chainId=31338）

PORT="${1:-}"
if [[ -z "$PORT" ]]; then
  echo "Usage: bash The-graph/scripts/sync-bondcore-from-deployments.sh <8558|8559>"
  exit 1
fi

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

if [[ "$PORT" == "8558" ]]; then
  DEP="$ROOT_DIR/lcv-vue-frontend/public/deployments.json"
elif [[ "$PORT" == "8559" ]]; then
  DEP="$ROOT_DIR/lcv-vue-frontend/public/deployments-8559.json"
else
  echo "ERROR: unsupported port: $PORT (expected 8558 or 8559)"
  exit 1
fi

SUBGRAPH_YAML="$ROOT_DIR/The-graph/subgraph-bondcore/subgraph.yaml"

if [[ ! -f "$DEP" ]]; then
  echo "ERROR: deployments not found: $DEP"
  exit 1
fi
if [[ ! -f "$SUBGRAPH_YAML" ]]; then
  echo "ERROR: subgraph.yaml not found: $SUBGRAPH_YAML"
  exit 1
fi

BC_ADDR="$(python3 - <<PY
import json
print(json.load(open("$DEP"))["BondCore"])
PY
)"

AM_ADDR="$(python3 - <<PY
import json
print(json.load(open("$DEP"))["AccountManager"])
PY
)"

SUBGRAPH_YAML="$SUBGRAPH_YAML" BC_ADDR="$BC_ADDR" AM_ADDR="$AM_ADDR" python3 - <<'PY'
import os
import re
from pathlib import Path

bc_addr = os.environ["BC_ADDR"]
am_addr = os.environ["AM_ADDR"]
p = Path(os.environ["SUBGRAPH_YAML"])
# 兼容：历史上某些脚本误把 "\\n" 字面量写进 yaml，先纠正成真正换行
raw = p.read_text(encoding="utf-8").replace("\\\\n", "\n")
s = raw.splitlines(keepends=True)

target = {
    "BondCore": bc_addr,
    "AccountManager": am_addr,
}
re_name = re.compile(r"^\s*name:\s*(\S+)\s*$")
re_addr = re.compile(r'^(\s*address:\s*)"0x[a-fA-F0-9]{40}"\s*$')

current = None
counts = {k: 0 for k in target.keys()}

for i, line in enumerate(s):
    m = re_name.match(line.rstrip("\n"))
    if m:
        nm = m.group(1)
        current = nm if nm in target else None
        continue

    if current in target:
        m2 = re_addr.match(line.rstrip("\n"))
        if m2:
            s[i] = m2.group(1) + f"\"{target[current]}\"" + "\n"
            counts[current] += 1
            current = None

if counts["BondCore"] != 1 or counts["AccountManager"] != 1:
    raise SystemExit(
        f"ERROR: expected to replace 1 BondCore + 1 AccountManager address, got BondCore={counts['BondCore']}, AccountManager={counts['AccountManager']}"
    )

p.write_text("".join(s), encoding="utf-8")
print("OK: updated subgraph.yaml BondCore address ->", bc_addr)
print("OK: updated subgraph.yaml AccountManager address ->", am_addr)
PY

echo "OK: deployments = $DEP"
echo "OK: subgraph.yaml = $SUBGRAPH_YAML"


