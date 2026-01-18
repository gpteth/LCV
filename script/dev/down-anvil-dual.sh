#!/usr/bin/env bash
set -euo pipefail

# 停止双 Anvil（按端口杀进程）
#
# 用法：
#   bash script/dev/down-anvil-dual.sh
#
# 可选环境变量：
# - ANVIL_PORT_31337: 默认 8558
# - ANVIL_PORT_31338: 默认 8559

ANVIL_PORT_31337="${ANVIL_PORT_31337:-8558}"
ANVIL_PORT_31338="${ANVIL_PORT_31338:-8559}"

echo "== stop anvil by ports =="

if ! command -v lsof >/dev/null 2>&1; then
  echo "ERROR: lsof not found. Please install it or kill the processes manually."
  exit 1
fi

# 先优雅退出（TERM），给 anvil 机会把 --state/--dump-state 写盘
P1="$(lsof -ti tcp:"$ANVIL_PORT_31337" || true)"
P2="$(lsof -ti tcp:"$ANVIL_PORT_31338" || true)"

if [[ -n "$P1" ]]; then
  kill -TERM $P1 || true
fi
if [[ -n "$P2" ]]; then
  kill -TERM $P2 || true
fi

# 等待端口释放（最多 2 秒），仍不退出再强杀
for _ in 1 2 3 4 5 6 7 8 9 10; do
  sleep 0.2
  L1="$(lsof -ti tcp:"$ANVIL_PORT_31337" || true)"
  L2="$(lsof -ti tcp:"$ANVIL_PORT_31338" || true)"
  [[ -z "$L1" && -z "$L2" ]] && break
done

(lsof -ti tcp:"$ANVIL_PORT_31337" | xargs -r kill -9) || true
(lsof -ti tcp:"$ANVIL_PORT_31338" | xargs -r kill -9) || true

echo "OK"


